/// 页面树渲染入口。
library;

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_session.dart';
import 'miniapp_node.dart';

class MiniAppRenderer extends StatelessWidget {
  const MiniAppRenderer({super.key, required this.session});

  final MiniAppSession session;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: session,
      builder: (context, _) {
        final tree = session.tree;
        if (tree == null) return const SizedBox.shrink();
        return MiniAppNodeView(session: session, node: tree);
      },
    );
  }
}
