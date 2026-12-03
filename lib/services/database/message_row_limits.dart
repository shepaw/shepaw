import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../utils/progress_content_utils.dart';
import '../logger_service.dart';

/// Android 的 sqflite 把查询结果装进 CursorWindow（默认约 2MB，部分机型更小）。
/// `SELECT * FROM messages` 只要碰上一行 metadata / content 超大，整条查询就抛
/// `DatabaseException(Row too big to fit into CursorWindow ...)`，聊天页整页空白。
///
/// 一个长回合的 `progress_content` / `progress_steps` 能累积到几 MB，而它们被
/// 整份 jsonEncode 进 `messages.metadata` 这一个 TEXT 列。
///
/// 这里的口径是：**数据库里保存原始全文，绝不在写入时截断用户正文**；所有查询
/// 只拿有界投影（超限列返回短桩），再由 [hydrateMessageRows] 用 SQL `substr`
/// 分块把原文读回 Dart 补全。业务方看到的是完整数据，CursorWindow 永远只承载
/// 小结果行。progress 元数据属于展示副本，落库前按字段语义裁剪（保留关键键）。
const int kMaxMessageTextUnits = 64 * 1024;
const int kMaxMessageMetadataUnits = 64 * 1024;
const int kMaxMessageProgressSteps = 200;
const int kMaxMessageStepFieldUnits = 4096;
const int kMaxMetadataLeafUnits = 8192;

const int _repairChunkUnits = 32 * 1024;
const int _repairMaxChunks = 4096;
const String _contentTrimMarker = '…（正文过长已截断）';
const int _contentTrimUnits = 10; // marker 的 UTF-16 单元 / SQLite 字符数
const String kMetadataTrimmedStub = '{"metadata_trimmed":true}';
const String kMessageContentOversizedColumn = 'content_oversized';

/// 关键字段：任何裁剪都不能丢，否则审批卡路由、隐藏行判定、附件引用、
/// 断线续传、历史正文还原、交互卡校验都会失效。
const Set<String> _criticalMetadataKeys = <String>{
  'status',
  'pouch_uri',
  'pouch_uri_scoped',
  'wire_content',
  'card_channel_id',
  'ui_hidden',
  'attachments',
  'request_id',
  'turn_id',
  'kind',
  'approval_id',
  'interaction_id',
  'is_recoverable',
  'trace_id',
  'content_seq',
  'hub_content_seq',
  'pending_host_user_content',
  'metadata_trimmed',
  'collapsible',
  'auto_collapse',
  'collapsible_title',
  'closed',
  'finalized',
  'reply_quote',
  'progress_content',
  'progress_steps',
  // 审批 / 表单 / 计划卡的结构体，丢了就再也认不出卡片。
  'form',
  'action_confirmation',
  'hub_interaction',
  'plan_approval',
  'peer_form',
  'dispatch_confirm',
  'relay_approval',
  'card_kind',
  'question',
  'answers',
  'options',
  'plan',
};

/// 只取 metadata 的查询也别直接 `columns: ['metadata']`：单列本身就可能超限。
const String messageSafeMetadataColumnSql =
    'CASE WHEN length(metadata) > $kMaxMessageMetadataUnits '
    "THEN '$kMetadataTrimmedStub' ELSE metadata END AS metadata";

/// `SELECT <this> FROM messages`：超限正文只回一段有界前缀 + 标记，并额外给出
/// `content_oversized` 标志；超限 metadata 回合法 JSON 桩。结果行永远远小于
/// CursorWindow。调用方必须把结果交给 [hydrateMessageRows] 补全原文。
/// [prefix] 给联表查询用（例如 `'m.'`），别名仍是裸列名。
String messageSafeColumns({String prefix = ''}) {
  final p = prefix;
  const contentCut = kMaxMessageTextUnits - _contentTrimUnits;
  return <String>[
    '${p}id',
    '${p}channel_id',
    '${p}sender_id',
    '${p}sender_type',
    '${p}sender_name',
    'CASE WHEN length(${p}content) > $kMaxMessageTextUnits '
        "THEN substr(${p}content, 1, $contentCut) || '$_contentTrimMarker' "
        'ELSE ${p}content END AS content',
    'CASE WHEN length(${p}content) > $kMaxMessageTextUnits '
        'THEN 1 ELSE 0 END AS $kMessageContentOversizedColumn',
    '${p}message_type',
    'CASE WHEN length(${p}metadata) > $kMaxMessageMetadataUnits '
        "THEN '$kMetadataTrimmedStub' ELSE ${p}metadata END AS metadata",
    '${p}reply_to_id',
    '${p}created_at',
    '${p}is_read',
  ].join(', ');
}

