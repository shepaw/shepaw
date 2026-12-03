/// P1-2 主机帧服务的测试替身：记录发出的帧，按 op 回 app_result / app_error。
library;

import 'dart:async';
import 'dart:convert';

import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/services/miniapp/miniapp_install_service.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';

typedef FakeInstallReply = Map<String, dynamic> Function(
  String op,
  Map<String, dynamic> frame,
);

/// E1-4 分享安装测试用的内联包字节（路径按字典序、无重复 rel）。
final List<List<String>> sharedPackageFiles = <List<String>>[
  <String>['app.json', 'eyJuYW1lIjoiQUkg5b6F5YqeIn0'],
  <String>['signature.json', 'eyJrZXlJZCI6IjAxMjM0NTY3ODlhYmNkZWYifQ'],
];

final String sharedShareLink =
    'shepaw://app/com.example.todo/share?source=group&p=abc-_1234'
    '&pkg=${base64Url.encode(utf8.encode(jsonEncode(sharedPackageFiles)))}';

/// install 帧里只保留签名载荷 p；包字节走 package_files。
final String sharedShareLinkWithoutPackage =
    stripMiniAppPackageQuery(sharedShareLink);

const List<String> sharedChainNames = <String>[
  'package_hash',
  'extract_boundaries',
  'per_file_hash',
  'root',
  'signature',
  'source_attestation',
  'revocation_blocklist',
  'version_gate',
  'permissions',
];

class FakeInstallHost {
  final StreamController<PeerControlEvent> _controller =
      StreamController<PeerControlEvent>.broadcast(sync: true);
  final List<Map<String, dynamic>> frames = <Map<String, dynamic>>[];
  FakeInstallReply? onRequest;
  /// 列出要「吞掉」回包的 phase：用于模拟 D15 的回包丢失 / 结果未知。
  final Set<String> dropReplyForPhases = <String>{};

  Stream<PeerControlEvent> get events => _controller.stream;

  Map<String, dynamic> result(
    Map<String, dynamic> frame,
    Map<String, Object?> body,
  ) =>
      <String, dynamic>{
        'type': AppFrameType.appResult.wireName,
        'request_id': frame['request_id'],
        'op': frame['op'],
        'result': body,
      };

  Map<String, dynamic> error(
    Map<String, dynamic> frame,
    String code,
    String message, {
    Map<String, Object?>? details,
    Map<String, Object?>? errorFields,
  }) =>
      <String, dynamic>{
        'type': AppFrameType.appError.wireName,
        'request_id': frame['request_id'],
        'op': frame['op'],
        'error': <String, dynamic>{
          'code': code,
          'message': message,
          if (details != null) 'details': details,
          if (errorFields != null) ...errorFields,
        },
      };

  Future<bool> send(String peerId, Map<String, dynamic> frame) async {
    frames.add(frame);
    final reply = onRequest?.call(frame['op'] as String? ?? '', frame) ??
        result(frame, <String, Object?>{'ok': true});
    // 同步回包：testWidgets 的 FakeAsync 不会替我们 flush 自定义 microtask，
    // 广播流在当前监听者上同步投递，正好让 completer 在 await 之前就完成。
    final phase = frame['phase'];
    if (phase is String && dropReplyForPhases.contains(phase)) return true;
    if (!_controller.isClosed) {
      _controller.add(PeerControlEvent(peerId: peerId, data: reply));
    }
    return true;
  }

  MiniAppInstallService service({
    MiniAppClientVersionReader? clientVersionReader,
    Duration? sharedTimeout,
    Duration? installTimeout,
  }) =>
      MiniAppInstallService(
        send: send,
        peerId: 'host-p12',
        events: events,
        clientVersionReader: clientVersionReader,
        sharedTimeout: sharedTimeout ?? kMiniAppSharedInstallTimeout,
        installTimeout: installTimeout ?? kMiniAppInstallTimeout,
      );

  Map<String, dynamic> lastFrame() => frames.last;

  Map<String, dynamic> frameFor(String op) =>
      frames.lastWhere((frame) => frame['op'] == op);

