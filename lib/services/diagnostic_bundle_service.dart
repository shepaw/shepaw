import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'cli_host.dart';
import 'diagnostic_config.dart';
import 'diagnostic_context.dart';
import 'diagnostic_event.dart';
import 'diagnostic_identity.dart';
import 'diagnostic_log_service.dart';
import 'diagnostic_scan_service.dart';
import '../peer/services/peer_agent_client_service.dart';
import '../peer/services/peer_connection_manager.dart';
import 'logger_service.dart';

class DiagnosticBundleResult {
  final String path;
  final int bytes;
  final int partCount;
  final String hostPart;

  const DiagnosticBundleResult({
    required this.path,
    required this.bytes,
    required this.partCount,
    required this.hostPart,
  });
}

/// 一键打包日志。用户触发、一次性执行、不常驻、不轮询、不自动上传。
///
/// 出包内容见 docs/diagnostics/CONTRACT.md §5。全过程有 15 秒超时与
/// 16 MiB 体积上限；脱敏在写入事件时做一次、出包时再做一次。
class _BuildToken {
  bool cancelled = false;
}

class DiagnosticBundleService {
  DiagnosticBundleService._();
  static final DiagnosticBundleService instance = DiagnosticBundleService._();

  /// 测试用：钉住 hub 根目录，避免出包读到开发者本机的真实日志。
  static String? hubRootOverrideForTesting;
  static bool? localCliSupportedOverrideForTesting;
  static bool disableMobileSnapshotForTesting = false;
  /// 测试用：注入手机端快照取数，跳过真实 peer 连接。
  static Future<Map<String, dynamic>?> Function(String peerId, String channelId)?
      mobileSnapshotFetcherForTesting;

  Future<DiagnosticBundleResult> createAndShare({
    DiagnosticContext? context,
  }) async {
    final result = await createBundle(context: context);
    if (result.path.isEmpty) {
      // 理论上只可能在超时路径出现；绝不能把空路径交给分享面板，
      // 也不能让 UI 显示「已生成」。
      throw StateError('diagnostic bundle was cancelled before it was written');
    }
    await Share.shareXFiles(
      [XFile(result.path)],
      subject: 'ShePaw diagnostics',
    );
    return result;
  }

  static const int _criticalReserveBytes = 256 * 1024;
  static const int _maxPartReadBytes = 2 * 1024 * 1024;

  final Map<String, Future<DiagnosticBundleResult>> _inFlightByKey = {};
  static int _bundleSequence = 0;

  static String _bundleKey(DiagnosticContext? context) => context == null
      ? 'none'
      : '${context.messageId}|${context.requestId}|${context.channelId}';

  Future<DiagnosticBundleResult> createBundle({
    DiagnosticContext? context,
  }) {
    final key = _bundleKey(context);
    // 按上下文分别去重：单槽会在「另一个上下文的 build 先完成」时把旧槽清掉，
    // 导致旧上下文的第三次调用又起一份重复 build。
    final running = _inFlightByKey[key];
    // 同一上下文共用同一个 future。不同上下文必须各跑各的：如果在这里把
    // 旧 build 标记 cancelled，旧调用方会拿到一个 path 为空的假成功结果，
    // 进而 Share.shareXFiles 一个空路径（没有任何超时发生）。
    if (running != null) return running;
    final token = _BuildToken();
    final future = _build(context, token).timeout(
      DiagnosticConfig.bundleTimeout,
      onTimeout: () {
        // Future.timeout 不会取消底层工作：打标记让 _build 在下一个阶段
        // 边界停下来，避免超时后还在后台读几十 MiB 日志。
        token.cancelled = true;
        throw TimeoutException(
          'diagnostic bundle exceeded ${DiagnosticConfig.bundleTimeout.inSeconds}s',
        );
      },
    );
    _inFlightByKey[key] = future;
    return future.whenComplete(() {
      if (identical(_inFlightByKey[key], future)) {
        _inFlightByKey.remove(key);
      }
    });
  }

