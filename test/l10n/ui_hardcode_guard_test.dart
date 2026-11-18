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
  final quoted = RegExp(r"'([^']*)'");

  bool isProse(String value) {
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return false;
    }
    final stripped = value
        .replaceAll(RegExp(r'\$\{[^}]*\}'), '')
        .replaceAll(RegExp(r'\$[A-Za-z_][A-Za-z0-9_]*'), '');
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(stripped)) return true;
    return RegExp(r'[A-Za-z]{3,}').hasMatch(stripped);
  }

  /// 三元、`??` 和数组里的兜底。小写状态值（`completed`）不当作用户文案。
  bool isVisibleFallback(String value) {
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return false;
    }
    final stripped = value
        .replaceAll(RegExp(r'\$\{[^}]*\}'), '')
        .replaceAll(RegExp(r'\$[A-Za-z_][A-Za-z0-9_]*'), '');
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(stripped)) return true;
    return RegExp(r'[A-Z][A-Za-z]{2,}').hasMatch(stripped);
  }

  void collect(List<String> hits, String path, String value, bool visible) {
    if (!(visible ? isVisibleFallback(value) : isProse(value))) return;
    hits.add('$path: $value');
  }

  test('这些界面不再把中英文写死在 Text / label / tooltip 里', () {
    final hits = <String>[];
    for (final path in files) {
      final text = File(path).readAsStringSync();
      for (final match in literal.allMatches(text)) {
        collect(hits, path, match.group(1) ?? '', false);
      }
      for (final rawLine in text.split('\n')) {
        final line = rawLine.replaceFirst(RegExp(r'\s*//.*'), '');
        final ternary = line.contains('?');
        if (ternary || line.contains('??')) {
          for (final match in quoted.allMatches(line)) {
            collect(hits, path, match.group(1) ?? '', true);
          }
        }
        final open = line.indexOf('[');
        final close = line.lastIndexOf(']');
        if (open >= 0 && close > open) {
          final body = line.substring(open, close);
          final values = quoted.allMatches(body).map((m) => m.group(1) ?? '');
          if (values.length >= 2) {
            for (final value in values) {
              collect(hits, path, value, true);
            }
          }
        }
      }
    }
    expect(hits, isEmpty, reason: hits.join('\n'));
  });
}