  void dispose() {
    unawaited(_controller.close());
  }
}

Map<String, Object?> prepareBody({
  String appId = 'com.example.todo',
  String draftId = 'dft_1',
  String version = '0.1.0',
  bool upgrade = false,
}) =>
    <String, Object?>{
      'ok': true,
      'phase': 'prepare',
      'app_id': appId,
      'draft_id': draftId,
      'name': 'AI 待办',
      'version': version,
      'installed_version': upgrade ? '0.0.9' : null,
      'upgrade': upgrade,
      'package_hash': 'hash-$version',
      'root_hash': 'root-$version',
      'source': 'self',
      'trust_tier': 'self',
      'key_id': 'abcdef0123456789',
      'key_kind': 'developer',
      'public_key': 'cHVibGlj',
      'data_version': 1,
      'installed_data_version': 1,
      'approval_token': 'apt_prepare',
      'approval_expires_at': 1795940000000,
      'permissions': <Object?>[
        <String, Object?>{
          'permission': 'storage.read',
          'capability': 'storage.read',
          'scope': '',
          'persistent': false,
          'default': 'allow',
        },
        <String, Object?>{
          'permission': 'storage.write',
          'capability': 'storage.write',
          'scope': '',
          'persistent': false,
          'default': 'allow',
        },
        <String, Object?>{
          'permission': 'agent.chat',
          'capability': 'agent.chat',
          'scope': '',
          'persistent': false,
          'default': 'allow',
        },
        <String, Object?>{
          'permission': 'notification.push',
          'capability': 'notification.push',
          'scope': '',
          'persistent': true,
          'default': 'deny',
        },
      ],
      'declared_permissions': <Object?>['storage.read', 'storage.write', 'agent.chat'],
      'warnings': <Object?>[],
      'shareable': false,
      'channel_submission': false,
    };

Map<String, Object?> commitBody({bool upgraded = false}) => <String, Object?>{
      'ok': true,
      'phase': 'commit',
      'app_id': 'com.example.todo',
      'installed_version': '0.1.0',
      'package_hash': 'hash-0.1.0',
      'source': 'self',
      'trust_tier': 'self',
      'upgraded': upgraded,
      'previous_version': upgraded ? '0.0.9' : null,
      'data_version': 1,
      'grants': <String, Object?>{
        'storage.read': 'allow',
        'storage.write': 'allow',
        'agent.chat': 'allow',
      },
      'install_session_token': 'ist_open',
      'session_id': 'ins_1',
      'device_id': 'dev-p12',
      'expires_at': 1795940000000,
      'shareable': false,
      'channel_submission': false,
    };

Map<String, Object?> listBody() => <String, Object?>{
      'apps': <Object?>[
        <String, Object?>{
          'app_id': 'com.example.todo',
          'name': 'AI 待办',
          'installed_version': '0.1.0',
          'package_hash': 'hash-0.1.0',
          'source': 'self',
          'trust_tier': 'self',
          'status': 'active',
          'data_version': 1,
          'installed_at': 1,
          'updated_at': 2,
          'shareable': false,
        },
      ],
    };

Map<String, Object?> openBody() {
  final apps = listBody()['apps']! as List<Object?>;
  return <String, Object?>{
    ...(apps.first as Map<Object?, Object?>).map(
      (key, value) => MapEntry('$key', value),
    ),
    'grants': <String, Object?>{
      'agent.chat': 'allow',
      'net.request:cdn.example.com': 'allow',
    },
      'audit': <Object?>[],
      'key_id': 'abcdef0123456789',
      'channel_submission': false,
      'manifest': <String, Object?>{
        'entry': 'home',
        'name': 'AI 待办',
      },
      'install_session_token': 'ist_open',
      'session_id': 'ins_1',
      'device_id': 'dev-p12',
      'expires_at': 1795940000000,
      'approval_token': 'apt_open',
      'approval_expires_at': 1795940000000,
      'permissions_view': <Object?>[],
    };
}

