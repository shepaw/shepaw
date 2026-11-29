/// 聊天里的应用卡片：只展示应用名 / 描述和一个「打开」入口，
/// 不内嵌可交互页面树（D24 第 1 条）。点开进入全屏预览会话。
library;

import 'package:flutter/material.dart';

import '../../screens/miniapps/miniapp_host_screen.dart';
import '../../services/miniapp/miniapp_launch.dart';

/// 惜宝发出的应用卡片 metadata：`message.metadata['miniapp']`。
class MiniAppCardPayload {
  const MiniAppCardPayload({
    required this.appId,
    required this.name,
    this.description,
    this.draftId,
    this.page = 'home',
    this.peerId,
  });

  final String appId;
  final String name;
  final String? description;
  final String? draftId;
  final String page;
  final String? peerId;

  MiniAppLaunch get launch => MiniAppLaunch(
        appId: appId,
        draftId: draftId,
        page: page,
        preview: draftId != null,
        title: name,
        peerId: peerId,
      );

  static MiniAppCardPayload? fromMetadata(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final appId = map['app_id'] ?? map['appId'];
    if (appId is! String || appId.isEmpty) return null;
    final name = map['name'];
    final description = map['description'];
    final draftId = map['draft_id'] ?? map['draftId'];
    final page = map['page'];
    final peerId = map['peer_id'] ?? map['peerId'];
    // 不读 preview_session_token：令牌是设备绑定的、30 分钟过期，且规范
    // 禁止落进聊天 metadata。Bridge 会用 preview_open 动态换取。
    return MiniAppCardPayload(
      appId: appId,
      name: name is String && name.isNotEmpty ? name : appId,
      description:
          description is String && description.isNotEmpty ? description : null,
      draftId: draftId is String && draftId.isNotEmpty ? draftId : null,
      page: page is String && page.isNotEmpty ? page : 'home',
      peerId: peerId is String && peerId.isNotEmpty ? peerId : null,
    );
  }
}

class MiniAppChatCard extends StatelessWidget {
  const MiniAppChatCard({super.key, required this.payload});

  final MiniAppCardPayload payload;

  void _open(BuildContext context) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => MiniAppHostScreen(launch: payload.launch),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _open(context),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.apps, color: scheme.onPrimaryContainer),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    payload.name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (payload.description != null)
                    Text(
                      payload.description!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    payload.draftId == null ? '打开应用' : '打开草稿预览',
                    style: TextStyle(fontSize: 12, color: scheme.primary),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
