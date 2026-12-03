/// 本机自装的帧服务（P1-2）。
///
/// App 只发 `app` 帧、按 `request_id` 收 `app_result` / `app_error`；
/// 安装态、授权判定、版本与包校验全在主机（D1 / D14）。管理 op 走
/// 已认证连接 + 主机确认门的 `approval_token`，运行 op 走
/// `install_session_token`。
library;

import 'dart:async';

import 'package:package_info_plus/package_info_plus.dart';
import 'package:uuid/uuid.dart';

import '../../peer/models/app_frames.dart';
import '../../peer/services/peer_connection_manager.dart';
import '../../storage/pouch_session.dart';
import 'miniapp_install_models.dart';
import 'miniapp_launch.dart';

typedef MiniAppInstallSender = Future<bool> Function(
  String peerId,
  Map<String, dynamic> frame,
);

typedef MiniAppClientVersionReader = Future<String> Function();

/// 与 `pubspec.yaml` 的 `version: 1.0.24+1` 对齐；升级发版时同步改这里。
/// 只在平台插件读不到版本时兜底，不能是空串或非 semver。
const String kMiniAppFallbackClientVersion = '1.0.24';

/// D15：`install` / `publish` / `submit` 的超时是 300s，且超时代表「结果未知」。
/// 只给 E1-4 分享安装 prepare/commit 放宽；其它 op 保持既有 15s 默认。
const Duration kMiniAppSharedInstallTimeout = Duration(seconds: 300);

/// E1-7 生命周期（self 升级 / 回滚 / 卸载）也走 `install` op，同样按 D15
/// 用 300s，且回包丢失一律标记「结果未知」，UI 不得自动换令牌二次提交。
const Duration kMiniAppInstallTimeout = Duration(seconds: 300);

final RegExp _kMiniAppSemver =
    RegExp(r'^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$');

String _normalizeClientVersion(String raw) {
  final trimmed = raw.trim();
  // PackageInfo.version 一般不含 buildNumber；万一带回 `+1`，先去掉 build
  // metadata，保持主机 minClientVersion 解析口径稳定。
  return trimmed.split('+').first;
}

/// 生产默认：读本机真实 App 版本。测试通过构造参数
/// `clientVersionReader` 注入固定 semver。
Future<String> readMiniAppClientVersion() async {
  try {
    final normalized =
        _normalizeClientVersion((await PackageInfo.fromPlatform()).version);
    if (_kMiniAppSemver.hasMatch(normalized)) return normalized;
  } catch (_) {
    // 平台通道不可用（flutter_test / 桌面未注册插件）时走发版常量。
  }
  return kMiniAppFallbackClientVersion;
}

class MiniAppInstallException implements Exception {
  const MiniAppInstallException(
    this.code,
    this.message, {
    this.requestId,
    this.details,
    this.unknownOutcome = false,
  });

  final String code;
  final String message;

  /// 超时 / 断线后仍可用同一个 request_id 向主机查询幂等结果。
  final String? requestId;

  /// 主机 `app_error` 的结构化上下文。E1-4 失败链会带 `details.chain`
  /// 或把 `chain` 展开在 error 对象顶层，两种都保留。
  final Map<String, Object?>? details;

  /// commit 超时 / 断线时主机可能已经写入安装态，不能自动换 token 重试。
  final bool unknownOutcome;

  bool get isUnknownOutcome => unknownOutcome || code == 'E_TIMEOUT';

  /// 失败链里最后一个非 ok 步骤；供 UI 显示「失败步骤」。
  String? get failingStep {
    final chain = details?['chain'];
    if (chain is! List || chain.isEmpty) return null;
    for (final raw in chain.reversed) {
      final step = MiniAppChainStep.fromJson(raw);
      if (step.name.isNotEmpty && step.status != 'ok') return step.name;
    }
    final last = MiniAppChainStep.fromJson(chain.last);
    return last.name.isEmpty ? null : last.name;
  }

  @override
  String toString() => '$code: $message';
}