Map<String, Object?> renderBody() => <String, Object?>{
      'page': 'home',
      'tree': <String, Object?>{
        'type': 'column',
        'children': <Object?>[
          <String, Object?>{'type': 'text', 'text': '已装应用'},
        ],
      },
      'state': <String, Object?>{} ,
      'bindings': <String, Object?>{},
      'derived': <String, Object?>{},
      'effects': <Object?>[],
      'list': null,
    };

List<Map<String, Object?>> sharedChain() => <Map<String, Object?>>[
      for (final name in sharedChainNames)
        <String, Object?>{
          'name': name,
          'status': 'ok',
          'detail': '主机已通过',
        },
    ];

/// 可达状态：本批拒绝 active 安装覆盖，version_gate 是硬闸门（不返回
/// 「九步全绿 + minClientVersion 不兼容警告」），prepare 的 TOFU 是 pending。
Map<String, Object?> sharedPrepareBody({
  String token = 'apt_shared_1',
  bool firstTrust = false,
  String source = 'group',
  String version = '1.2.0',
  Object? warnings,
}) =>
    <String, Object?>{
      'ok': true,
      'phase': 'prepare',
      'app_id': 'com.example.todo',
      'version': version,
      'installed_version': null,
      'upgrade': false,
      'package_hash': 'a' * 64,
      'root_hash': 'b' * 64,
      'source': source,
      'trust_tier': 'self',
      'name': 'AI 待办',
      'description': '分享版本的介绍文案',
      'icon': 'assets/icon.png',
      'homepage': 'https://example.com/todo',
      'manifest': <String, Object?>{
        'name': 'AI 待办',
        'description': '分享版本的介绍文案',
        'icon': 'assets/icon.png',
        'homepage': 'https://example.com/todo',
      },
      'publisher': <String, Object?>{
        'id': 'local',
        'keyId': '0123456789abcdef',
        'publicKey': 'public-key',
      },
      'publisher_id': 'local',
      'key_id': '0123456789abcdef',
      'public_key': 'public-key',
      'source_policy': <String, Object?>{
        'source': source,
        'audience': source == 'group' ? '仅群内成员可见' : '持链接者可见',
        'public_directory': false,
        'channel_submission': false,
      },
      // 真实主机对象形状，不是 E1-2 的 List<String> 假 host。
      'permission_diff': <String, Object?>{
        'previous_version': '1.1.0',
        'added': <Object?>['camera.capture'],
        'removed': <Object?>['notification.push'],
      },
      'permissions': <Object?>[
        <String, Object?>{
          'permission': 'storage.read',
          'capability': 'storage.read',
          'scope': '',
          'persistent': false,
          'default': 'allow',
          'current': 'allow',
        },
        <String, Object?>{
          'permission': 'agent.chat',
          'capability': 'agent.chat',
          'scope': '',
          'persistent': false,
          'default': 'allow',
          'current': 'allow',
        },
        <String, Object?>{
          'permission': 'camera.capture',
          'capability': 'camera.capture',
          'scope': '',
          'persistent': false,
          'default': 'deny',
          'current': 'deny',
        },
        <String, Object?>{
          'permission': 'notification.push',
          'capability': 'notification.push',
          'scope': '',
          'persistent': true,
          'default': 'deny',
          'current': 'deny',
        },
      ],
      'warnings': warnings ?? <Object?>[],
      'approval_token': token,
      'approval_expires_at': 1795940000000,
      'approval_binding': <String, Object?>{
        'kind': 'install',
        'app_id': 'com.example.todo',
        'version': version,
        'permissions_digest': 'perm-1',
      },
      'approval_binding_digest': 'bind-shared-1',
      'tofu': <String, Object?>{
        'first_trust': firstTrust,
        'status': firstTrust ? 'pending' : 'matched',
        'pin_collection': 'app_share_pins',
        'pin_id': 'com.example.todo__local',
      },
      'chain': sharedChain(),
      'client_version': '1.0.24',
      'shareable': false,
      'channel_submission': false,
    };

