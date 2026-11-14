import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' as io_client;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/update_model.dart';
import 'logger_service.dart';
import 'notification_service.dart';
import 'update_checksum.dart';
import 'update_signature.dart';

// UpdatePending 以前定义在本文件；为让 UpdateCheckResult 能携带它而不产生
// services → models → services 的循环依赖，模型移到 models 层后从这里再导出。
export '../models/update_model.dart' show UpdatePending;

/// 本机平台 / 架构（与清单 v2 的 platform/arch 同口径）。
/// 放在这里供下载与恢复共用，避免 services 之间循环 import。
String? updateLocalPlatform() {
  if (Platform.isIOS) return 'ios';
  if (Platform.isAndroid) return 'android';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isWindows) return 'windows';
  if (Platform.isLinux) return 'linux';
  return null;
}

String updateLocalArch() {
  // macOS App 是 universal 双架构；iOS / Android 安装包也不按 CPU 拆分。
  if (Platform.isMacOS || Platform.isIOS || Platform.isAndroid) {
    return 'universal';
  }
  if (Platform.isWindows) {
    final value = (Platform.environment['PROCESSOR_ARCHITECTURE'] ?? '')
        .toLowerCase();
    return value.contains('arm') ? 'arm64' : 'x86_64';
  }
  if (Platform.isLinux) {
    try {
      final result = Process.runSync('uname', ['-m']);
      if (result.exitCode == 0) {
        final machine = (result.stdout as String).trim().toLowerCase();
        if (machine.contains('aarch64') || machine.contains('arm64')) {
          return 'arm64';
        }
        if (machine.contains('x86_64') || machine.contains('amd64')) {
          return 'x86_64';
        }
        return machine;
      }
    } catch (_) {}
  }
  return 'unknown';
}

bool updatePlatformArchMatches(
  String manifestPlatform,
  String manifestArch,
  String localPlatform,
  String localArch,
) {
  if (manifestPlatform != localPlatform) return false;
  if (manifestArch == 'universal') return true;
  if (localArch == 'universal') return false;
  String normalize(String value) => switch (value.toLowerCase()) {
        'aarch64' || 'arm64' || 'arm' => 'arm64',
        'x86_64' || 'amd64' || 'x64' => 'x86_64',
        _ => value.toLowerCase(),
      };
  return normalize(manifestArch) == normalize(localArch);
}

/// 更新链路**唯一**的下载实现。
///
/// 统一负责：URL 白名单（含逐跳重定向）、文件名消毒、`.part` 临时文件、
/// 超时（可取消）与重试、可用空间预检、fileSize + sha256 强校验、原子 rename、
/// pending（含完整签名清单）持久化与安装前重校验。
class UpdateSecureDownload {
  /// [publicKeyHex] / [directory] 仅供纯逻辑测试注入；生产走内置公钥与
  /// path_provider 的 updates 目录。
  UpdateSecureDownload({
    this.publicKeyHex = kUpdatePublicKeyHex,
    this.directory,
  });

  final String publicKeyHex;
  final Directory? directory;

  static const String pendingKey = 'update_pending';
  static const String _legacyPendingPathKey = 'update_pending_install_path';
  static const String _legacyPendingVersionKey = 'update_pending_install_version';

  /// 与 [UpdateService] 共用的缓存键：下载成功后必须清掉，避免重启重复提示/下载。
  static const String cachedInfoKey = 'update_cached_info';

  /// 通知 payload / 商店地址的 SharedPreferences 键；清理由这里统一提供，
  /// 避免 UpdateService / UpdateNotificationService / 下载服务互相 import。
  static const String notificationPayloadKey = 'update_notification_payload';
  static const String storeUrlKey = 'update_store_url';

  /// 撤回水位：同 seq 的幂等撤回不会推进 `update_last_seq`，因此必须独立记录
  /// 「已撤回的最大 seq」与「已撤回的完整版本串」，供恢复/下载/重校验兜底。
  static const String yankedSeqKey = 'update_yanked_seq';
  static const String yankedVersionsKey = 'update_yanked_versions';

  /// 该版本是否已被撤回（按持久化水位判定，不依赖缓存/payload 是否被抹掉）。
  static Future<bool> isYankedVersion(UpdateInfo info) async {
    final prefs = await SharedPreferences.getInstance();
    final watermark = prefs.getInt(yankedSeqKey) ?? 0;
    final versions = prefs.getStringList(yankedVersionsKey) ?? const <String>[];
    return info.yanked ||
        info.seq <= watermark ||
        versions.contains(info.fullVersion);
  }

