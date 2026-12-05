import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/paired_peer.dart';
import 'package:shepaw/peer/peer_detail_sections.dart';
import 'package:shepaw/services/contacts_directory.dart';

PeerDetailSections sections({
  bool isHost = false,
  ContactSection? section = ContactSection.worker,
  bool unlistedNode = false,
  bool hasAgents = false,
  List<String>? capabilities,
}) =>
    PeerDetailSections.of(
      isHost: isHost,
      section: section,
      unlistedNode: unlistedNode,
      hasAgents: hasAgents,
      capabilities: capabilities,
    );

void main() {
  group('设备详情按角色显示区块', () {
    test('主机：Agent、管理、引擎、删除都有', () {
      final s = sections(
        isHost: true,
        section: ContactSection.host,
        hasAgents: true,
        capabilities: const [],
      );
      expect(s.showAgents, isTrue);
      expect(s.showManageAgents, isTrue);
      expect(s.showEngine, isTrue);
      expect(s.showDelete, isTrue);
    });

    test('全托管工作节点：Agent、管理、引擎都有', () {
      final s = sections(
        hasAgents: true,
        capabilities: NodeCapabilities.legacyDefaults,
      );
      expect(s.showAgents, isTrue);
      expect(s.showManageAgents, isTrue);
      expect(s.showEngine, isTrue);
      expect(s.showDelete, isTrue);
    });

    test('老节点没传 capabilities 时按全托管兜底', () {
      final s = sections(hasAgents: true);
      expect(s.showAgents, isTrue);
      expect(s.showManageAgents, isTrue);
      expect(s.showEngine, isTrue);
    });

    test('手机客户端：不显示引擎与管理，但有 Agent 时仍显示 Agent', () {
      final s = sections(
        section: ContactSection.mobileClient,
        capabilities: const [NodeCapabilities.agents],
      );
      expect(s.showAgents, isTrue);
      expect(s.showManageAgents, isFalse);
      expect(s.showEngine, isFalse);
      expect(s.showDelete, isTrue);

      final withAgents = sections(
        section: ContactSection.mobileClient,
        hasAgents: true,
        capabilities: const [],
      );
      expect(withAgents.showAgents, isTrue);
      expect(withAgents.showManageAgents, isFalse);
      expect(withAgents.showEngine, isFalse);
      expect(
          sections(section: ContactSection.mobileClient, capabilities: const [])
              .showAgents,
          isFalse);
    });

    test('名单没同步回来的节点行：只读，没有删除与引擎入口', () {
      final s = sections(
        unlistedNode: true,
        hasAgents: true,
        capabilities: NodeCapabilities.legacyDefaults,
      );
      expect(s.showAgents, isTrue);
      expect(s.showManageAgents, isTrue);
      expect(s.showEngine, isFalse);
      expect(s.showDelete, isFalse);
    });

    test('拿不到通讯录那一行时按客户端兜底', () {
      final s = sections(section: null, capabilities: const []);
      expect(s.showAgents, isFalse);
      expect(s.showManageAgents, isFalse);
      expect(s.showEngine, isFalse);
    });
  });

  group('按 capabilities 裁剪', () {
    test('只共享 Agent 的节点：看得到 Agent，没有管理与引擎', () {
      final s = sections(capabilities: const [NodeCapabilities.agents]);
      expect(s.showAgents, isTrue);
      expect(s.showManageAgents, isFalse);
      expect(s.showEngine, isFalse);
      expect(s.showDelete, isTrue);
    });

    test('没有 agents 但已有 Agent 归属时仍显示名单', () {
      final s = sections(
        hasAgents: true,
        capabilities: const [NodeCapabilities.manage],
      );
      expect(s.showAgents, isTrue);
      expect(s.showManageAgents, isTrue);
      expect(s.showEngine, isFalse);
    });

    test('完全不给能力位：只留删除入口', () {
      final s = sections(capabilities: const []);
      expect(s.showAgents, isFalse);
      expect(s.showManageAgents, isFalse);
      expect(s.showEngine, isFalse);
      expect(s.showDelete, isTrue);
    });

    test('engine_control 单独开放时只多出引擎入口', () {
      final s = sections(capabilities: const [
        NodeCapabilities.agents,
        NodeCapabilities.engineControl,
      ]);
      expect(s.showAgents, isTrue);
      expect(s.showManageAgents, isFalse);
      expect(s.showEngine, isTrue);
    });

    test('engine_control 也挡不住 unlistedNode', () {
      final s = sections(
        unlistedNode: true,
        capabilities: const [NodeCapabilities.engineControl],
      );
      expect(s.showEngine, isFalse);
    });

    test('未知能力位不会误开入口', () {
      final s = sections(capabilities: const ['future_cap', 'os.command.exec']);
      expect(s.showAgents, isFalse);
      expect(s.showManageAgents, isFalse);
      expect(s.showEngine, isFalse);
    });

    test('本机主机的入口不受空能力位影响', () {
      final s = sections(isHost: true, capabilities: const []);
      expect(s.showAgents, isTrue);
      expect(s.showManageAgents, isTrue);
      expect(s.showEngine, isTrue);
    });
  });
}