  Future<DiagnosticBundleResult> _build(
    DiagnosticContext? context,
    _BuildToken token,
  ) async {
    final diag = DiagnosticLogService.instance;
    await diag.initialize(runCleanup: false);
    await diag.cleanupIfDue();
    await diag.flush();
    await LoggerService().flush();

    // 出包时顺带跑一次主动巡检（24 小时内最多一次），把隐藏 bug 候选一起带上。
    final scanReport = await DiagnosticScanService.instance.scanIfDue() ??
        await DiagnosticScanService.instance.latestReport();
    // scan 自己会写 diag.scan / diag.retention 事件；出包前落盘，
    // 否则这些事件既不在包里，也会一直停在内存队列。
    await diag.flush();

    final identity = diag.identity;
    final archive = Archive();
    final parts = <Map<String, dynamic>>[];
    var used = 0;

    // critical 部件（manifest / context / findings / SOP / README）享有
    // 预留预算：日志再大也不能把它们挤掉或裁成半截 JSON。
    bool addText(
      String path,
      String content, {
      String source = 'app',
      bool critical = false,
    }) {
      final limit = critical
          ? DiagnosticConfig.maxBundleBytes
          : DiagnosticConfig.maxBundleBytes - _criticalReserveBytes;
      if (used >= limit) return false;
      final remaining = limit - used;
      final jsonPart = path.endsWith('.json') || path.endsWith('.jsonl');
      var text = DiagnosticRedactor.redact(content);
      // 只有纯文本部件可以先裁到 4 MiB；JSON 一裁就是非法文档。
      if (!jsonPart && text.length > 4 * 1024 * 1024) {
        text = DiagnosticRedactor.clip(text, 4 * 1024 * 1024);
      }
      var bytes = utf8.encode(text);
      while (bytes.length > remaining) {
        // JSON / JSONL 一裁就是半个文档或半行，宁可整个部件不放进包。
        if (critical || jsonPart) return false;
        // 字节→字符比例只是估算（中文/emoji 是多字节，clip 还会补省略号），
        // 必须迭代复核，否则 used 会悄悄越过 16 MiB 上限。
        final ratio = (remaining / bytes.length) * 0.95;
        final target = (text.length * ratio).floor();
        if (target <= 0) return false;
        final next = DiagnosticRedactor.clip(text, target);
        final nextBytes = utf8.encode(next);
        if (nextBytes.length >= bytes.length) return false; // 没收敛就放弃该部件
        text = next;
        bytes = nextBytes;
      }
      if (bytes.isEmpty) return false;
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
      used += bytes.length;
      parts.add({
        'path': path,
        'bytes': bytes.length,
        'source': source,
        'redacted': true,
      });
      return true;
    }

    // 1) 问题上下文：只带 ID，不带聊天正文（除非用户显式勾选预览）。
    addText(
      'context.json',
      const JsonEncoder.withIndent('  ').convert(
        context == null || context.isEmpty
            ? {
                'schema': 'shepaw-diag-context-v1',
                'source': 'app',
                'note': 'no conversation selected; use channel_id + time window',
                'generated_at_utc': diagnosticUtcStamp(),
              }
            : context.toJson(),
      ),
      critical: true,
    );

    // 1b) 主动巡检结论 + 给 Agent 的排查 SOP（都在包内，不依赖外部文档）。
    addText(
      'findings.json',
      const JsonEncoder.withIndent('  ').convert(
        scanReport?.toJson() ??
            {
              'schema': 'shepaw-diag-scan-v1',
              'findings': <dynamic>[],
              'note': 'scan unavailable; see app/events for raw events',
            },
      ),
      critical: true,
    );
    addText('SOP.txt', _sopText(), critical: true);

    // 2) 结构化事件（问题级优先，info 次之）。
    final eventFiles = await diag.eventFiles();
    eventFiles.sort((a, b) {
      final an = a.uri.pathSegments.last;
      final bn = b.uri.pathSegments.last;
      // 注意 `diag_info_` 也以 `diag_` 开头；必须用「非 info」当问题级判据，
      // 否则 info 文件会排到前面、把预算吃光后今天的错误一条都进不了包。
      final ap = an.startsWith('diag_info_') ? 1 : 0;
      final bp = bn.startsWith('diag_info_') ? 1 : 0;
      return ap != bp ? ap.compareTo(bp) : b.path.compareTo(a.path);
    });
    for (final file in eventFiles) {
      if (token.cancelled) break;
      try {
        addText(
          'app/events/${file.uri.pathSegments.last}',
          await _readBoundedText(file),
        );
      } catch (_) {}
    }

    // 3) 文本日志（新→旧，受保留期与总量上限约束）。
    final logFiles = await LoggerService().logFilesForBundle();
    for (final file in logFiles) {
      if (token.cancelled) break;
      try {
        addText(
          'app/logs/${file.uri.pathSegments.last}',
          await _readBoundedText(file),
        );
      } catch (_) {}
    }

    // 4) 主机侧现场（仅桌面端本机有 hub 时可得；手机端明确标注缺失）。
    final hostPart = token.cancelled
        ? <String, dynamic>{
            'status': 'unavailable',
            'reason': 'bundle build superseded or timed out',
          }
        : await _addHostPart(
            addText,
            channelId: context?.channelId,
          );

    // 5) manifest 与说明最后写，这样能带上真实 parts 清单。
    final manifest = <String, dynamic>{
      'schema': 'shepaw-diag-bundle-v1',
      'generated_at_utc': diagnosticUtcStamp(),
      'identity': identity.toJson(),
      'timezone_note':
          'all timestamps in this bundle are UTC; local offset was ${identity.utcOffset}',
      'redaction':
          'secrets masked; ID fields preserved; chat content excluded by default',
      'retention': {
        'text_log_days': DiagnosticConfig.textLogRetentionDays,
        'info_event_days': DiagnosticConfig.infoEventRetentionDays,
        'problem_event_days': DiagnosticConfig.problemEventRetentionDays,
        'bundle_days': DiagnosticConfig.bundleRetentionDays,
        'max_text_log_dir_bytes': DiagnosticConfig.maxTextLogDirBytes,
        'max_event_dir_bytes': DiagnosticConfig.maxEventDirBytes,
        'max_bundle_bytes': DiagnosticConfig.maxBundleBytes,
      },
      'host_part': hostPart,
      'findings_count': scanReport?.findings.length ?? 0,
      'parts': parts,
      'total_uncompressed_bytes': used,
    };
    addText('manifest.json', const JsonEncoder.withIndent('  ').convert(manifest),
        critical: true);
    addText('README.txt', _readme(identity, hostPart), critical: true);

    // 6) 落盘到临时目录，文件名带 UTC 时间戳与设备短号。
    final tmp = await getTemporaryDirectory();
    // 毫秒级时间戳 + 设备短号不足以保证唯一：两个不同上下文的 build 若落在
    // 同一毫秒会互相覆盖，其中一个超时删除时还会删掉另一个成功的包。
    final seq = (++_bundleSequence).toString().padLeft(4, '0');
    final stamp = diagnosticUtcStamp().replaceAll(RegExp(r'[^0-9]'), '');
    final shortDevice = identity.deviceId.isEmpty
        ? 'local'
        : identity.deviceId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').length >= 6
            ? identity.deviceId
                .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
                .substring(0, 6)
            : 'dev';
    final outPath =
        '${tmp.path}/${DiagnosticConfig.bundlePrefix}$stamp-$shortDevice-$seq.zip';
    if (token.cancelled) {
      // 调用方已经收到 TimeoutException：不要再编码/写半个 zip，也不要跑清理。
      return const DiagnosticBundleResult(
        path: '',
        bytes: 0,
        partCount: 0,
        hostPart: 'cancelled',
      );
    }
    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('failed to encode diagnostic bundle');
    }
    await File(outPath).writeAsBytes(encoded, flush: true);
    if (token.cancelled) {
      // 超时刚好落在写盘之后：删掉这个没人会读的孤儿包。
      try {
        await File(outPath).delete();
      } catch (_) {}
      return const DiagnosticBundleResult(
        path: '',
        bytes: 0,
        partCount: 0,
        hostPart: 'cancelled',
      );
    }
    // 编码/写盘期间也可能超时，清理动作只留给真正完成的出包。
    // 用户主动出包时顺带清理过期日志与旧包（24 小时内最多一次）。
    await LoggerService().clearOldLogs();
    if (token.cancelled) {
      // 超时落在清理期间：这个包同样没人会读，删掉。
      try {
        await File(outPath).delete();
      } catch (_) {}
      return const DiagnosticBundleResult(
        path: '',
        bytes: 0,
        partCount: 0,
        hostPart: 'cancelled',
      );
    }

