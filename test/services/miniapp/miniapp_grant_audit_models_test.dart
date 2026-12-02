/// P2-E1-5 App 模型层：分组授权 helper、审计行与分页元数据的防御式解析。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';

import 'miniapp_install_fake_host.dart';

Map<String, Object?> installedDetail({
  Map<String, Object?>? grants,
  List<Object?>? audit,
  List<Object?>? permissionsView,
  Map<String, Object?>? extra,
}) {
  final base =
      (listBody()['apps']! as List<Object?>).first as Map<Object?, Object?>;
  return <String, Object?>{
    ...base.map((key, value) => MapEntry('$key', value)),
    'grants': grants ??
        const <String, Object?>{
          'pouch.read:app:com.example.todo': 'allow',
          'pouch.read:group:grp_42:shared': 'deny',
          'pouch.write:group:grp_42:shared': 'deny',
          'agent.chat': 'allow',
          'notification.push': 'deny',
        },
    'audit': audit ?? const <Object?>[],
    'permissions_view': permissionsView ?? const <Object?>[],
    'approval_token': 'apt_detail',
    'approval_expires_at': 1795940000000,
    ...?extra,
  };
}

Map<String, Object?> auditRow({
  required String id,
  required String capability,
  required String outcome,
  required int createdAt,
  String sessionId = 'ins_1',
}) =>
    <String, Object?>{
      'id': id,
      'app_id': 'com.example.todo',
      'app_version': '0.1.0',
      'capability': capability,
      'params_digest': 'abcdef1234567890',
      'outcome': outcome,
      'created_at': createdAt,
      'session_id': sessionId,
      'source': 'self',
      'device_id': 'dev-p12',
    };