class MiniAppInstallService {
  MiniAppInstallService({
    MiniAppInstallSender? send,
    Future<PouchSession?> Function()? readActive,
    this.peerId,
    Stream<PeerControlEvent>? events,
    this.timeout = const Duration(seconds: 15),
    this.sharedTimeout = kMiniAppSharedInstallTimeout,
    this.installTimeout = kMiniAppInstallTimeout,
    MiniAppClientVersionReader? clientVersionReader,
  })  : _send = send ?? PeerConnectionManager.instance.sendControl,
        _readActive = readActive ?? PouchSessionStore.readActive,
        _clientVersionReader = clientVersionReader ?? readMiniAppClientVersion,
        events = events ?? PeerConnectionManager.instance.controlEvents;

  final MiniAppInstallSender _send;
  final Future<PouchSession?> Function() _readActive;
  final MiniAppClientVersionReader _clientVersionReader;
  /// 测试注入：跳过读登录态。
  final String? peerId;
  final Stream<PeerControlEvent> events;
  final Duration timeout;
  final Duration sharedTimeout;
  final Duration installTimeout;
  final Uuid _uuid = const Uuid();
  String _lastHostPeerId = '';

  /// 本服务实际发帧用的主机 peerId。`_sendFrame` 已按
  /// `peerId → PouchSessionStore.readActive().hostPeerId` 解析过一次，
  /// 这里把结果暴露给会话层做 effect 帧来源过滤（E1-8）。
  String get hostPeerId {
    final injected = peerId?.trim() ?? '';
    return injected.isNotEmpty ? injected : _lastHostPeerId;
  }

  Future<MiniAppInstallPrepare> prepare({
    required String appId,
    required String draftId,
    String source = 'self',
  }) async {
    final reply = await _requestRaw(
      'install',
      <String, Object?>{
        'phase': 'prepare',
        'app_id': appId,
        'draft_id': draftId,
        'source': source,
      },
      timeout: installTimeout,
      unknownOutcomeOnFailure: true,
    );
    return MiniAppInstallPrepare.fromJson(reply);
  }

  Future<MiniAppInstallResult> commit({
    required String approvalToken,
    required Map<String, bool> grants,
    String source = 'self',
  }) async {
    final reply = await _requestRaw(
      'install',
      <String, Object?>{
        'phase': 'commit',
        'source': source,
        'grants': grants,
      },
      approvalToken: approvalToken,
      timeout: installTimeout,
      unknownOutcomeOnFailure: true,
    );
    return MiniAppInstallResult.fromJson(reply);
  }

  /// P2-E1-4：group|link 分享安装的 prepare。包字节、来源、链接和真实 App
  /// 版本都交给主机按 D24 cl.7 全链重验；主机是确认门，`approval_token`
  /// 只能由 prepare 回包携带，App 不生成、不缓存授权结论。
  ///
  /// [clientVersion] 仅给测试/特殊调用覆盖；生产路径不传，由
  /// `clientVersionReader` 默认值读 `PackageInfo.fromPlatform().version`。
  /// [requestId] 只给 D15 同 id 重试 / 测试用。
  Future<MiniAppSharedPrepare> prepareShared({
    required String link,
    required String source,
    required List<List<String>> packageFiles,
    String? clientVersion,
    String? appId,
    String? requestId,
  }) async {
    final version = await _resolveClientVersion(clientVersion);
    final id = requestId ?? _uuid.v4();
    final reply = await _requestRaw(
      'install',
      _sharedFields(
        phase: 'prepare',
        link: link,
        source: source,
        packageFiles: packageFiles,
        clientVersion: version,
        appId: appId,
        requestId: id,
      ),
      requestId: id,
      timeout: sharedTimeout,
      checkSharedFrameSize: true,
    );
    return MiniAppSharedPrepare.fromJson(
      reply,
      source: source,
      clientVersion: version,
      requestId: id,
    );
  }

