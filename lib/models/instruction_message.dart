import 'dart:convert';

/// 指令正文里的轻量 Mustache 变量：`{{name}}` / `{{name:default}}`。
class InstructionVariable {
  const InstructionVariable(this.name, this.defaultValue);

  final String name;
  final String defaultValue;

  bool get hasDefault => defaultValue.isNotEmpty;

  static final RegExp _pattern = RegExp(
    r'\{\{\s*([^:{}]+?)\s*(?::\s*([^{}]*?))?\s*\}\}',
  );

  /// 按出现顺序解析，重名只保留第一次。
  static List<InstructionVariable> parse(String template) {
    final result = <InstructionVariable>[];
    final seen = <String>{};
    for (final match in _pattern.allMatches(template)) {
      final name = (match.group(1) ?? '').trim();
      if (name.isEmpty || !seen.add(name)) continue;
      result.add(InstructionVariable(name, (match.group(2) ?? '').trim()));
    }
    return result;
  }

  static Map<String, String> initialValues(String template) => {
        for (final variable in parse(template)) variable.name: variable.defaultValue,
      };

  /// 还没填的必填变量。带默认值或已填写的变量不阻塞发送。
  static List<String> missing(String template, Map<String, String> values) => [
        for (final variable in parse(template))
          if (!variable.hasDefault &&
              (values[variable.name] ?? '').trim().isEmpty)
            variable.name,
      ];

  static String expand(String template, Map<String, String> values) =>
      template.replaceAllMapped(_pattern, (match) {
        final name = (match.group(1) ?? '').trim();
        final fallback = (match.group(2) ?? '').trim();
        final value = (values[name] ?? '').trim();
        if (value.isNotEmpty) return value;
        return fallback;
      });
}

/// Composer 胶囊 / 消息 `metadata['instruction']` 的结构化载荷。
///
/// 旧消息的 metadata 是一个 String 标题；[parseMetadata] 只把它当标题读，
/// 不猜正文，保证历史消息不会因新格式而崩。
class AttachedInstruction {
  const AttachedInstruction({
    required this.id,
    required this.name,
    required this.contentSnapshot,
    this.revision = 1,
    this.builtinId = '',
    this.sendOnSelect = false,
    this.variables = const <String, String>{},
    this.userNote = '',
    this.legacy = false,
  });

  final String id;
  final String name;

  /// 原始正文快照（可能还带 `{{变量}}`）。发送前再展开。
  final String contentSnapshot;
  final int revision;
  final String builtinId;
  final bool sendOnSelect;
  final Map<String, String> variables;
  final String userNote;

  /// 旧 String metadata：只有标题，没有可展开正文。
  final bool legacy;

  bool get isDistill => builtinId == 'distill_instruction';

  List<InstructionVariable> get variablesInContent =>
      InstructionVariable.parse(contentSnapshot);

  List<String> get missingVariables =>
      InstructionVariable.missing(contentSnapshot, variables);

  String renderContent() =>
      InstructionVariable.expand(contentSnapshot, variables);

  AttachedInstruction copyWith({
    String? id,
    String? name,
    String? contentSnapshot,
    int? revision,
    String? builtinId,
    bool? sendOnSelect,
    Map<String, String>? variables,
    String? userNote,
    bool? legacy,
  }) =>
      AttachedInstruction(
        id: id ?? this.id,
        name: name ?? this.name,
        contentSnapshot: contentSnapshot ?? this.contentSnapshot,
        revision: revision ?? this.revision,
        builtinId: builtinId ?? this.builtinId,
        sendOnSelect: sendOnSelect ?? this.sendOnSelect,
        variables: variables ?? this.variables,
        userNote: userNote ?? this.userNote,
        legacy: legacy ?? this.legacy,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'content_snapshot': contentSnapshot,
        'revision': revision,
        'builtin_id': builtinId,
        'send_on_select': sendOnSelect,
        'variables': variables,
        if (userNote.isNotEmpty) 'user_note': userNote,
        if (legacy) 'legacy': true,
      };