void main() {
  group('按 capability 分组授权', () {
    test('两个 scope 归到同一 capability，persistent 由静态表识别', () {
      final detail = MiniAppInstalledApp.fromJson(installedDetail());
      final groups = groupMiniAppGrants(
        detail.grants,
        detail.permissionsView,
        appId: detail.appId,
      );
      final pouch = groups.firstWhere((g) => g.capability == 'pouch.read');
      expect(pouch.items.map((item) => item.key), <String>[
        'pouch.read:app:com.example.todo',
        'pouch.read:group:grp_42:shared',
      ]);
      expect(pouch.label, '储物袋读取');
      expect(
        groups
            .firstWhere((g) => g.capability == 'notification.push')
            .persistent,
        isTrue,
      );
      expect(
        groups.firstWhere((g) => g.capability == 'agent.chat').persistent,
        isFalse,
      );
      expect(miniAppGrantDecisions(detail), <String, bool>{
        'pouch.read:app:com.example.todo': true,
        'pouch.read:group:grp_42:shared': false,
        'pouch.write:group:grp_42:shared': false,
        'agent.chat': true,
        'notification.push': false,
      });
    });

    test('permissions_view 补常驻标记与尚未落 grant 的声明项', () {
      final detail = MiniAppInstalledApp.fromJson(installedDetail(
        grants: const <String, Object?>{'media.session': 'allow'},
        permissionsView: <Object?>[
          <String, Object?>{
            'permission': 'media.session',
            'capability': 'media.session',
            'scope': '',
            'persistent': true,
            'default': 'deny',
            'current': 'allow',
          },
          <String, Object?>{
            'permission': 'background.sync',
            'capability': 'background.sync',
            'scope': '',
            'persistent': true,
            'default': 'deny',
          },
        ],
      ));
      final groups = groupMiniAppGrants(
        detail.grants,
        detail.permissionsView,
        appId: detail.appId,
      );
      expect(
          groups.singleWhere((g) => g.capability == 'media.session').persistent,
          isTrue);
      expect(
          groups
              .singleWhere((g) => g.capability == 'background.sync')
              .persistent,
          isTrue);
      expect(miniAppGrantDecisions(detail), <String, bool>{
        'media.session': true,
        'background.sync': false, // 常驻能力默认拒绝，需显式开启
      });
    });

    test('隐式自身 app scope 不凭空造 grant 键（D17 cl.3）', () {
      final detail = MiniAppInstalledApp.fromJson(installedDetail(
        grants: const <String, Object?>{'agent.chat': 'allow'},
        permissionsView: <Object?>[
          <String, Object?>{
            'permission': 'pouch.read:app:com.example.todo',
            'capability': 'pouch.read',
            'scope': 'app:com.example.todo',
            'persistent': false,
            'default': 'allow',
          },
          <String, Object?>{
            'permission': 'pouch.read:group:grp_42:shared',
            'capability': 'pouch.read',
            'scope': 'group:grp_42:shared',
            'persistent': false,
            'default': 'deny',
          },
        ],
      ));
      final groups = groupMiniAppGrants(
        detail.grants,
        detail.permissionsView,
        appId: detail.appId,
      );
      expect(
        groups.singleWhere((g) => g.capability == 'pouch.read').items.map(
              (item) => item.key,
            ),
        <String>['pouch.read:group:grp_42:shared'],
      );
      expect(miniAppGrantDecisions(detail), <String, bool>{
        'agent.chat': true,
        'pouch.read:group:grp_42:shared': false,
      });
    });

    test('group scope 显示群名，未知群退回 gid', () {
      expect(miniAppGroupIdFromScope('group:grp_42:shared'), 'grp_42');
      expect(miniAppGroupIdFromScope('cdn.example.com'), isNull);
      expect(
        miniAppScopeLabel('group:grp_42:shared', <String, String>{
          'grp_42': '项目群',
        }),
        '群共享：项目群',
      );
      expect(
        miniAppScopeLabel('group:grp_42:shared', const <String, String>{}),
        '群共享：grp_42',
      );
      expect(miniAppScopeLabel('', const <String, String>{}), '无 scope（仅应用自身）');
    });
  });

  group('app_audit 解析', () {
    test('旧主机形状：没有分页字段与 permissions_view 也不炸', () {
      final detail = MiniAppInstalledApp.fromJson(installedDetail());
      expect(detail.audit, isEmpty);
      expect(detail.permissionsView, isEmpty);
      expect(detail.auditTotal, isNull);
      expect(detail.auditHasMore, isFalse);
      expect(detail.auditBefore, isNull);
    });

    test('顶层 audit_total / audit_has_more / audit_before', () {
      final detail = MiniAppInstalledApp.fromJson(installedDetail(
        audit: <Object?>[
          auditRow(
            id: 'a1',
            capability: 'pouch.read',
            outcome: 'allowed',
            createdAt: 1795940000000,
          )
        ],
        extra: const <String, Object?>{
          'audit_total': 120,
          'audit_has_more': true,
          'audit_before': 1795940000000,
        },
      ));
      expect(detail.audit, hasLength(1));
      expect(detail.auditTotal, 120);
      expect(detail.auditHasMore, isTrue);
      expect(detail.auditBefore, 1795940000000);
    });

    test('嵌套 audit 对象（rows / total / has_more / cursor）', () {
      final detail = MiniAppInstalledApp.fromJson(installedDetail(
        extra: <String, Object?>{
          'audit': <String, Object?>{
            'rows': <Object?>[
              auditRow(
                id: 'a2',
                capability: 'net.request',
                outcome: 'denied',
                createdAt: 1795940060000,
              ),
            ],
            'total': 3,
            'has_more': true,
            'cursor': 1795940060000,
          },
        },
      ));
      expect(detail.audit, hasLength(1));
      expect(detail.audit.single['capability'], 'net.request');
      expect(detail.auditTotal, 3);
      expect(detail.auditHasMore, isTrue);
      expect(detail.auditBefore, 1795940060000);
    });

    test('审计行 outcome 归一 / digest 短显 / 时间 / 来源', () {
      final row = MiniAppAuditEntry.fromJson(auditRow(
        id: 'a1',
        capability: 'pouch.read',
        outcome: 'deny',
        createdAt: 1795940000000,
      ));
      expect(row.normalizedOutcome, 'denied');
      expect(row.outcomeLabel, '拒绝 denied');
      expect(row.shortDigest, 'abcdef123456…');
      expect(
        row.timeLabel,
        matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$')),
      );
      expect(row.sourceLabel, contains('com.example.todo'));
      expect(row.sourceLabel, contains('v0.1.0'));
      expect(row.sourceLabel, contains('ins_1'));
      expect(
        MiniAppAuditEntry.fromJson(<String, Object?>{}).shortDigest,
        '—',
      );
      expect(
        MiniAppAuditEntry.fromJson(<String, Object?>{}).sourceLabel,
        contains('会话 —'),
      );
      expect(
        MiniAppAuditEntry.fromJson(<String, Object?>{
          'outcome': 'privileged',
        }).normalizedOutcome,
        'privileged',
      );
      expect(
        MiniAppAuditEntry.fromJson(<String, Object?>{
          'outcome': 'E_PERMISSION_MISSING',
        }).normalizedOutcome,
        'missing',
      );
    });
  });
}