  /// P2-E1-4：commit 重跑全链 + 消费一次性令牌。`approval_token` 走管理帧
  /// 的确认门字段，不进会话令牌矩阵。commit 超时是「结果未知」，异常带
  /// `requestId` / `unknownOutcome`，UI 不得自动换 token 再提交。
  Future<MiniAppSharedInstallResult> commitShared({
    required String approvalToken,
    required Map<String, bool> grants,
    required String link,
    required String source,
    required List<List<String>> packageFiles,
    String? clientVersion,
    String? requestId,
  }) async {
    final id = requestId ?? _uuid.v4();
    if (approvalToken.trim().isEmpty) {
      throw MiniAppInstallException(
        kAppErrorApprovalRequired,
        '缺主机签发的 approval_token',
        requestId: id,
      );
    }
    final version = await _resolveClientVersion(clientVersion);
    final reply = await _requestRaw(
      'install',
      _sharedFields(
        phase: 'commit',
        link: link,
        source: source,
        packageFiles: packageFiles,
        clientVersion: version,
        grants: grants,
        requestId: id,
      ),
      approvalToken: approvalToken,
      requestId: id,
      timeout: sharedTimeout,
      checkSharedFrameSize: true,
      unknownOutcomeOnFailure: true,
    );
    return MiniAppSharedInstallResult.fromJson(
      reply,
      source: source,
      requestId: id,
    );
  }

  Future<String> _resolveClientVersion(String? override) async {
    String raw;
    try {
      raw = override ?? await _clientVersionReader();
    } catch (_) {
      raw = kMiniAppFallbackClientVersion;
    }
    final normalized = _normalizeClientVersion(raw);
    if (!_kMiniAppSemver.hasMatch(normalized)) {
      throw MiniAppInstallException(
        kAppErrorInputInvalid,
        'client_version 不是有效 semver: $raw',
      );
    }
    return normalized;
  }

  Map<String, Object?> _sharedFields({
    required String phase,
    required String link,
    required String source,
    required List<List<String>> packageFiles,
    required String clientVersion,
    required String requestId,
    String? appId,
    Map<String, bool>? grants,
  }) {
    if (source != 'group' && source != 'link') {
      throw MiniAppInstallException(
        kAppErrorInputInvalid,
        '分享安装只接受 group|link 来源',
        requestId: requestId,
      );
    }
    final parsed = MiniAppShareDeepLink.parse(link);
    if (parsed == null || parsed.source != source) {
      throw MiniAppInstallException(
        kAppErrorInputInvalid,
        '分享链接格式不对，或 source 与链接不一致',
        requestId: requestId,
      );
    }
    final check = validateMiniAppPackageFiles(packageFiles);
    if (!check.isValid) {
      throw MiniAppInstallException(
        check.errorCode ?? kAppErrorInputInvalid,
        check.error ?? 'package_files 非法',
        requestId: requestId,
      );
    }
    // 主机只消费帧内联 package_files；链接里的 pkg 是同一份字节，留着会
    // 让中等包超过 192 KiB 帧上限。见 stripMiniAppPackageQuery 注释。
    final frameLink = stripMiniAppPackageQuery(link);
    // app_id 以链接为准，避免 App 覆盖已签名载荷里的路由提示。
    final resolvedAppId = parsed.appId.isNotEmpty ? parsed.appId : (appId ?? '');
    return <String, Object?>{
      'phase': phase,
      'source': source,
      'link': frameLink,
      'package_files': check.files,
      'client_version': clientVersion,
      if (resolvedAppId.isNotEmpty) 'app_id': resolvedAppId,
      if (grants != null) 'grants': grants,
    };
  }

  Future<List<MiniAppInstalledApp>> list() async {
    final reply = await _requestRaw('list', const <String, Object?>{});
    final apps = reply['apps'];
    if (apps is! List) return const <MiniAppInstalledApp>[];
    return apps
        .map(MiniAppInstalledApp.fromJson)
        .where((app) => app.appId.isNotEmpty)
        .toList(growable: false);
  }