final String messageSafeColumnsSql = messageSafeColumns();

bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;

/// [cut] 是第一个被排除的 UTF-16 单元；若它是低代理项，回退一格，
/// 避免把一对代理项切成半个 emoji。
int _safeCut(String value, int cut) {
  if (cut <= 0) return 0;
  if (cut >= value.length) return value.length;
  return _isLowSurrogate(value.codeUnitAt(cut)) ? cut - 1 : cut;
}

String _clipUtf16(String value, int maxUnits) {
  if (value.length <= maxUnits) return value;
  return '${value.substring(0, _safeCut(value, maxUnits))}…';
}

/// 递归裁掉所有超长叶子，避免「嵌套结构里藏着 5MB」时只能整体丢弃。
Object? _clipStringsDeep(Object? value, [int maxUnits = kMaxMetadataLeafUnits]) {
  if (value is String) return _clipUtf16(value, maxUnits);
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        entry.key.toString(): _clipStringsDeep(entry.value, maxUnits),
    };
  }
  if (value is List) {
    return value.map((item) => _clipStringsDeep(item, maxUnits)).toList();
  }
  return value;
}

/// 兜底路径里关键字段的保底表示：结构保留、叶子有界、列表/映射只留有限项。
Object? _boundedCriticalValue(Object? value,
    [int leafUnits = 1024, int maxItems = 32]) {
  if (value is String) return _clipUtf16(value, leafUnits);
  if (value is List) {
    final tail =
        value.length > maxItems ? value.sublist(value.length - maxItems) : value;
    return tail
        .map((item) => _boundedCriticalValue(item, leafUnits, maxItems))
        .toList();
  }
  if (value is Map) {
    final entries = value.entries.toList();
    final kept = entries.length > maxItems ? entries.sublist(0, maxItems) : entries;
    return <String, dynamic>{
      for (final entry in kept)
        entry.key.toString():
            _boundedCriticalValue(entry.value, leafUnits, maxItems),
    };
  }
  return value;
}

Object? _capStep(Object? step) {
  if (step is! Map) return step;
  final out = Map<String, dynamic>.from(step);
  // 主机 step_json 只裁 body/input/output/error；title / summary 来自引擎帧，
  // 也可能很长，必须一起裁，否则单个步骤就能顶破整份 metadata。
  for (final key in const [
    'body',
    'input',
    'output',
    'error',
    'tool_input',
    'tool_output',
    'tool_error',
    'title',
    'summary',
  ]) {
    final value = out[key];
    if (value is String && value.length > kMaxMessageStepFieldUnits) {
      out[key] = _clipUtf16(value, kMaxMessageStepFieldUnits);
    }
  }
  return out;
}

bool _isOmittedHead(Object? value) => value is Map && value['id'] == 'omitted';

/// 保留主机下发的 `omitted` 汇总头，取最近 [kMaxMessageProgressSteps] 个步骤，
/// 并把被跳过的步数累加进汇总头（否则「N earlier steps」会少算）。
List<dynamic> _capStepList(List<dynamic> steps) {
  final hasOmitted = steps.isNotEmpty && _isOmittedHead(steps.first);
  final keep = kMaxMessageProgressSteps - (hasOmitted ? 1 : 0);
  final realStart = hasOmitted ? 1 : 0;
  final realCount = steps.length - realStart;
  final dropped = realCount > keep ? realCount - keep : 0;
  final start = realStart + dropped;
  final capped = <dynamic>[];
  if (hasOmitted) {
    final head = Map<String, dynamic>.from(steps.first as Map);
    if (dropped > 0) {
      final omitted = ((head['omitted'] as num?)?.toInt() ?? 0) + dropped;
      head['omitted'] = omitted;
      head['title'] = '$omitted earlier steps';
      head['omitted_tools'] =
          ((head['omitted_tools'] as num?)?.toInt() ?? 0) + dropped;
    }
    capped.add(head);
  }
  for (var i = start; i < steps.length; i++) {
    capped.add(_capStep(steps[i]));
  }
  return capped;
}