Map<String, Object?> sharedCommitBody({String source = 'group'}) =>
    <String, Object?>{
      'ok': true,
      'phase': 'commit',
      'app_id': 'com.example.todo',
      'installed_version': '1.2.0',
      'source': source,
      'trust_tier': 'self',
      'chain': sharedChain(),
      'audit': <Object?>[
        <String, Object?>{
          'action': 'install',
          'source': source,
          'app_id': 'com.example.todo',
          'version': '1.2.0',
        },
      ],
      'grants': <String, Object?>{
        'storage.read': 'allow',
        'agent.chat': 'allow',
        'camera.capture': 'deny',
      },
      'install_session_token': 'ist_shared',
      'approval_binding_digest': 'bind-shared-1',
      'shareable': false,
      'channel_submission': false,
    };

// ---- P2-E1-7 生命周期测试 fixture（追加，不改动上面的 helper） ----

/// `get` 回包：主机在 detail 之外另签一枚一次性 manage token。
/// previous_version / 快照字段是「主机版本可能返回」的可选信息。
Map<String, Object?> detailBody({
  String token = 'apt_get_1',
  String appId = 'com.example.todo',
  String version = '0.1.1',
  String previousVersion = '0.1.0',
  int dataVersion = 2,
  String activeSnapshotId = 'snap_active',
  String previousSnapshotId = 'snap_previous',
}) => <String, Object?>{
  'app_id': appId,
  'name': 'AI 待办',
  'installed_version': version,
  // 主机 get 永远带 draft_id 键；没草稿时是 null（E1-7 复审返修）。
  'draft_id': null,
  'previous_version': previousVersion,
  'package_hash': 'hash-$version',
  'source': 'self',
  'trust_tier': 'self',
  'status': 'active',
  'data_version': dataVersion,
  'installed_at': 1,
  'updated_at': 2,
  'active_snapshot_id': activeSnapshotId,
  'previous_snapshot_id': previousSnapshotId,
  'snapshot_state': 'ready',
  'key_id': 'abcdef0123456789',
  'grants': <String, Object?>{'storage.read': 'allow'},
  'audit': <Object?>[],
  'approval_token': token,
  'approval_expires_at': 1795940000000,
  'approval_binding_digest': 'bind-manage-1',
  'shareable': false,
  'channel_submission': false,
};

Map<String, Object?> rollbackPrepareBody({
  String token = 'apt_rollback_1',
  String appId = 'com.example.todo',
  String targetVersion = '0.1.0',
}) => <String, Object?>{
  'ok': true,
  'phase': 'prepare',
  'app_id': appId,
  'target_version': targetVersion,
  'target_package_hash': 'hash-$targetVersion',
  'approval_binding_digest': 'bind-rollback-1',
  'approval_token': token,
  'approval_expires_at': 1795940000000,
};

Map<String, Object?> rollbackBody({
  String appId = 'com.example.todo',
  String installedVersion = '0.1.0',
}) => <String, Object?>{
  'ok': true,
  'app_id': appId,
  'installed_version': installedVersion,
  'package_hash': 'hash-$installedVersion',
  'rolled_back_from': '0.1.1',
  'data_version': 1,
  'install_session_token': 'ist_rollback',
  'session_id': 'ins_rollback',
  'device_id': 'dev-p12',
  'expires_at': 1795940000000,
};

/// 升级 prepare：dataVersion 从 1 升到 2，主机回 warnings 与已装版本。
Map<String, Object?> upgradePrepareBody({
  String token = 'apt_upgrade_1',
  String draftId = 'dft_1',
  String version = '0.1.2',
}) => <String, Object?>{
  ...prepareBody(
    appId: 'com.example.todo',
    draftId: draftId,
    version: version,
    upgrade: true,
  ),
  'previous_version': '0.1.1',
  'data_version': 2,
  'installed_data_version': 1,
  'approval_token': token,
  'warnings': <Object?>[
    <String, Object?>{
      'code': 'E_DATA_MIGRATION_MISSING',
      'message': 'dataVersion 增大需要 actions.migrate 与数据快照',
    },
  ],
};