  /// P2-E1-5：主机 `get` 支持 `audit_before` / `audit_limit` 游标，用于翻更早
  /// 的 `app_audit` 行；不新增 management op。不传游标时仍是原来的首页回包。
  Future<MiniAppInstalledApp> detail(
    String appId, {
    int? auditBefore,
    int? auditLimit,
  }) async {
    final reply = await _requestRaw('get', <String, Object?>{
      'app_id': appId,
      if (auditBefore != null) 'audit_before': auditBefore,
      if (auditLimit != null) 'audit_limit': auditLimit,
    });
    return MiniAppInstalledApp.fromJson(reply);
  }

  Future<MiniAppOpenedApp> open(String appId) async {
    final reply = await _requestRaw('open', <String, Object?>{'app_id': appId});
    return MiniAppOpenedApp.fromJson(reply);
  }

  Future<Map<String, String>> setPermissions({
    required String appId,
    required String approvalToken,
    required Map<String, bool> grants,
  }) async {
    final reply = await _requestRaw(
      'permission',
      <String, Object?>{
        'app_id': appId,
        'grants': grants,
      },
      approvalToken: approvalToken,
    );
    return _stringMap(reply['grants']);
  }

  Future<void> uninstall({
    required String appId,
    required String approvalToken,
  }) async {
    await _requestRaw(
      'uninstall',
      <String, Object?>{'app_id': appId},
      approvalToken: approvalToken,
      timeout: installTimeout,
      unknownOutcomeOnFailure: true,
    );
  }

  // ---- P2-E1-7：卸载 / 更新 / 回滚（仍走 install op 的 phase） ----

  /// `get` 的原始回包里可能带 `previous_version` / 快照状态（由主机版本
  /// 决定，不强制要求）。面板展示走这条只读入口；确认令牌仍由
  /// [detail] / [rollbackPrepare] 现取现用，不从这里缓存。
  Future<MiniAppLifecycleInfo> lifecycleInfo(String appId) async {
    final reply = await _requestRaw('get', <String, Object?>{'app_id': appId});
    return MiniAppLifecycleInfo.fromJson(reply);
  }

  /// 回滚确认门：目标版本、包 hash、绑定摘要全由主机重算并签发一次性
  /// `approval_token`；App 只发 `app_id`，不指定回滚到哪个版本。
  Future<MiniAppRollbackPrepare> rollbackPrepare({
    required String appId,
  }) async {
    final reply = await _requestRaw('install', <String, Object?>{
      'phase': 'rollback.prepare',
      'app_id': appId,
    }, timeout: installTimeout, unknownOutcomeOnFailure: true);
    return MiniAppRollbackPrepare.fromJson(reply);
  }

  /// 消费 [rollbackPrepare] 签发的令牌。令牌走管理帧的 `approval_token`
  /// 字段，不进 `install_session_token` / `preview_session_token` 矩阵。
  Future<MiniAppRollbackResult> rollback({
    required String appId,
    required String approvalToken,
  }) async {
    if (approvalToken.trim().isEmpty) {
      throw const MiniAppInstallException(
        kAppErrorApprovalRequired,
        '缺主机签发的 approval_token',
      );
    }
    final reply = await _requestRaw(
        'install',
        <String, Object?>{
          'phase': 'rollback',
          'app_id': appId,
        },
        approvalToken: approvalToken,
        timeout: installTimeout,
        unknownOutcomeOnFailure: true);
    return MiniAppRollbackResult.fromJson(reply);
  }

  /// 自装应用的升级触发：复用 `install.prepare` 的 `source:'self'` 全链
  /// （主机冻结草稿、patch 位自增、签发确认令牌）。主机回包已经带
  /// `upgrade` / `installed_version`（即 previous_version）/
  /// `data_version` / `installed_data_version` / `warnings`，不另造字段；
  /// UI 用 `MiniAppUpgradeView` 扩展读 previous_version 与 dataVersion 增量。
  /// 真正切换版本、执行 `actions.migrate` 与快照原子切换在 `commit`。
  Future<MiniAppInstallPrepare> prepareUpgrade({
    required String appId,
    required String draftId,
  }) async {
    final reply = await _requestRaw('install', <String, Object?>{
      'phase': 'prepare',
      'app_id': appId,
      'draft_id': draftId,
      'source': 'self',
    }, timeout: installTimeout, unknownOutcomeOnFailure: true);
    final normalized = Map<String, Object?>.from(reply);
    final previous = reply['previous_version'];
    if (previous is String && previous.isNotEmpty) {
      // E1-7 主机可能直接回 previous_version；对齐成 MiniAppInstallPrepare
      // 已有的 installed_version 口径（升级前已装版本），不新增模型字段。
      normalized['installed_version'] = previous;
      normalized['upgrade'] = true;
    } else if (reply['installed_version'] is String &&
        (reply['installed_version'] as String).isNotEmpty) {
      // 老主机只回 installed_version 时也说明这次是升级，不凭空捏造。
      normalized['upgrade'] = true;
    }
    return MiniAppInstallPrepare.fromJson(normalized);
  }