/// 丢最老的 [count] 步，并同步更新 `omitted` 计数；汇总头永远不能丢。
List<dynamic> _dropSteps(List<dynamic> steps, int count) {
  if (count <= 0 || steps.isEmpty) return steps;
  final hasOmitted = _isOmittedHead(steps.first);
  final realStart = hasOmitted ? 1 : 0;
  final drop = count.clamp(0, steps.length - realStart);
  final rest = steps.sublist(realStart + drop);
  if (!hasOmitted) return rest;
  final head = Map<String, dynamic>.from(steps.first as Map);
  final omitted = ((head['omitted'] as num?)?.toInt() ?? 0) + drop;
  head['omitted'] = omitted;
  head['title'] = '$omitted earlier steps';
  head['omitted_tools'] =
      ((head['omitted_tools'] as num?)?.toInt() ?? 0) + drop;
  return <dynamic>[head, ...rest];
}

/// 批量把 `progress_steps` 裁到预算内，避免逐步 `jsonEncode` 的 O(n²)。
void _trimStepsToBudget(Map<String, dynamic> out, int encodedLength) {
  final steps = out['progress_steps'];
  if (steps is! List || steps.isEmpty) return;
  final hasOmitted = _isOmittedHead(steps.first);
  final realStart = hasOmitted ? 1 : 0;
  final sizes = <int>[
    for (var i = realStart; i < steps.length; i++)
      jsonEncode(steps[i]).length + 1,
  ];
  var current = encodedLength;
  var drop = 0;
  while (current > kMaxMessageMetadataUnits && drop < sizes.length) {
    current -= sizes[drop];
    drop++;
  }
  if (drop > 0) out['progress_steps'] = _dropSteps(steps, drop);
}

/// 最后一道兜底：只留关键键的有界表示，且结果必须真的落在预算内。
Map<String, dynamic> _boundedMinimal(Map<String, dynamic> out) {
  const essentialKeys = <String>[
    'status',
    'pouch_uri',
    'pouch_uri_scoped',
    'card_channel_id',
    'ui_hidden',
    'wire_content',
    'attachments',
    'request_id',
    'turn_id',
    'approval_id',
    'interaction_id',
    'form',
    'action_confirmation',
    'plan_approval',
    'hub_interaction',
    'peer_form',
    'dispatch_confirm',
    'relay_approval',
    'progress_content',
    'progress_steps',
  ];
  final minimal = <String, dynamic>{'metadata_trimmed': true};
  for (final key in essentialKeys) {
    final value = out[key];
    if (value == null) continue;
    minimal[key] = _boundedCriticalValue(value, 256, 8);
  }
  if (jsonEncode(minimal).length <= kMaxMessageMetadataUnits) return minimal;
  // 极端情况（几乎不可达）：关键键仍全部保留，字符串压到 256，结构体丢弃。
  final scalars = <String, dynamic>{'metadata_trimmed': true};
  for (final entry in minimal.entries) {
    final value = entry.value;
    if (value is num || value is bool) {
      scalars[entry.key] = value;
    } else if (value is String) {
      scalars[entry.key] = _clipUtf16(value, 256);
    } else if (value is Map || value is List) {
      scalars[entry.key] = const <String, dynamic>{'trimmed': true};
    }
  }
  return scalars;
}

