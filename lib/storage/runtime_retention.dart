import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../services/app_lifecycle_service.dart';
import '../services/local_database_service.dart';
import '../services/database/message_row_limits.dart';
import '../services/logger_service.dart';
import 'device_identity.dart';
import 'local_store.dart';
import 'store_protocol.dart';
import 'store_service.dart';

/// 从文本里抽出「本机 runtime 附件」的相对路径。
///
/// 消息 metadata / 正文里的 `pouch://runtime/…/attachments/…`（地址不带设备段，
/// docs/pouch_uri_no_device_decision.md）。其他分区忽略。
Set<String> referencedRuntimeAttachmentPaths(
  Iterable<String> texts,
) {
  final out = <String>{};
  final re = RegExp(
    r'''pouch://runtime/[^\s"'`<>)\]]+''',
  );
  for (final text in texts) {
    for (final match in re.allMatches(text)) {
      try {
        final parsed = parseStoreUri(match.group(0)!);
        if (!parsed.path.contains('/attachments/')) continue;
        out.add(normalizeStorePath(parsed.path));
      } catch (_) {}
    }
  }
  return out;
}

/// 本机 agent 分区（runtime / artifacts / attachments / cognition）已用字节。
int agentQuotaUsedBytes(Map<String, dynamic>? stats, String deviceId) {
  final devices = stats?['devices'];
  if (devices is! Map) return 0;
  final per = devices[deviceId];
  if (per is! Map) return 0;
  var used = 0;
  for (final space in StoreSpace.agentQuotaSpaces) {
    final value = per[space];
    if (value is int) {
      used += value;
    } else if (value is num) {
      used += value.toInt();
    }
  }
  return used;
}

/// 达到配额 80% 时提示。产物不因这条被删除。
bool agentQuotaNeedsAttention(
  int usedBytes, {
  int capBytes = LocalStore.defaultAgentSpaceQuotaBytes,
}) {
  if (capBytes <= 0 || usedBytes <= 0) return false;
  return usedBytes * 5 >= capBytes * 4;
}

/// 前台保留清理（`docs/runtime_lifecycle_decision.md`）。
///
/// 后台不跑。版本裁剪每台设备清自己的 `.versions`。会话归档与孤儿附件
/// 只在 master 上跑，避免多端各删一遍；附件只判断本机消息库能看见的引用。
class RuntimeRetentionService {
  RuntimeRetentionService._();
  static final RuntimeRetentionService instance = RuntimeRetentionService._();

  static const interval = Duration(hours: 1);
  static const _tag = 'RuntimeRetention';

  final _log = LoggerService();
  Timer? _timer;
  StreamSubscription<Duration>? _resumeSub;
  bool _running = false;

  void start() {
    _resumeSub ??= AppLifecycleService().onResume.listen((_) {
      unawaited(run());
    });
    _timer ??= Timer.periodic(interval, (_) {
      unawaited(run());
    });
    unawaited(run());
  }

  @visibleForTesting
  Future<void> run({bool Function()? isForeground}) async {
    final foreground = isForeground ?? () => AppLifecycleService().isInForeground;
    if (!foreground() || _running) return;
    _running = true;
    try {
      final store = await StoreService.instance.localStore();
      final staging = await store.gcStaging();
      final recycle = await store.gcRecycle();
      final self = await DeviceIdentity.deviceId();
      final versions = await store.pruneOldVersions(self);
      var archives = 0;
      var orphans = 0;
      if (await StoreService.instance.isMaster()) {
        for (final deviceId in await store.listDeviceIds()) {
          archives += await store.pruneSessionArchives(deviceId);
        }
        final refs = await _referencedAttachmentPaths(self);
        if (refs != null) {
          orphans = await store.pruneOrphanAttachments(self, refs);
        }
      }
      if (staging > 0 || recycle > 0 || versions > 0 || archives > 0 || orphans > 0) {
        _log.info(
          'retention staging=$staging recycleBytes=$recycle '
          'versions=$versions archives=$archives orphans=$orphans',
          tag: _tag,
        );
      }
    } catch (e) {
      _log.warning('retention failed: $e', tag: _tag);
    } finally {
      _running = false;
    }
  }

  /// 消息库不可用时返回 null，调用方跳过附件清理，避免把还在用的文件删掉。
  Future<Set<String>?> _referencedAttachmentPaths(String deviceId) async {
    try {
      final db = await LocalDatabaseService().database;
      final rows = await db.rawQuery(
        "SELECT id, "
        "CASE WHEN length(content) > $kMaxMessageTextUnits THEN NULL "
        "ELSE content END AS content, "
        "CASE WHEN length(metadata) > $kMaxMessageMetadataUnits THEN NULL "
        "ELSE metadata END AS metadata, "
        "length(content) AS content_len, length(metadata) AS meta_len "
        "FROM messages "
        "WHERE metadata LIKE '%/attachments/%' "
        "OR content LIKE '%/attachments/%'",
      );
      final texts = <String>[];
      for (final row in rows) {
        final id = row['id'] as String?;
        if (id == null || id.isEmpty) return null;
        final contentLen = (row['content_len'] as num?)?.toInt() ?? 0;
        final metaLen = (row['meta_len'] as num?)?.toInt() ?? 0;
        // 超限列一律分块读回**原文**再扫引用：截断前缀 / 裁剪后的 metadata
        // 都可能漏掉尾部或字段里的附件 URI，那样会误删还在用的文件。
        if (contentLen > kMaxMessageTextUnits) {
          final full = await readMessageColumnInChunks(db, id, 'content');
          if (full == null) return null;
          texts.add(full);
        } else {
          final content = row['content'];
          if (content is String && content.isNotEmpty) texts.add(content);
        }
        if (metaLen > kMaxMessageMetadataUnits) {
          final full = await readMessageColumnInChunks(db, id, 'metadata');
          if (full == null) return null;
          texts.add(full);
        } else {
          final metadata = row['metadata'];
          if (metadata is String && metadata.isNotEmpty) texts.add(metadata);
        }
      }
      return referencedRuntimeAttachmentPaths(texts);
    } catch (e) {
      _log.warning('attachment refs unavailable, skip orphan prune: $e', tag: _tag);
      return null;
    }
  }
}
