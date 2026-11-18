import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 拦住已经收进 ARB 的界面又写回英/中文硬编码。
///
/// 只扫用户看得见的 `Text` / `labelText` / `tooltip` / `hintText`，
/// 技术标识符和代码注释不在这张网里。
void main() {
  const files = <String>[
    'lib/widgets/chat/chat_app_bar.dart',
    'lib/widgets/agent_search_delegate.dart',
    'lib/screens/image_viewer_screen.dart',
    'lib/widgets/chat/group_members_panel.dart',
    'lib/widgets/permission_audit_bubble.dart',
    'lib/widgets/file_upload_bubble.dart',
    'lib/widgets/file_message_bubble.dart',
    'lib/widgets/multi_select_bubble.dart',
    'lib/widgets/action_confirmation_buttons.dart',
    'lib/screens/she_memory_screen.dart',
    'lib/widgets/chat/hub_group_sessions_sheet.dart',
    'lib/widgets/flow/flow_artifact_card.dart',
    'lib/screens/workspace_binding_screen.dart',
    'lib/peer/screens/peer_qr_display_screen.dart',
  ];

  final literal = RegExp(
    r"""(?:Text\(\s*|labelText:\s*|tooltip:\s*|hintText:\s*)'([^']*)'""",
  );

  bool isProse(String value) {
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return false;
    }
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(value)) return true;
    return RegExp(r'[A-Za-z]{3,}').hasMatch(value);
  }

  test('这些界面不再把中英文写死在 Text / label / tooltip 里', () {
    final hits = <String>[];
    for (final path in files) {
      final text = File(path).readAsStringSync();
      for (final match in literal.allMatches(text)) {
        final value = match.group(1) ?? '';
        final stripped = value
            .replaceAll(RegExp(r'\$\{[^}]*\}'), '')
            .replaceAll(RegExp(r'\$[A-Za-z_][A-Za-z0-9_]*'), '');
        if (!isProse(stripped)) continue;
        hits.add('$path: $value');
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
