import 'jade_slip_quick_create_seed.dart';

/// A model suggestion for who should run the slip. `kind` is `agent` or `flow`.
class SlipSuggestedExecutor {
  const SlipSuggestedExecutor({
    this.kind = '',
    this.id = '',
    this.name = '',
    this.reason = '',
  });

  final String kind;
  final String id;
  final String name;
  final String reason;

  bool get isEmpty => id.trim().isEmpty && name.trim().isEmpty;

  String get display => [
        if (name.trim().isNotEmpty) name.trim(),
        if (id.trim().isNotEmpty && id.trim() != name.trim()) id.trim(),
        if (reason.trim().isNotEmpty) '（${reason.trim()}）',
      ].join('');

  static SlipSuggestedExecutor? fromRaw(Object? raw) {
    if (raw is! Map) return null;
    String text(String key) => raw[key]?.toString().trim() ?? '';
    final parsed = SlipSuggestedExecutor(
      kind: text('kind'),
      id: text('id'),
      name: text('name'),
      reason: text('reason'),
    );
    return parsed.isEmpty ? null : parsed;
  }
}

/// The step-2 preview. Every field is editable inline in the sheet.
class SlipDraft {
  const SlipDraft({
    required this.seed,
    required this.title,
    required this.body,
    this.goal = '',
    this.constraints = '',
    this.doneWhen = '',
    this.items = const <String>[],
    this.deliverables = const <String>[],
    this.suggestedExecutor,
    this.degraded = false,
    this.reason = '',
  });

  final JadeSlipQuickCreateSeed seed;
  final String title;
  final String body;
  final String goal;
  final String constraints;
  final String doneWhen;
  final List<String> items;
  final List<String> deliverables;
  final SlipSuggestedExecutor? suggestedExecutor;
  final bool degraded;
  final String reason;

  SlipDraft copyWith({
    String? title,
    String? body,
    String? goal,
    String? constraints,
    String? doneWhen,
    List<String>? items,
    List<String>? deliverables,
    SlipSuggestedExecutor? suggestedExecutor,
    bool clearExecutor = false,
  }) =>
      SlipDraft(
        seed: seed,
        title: title ?? this.title,
        body: body ?? this.body,
        goal: goal ?? this.goal,
        constraints: constraints ?? this.constraints,
        doneWhen: doneWhen ?? this.doneWhen,
        items: items ?? this.items,
        deliverables: deliverables ?? this.deliverables,
        suggestedExecutor: clearExecutor
            ? null
            : (suggestedExecutor ?? this.suggestedExecutor),
        degraded: degraded,
        reason: reason,
      );
}

/// Local rule-based draft: first line → title, `- [ ]` / `- [x]` → checklist,
/// full pasted text → body. This is the *only* path that must work offline.
/// [degraded] defaults to true because the caller reaches it when the host
/// frame failed; the host itself also returns `degraded: true` when its own
/// model is unavailable.
SlipDraft localSlipDraft(
  JadeSlipQuickCreateSeed seed, {
  bool degraded = true,
  String reason = '',
}) {
  final raw = seed.rawText;
  final items = <String>[];
  final re = RegExp(r'^\s*[-*]\s*\[([ xX])\]\s*(.+)$', multiLine: true);
  for (final match in re.allMatches(raw)) {
    final text = match.group(2)?.trim() ?? '';
    if (text.isNotEmpty) items.add(text);
  }
  var firstLine = '';
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) {
      firstLine = trimmed;
      break;
    }
  }
  final goal = firstLine.length > 200
      ? firstLine.substring(0, 200)
      : firstLine;
  return SlipDraft(
    seed: seed,
    title: jadeSlipFallbackTitle(seed),
    body: seed.composeBody(),
    goal: goal,
    items: items,
    degraded: degraded,
    reason: reason,
  );
}

List<String> _stringList(Object? raw) => <String>[
      for (final value in (raw is List ? raw : const []))
        if (value is String && value.trim().isNotEmpty) value.trim(),
    ];

List<String> _deliverableNames(Object? raw) => <String>[
      for (final value in (raw is List ? raw : const []))
        if (value is String && value.trim().isNotEmpty)
          value.trim()
        else if (value is Map && (value['name']?.toString().trim() ?? '').isNotEmpty)
          value['name'].toString().trim(),
    ];

/// Decode `slip_draft_resp`. Any failure — error frame, timeout, missing
/// `data`, `success:false`, malformed draft — falls back to the local rule
/// draft. A `degraded:true` host draft is still a usable draft, never a
/// failure. Creation must never be blocked by the model.
SlipDraft slipDraftFromReply(
  Map<String, dynamic> reply,
  JadeSlipQuickCreateSeed seed,
) {
  String reason = reply['error']?.toString().trim() ?? '';
  final data = reply['data'];
  if (data is! Map) {
    return localSlipDraft(seed,
        reason: reason.isEmpty ? '主机没有返回草稿数据' : reason);
  }
  final typed = Map<String, dynamic>.from(data);
  if (typed['success'] != true) {
    reason = typed['error']?.toString().trim() ?? '';
    return localSlipDraft(seed,
        reason: reason.isEmpty ? '主机拒绝了草稿请求' : reason);
  }
  final rawDraft = typed['draft'];
  if (rawDraft is! Map) {
    return localSlipDraft(seed, reason: '主机草稿缺少 draft 字段');
  }
  final draft = Map<String, dynamic>.from(rawDraft);
  final fallback = localSlipDraft(seed, degraded: false);
  String text(String key, String fallbackValue) {
    final value = draft[key]?.toString().trim() ?? '';
    return value.isEmpty ? fallbackValue : value;
  }

  final hostItems = _stringList(draft['items']);
  final hostDeliverables = _deliverableNames(draft['deliverables']);
  final degraded = typed['degraded'] == true;
  return SlipDraft(
    seed: seed,
    title: text('title', fallback.title),
    // Preserve the original words / discussion context even if the host only
    // echoed raw_text in body.
    body: seed.composeBody(),
    goal: text('goal', fallback.goal),
    constraints: text('constraints', fallback.constraints),
    doneWhen: text('done_when', fallback.doneWhen),
    items: hostItems.isEmpty && draft['items'] == null
        ? fallback.items
        : hostItems,
    deliverables: hostDeliverables,
    suggestedExecutor: SlipSuggestedExecutor.fromRaw(
      draft['suggested_executor'],
    ),
    degraded: degraded,
    reason: typed['reason']?.toString().trim() ?? '',
  );
}