/// 写入前的 metadata 裁剪。先按字段语义裁（进度正文、步骤数、步骤字段、
/// 嵌套叶子），再按最终 JSON 长度做硬兜底；[_criticalMetadataKeys] 里的键
/// 永远保留，兜底也只保留关键键而不是丢成裸标记。
Map<String, dynamic>? capMessageMetadata(Map<String, dynamic>? metadata) {
  if (metadata == null) return null;
  final out = Map<String, dynamic>.from(metadata);

  final progress = out['progress_content'];
  if (progress is String && progress.isNotEmpty) {
    out['progress_content'] = capProgressContent(progress);
  }
  final steps = out['progress_steps'];
  if (steps is List) out['progress_steps'] = _capStepList(steps);

  // progress_content / progress_steps 已经按语义裁过，别再被叶子裁剪毁掉
  // 头尾结构；关键键（卡片、附件、wire_content）也不做通用叶子裁剪。
  for (final key in out.keys.toList()) {
    if (_criticalMetadataKeys.contains(key)) continue;
    out[key] = _clipStringsDeep(out[key]);
  }

  var encoded = jsonEncode(out);
  _trimStepsToBudget(out, encoded.length);
  encoded = jsonEncode(out);

  var guard = 0;
  while (encoded.length > kMaxMessageMetadataUnits && guard++ < 64) {
    String? longestKey;
    var longestLength = 0;
    for (final entry in out.entries) {
      if (_criticalMetadataKeys.contains(entry.key)) continue;
      final value = entry.value;
      if (value is String && value.length > longestLength) {
        longestKey = entry.key;
        longestLength = value.length;
      }
    }
    if (longestKey != null) {
      out[longestKey] = _clipUtf16(out[longestKey] as String, 256);
    } else {
      String? dropKey;
      var dropSize = 0;
      for (final entry in out.entries) {
        if (_criticalMetadataKeys.contains(entry.key)) continue;
        final size = jsonEncode(entry.value).length;
        if (size > dropSize) {
          dropKey = entry.key;
          dropSize = size;
        }
      }
      if (dropKey == null) break;
      out.remove(dropKey);
    }
    encoded = jsonEncode(out);
  }
  // 关键键本身过大时，宁可裁其值也绝不删键（删了审批卡 / 附件 / 隐藏标记
  // 就再也认不出来了）。
  if (encoded.length > kMaxMessageMetadataUnits) {
    for (final key in out.keys.toList()) {
      if (!_criticalMetadataKeys.contains(key)) continue;
      final value = out[key];
      if (value is String && value.length > 2048) {
        out[key] = _clipUtf16(value, 2048);
      }
    }
    encoded = jsonEncode(out);
  }
  if (encoded.length > kMaxMessageMetadataUnits) {
    return _boundedMinimal(out);
  }
  return out;
}

/// 所有 `messages.metadata` 的落库入口统一走这里，别再直接 `jsonEncode`。
String? encodeMessageMetadata(Map<String, dynamic>? metadata) {
  if (metadata == null) return null;
  return jsonEncode(capMessageMetadata(metadata));
}

/// 导入 / 复制整行时用：只裁 metadata（展示副本），正文原样保留。
/// 投影带出来的 `content_oversized` 不是表字段，必须去掉。
Map<String, dynamic> capMessageRowForStorage(Map<String, dynamic> row) {
  final out = Map<String, dynamic>.from(row)
    ..remove(kMessageContentOversizedColumn);
  final metadata = out['metadata'];
  if (metadata is Map) {
    out['metadata'] =
        encodeMessageMetadata(Map<String, dynamic>.from(metadata));
  } else if (metadata is String && metadata.isNotEmpty) {
    try {
      final decoded = jsonDecode(metadata);
      if (decoded is Map) {
        out['metadata'] =
            encodeMessageMetadata(Map<String, dynamic>.from(decoded));
      } else {
        // 老数据的 metadata 是数组/标量：保留一份有界表示，不要静默丢成 NULL。
        out['metadata'] = jsonEncode(<String, dynamic>{
          'metadata_trimmed': true,
          'legacy_metadata': _clipStringsDeep(decoded),
        });
        LoggerService().warning(
          'non-object message metadata kept as bounded stub',
          tag: 'Migration',
        );
      }
    } catch (_) {
      out['metadata'] = kMetadataTrimmedStub;
      LoggerService().warning(
        'malformed message metadata replaced with stub',
        tag: 'Migration',
      );
    }
  }
  return out;
}

/// 分块读回某个大 TEXT 列。SQLite `substr` / `length` 按 Unicode 字符计，
/// 每次只把 [_repairChunkUnits] 个字符搬进 CursorWindow，永远不会触发
/// "Row too big to fit"。列名只允许内部白名单里的两个。
Future<String?> readMessageColumnInChunks(
    DatabaseExecutor db, String id, String column) async {
  assert(column == 'content' || column == 'metadata');
  final buffer = StringBuffer();
  var offset = 1;
  for (var i = 0; i < _repairMaxChunks; i++) {
    final parts = await db.rawQuery(
      'SELECT substr($column, ?, ?) AS part, '
      'length(substr($column, ?, ?)) AS part_len '
      'FROM messages WHERE id = ?',
      [offset, _repairChunkUnits, offset, _repairChunkUnits, id],
    );
    if (parts.isEmpty) break;
    final part = parts.first['part'] as String?;
    // 偏移量必须跟着 SQLite 的字符计数走；Dart 的 String.length 是 UTF-16
    // 单元，emoji 上两者不同，直接用 part.length 会让拼接错位。
    final partLength = (parts.first['part_len'] as num?)?.toInt() ?? 0;
    if (part == null || part.isEmpty) break;
    buffer.write(part);
    if (partLength < _repairChunkUnits) break;
    offset += partLength;
  }
  return buffer.isEmpty ? null : buffer.toString();
}