  /// 系统通知 id（与 [UpdateNotificationService] 共用；这里不能反向 import）。
  static const int notifIdAvailable = 9001;
  static const int notifIdReady = 9002;

  static const int maxRedirects = 5;
  static const int maxAttempts = 3;
  static const Duration connectTimeout = Duration(seconds: 15);
  static const Duration idleTimeout = Duration(seconds: 60);
  static const Duration overallTimeout = Duration(minutes: 15);

  final LoggerService _logger = LoggerService();

  static const String kTag = 'UpdateDownload';

  /// N9/N1：清通知 payload（并撤 9001）；[includeStoreUrl] / [includeReady]
  /// 用于撤回与「已完成安装」这类需要把整条更新链路清干净的场景。
  static Future<void> clearNotificationPayload({
    bool includeStoreUrl = false,
    bool includeReady = false,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(notificationPayloadKey);
    if (includeStoreUrl) await prefs.remove(storeUrlKey);
    await NotificationService().cancelNotification(notifIdAvailable);
    if (includeReady) {
      await NotificationService().cancelNotification(notifIdReady);
    }
  }

  Future<Directory> _downloadDirectory() async =>
      directory ?? await _defaultDirectory();

  /// 下载、校验并登记 pending。
  ///
  /// [directory] / [client] / [timeout] 仅供测试注入；生产为
  /// `followRedirects: false` 的 IOClient 与 15 分钟整体超时。
  Future<UpdatePending> download(
    UpdateInfo info, {
    void Function(int received, int? total)? onProgress,
    Directory? directory,
    http.Client? client,
    int attempts = maxAttempts,
    Duration? timeout,
  }) async {
    // 下载前对传入的 UpdateInfo 再验一次签：调用方可能来自缓存/通知 payload。
    final verification = await verifyManifestDetailed(
      info.toJson(),
      publicKeyHex: publicKeyHex,
    );
    if (!verification.accepted) {
      throw UpdateRejected(
        verification.failure ?? UpdateRejectionReason.invalidSignature,
        '下载前验签失败: ${verification.detail ?? '未知原因'}',
      );
    }
    // 中4/中5：所有调用方（含从 pending 记录恢复后重新下载）都必须在入口
    // 重跑撤回/过期护栏，不能只依赖「检查更新那一次」的结果。
    if (info.yanked || await isYankedVersion(info)) {
      throw UpdateRejected(
        UpdateRejectionReason.yanked,
        '清单 ${info.fullVersion} (seq=${info.seq}) 已撤回，拒绝下载',
      );
    }
    if (info.isExpiredAt(DateTime.now())) {
      throw UpdateRejected(
        UpdateRejectionReason.expired,
        '清单已于 ${info.expiry} 过期，拒绝下载',
      );
    }
    // N3：capability 必须由**本机平台**决定，签名清单不能自称是别的平台。
    final local = updateLocalPlatform();
    if (local == null || info.platform != local) {
      throw UpdateRejected(
        UpdateRejectionReason.platformMismatch,
        '清单平台 ${info.platform} 与本机 $local 不符，拒绝下载',
      );
    }
    if (!updatePlatformArchMatches(
      info.platform,
      info.arch,
      local,
      updateLocalArch(),
    )) {
      throw UpdateRejected(
        UpdateRejectionReason.archMismatch,
        '清单架构 ${info.arch} 与本机不符，拒绝下载',
      );
    }
    final capability = UpdateCapability.forPlatform(local);
    if (capability != UpdateCapability.install &&
        capability != UpdateCapability.guide &&
        capability != UpdateCapability.download) {
      throw UpdateRejected(
        UpdateRejectionReason.platformMismatch,
        '平台 $local 的能力是 ${capability.wireName}，不允许下载',
      );
    }
    if (!isAllowedUpdateUrl(info.downloadUrl)) {
      throw UpdateRejected(
        UpdateRejectionReason.invalidUrl,
        '下载 URL 非 HTTPS 白名单地址: ${info.downloadUrl}',
      );
    }
    UpdateChecksum.requireValidChecksum(info.checksum);

    final fileName = sanitizeUpdateFileName(info.downloadUrl, info.version);
    final dir = directory ?? await _downloadDirectory();
    await dir.create(recursive: true);
    final part = File(p.join(dir.path, '$fileName.part'));
    final target = File(p.join(dir.path, fileName));

    await _preflightSpace(dir, info.fileSize);

    final ownsClient = client == null;
    final httpClient = client ?? _redirectlessClient();
    Object? lastError;
    try {
      for (var attempt = 1; attempt <= attempts; attempt++) {
        try {
          await _deleteQuietly(part);
          final received = await _downloadOnce(
            client: httpClient,
            url: info.downloadUrl,
            part: part,
            total: info.fileSize,
            onProgress: onProgress,
            timeout: timeout ?? overallTimeout,
          );
          if (!await UpdateChecksum.matchesFileWithSize(
            part,
            info.fileSize,
            info.checksum,
          )) {
            throw UpdateRejected(
              UpdateRejectionReason.fileIntegrity,
              '下载物校验失败 (received=$received, expected=${info.fileSize})',
            );
          }
          await _deleteQuietly(target);
          await part.rename(target.path); // 同目录原子替换
          final pending = UpdatePending(
            path: target.path,
            version: info.version,
            buildNumber: info.buildNumber,
            seq: info.seq,
            checksum: info.checksum,
            fileSize: info.fileSize,
            downloadUrl: info.downloadUrl,
            platform: info.platform,
            capability: capability,
            // S3：把完整签名清单一起持久化，安装前的验签链不断。
            manifest: Map<String, dynamic>.from(info.toJson()),
          );
          await savePending(pending);
          _logger.info(
            'Download verified: ${p.basename(target.path)} '
            '(${info.fileSize} bytes, attempt=$attempt)',
            tag: kTag,
          );
          return pending;
        } catch (e) {
          lastError = e;
          await _deleteQuietly(part);
          _logger.warning(
            'Download attempt $attempt/$attempts failed: $e',
            tag: kTag,
          );
          if (attempt == attempts) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
        }
      }
      throw lastError ?? StateError('download failed');
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  Future<int> _downloadOnce({
    required http.Client client,
    required String url,
    required File part,
    required int total,
    required void Function(int received, int? total)? onProgress,
    required Duration timeout,
  }) async {
    var current = Uri.parse(url);
    for (var hop = 0; hop <= maxRedirects; hop++) {
      // 每一跳都重新校验，GitHub 资产会 302 到对象存储。
      if (!isAllowedUpdateUrl(current.toString())) {
        throw UpdateRejected(
          UpdateRejectionReason.invalidUrl,
          '重定向目标不在 HTTPS 白名单: ${current.origin}',
        );
      }
      final request = http.Request('GET', current)..followRedirects = false;
      final response = await client.send(request);
      final redirect = response.isRedirect ||
          (response.statusCode >= 300 && response.statusCode < 400);
      if (redirect) {
        final location = response.headers['location'];
        await response.stream.drain<void>();
        if (location == null || location.isEmpty) {
          throw UpdateRejected(
            UpdateRejectionReason.invalidUrl,
            '重定向缺少 Location 头: ${current.origin}',
          );
        }
        current = current.resolve(location);
        continue;
      }
      if (response.statusCode != 200) {
        await response.stream.drain<void>();
        throw UpdateRejected(
          UpdateRejectionReason.network,
          '下载返回 HTTP ${response.statusCode}',
        );
      }
      return _writeBody(
        response.stream,
        part,
        total,
        response.contentLength ?? total,
        onProgress,
        timeout,
      );
    }
    throw const UpdateRejected(
      UpdateRejectionReason.invalidUrl,
      '重定向次数超过上限（每跳都需重新校验白名单）',
    );
  }

  /// N6：写盘前拒超长；超时/失败先取消订阅并 close sink，再允许重试，
  /// 不会与仍在写 `.part` 的旧流抢同一个文件。
  Future<int> _writeBody(
    Stream<List<int>> stream,
    File part,
    int total,
    int declared,
    void Function(int received, int? total)? onProgress,
    Duration timeout,
  ) async {
    final sink = part.openWrite();
    final completer = Completer<int>();
    StreamSubscription<List<int>>? subscription;
    Timer? idle;
    Timer? overall;
    var received = 0;

    void fail(Object error) {
      if (!completer.isCompleted) completer.completeError(error);
      unawaited(subscription?.cancel());
    }

    void resetIdle() {
      idle?.cancel();
      idle = Timer(idleTimeout, () => fail(
            const UpdateRejected(
              UpdateRejectionReason.network,
              '下载空闲超时',
            ),
          ));
    }

    try {
      overall = Timer(timeout, () => fail(
            const UpdateRejected(
              UpdateRejectionReason.network,
              '下载整体超时',
            ),
          ));
      resetIdle();
      subscription = stream.listen(
        (chunk) {
          if (completer.isCompleted) return;
          resetIdle();
          if (received + chunk.length > total) {
            fail(UpdateRejected(
              UpdateRejectionReason.fileIntegrity,
              '下载字节数超过清单 fileSize=$total',
            ));
            return;
          }
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, declared);
        },
        onError: (Object e, StackTrace s) {
          if (!completer.isCompleted) completer.completeError(e, s);
          unawaited(subscription?.cancel());
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete(received);
        },
        cancelOnError: true,
      );
      return await completer.future;
    } finally {
      overall?.cancel();
      idle?.cancel();
      await subscription?.cancel();
      await sink.close();
    }
  }

  http.Client _redirectlessClient() {
    final inner = HttpClient();
    inner.connectionTimeout = connectTimeout;
    inner.idleTimeout = idleTimeout;
    return io_client.IOClient(inner);
  }

  Future<Directory> _defaultDirectory() async {
    try {
      final support = await getApplicationSupportDirectory();
      return Directory(p.join(support.path, 'updates'));
    } catch (e) {
      _logger.warning('getApplicationSupportDirectory failed: $e', tag: kTag);
      final temp = await getTemporaryDirectory();
      return Directory(p.join(temp.path, 'shepaw_updates'));
    }
  }

  /// 可用空间预检；拿不到空间信息就跳过（记日志），不阻断下载。
  Future<void> _preflightSpace(Directory dir, int fileSize) async {
    final available = await availableBytes(dir);
    if (available == null) {
      _logger.info(
        'Free-space probe unavailable, skipping preflight for $fileSize bytes',
        tag: kTag,
      );
      return;
    }
    if (available < fileSize) {
      throw UpdateRejected(
        UpdateRejectionReason.diskSpace,
        '可用空间不足：需要 $fileSize 字节，可用 $available 字节',
      );
    }
  }

  /// 读 `df -k` 的 Available 列；任何失败返回 null。
  static Future<int?> availableBytes(Directory dir) async {
    if (Platform.isWindows) return null;
    try {
      final result = await Process.run(
        'df',
        ['-k', dir.path],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      if (result.exitCode != 0) return null;
      final lines = (result.stdout as String)
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.length < 2) return null;
      final header = lines.first.toLowerCase().split(RegExp(r'\s+'));
      var column = header.indexWhere((c) => c.contains('available'));
      if (column < 0) column = 3;
      final cells = lines.last.split(RegExp(r'\s+'));
      if (cells.length <= column) return null;
      final kb = int.tryParse(cells[column]);
      if (kb == null) return null;
      return kb * 1024;
    } catch (_) {
      return null;
    }
  }

  Future<UpdatePending?> readPending() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(pendingKey);
    if (raw == null || raw.isEmpty) {
      if (prefs.containsKey(_legacyPendingPathKey) ||
          prefs.containsKey(_legacyPendingVersionKey)) {
        await clearPending();
      }
      return null;
    }
    try {
      final pending =
          UpdatePending.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      // S3：旧 pending 没有签名清单，无法证明 checksum/size 的来源。
      if (pending.manifest == null) {
        _logger.warning('Legacy pending without signed manifest dropped',
            tag: kTag);
        await clearPending();
        return null;
      }
      return pending;
    } catch (e) {
      _logger.warning('Malformed pending record dropped: $e', tag: kTag);
      await clearPending();
      return null;
    }
  }

  Future<void> savePending(UpdatePending pending) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(pendingKey, jsonEncode(pending.toJson()));
    await prefs.remove(_legacyPendingPathKey);
    await prefs.remove(_legacyPendingVersionKey);
    // R4#6：已下载并校验完毕，缓存里的「有更新」立刻作废；签名副本现在
    // 随 pending 一起保存，直到 pending 被清除。
    await prefs.remove(cachedInfoKey);
    // N9：下载已落地，「发现新版本」payload 与 9001 都不该再驱动一次下载。
    await clearNotificationPayload();
  }

