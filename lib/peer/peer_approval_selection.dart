import '../l10n/app_localizations.dart';

/// 群执行器审批的风险档。主机 / 群策略会用它决定要不要先问用户。
enum PeerApprovalRisk { low, high }

/// Pure helpers for merging / superseding peer tool-approval selections.
class PeerApprovalSelection {
  PeerApprovalSelection._();

  /// Merge a resolved approval onto [data] (mutates in place).
  ///
  /// Used by group executor final save and by UI optimistic updates.
  static void applySelection(
    Map<String, dynamic> data,
    Map<String, dynamic> responseData, {
    int? selectedAtMs,
  }) {
    final selectedId = responseData['selected_action_id'] as String?;
    if (selectedId == null || selectedId.isEmpty) return;
    data['selected_action_id'] = selectedId;
    final label = responseData['selected_action_label'] as String?;
    if (label != null && label.isNotEmpty) {
      data['selected_action_label'] = label;
    }
    data['selected_at'] =
        responseData['selected_at'] ??
        selectedAtMs ??
        DateTime.now().millisecondsSinceEpoch;
  }

  /// Completer payload that auto-denies a superseded in-flight approval.
  static Map<String, dynamic> buildSupersededDenyResponse([
    AppLocalizations? l10n,
  ]) =>
      {
        'selected_action_id': 'deny',
        'selected_action_label':
            l10n?.peerApproval_superseded ?? 'Superseded by a later approval',
        '_approval_submitted': false,
        '_superseded': true,
      };

  /// Parse `_approvalRisk` from hub metadata.
  static PeerApprovalRisk parseRisk(Map<String, dynamic> data) {
    final raw = data['_approvalRisk'] as String?;
    return raw == 'low' ? PeerApprovalRisk.low : PeerApprovalRisk.high;
  }
}
