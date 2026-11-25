import 'package:flutter/material.dart';

import '../screens/agent_storage_bag_screen.dart';

/// 打开某个 agent 的储物袋（助手资料页：运行时、认知、工具）。
///
/// 会话面板底部的「储物袋」不走这里，那是当前这次聊天的入口
/// （`openChatStorageSpace`）。
Future<void> openAgentStorageBag(
  BuildContext context, {
  required String ownerId,
  required String displayName,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => AgentStorageBagScreen(
        ownerId: ownerId,
        displayName: displayName,
      ),
    ),
  );
}
