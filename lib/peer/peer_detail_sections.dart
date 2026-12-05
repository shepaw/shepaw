import '../services/contacts_directory.dart';
import 'models/paired_peer.dart';

/// 设备详情页按角色与能力位决定显示哪些区块。
///
/// 主机、工作节点、客户端、名单没同步回来的节点行共用一个页面模板，但能做的
/// 事完全不同：客户端上「Agent」「引擎」没有意义，未同步的节点行没有真正的
/// 配对记录，不该给删除入口。工作节点还要按 `capabilities` 逐项裁剪。
class PeerDetailSections {
  const PeerDetailSections({
    required this.showAgents,
    required this.showManageAgents,
    required this.showEngine,
    required this.showDelete,
  });

  /// [section] 为 null 表示拿不到通讯录那一行，只能按 peer 自己判断。
  /// [capabilities] 传 peer 的 [PairedPeer.effectiveCapabilities]；不传时按
  /// 老节点兜底（工作节点视作全托管），避免老调用点把入口全藏了。
  factory PeerDetailSections.of({
    required bool isHost,
    required ContactSection? section,
    required bool unlistedNode,
    required bool hasAgents,
    List<String>? capabilities,
  }) {
    final caps = (capabilities ??
            (section == ContactSection.worker
                ? NodeCapabilities.legacyDefaults
                : const <String>[]))
        .toSet();
    return PeerDetailSections(
      showAgents: isHost || caps.contains(NodeCapabilities.agents) || hasAgents,
      showManageAgents: isHost || caps.contains(NodeCapabilities.manage),
      showEngine: isHost ||
          (caps.contains(NodeCapabilities.engineControl) && !unlistedNode),
      showDelete: !unlistedNode,
    );
  }

  final bool showAgents;
  final bool showManageAgents;
  final bool showEngine;
  final bool showDelete;
}