  /// 已安装应用的 render / eval / invoke。`MiniAppInstalledExecutor` 用它
  /// 把主机能力结果带回来，App 侧运行时只是镜像。
  Future<Map<String, Object?>> runtime({
    required String op,
    required String appId,
    required String installSessionToken,
    Map<String, Object?> fields = const <String, Object?>{},
    String? requestId,
  }) async {
    final id = requestId ?? _uuid.v4();
    final frame = buildAppInstalledRuntimeRequest(
      requestId: id,
      op: op,
      appId: appId,
      installSessionToken: installSessionToken,
      fields: fields,
    );
    return _sendFrame(frame, id);
  }

  Future<Map<String, Object?>> _requestRaw(
    String op,
    Map<String, Object?> fields, {
    String? approvalToken,
    String? requestId,
    Duration? timeout,
    bool checkSharedFrameSize = false,
    bool unknownOutcomeOnFailure = false,
  }) async {
    final id = requestId ?? _uuid.v4();
    final appId = fields['app_id'] as String?;
    final frame = buildAppManagementRequest(
      requestId: id,
      op: op,
      appId: appId,
      fields: fields,
      approvalToken: approvalToken,
    );
    if (checkSharedFrameSize) {
      // 复用 app_frames.dart 的紧凑 UTF-8 字节算法；先于 validateAppRequest
      // 给出可操作提示，不让中等包只回一个泛化的 E_PAYLOAD_TOO_LARGE。
      int bytes;
      try {
        bytes = appFrameBytes(frame);
      } catch (error) {
        throw MiniAppInstallException(
          kAppErrorInputInvalid,
          'app 帧不是合法 JSON: $error',
          requestId: id,
        );
      }
      if (bytes > kAppFrameMaxBytes) {
        throw MiniAppInstallException(
          kAppErrorPayloadTooLarge,
          _sharedPackageTooLargeHint(bytes, id),
          requestId: id,
        );
      }
    }
    return _sendFrame(
      frame,
      id,
      timeout: timeout,
      unknownOutcomeOnFailure: unknownOutcomeOnFailure,
    );
  }

  String _sharedPackageTooLargeHint(int bytes, String requestId) =>
      '包过大，需带外传递 / 本批不支持（帧 $bytes 字节，'
      '上限 $kAppFrameMaxBytes 字节；request_id=$requestId）。'
      'Phase 2.5 channel zip 或 D18 pouch.write 是后续路径；'
      '请先检查已安装列表，不要自动换令牌重发。';