  factory AttachedInstruction.fromJson(Object? raw) {
    if (raw is String) return AttachedInstruction.legacyTitle(raw);
    if (raw is! Map) {
      throw ArgumentError('unsupported attached instruction: $raw');
    }
    final json = Map<String, dynamic>.from(raw);
    final variables = <String, String>{};
    final rawVariables = json['variables'];
    if (rawVariables is Map) {
      for (final entry in rawVariables.entries) {
        variables[entry.key.toString()] = entry.value?.toString() ?? '';
      }
    }
    return AttachedInstruction(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ??
          json['instruction_name']?.toString() ??
          '',
      contentSnapshot: json['content_snapshot']?.toString() ??
          json['contentSnapshot']?.toString() ??
          json['content']?.toString() ??
          '',
      revision: _intOf(json['revision']) ?? 1,
      builtinId: json['builtin_id']?.toString() ??
          json['builtinId']?.toString() ??
          '',
      sendOnSelect: json['send_on_select'] == true ||
          json['sendOnSelect'] == true,
      variables: variables,
      userNote: json['user_note']?.toString() ?? '',
      legacy: json['legacy'] == true,
    );
  }

  factory AttachedInstruction.legacyTitle(String title) =>
      AttachedInstruction(
        id: '',
        name: title,
        contentSnapshot: '',
        legacy: true,
      );

  /// 解析历史消息 metadata；非 String / Map 一律视为没有指令。
  static AttachedInstruction? parseMetadata(Object? raw) {
    if (raw is String) {
      return raw.trim().isEmpty ? null : AttachedInstruction.legacyTitle(raw);
    }
    if (raw is Map) {
      final parsed = AttachedInstruction.fromJson(raw);
      return parsed.name.trim().isEmpty ? null : parsed;
    }
    return null;
  }

  /// 兼容旧 String 格式：只返回标题。
  static String? titleOf(Object? raw) => parseMetadata(raw)?.name;

  /// 写进消息 metadata 的结构化载荷。
  ///
  /// [deliveredContent] 是本次**真正发给 Agent 的全文**（含内置指令前缀与
  /// 「补充说明」），展开气泡必须显示它，而不是只显示展开过变量的原正文。
  /// legacy 胶囊没有正文快照，允许 `content_snapshot` 为空，但照样写结构化
  /// metadata：气泡要靠它渲染用户补充说明，旧 String 会把正文藏掉。
  Map<String, dynamic> toMessageMetadata({
    required String userNote,
    String? deliveredContent,
  }) =>
      <String, dynamic>{
        'id': id,
        'name': name,
        'revision': revision,
        'content_snapshot': deliveredContent ?? renderContent(),
        'user_note': userNote,
        'variables': Map<String, String>.from(variables),
        if (legacy) 'legacy': true,
      };

  /// 兼容旧 String 格式：只有旧 String 才保留 String；新结构化对象即使 id
  /// 为空 / legacy 也保持 Map，避免把用户补充说明丢成一句标题。
  static Object? normalizeInstructionMetadata(Object? raw) {
    final parsed = parseMetadata(raw);
    if (parsed == null) return null;
    if (raw is String) return parsed.name;
    // 已写好的 content_snapshot 就是本次实际投递全文，不能再 renderContent()
    // 把它换回变量展开前的原正文。
    return parsed.toMessageMetadata(
      userNote: parsed.userNote,
      deliveredContent: parsed.contentSnapshot,
    );
  }

  static int? _intOf(Object? value) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}

/// 发给主机 `previews()` 的指令展示标题。结构化 Map 取 `name`，空则不写字段。
String? instructionWireTitle(Object? raw) {
  final title = AttachedInstruction.titleOf(raw)?.trim() ?? '';
  if (title.isEmpty) return null;
  return title;
}

/// 把 legacy String 或结构化 Map 写入消息 metadata 的统一入口。
Map<String, dynamic>? instructionMessageMetadata(
  Object? value, [
  Map<String, dynamic>? metadata,
]) {
  final normalized = AttachedInstruction.normalizeInstructionMetadata(value);
  if (normalized == null) return metadata;
  final result = metadata ?? <String, dynamic>{};
  result['instruction'] = normalized;
  return result;
}

/// 解析 SQLite / SharedPreferences 里存下来的 JSON 字符串。
Map<String, dynamic>? decodeAttachedInstructionJson(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
  } catch (_) {
    return null;
  }
}