    return DiagnosticBundleResult(
      path: outPath,
      bytes: encoded.length,
      partCount: parts.length,
      hostPart: hostPart['status'] as String? ?? 'unknown',
    );
  }

  /// 有界读盘：主机侧文件不受 App 保留期管理，可能比预期大得多。
  /// 文本类取尾部；JSON 类超限时不截断（会产生非法 JSON），改回明确标记。
  Future<String> _readBoundedText(File file, {bool json = false}) async {
    final length = await file.length();
    if (json && length > _maxPartReadBytes) {
      return '{"truncated":true,"reason":"source file too large",'
          '"bytes":$length}';
    }
    // 进程被杀时日志可能停在半个 UTF-8 字符上；allowMalformed 避免整份文件
    // 因为一两个坏字节被 readAsString 抛掉。
    if (length <= _maxPartReadBytes) {
      return utf8.decode(await file.readAsBytes(), allowMalformed: true);
    }
    final raf = await file.open();
    try {
      await raf.setPosition(length - _maxPartReadBytes);
      final bytes = await raf.read(_maxPartReadBytes);
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      await raf.close();
    }
  }

  Future<Map<String, dynamic>> _addHostPart(
    bool Function(String path, String content, {String source}) addText, {
    String? channelId,
  }) async {
    final localCli = localCliSupportedOverrideForTesting ??
        CliHost.localCliSupported;
    if (!localCli) {
      if (disableMobileSnapshotForTesting) {
        return {
          'status': 'unavailable',
          'reason': 'no local hub on this device (mobile client)',
        };
      }
      return _addMobileHostPart(addText, channelId);
    }
    final root = hubRootOverrideForTesting ?? CliHost.hubRoot();
    if (!await Directory(root).exists()) {
      return {
        'status': 'unavailable',
        'reason': 'hub root not found on this device',
        'hub_root_hint': root,
      };
    }

    var added = 0;
    Future<void> snapshot(String rel, String outRel) async {
      final file = File('$root/$rel');
      if (!await file.exists()) return;
      try {
        final raw =
            await _readBoundedText(file, json: outRel.endsWith('.json'));
        if (addText('host/$outRel', raw, source: 'host')) added++;
      } catch (_) {}
    }

    for (final name in const ['hub.log', 'hub.log.1', 'hub.log.2']) {
      await snapshot('logs/$name', 'logs/$name');
    }
    await snapshot('session-runtime.json', 'state/session-runtime.json');
    // 队列里的 message 带聊天正文：只投影 ID 字段，与主机侧
    // diag_snapshot / diag_bundle 的做法一致，不能整份塞进分享包。
    final queue = File('$root/session-queue.json');
    if (await queue.exists()) {
      try {
        final decoded = jsonDecode(await _readBoundedText(queue, json: true));
        final projected = <String, dynamic>{};
        if (decoded is Map && decoded['channels'] is Map) {
          (decoded['channels'] as Map).forEach((key, value) {
            final items = <Map<String, dynamic>>[];
            if (value is List) {
              for (final item in value) {
                if (item is! Map) continue;
                final msg = item['message'];
                final fields = <String, dynamic>{};
                for (final field in const [
                  'type',
                  'request_id',
                  'channel_id',
                  'session_id',
                  'message_id',
                  'trace_id',
                ]) {
                  if (msg is Map && msg[field] != null) fields[field] = msg[field];
                }
                for (final field in const ['peer_id', 'position']) {
                  if (item[field] != null) fields[field] = item[field];
                }
                items.add(fields);
              }
            }
            projected[key.toString()] = items;
          });
        }
        if (addText(
          'host/state/session-queue.json',
          const JsonEncoder.withIndent('  ').convert({
            'schema': 'shepaw-diag-queue-v1',
            'note': 'message bodies stripped; only IDs retained',
            'channels': projected,
          }),
          source: 'host',
        )) {
          added++;
        }
      } catch (_) {}
    }

    // turns.json 只投影定位字段，不把聊天正文带进包。
    final turns = File('$root/turns.json');
    if (await turns.exists()) {
      try {
        final decoded = jsonDecode(await _readBoundedText(turns, json: true));
        if (decoded is Map && decoded['turns'] is Map) {
          final projected = <String, dynamic>{};
          (decoded['turns'] as Map).forEach((key, value) {
            if (value is! Map) return;
            projected[key.toString()] = {
              'session_id': value['session_id'],
              'agent_id': value['agent_id'],
              'status': value['status'],
              'error': value['error'],
              'end_reason': value['end_reason'],
              'terminal_at_ms': value['terminal_at_ms'],
            };
          });
          if (addText(
            'host/state/turns_index.json',
            const JsonEncoder.withIndent('  ').convert({
              'schema': 'shepaw-diag-turns-v1',
              'source': 'turns.json',
              'note': 'text/content/metadata stripped; request_id is the key',
              'turns': projected,
            }),
            source: 'host',
          )) {
            added++;
          }
        }
      } catch (_) {}
    }

    // 主机结构化诊断事件（`shepaw diag collect` 产出）。
    final hostDiag = Directory('$root/${DiagnosticConfig.diagDirName}');
    if (await hostDiag.exists()) {
      await for (final entity in hostDiag.list(followLinks: false)) {
        if (entity is File &&
            RegExp(r'^diag(?:_info)?_\d{4}-\d{2}-\d{2}.*\.jsonl$')
                .hasMatch(entity.uri.pathSegments.last)) {
          await snapshot(
            '${DiagnosticConfig.diagDirName}/${entity.uri.pathSegments.last}',
            'events/${entity.uri.pathSegments.last}',
          );
        }
      }
    }

    // 最新审计文件末尾，够看最近的命令失败即可。
    final auditDir = Directory('$root/audit');
    if (await auditDir.exists()) {
      File? newest;
      await for (final entity in auditDir.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.jsonl')) {
          if (newest == null ||
              entity.path.compareTo(newest.path) > 0) {
            newest = entity;
          }
        }
      }
      if (newest != null) {
        try {
          final lines = (await _readBoundedText(newest)).split('\n');
          final tail = lines.length > 400 ? lines.sublist(lines.length - 400) : lines;
          if (addText('host/audit_tail.jsonl', tail.join('\n'), source: 'host')) {
            added++;
          }
        } catch (_) {}
      }
    }

    return {
      'status': added > 0 ? 'available' : 'empty',
      'parts_added': added,
      'hub_root_hint': root,
      'note': 'hub.log timestamps are UTC',
    };
  }

  /// 手机端：向配对主机要一份小的、脱敏的现场快照（不是整个 zip）。
  /// 老主机不支持 `diag_snapshot_req` 时 4 秒超时回退，绝不拖住出包。
  Future<Map<String, dynamic>> _addMobileHostPart(
    bool Function(String path, String content, {String source}) addText,
    String? channelId,
  ) async {
    final injected = mobileSnapshotFetcherForTesting;
    if (injected != null) {
      final peers = PeerConnectionManager.instance.connectedPeerIds;
      final parts = await injected(
        peers.isEmpty ? 'peer-test' : peers.first,
        channelId ?? '',
      );
      return _mergeMobileParts(addText, parts);
    }
    final peers = PeerConnectionManager.instance.connectedPeerIds;
    if (peers.isEmpty) {
      return {
        'status': 'unavailable',
        'reason': 'no paired host connected',
        'hint': 'connect to the paired host, then repackage',
      };
    }
    Map<String, dynamic>? parts;
    try {
      parts = await PeerAgentClientService.instance.requestDiagnosticSnapshot(
        peerId: peers.first,
        channelId: channelId ?? '',
      );
    } catch (_) {}
    return _mergeMobileParts(addText, parts);
  }

  Map<String, dynamic> _mergeMobileParts(
    bool Function(String path, String content, {String source}) addText,
    Map<String, dynamic>? parts,
  ) {
    if (parts == null || parts.isEmpty) {
      return {
        'status': 'unavailable',
        'reason': 'paired host did not return a snapshot (old host or timeout)',
        'hint': 'on the host run `shepaw diag bundle` and share that zip too',
      };
    }

    var added = 0;
    var total = 0;
    for (final entry in parts.entries) {
      final name = entry.key.toString();
      final value = entry.value;
      if (value is! String) continue;
      // 只接受安全相对路径，防止主机侧拼出 ../ 之类的越界名字。
      if (!RegExp(r'^[a-zA-Z0-9_./-]+$').hasMatch(name) ||
          name.contains('..')) {
        continue;
      }
      final size = utf8.encode(value).length;
      if (total + size > DiagnosticConfig.scanSnapshotMaxBytes) break;
      if (addText('host/remote/$name', value, source: 'host')) {
        added++;
        total += size;
      }
    }
    return {
      'status': added > 0 ? 'available' : 'empty',
      'parts_added': added,
      'source': 'paired host snapshot (diag_snapshot_req)',
      'note': 'hub.log timestamps are UTC; snapshot is redacted and size-capped',
    };
  }

  String _sopText() {
    return '''ShePaw 诊断 SOP（给分析这个包的 Agent）
========================================

固定步骤（不要跳步，不要猜）：
  1. 读 manifest.json：对齐 app/host 版本与 build_id、时区偏移、保留期、parts。
     **合进 main ≠ 生效**：先确认出问题那一刻设备上实际跑的是哪个 build_id。
  2. 读 context.json：拿 channel_id / session_id / message_id /
     request_id（= 主机 turn_id = turns.json 的 key）/ trace_id 与时间窗。
  3. 读 findings.json（主动巡检的候选），再读 app/events/*.jsonl 与
     host/events/*.jsonl：一行一条 JSON，ts 一律 UTC ISO8601 带 Z。
  4. 按 (component, ts) 重建时序：App 上行 → hub 受理 → turn.started →
     引擎工具调用 → turn.finished/turn.error → 回复落库。
  5. 最后才看 app/logs/*.log（本地时间文本）与 host/hub.log*（UTC 文本）。
     比对用户看到的本地时间时用 manifest 里的 utc_offset 换算。
  6. 列候选根因 → 最小复现 → 才动手改代码。证据不足就问用户。

时间口径：
  - hub.log、结构化事件、manifest、context 全部 UTC。
  - turns.json 的 terminal_at_ms 是 epoch 毫秒。
  - 本机是 UTC+8 时，日志里的 14:03Z 是本机 22:03，别把「卡了 5 分钟」
    误判成「卡了 8 小时」。

已知误报（别照着修）：
  - App 的 delivered=false 只表示「没有活动 turn 的确认回调」，不是投递失败。
  - late output 是主机自发 flow 回合每片 chunk 的正常路径被误记成迟到。
  - hub event dropped: queue full or peer gone 在重连窗口内属正常。
  - SheAgentImpression 的 master_offline / version_conflict WARNING 在启动期
    会成片出现，属重复噪声；巡检已按 (event, message) 60 秒合并。
  - 信任边界开关默认 observe，observe 下的 warn 不是真的拒绝。
  - flutter test 的历史基线失败不算本次改动引入的回归。

在配对主机上可以跑：
  shepaw diag trace <request_id> --json
  shepaw diag scan --json
  shepaw diag sop
''';
  }

  String _readme(DiagnosticIdentity identity, Map<String, dynamic> hostPart) {
    return '''
ShePaw diagnostic bundle (schema v1)
Generated (UTC): ${diagnosticUtcStamp()}
App: ${identity.appVersion}+${identity.buildNumber}  build_id: ${identity.buildId}
Platform: ${identity.platform}   local UTC offset: ${identity.utcOffset}

How to use this bundle:
  1. Read manifest.json for identity, retention policy and the parts list.
  2. Read context.json for the reported conversation: channel_id / session_id /
     message_id / request_id (request_id == host turn_id == turns.json key).
  3. Read app/events/*.jsonl first: structured warn/error and terminal events,
     one JSON object per line, all ts fields are UTC ISO8601 with Z.
  4. Then app/logs/*.log (local-time text) and host/* (hub.log is UTC).
  5. On the paired host, `shepaw diag trace <request_id>` joins hub/engine
     records for the same turn.

Privacy: secrets are masked, ID fields are preserved, chat content is excluded
by default. host_part: ${hostPart['status']} (${hostPart['reason'] ?? 'see manifest'}).
All timestamps are UTC unless a part explicitly says otherwise; convert with
the local offset above before comparing with what the user saw on screen.
''';
  }
}
