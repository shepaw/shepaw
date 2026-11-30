import '../../models/jade_slip.dart';

/// 动态按 (kind, 文案) 全局合并；文案由调用方提供 l10n 后的版本。
class SlipEventGroup {
  SlipEventGroup(this.event, this.label);
  final JadeSlipEvent event;
  final String label;
  int count = 1;
}

List<SlipEventGroup> slipGroupEvents(
  List<JadeSlipEvent> events,
  String Function(JadeSlipEvent event) labelOf,
) {
  final groups = <SlipEventGroup>[];
  final byKey = <String, SlipEventGroup>{};
  for (final event in events) {
    final label = labelOf(event);
    final key = '${event.kind}\u0000$label';
    final existing = byKey[key];
    if (existing != null) {
      existing.count++;
    } else {
      final group = SlipEventGroup(event, label);
      byKey[key] = group;
      groups.add(group);
    }
  }
  return groups;
}

String slipEvidenceName(String ref) {
  try {
    return Uri.decodeComponent(Uri.parse(ref).pathSegments.last);
  } catch (_) {
    return ref;
  }
}

String slipFormatStamp(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')} $hh:$mm';
}