/// 读侧桩（或 NULL）时，分块读回原始 metadata 并裁成有界 JSON。
/// 返回 null 表示确实读不出来（调用方要保守处理，不要当成 `{}` 覆盖写回）。
Future<String?> recoverMessageMetadataJson(
    DatabaseExecutor db, String id) async {
  try {
    final raw = await readMessageColumnInChunks(db, id, 'metadata');
    if (raw == null) return null;
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return jsonEncode(capMessageMetadata(Map<String, dynamic>.from(decoded)));
    }
    return kMetadataTrimmedStub;
  } catch (_) {
    return null;
  }
}

/// 把有界投影补全成业务方看到的行：
/// - metadata 桩 → 分块读回原文并裁成有界 JSON（保留关键键）
/// - content 截断 → 分块读回**完整正文**（不丢尾部）
/// - 去掉辅助列 `content_oversized`
/// 正常行只做一次 Map 判断，不额外查库。
Future<List<Map<String, dynamic>>> hydrateMessageRows(
    DatabaseExecutor db, List<Map<String, dynamic>> rows) async {
  final out = <Map<String, dynamic>>[];
  for (final row in rows) {
    final id = row['id'] as String?;
    var mutable = row;
    if (id != null && id.isNotEmpty) {
      if (row['metadata'] == kMetadataTrimmedStub) {
        final recovered = await recoverMessageMetadataJson(db, id);
        if (recovered != null) {
          mutable = <String, dynamic>{...mutable, 'metadata': recovered};
        }
      }
      if (row[kMessageContentOversizedColumn] == 1) {
        final full = await readMessageColumnInChunks(db, id, 'content');
        if (full != null) {
          mutable = <String, dynamic>{...mutable, 'content': full};
        }
      }
    }
    if (mutable.containsKey(kMessageContentOversizedColumn)) {
      mutable = <String, dynamic>{...mutable}
        ..remove(kMessageContentOversizedColumn);
    }
    out.add(mutable);
  }
  return out;
}

/// 自愈结果。[ok] 为 false 时不写完成标记，下次开库要重试。
class MessageRepairReport {
  final int repaired;
  final int failed;
  final String? error;

  const MessageRepairReport({
    this.repaired = 0,
    this.failed = 0,
    this.error,
  });

  bool get ok => failed == 0 && error == null;
}

/// 数据库打开时修掉历史超大 metadata 行，让库里不再留 5MB 的脏行。
///
/// 只查 id，再用分块 `substr` 读回、裁好写回；**正文一律不动**。读不出来
/// 的行保持原样并计入 [MessageRepairReport.failed]，下次开库重试——绝不能
/// 用桩覆盖掉原文，那样重试就再也救不回来了。
Future<MessageRepairReport> repairOversizedMessageRows(
    DatabaseExecutor db) async {
  var repaired = 0;
  var failed = 0;
  String? fatal;
  try {
    final rows = await db.rawQuery(
      'SELECT id FROM messages WHERE length(metadata) > ?',
      [kMaxMessageMetadataUnits],
    );
    for (final row in rows) {
      final id = row['id'] as String?;
      if (id == null || id.isEmpty) {
        failed++;
        continue;
      }
      final capped = await recoverMessageMetadataJson(db, id);
      if (capped == null) {
        failed++;
        continue; // 保留原行，下次开库重试
      }
      await db.update(
        'messages',
        {'metadata': capped},
        where: 'id = ?',
        whereArgs: [id],
      );
      repaired++;
    }
  } catch (e) {
    fatal = e.toString();
  }
  if (failed > 0 || fatal != null) {
    LoggerService().warning(
      'oversized message repair incomplete: '
      'repaired=$repaired failed=$failed error=$fatal',
      tag: 'Migration',
    );
  }
  return MessageRepairReport(repaired: repaired, failed: failed, error: fatal);
}