  Future<Map<String, Object?>> _sendFrame(
    Map<String, dynamic> frame,
    String requestId, {
    Duration? timeout,
    bool unknownOutcomeOnFailure = false,
  }) async {
    final effectiveTimeout = timeout ?? this.timeout;
    String? validation;
    try {
      validation = validateAppRequest(frame);
    } catch (error) {
      throw MiniAppInstallException(
        kAppErrorInputInvalid,
        'app 帧本地校验失败: $error',
        requestId: requestId,
      );
    }
    if (validation != null) {
      throw MiniAppInstallException(
        validation,
        'app 帧本地校验失败',
        requestId: requestId,
      );
    }
    final host = peerId ?? (await _readActive())?.hostPeerId ?? '';
    _lastHostPeerId = host.trim();
    if (host.trim().isEmpty) {
      throw MiniAppInstallException(
        'E_OFFLINE',
        '还没有连接主机',
        requestId: requestId,
      );
    }
    final done = Completer<Map<String, dynamic>>();
    var frameSent = false;
    void offline(Object error, [StackTrace? stack]) {
      if (!done.isCompleted) {
        done.completeError(
          MiniAppInstallException(
            'E_OFFLINE',
            '与主机的连接已断开: $error',
            requestId: requestId,
            unknownOutcome: unknownOutcomeOnFailure && frameSent,
          ),
        );
      }
    }

    final sub = events.listen(
      (event) {
        if (event.peerId != host) return;
        final type = AppFrameType.fromWire(event.data['type']);
        if (type != AppFrameType.appResult && type != AppFrameType.appError) {
          return;
        }
        if (event.data['request_id'] != requestId) return;
        // 会话级 request_id 可能被缓存复用；op 不一致必须当成串帧丢弃，
        // 不能把别的 op 的 result 当成当前请求消费。
        final op = event.data['op'];
        if (op is String && op.isNotEmpty && op != frame['op']) {
          return;
        }
        if (done.isCompleted) return;
        done.complete(event.data);
      },
      onError: offline,
      onDone: () => offline('control stream closed'),
    );
    try {
      final sent = await _send(host, frame);
      if (!sent) {
        throw MiniAppInstallException(
          'E_OFFLINE',
          '控制帧没有发出去',
          requestId: requestId,
        );
      }
      frameSent = true;
      final reply = await done.future.timeout(effectiveTimeout);
      if (reply['type'] == AppFrameType.appError.wireName) {
        final errorMap = _object(reply['error']);
        final code = errorMap['code'] is String
            ? errorMap['code'] as String
            : kAppErrorCapabilityUnsupported;
        final message = errorMap['message'] is String
            ? errorMap['message'] as String
            : '主机拒绝了请求';
        throw MiniAppInstallException(
          code,
          message,
          requestId: requestId,
          details: _errorDetails(errorMap),
        );
      }
      final result = reply['result'];
      final map = _object(result);
      // 主机把 patch 也放在响应顶层，合并进 result 供运行时统一消费。
      // `revision` 不合并：那是主机自己的页面 revision 序号，不是本地
      // 运行时的 baseRevision，硬套会让 patch 被当成过期而丢弃。
      for (final key in [
        'statePatch',
        'derivedPatch',
        'renderPatch',
        'baseRevision',
      ]) {
        if (reply.containsKey(key) && !map.containsKey(key)) {
          map[key] = reply[key];
        }
      }
      return map;
    } on TimeoutException {
      // D15：超时是「结果未知」。commit 的调用方必须拿同一个 request_id
      // 检查 / 重试，不能换令牌自动二次提交。
      throw MiniAppInstallException(
        'E_OFFLINE',
        '等待主机回复超时（结果未知，request_id=$requestId）',
        requestId: requestId,
        unknownOutcome: unknownOutcomeOnFailure,
      );
    } on MiniAppInstallException {
      rethrow;
    } catch (error) {
      throw MiniAppInstallException(
        'E_OFFLINE',
        '与主机通信失败: $error',
        requestId: requestId,
        unknownOutcome: unknownOutcomeOnFailure && frameSent,
      );
    } finally {
      await sub.cancel();
    }
  }
}

Map<String, Object?>? _errorDetails(Map<String, Object?> error) {
  final nested = error['details'];
  if (nested is Map) return _object(nested);
  final details = <String, Object?>{};
  for (final entry in error.entries) {
    if (entry.key == 'code' || entry.key == 'message') continue;
    details[entry.key] = entry.value;
  }
  return details.isEmpty ? null : details;
}

Map<String, Object?> _object(Object? raw) =>
    raw is Map ? Map<String, Object?>.from(raw) : <String, Object?>{};

Map<String, String> _stringMap(Object? raw) => raw is Map
    ? raw.map((key, value) => MapEntry('$key', '$value'))
    : const <String, String>{};