  Future<void> clearPending() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(pendingKey);
    await prefs.remove(_legacyPendingPathKey);
    await prefs.remove(_legacyPendingVersionKey);
    // R4#15：pending 没了，「已就绪」通知不能留下一个点了没反应的空操作。
    await NotificationService().cancelNotification(notifIdReady);
  }

  /// 安装 / 打开前的重校验：签名清单 → 字段绑定 → 平台/目录 → size + sha256。
  Future<bool> revalidate(UpdatePending pending) async {
    if (pending.checksum.isEmpty || pending.fileSize <= 0) return false;
    final local = updateLocalPlatform();
    if (local == null) return false;
    // N12：能力必须由本机平台决定，不能只信 pending 里可写的 capability。
    if (pending.platform != local ||
        pending.capability != UpdateCapability.forPlatform(local)) {
      _logger.warning('Pending platform/capability mismatch', tag: kTag);
      return false;
    }
    final manifest = pending.manifest;
    if (manifest == null) return false;
    final verification = await verifyManifestDetailed(
      manifest,
      publicKeyHex: publicKeyHex,
    );
    if (!verification.accepted) {
      _logger.warning('Pending manifest signature rejected', tag: kTag);
      return false;
    }
    final UpdateInfo info;
    try {
      info = UpdateInfo.fromJson(manifest);
    } on FormatException {
      return false;
    }
    // 中4/中5：签名清单也要重跑撤回/过期护栏。
    if (info.yanked ||
        await isYankedVersion(info) ||
        info.isExpiredAt(DateTime.now())) {
      _logger.warning('Pending manifest yanked or expired', tag: kTag);
      return false;
    }
    // S3：把记录里的每个安全字段绑回签名清单。
    if (info.version != pending.version ||
        info.buildNumber != pending.buildNumber ||
        info.seq != pending.seq ||
        info.checksum != pending.checksum ||
        info.fileSize != pending.fileSize ||
        info.downloadUrl != pending.downloadUrl ||
        info.platform != pending.platform ||
        info.capability != pending.capability) {
      _logger.warning('Pending fields do not match signed manifest', tag: kTag);
      return false;
    }
    // N12：路径必须落在本次下载的 updates 目录内，杜绝把任意文件交给安装器。
    try {
      final dir = await _downloadDirectory();
      if (!p.isWithin(dir.path, pending.path)) {
        _logger.warning('Pending path outside updates dir: ${pending.path}',
            tag: kTag);
        return false;
      }
    } catch (e) {
      _logger.warning('Cannot resolve updates dir: $e', tag: kTag);
      return false;
    }
    final ok = await UpdateChecksum.matchesFileWithSize(
      File(pending.path),
      pending.fileSize,
      pending.checksum,
    );
    if (!ok) {
      _logger.warning('Pending file failed revalidation: ${pending.path}',
          tag: kTag);
    }
    return ok;
  }

  /// 版本变化（升级完成）后清 pending；失败/未升级时保留，允许重试。
  Future<bool> clearPendingIfInstalled(VersionInfo current) async {
    final pending = await readPending();
    if (pending == null) return false;
    VersionInfo target;
    try {
      target = VersionInfo.parse(pending.fullVersion);
    } on FormatException {
      return false;
    }
    if (current.compareTo(target) < 0) return false;
    await clearPending();
    _logger.info('Pending cleared after version change to $current', tag: kTag);
    return true;
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

/// 平台指引文案。不新增 l10n 键，按 localeName 选择中英文，避免生成文件漂移。
class UpdateGuidance {
  const UpdateGuidance._();

  static bool _zh(String localeName) =>
      localeName.toLowerCase().startsWith('zh');

  /// macOS 明确「解压替换」，绝不声称自动安装。
  static String macos(String localeName) => _zh(localeName)
      ? '已下载并校验完成。请在 Finder 中解压下载物，然后手动替换 ShePaw.app；应用不会自动安装更新。'
      : 'Downloaded and verified. Extract the archive in Finder and manually replace ShePaw.app. This app does not install updates automatically.';

  static String android(String localeName) => _zh(localeName)
      ? '已下载并校验完成，即将交由系统安装器完成安装。'
      : 'Downloaded and verified. The system installer will now open to complete the update.';

  /// Windows / Linux：给出文件位置与（白名单内的）下载页链接，绝不执行下载物。
  static String desktop(String localeName, {String? downloadUrl}) {
    final body = _zh(localeName)
        ? '已下载并校验完成。请到文件位置手动安装；应用不会执行下载物，也不会自行退出。'
        : 'Downloaded and verified. Open the file location to install manually; the app will not run the download or exit.';
    if (downloadUrl == null || !isAllowedUpdateUrl(downloadUrl)) return body;
    final link = _zh(localeName)
        ? '下载页：$downloadUrl'
        : 'Download page: $downloadUrl';
    return '$body\n$link';
  }

  static String store(String localeName) => _zh(localeName)
      ? '请前往 App Store 更新。'
      : 'Please update from the App Store.';

  static String savedAt(String path, String localeName) => _zh(localeName)
      ? '文件位置：$path'
      : 'Saved to: $path';

  static String forCapability(
    UpdateCapability capability,
    String localeName, {
    String? filePath,
    String? downloadUrl,
  }) {
    final body = switch (capability) {
      UpdateCapability.install => android(localeName),
      UpdateCapability.guide => macos(localeName),
      UpdateCapability.download || UpdateCapability.none =>
        desktop(localeName, downloadUrl: downloadUrl),
      UpdateCapability.store => store(localeName),
    };
    if (filePath == null) return body;
    return '$body\n${savedAt(filePath, localeName)}';
  }
}
