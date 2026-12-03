import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/services/miniapp/miniapp_install_models.dart';
import 'package:shepaw/services/miniapp/miniapp_install_service.dart';

import 'miniapp_install_fake_host.dart';

String _linkWithPackageFiles(String source, List<List<String>> files) =>
    'shepaw://app/com.example.todo/share?source=$source&p=abc-_1234'
    '&pkg=${base64Url.encode(utf8.encode(jsonEncode(files)))}';

List<List<String>> _packageFilesWithRawBytes(int rawBytes) {
  final raw = String.fromCharCodes(List<int>.filled(rawBytes, 97));
  final encoded = base64Url.encode(utf8.encode(raw));
  return <List<String>>[
    <String>['app.json', 'YQ'],
    <String>['signature.json', 'YQ'],
    <String>['pages/home.json', encoded],
  ];
}

void main() {
  _streamFailureTests();
  _e17LifecycleTests();
  late FakeInstallHost host;
  late MiniAppInstallService service;

  setUp(() {
    host = FakeInstallHost();
    service = host.service();
  });
  tearDown(() => host.dispose());

  test('prepare 发 install 管理帧，解析出权限默认决策与确认令牌', () async {
    host.onRequest = (op, frame) => host.result(frame, prepareBody());
    final prepared = await service.prepare(
      appId: 'com.example.todo',
      draftId: 'dft_1',
    );
    final frame = host.lastFrame();
    expect(frame['op'], 'install');
    expect(frame['phase'], 'prepare');
    expect(frame['app_id'], 'com.example.todo');
    expect(frame['draft_id'], 'dft_1');
    expect(frame['source'], 'self');
    expect(frame.containsKey('preview_session_token'), isFalse);
    expect(frame.containsKey('install_session_token'), isFalse);
    expect(prepared.source, 'self');
    expect(prepared.trustTier, 'self');
    expect(prepared.shareable, isFalse);
    expect(prepared.channelSubmission, isFalse);
    expect(prepared.approvalToken, 'apt_prepare');
    expect(prepared.permissions.length, 4);
    final push = prepared.permissions
        .firstWhere((item) => item.capability == 'notification.push');
    expect(push.persistent, isTrue);
    expect(push.initiallyAllowed, isFalse);
    expect(prepared.defaultGrants()['agent.chat'], isTrue);
    expect(prepared.defaultGrants()['notification.push'], isFalse);
  });

  test('commit 带 approval_token 与逐项授权，不带会话令牌', () async {
    host.onRequest = (op, frame) => host.result(frame, commitBody());
    final result = await service.commit(
      approvalToken: 'apt_prepare',
      grants: const <String, bool>{'agent.chat': false},
    );
    final frame = host.lastFrame();
    expect(frame['approval_token'], 'apt_prepare');
    expect(frame['phase'], 'commit');
    expect(frame['grants'], <String, bool>{'agent.chat': false});
    expect(frame.containsKey('install_session_token'), isFalse);
    expect(result.installSessionToken, 'ist_open');
    expect(result.source, 'self');
    expect(result.channelSubmission, isFalse);
  });

  test('主机的 E_APPROVAL_REQUIRED 原样抛给调用方', () async {
    host.onRequest = (op, frame) =>
        host.error(frame, kAppErrorApprovalRequired, '确认令牌已过期');
    await expectLater(
      service.commit(approvalToken: 'stale', grants: const <String, bool>{}),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.code, 'code', kAppErrorApprovalRequired),
      ),
    );
  });

  test('prepareShared 的帧形状、主机链和对象形权限差异', () async {
    final sharedService = host.service(
      clientVersionReader: () async => '1.0.24',
    );
    host.onRequest = (op, frame) => host.result(frame, sharedPrepareBody());
    final prepared = await sharedService.prepareShared(
      link: sharedShareLink,
      source: 'group',
      packageFiles: sharedPackageFiles,
      appId: 'com.example.todo',
    );
    final frame = host.lastFrame();
    expect(frame['op'], 'install');
    expect(frame['phase'], 'prepare');
    expect(frame['source'], 'group');
    expect(frame['link'], sharedShareLinkWithoutPackage);
    expect(frame['link'], isNot(contains('&pkg=')));
    expect(frame['app_id'], 'com.example.todo');
    expect(frame['package_files'], sharedPackageFiles);
    expect(frame['client_version'], '1.0.24');
    expect(frame.containsKey('approval_token'), isFalse);
    expect(frame.containsKey('preview_session_token'), isFalse);
    expect(frame.containsKey('install_session_token'), isFalse);
    expect(validateAppRequest(frame), isNull);
    expect(prepared.appId, 'com.example.todo');
    expect(prepared.version, '1.2.0');
    expect(prepared.description, '分享版本的介绍文案');
    expect(prepared.publisherId, 'local');
    expect(prepared.keyId, '0123456789abcdef');
    expect(prepared.approvalToken, 'apt_shared_1');
    expect(prepared.approvalBindingDigest, 'bind-shared-1');
    expect(prepared.firstTrust, isFalse);
    expect(prepared.requestId, frame['request_id']);
    expect(prepared.permissionDiff.previousVersion, '1.1.0');
    expect(prepared.permissionDiff.added, <String>['camera.capture']);
    expect(prepared.permissionDiff.removed, <String>['notification.push']);
    expect(prepared.chain.map((step) => step.name), sharedChainNames);
    expect(prepared.shareable, isFalse);
    expect(prepared.channelSubmission, isFalse);
    expect(prepared.defaultGrants()['agent.chat'], isTrue);
    expect(prepared.defaultGrants()['notification.push'], isFalse);
  });

  test('commitShared 把 approval_token 放在确认门字段，包字节原样往返', () async {
    final sharedService = host.service(
      clientVersionReader: () async => '1.0.24',
    );
    host.onRequest = (op, frame) => host.result(frame, sharedCommitBody());
    final result = await sharedService.commitShared(
      approvalToken: 'apt_shared_1',
      grants: const <String, bool>{
        'storage.read': true,
        'agent.chat': false,
      },
      link: sharedShareLink,
      source: 'group',
      packageFiles: sharedPackageFiles,
      requestId: 'req-shared-fixed',
    );
    final frame = host.lastFrame();
    expect(frame['op'], 'install');
    expect(frame['phase'], 'commit');
    expect(frame['source'], 'group');
    expect(frame['link'], sharedShareLinkWithoutPackage);
    expect(frame['link'], isNot(contains('&pkg=')));
    expect(frame['request_id'], 'req-shared-fixed');
    expect(frame['package_files'], sharedPackageFiles);
    expect(frame['client_version'], '1.0.24');
    expect(frame['approval_token'], 'apt_shared_1');
    expect(frame['grants'], <String, bool>{
      'storage.read': true,
      'agent.chat': false,
    });
    expect(frame.containsKey('preview_session_token'), isFalse);
    expect(frame.containsKey('install_session_token'), isFalse);
    expect(appSessionTokenKind(frame), isNull);
    expect(validateAppRequest(frame), isNull);
    expect(result.installedVersion, '1.2.0');
    expect(result.source, 'group');
    expect(result.requestId, 'req-shared-fixed');
    expect(result.chain.map((step) => step.name), sharedChainNames);
    expect(result.audit, hasLength(1));
  });

  test('app_id 以链接为准，忽略不同的调用方覆盖值', () async {
    final sharedService = host.service(
      clientVersionReader: () async => '1.0.24',
    );
    host.onRequest = (op, frame) => host.result(frame, sharedPrepareBody());
    await sharedService.prepareShared(
      link: sharedShareLink,
      source: 'group',
      packageFiles: sharedPackageFiles,
      appId: 'com.attacker.override',
    );
    expect(host.lastFrame()['app_id'], 'com.example.todo');
  });

  test('中等包只发一次字节：剥离链接 pkg 后帧低于 192 KiB 上限', () async {
    final sharedService = host.service(
      clientVersionReader: () async => '1.0.24',
    );
    final files = _packageFilesWithRawBytes(83 * 1024);
    final linkWithPkg = _linkWithPackageFiles('group', files);
    host.onRequest = (op, frame) => host.result(frame, sharedPrepareBody());
    await sharedService.prepareShared(
      link: linkWithPkg,
      source: 'group',
      packageFiles: files,
    );
    final frame = host.lastFrame();
    expect(frame['link'], sharedShareLinkWithoutPackage);
    expect(frame['link'], isNot(contains('&pkg=')));
    expect(frame['link'], contains('source=group&p=abc-_1234'));
    expect(frame['package_files'], files);
    expect(appFrameBytes(frame), lessThan(kAppFrameMaxBytes));
    final fullLinkFrame = Map<String, dynamic>.from(frame)
      ..['link'] = linkWithPkg;
    expect(appFrameBytes(fullLinkFrame), greaterThan(kAppFrameMaxBytes));
    expect(validateAppRequest(frame), isNull);
  });

  test('超大内联包在发帧前给带外传递提示，不发帧', () async {
    final sharedService = host.service(
      clientVersionReader: () async => '1.0.24',
    );
    final files = _packageFilesWithRawBytes(200 * 1024);
    await expectLater(
      sharedService.prepareShared(
        link: sharedShareLink,
        source: 'group',
        packageFiles: files,
      ),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.code, 'code', kAppErrorPayloadTooLarge)
            .having((e) => e.message, 'message',
                contains('包过大，需带外传递 / 本批不支持'))
            .having((e) => e.requestId, 'requestId', isNotNull),
      ),
    );
    expect(host.frames, isEmpty);
  });

  test('主机 app_error 的 details.chain / 展开 chain 都保留失败步骤', () async {
    final sharedService = host.service(
      clientVersionReader: () async => '1.0.24',
    );
    final chain = <Object?>[
      <String, Object?>{'name': 'package_hash', 'status': 'ok', 'detail': ''},
      <String, Object?>{
        'name': 'per_file_hash',
        'status': 'failed',
        'detail': 'hash mismatch',
      },
    ];
    for (final errorFields in <Map<String, Object?>>[
      <String, Object?>{'details': <String, Object?>{'chain': chain}},
      <String, Object?>{'chain': chain},
    ]) {
      host.onRequest = (op, frame) => host.error(
            frame,
            kAppErrorCacheTampered,
            '链失败',
            errorFields: errorFields,
          );
      await expectLater(
        sharedService.prepareShared(
          link: sharedShareLink,
          source: 'group',
          packageFiles: sharedPackageFiles,
        ),
        throwsA(
          isA<MiniAppInstallException>()
              .having((e) => e.code, 'code', kAppErrorCacheTampered)
              .having((e) => e.requestId, 'requestId', isNotNull)
              .having((e) => e.details?['chain'], 'details.chain', isA<List>())
              .having((e) => e.failingStep, 'failingStep', 'per_file_hash'),
        ),
      );
    }
  });

  test('commit 超时异常带 requestId 与未知结果标记', () async {
    final timed = MiniAppInstallService(
      send: (_, frame) async {
        host.frames.add(frame);
        // 故意不回包：短 sharedTimeout 触发 D15「结果未知」。
        return true;
      },
      peerId: 'host-p12',
      events: host.events,
      clientVersionReader: () async => '1.0.24',
      sharedTimeout: const Duration(milliseconds: 5),
    );
    await expectLater(
      timed.commitShared(
        approvalToken: 'apt_shared_1',
        grants: const <String, bool>{'storage.read': true},
        link: sharedShareLink,
        source: 'group',
        packageFiles: sharedPackageFiles,
      ),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.code, 'code', 'E_OFFLINE')
            .having((e) => e.unknownOutcome, 'unknownOutcome', isTrue)
            .having((e) => e.requestId, 'requestId', isNotNull),
      ),
    );
    expect(host.frames.where((f) => f['phase'] == 'commit'), hasLength(1));
  });

  test('分享安装的主机闸门错误码原样透传', () async {
    final sharedService = host.service(
      clientVersionReader: () async => '1.0.24',
    );
    for (final code in <String>[
      kAppErrorApprovalRequired,
      kAppErrorClientUnsupported,
      'E_APP_BLOCKED',
      'E_PUBLISHER_PIN_MISMATCH',
      kAppErrorPayloadTooLarge,
      kAppErrorCacheTampered,
    ]) {
      host.onRequest = (op, frame) =>
          host.error(frame, code, '主机拒绝了分享安装');
      await expectLater(
        sharedService.prepareShared(
          link: sharedShareLink,
          source: 'group',
          packageFiles: sharedPackageFiles,
        ),
        throwsA(
          isA<MiniAppInstallException>().having((e) => e.code, 'code', code),
        ),
        reason: 'code=$code',
      );
    }
    host.onRequest = (op, frame) =>
        host.error(frame, kAppErrorApprovalRequired, '令牌已消费');
    await expectLater(
      sharedService.commitShared(
        approvalToken: 'apt_shared_1',
        grants: const <String, bool>{'storage.read': true},
        link: sharedShareLink,
        source: 'group',
        packageFiles: sharedPackageFiles,
      ),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.code, 'code', kAppErrorApprovalRequired),
      ),
    );
  });

  test('client_version 非法或 package_files 畸形时不发帧', () async {
    final badVersion = host.service(clientVersionReader: () async => '');
    await expectLater(
      badVersion.prepareShared(
        link: sharedShareLink,
        source: 'group',
        packageFiles: sharedPackageFiles,
      ),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.code, 'code', kAppErrorInputInvalid),
      ),
    );
    final badFiles = host.service(clientVersionReader: () async => '1.0.24');
    await expectLater(
      badFiles.prepareShared(
        link: sharedShareLink,
        source: 'group',
        packageFiles: <List<String>>[
          <String>['app.json', 'YQ'],
          <String>['app.json', 'YQ'],
          <String>['signature.json', 'YQ'],
        ],
      ),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.code, 'code', kAppErrorInputInvalid)
            .having((e) => e.message, 'message', contains('重复路径')),
      ),
    );
    expect(host.frames, isEmpty);
  });

  test('拒绝权限后 invoke 返回 E_PERMISSION_DENIED', () async {
    host.onRequest = (op, frame) {
      if (op == 'invoke') {
        return host.error(frame, kAppErrorPermissionDenied, '用户未授予 agent.chat');
      }
      return host.result(frame, renderBody());
    };
    await expectLater(
      service.runtime(
        op: 'invoke',
        appId: 'com.example.todo',
        installSessionToken: 'ist_open',
        fields: const <String, Object?>{'action': 'askAi'},
      ),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.code, 'code', kAppErrorPermissionDenied),
      ),
    );
    final frame = host.lastFrame();
    expect(frame['install_session_token'], 'ist_open');
  });

  test('list / get / open 的解析与 no-share 标记', () async {
    host.onRequest = (op, frame) => switch (op) {
          'list' => host.result(frame, listBody()),
          'get' => host.result(
            frame,
            <String, Object?>{
              ...((listBody()['apps']! as List<Object?>).first as Map)
                  .map((key, value) => MapEntry('$key', value)),
              'grants': <String, Object?>{'agent.chat': 'deny'},
              'audit': <Object?>[],
              'approval_token': 'apt_get',
            },
          ),
          'open' => host.result(frame, openBody()),
          _ => host.result(frame, const <String, Object?>{'ok': true}),
        };
    final apps = await service.list();
    expect(apps.length, 1);
    expect(apps.first.shareable, isFalse);
    final detail = await service.detail('com.example.todo');
    expect(detail.grants['agent.chat'], 'deny');
    final opened = await service.open('com.example.todo');
    expect(opened.installSessionToken, 'ist_open');
    expect(opened.manifest['entry'], 'home');
    expect(opened.detail.trustTier, 'self');
  });

  test('permission op 使用主机确认门 token', () async {
    host.onRequest = (op, frame) => host.result(
      frame,
      const <String, Object?>{
        'ok': true,
        'grants': <String, Object?>{'agent.chat': 'deny'},
      },
    );
    final grants = await service.setPermissions(
      appId: 'com.example.todo',
      approvalToken: 'apt_open',
      grants: const <String, bool>{'agent.chat': false},
    );
    expect(grants['agent.chat'], 'deny');
    expect(host.lastFrame()['approval_token'], 'apt_open');
    expect(host.lastFrame()['op'], 'permission');
  });

  test('没有连接主机时直接回 E_OFFLINE，不发帧', () async {
    final offline = MiniAppInstallService(
      send: host.send,
      readActive: () async => null,
      events: host.events,
    );
    await expectLater(
      offline.list(),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.code, 'code', 'E_OFFLINE'),
      ),
    );
    expect(host.frames, isEmpty);
  });
}

void _streamFailureTests() {
  test('控制流报错 / 关闭时立刻回 E_OFFLINE，不等 15 秒', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    addTearDown(controller.close);
    final service = MiniAppInstallService(
      send: (_, __) async {
        // 帧发出后立刻让流报错，模拟主机连接断开。
        scheduleMicrotask(() => controller.addError('disconnected'));
        return true;
      },
      peerId: 'host-p12',
      events: controller.stream,
      timeout: const Duration(seconds: 10),
    );
    await expectLater(
      service.list(),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.code, 'code', 'E_OFFLINE'),
      ),
    );
  });

  test('响应 op 不一致时不会被当成当前请求的结果', () async {
    final controller = StreamController<PeerControlEvent>.broadcast();
    addTearDown(controller.close);
    final service = MiniAppInstallService(
      send: (_, frame) async {
        scheduleMicrotask(() {
          controller.add(PeerControlEvent(
            peerId: 'host-p12',
            data: <String, dynamic>{
              'type': 'app_result',
              'request_id': frame['request_id'],
              'op': 'invoke',
              'result': <String, Object?>{'apps': <Object?>[]},
            },
          ));
          controller.add(PeerControlEvent(
            peerId: 'host-p12',
            data: <String, dynamic>{
              'type': 'app_result',
              'request_id': frame['request_id'],
              'op': 'list',
              'result': <String, Object?>{'apps': <Object?>[]},
            },
          ));
        });
        return true;
      },
      peerId: 'host-p12',
      events: controller.stream,
    );
    // 第一条 op=invoke 的串帧被忽略，第二条 op=list 才是正确匹配。
    final apps = await service.list();
    expect(apps, isEmpty);
  });
}

// ---- P2-E1-7：回滚 / 升级 / 一次性令牌的帧级用例（追加） ----
void _e17LifecycleTests() {
  late FakeInstallHost host;
  late MiniAppInstallService service;

  setUp(() {
    host = FakeInstallHost();
    service = host.service();
  });
  tearDown(() => host.dispose());

  test('rollbackPrepare 发 install 的 rollback.prepare phase，解析主机绑定摘要', () async {
    host.onRequest = (op, frame) => host.result(frame, rollbackPrepareBody());
    final prepared = await service.rollbackPrepare(appId: 'com.example.todo');
    final frame = host.lastFrame();
    expect(frame['op'], 'install');
    expect(frame['phase'], 'rollback.prepare');
    expect(frame['app_id'], 'com.example.todo');
    expect(frame.containsKey('approval_token'), isFalse);
    expect(frame.containsKey('install_session_token'), isFalse);
    expect(frame.containsKey('preview_session_token'), isFalse);
    expect(appSessionTokenKind(frame), isNull);
    expect(validateAppRequest(frame), isNull);
    expect(prepared.appId, 'com.example.todo');
    expect(prepared.targetVersion, '0.1.0');
    expect(prepared.targetPackageHash, 'hash-0.1.0');
    expect(prepared.approvalToken, 'apt_rollback_1');
    expect(prepared.approvalExpiresAt, 1795940000000);
    expect(prepared.approvalBindingDigest, 'bind-rollback-1');
    expect(prepared.hasApprovalToken, isTrue);
  });

  test('rollback 把主机令牌放在确认门字段，不进会话令牌矩阵', () async {
    host.onRequest = (op, frame) => host.result(frame, rollbackBody());
    final result = await service.rollback(
      appId: 'com.example.todo',
      approvalToken: 'apt_rollback_1',
    );
    final frame = host.lastFrame();
    expect(frame['op'], 'install');
    expect(frame['phase'], 'rollback');
    expect(frame['app_id'], 'com.example.todo');
    expect(frame['approval_token'], 'apt_rollback_1');
    expect(frame.containsKey('install_session_token'), isFalse);
    expect(frame.containsKey('preview_session_token'), isFalse);
    expect(appSessionTokenKind(frame), isNull);
    expect(validateAppRequest(frame), isNull);
    expect(result.installedVersion, '0.1.0');
    expect(result.previousVersion, '0.1.1');
    expect(result.installSessionToken, 'ist_rollback');
  });

  test('rollback 缺主机令牌时本地拒绝，不发帧', () async {
    await expectLater(
      service.rollback(appId: 'com.example.todo', approvalToken: '  '),
      throwsA(
        isA<MiniAppInstallException>().having(
          (e) => e.code,
          'code',
          kAppErrorApprovalRequired,
        ),
      ),
    );
    expect(host.frames, isEmpty);
  });

  test(
    'prepareUpgrade 复用 self install.prepare，露出 previous_version 与迁移增量',
    () async {
      host.onRequest = (op, frame) => host.result(frame, upgradePrepareBody());
      final prepared = await service.prepareUpgrade(
        appId: 'com.example.todo',
        draftId: 'dft_1',
      );
      final frame = host.lastFrame();
      expect(frame['op'], 'install');
      expect(frame['phase'], 'prepare');
      expect(frame['source'], 'self');
      expect(frame['app_id'], 'com.example.todo');
      expect(frame['draft_id'], 'dft_1');
      expect(frame.containsKey('approval_token'), isFalse);
      expect(frame.containsKey('install_session_token'), isFalse);
      expect(validateAppRequest(frame), isNull);
      expect(prepared.isUpgrade, isTrue);
      expect(prepared.previousVersion, '0.1.1');
      expect(prepared.dataVersionDelta, 1);
      expect(prepared.migrationWarnings, hasLength(1));
      expect(prepared.approvalToken, 'apt_upgrade_1');
      final info = MiniAppLifecycleInfo.fromPrepare(prepared);
      expect(info.hasPreviousVersion, isTrue);
      expect(info.dataVersionDelta, 1);
    },
  );

  test('lifecycleInfo 防御式解析 previous_version / dataVersion / 快照状态', () async {
    host.onRequest = (op, frame) => host.result(frame, detailBody());
    final info = await service.lifecycleInfo('com.example.todo');
    expect(host.lastFrame()['op'], 'get');
    expect(host.lastFrame()['app_id'], 'com.example.todo');
    expect(info.installedVersion, '0.1.1');
    expect(info.previousVersion, '0.1.0');
    expect(info.dataVersion, 2);
    expect(info.activeSnapshotId, 'snap_active');
    expect(info.previousSnapshotId, 'snap_previous');
    expect(info.snapshotState, 'ready');
    expect(info.snapshotLabel, contains('snap_active'));

    // 老主机不回这些字段时不能要求、不能推断。
    host.onRequest = (op, frame) => host.result(frame, const <String, Object?>{
      'app_id': 'com.example.todo',
      'installed_version': '0.1.1',
    });
    final sparse = await service.lifecycleInfo('com.example.todo');
    expect(sparse.hasPreviousVersion, isFalse);
    expect(sparse.hasSnapshotInfo, isFalse);
    expect(sparse.dataVersion, 1);
    expect(sparse.snapshotLabel, contains('主机未返回'));
  });

  test('生命周期错误码原样透传', () async {
    for (final code in <String>[
      kAppErrorApprovalRequired,
      kAppErrorAppNotInstalled,
      kAppErrorDataMigrationMissing,
      'E_DATA_SNAPSHOT_MISSING',
    ]) {
      host.onRequest = (op, frame) => host.error(frame, code, '主机拒绝');
      await expectLater(
        service.rollbackPrepare(appId: 'com.example.todo'),
        throwsA(
          isA<MiniAppInstallException>().having((e) => e.code, 'code', code),
        ),
        reason: 'rollbackPrepare code=$code',
      );
      await expectLater(
        service.rollback(appId: 'com.example.todo', approvalToken: 'apt_x'),
        throwsA(
          isA<MiniAppInstallException>().having((e) => e.code, 'code', code),
        ),
        reason: 'rollback code=$code',
      );
      await expectLater(
        service.prepareUpgrade(appId: 'com.example.todo', draftId: 'dft_1'),
        throwsA(
          isA<MiniAppInstallException>().having((e) => e.code, 'code', code),
        ),
        reason: 'prepareUpgrade code=$code',
      );
    }
  });

  test('rollback 令牌一次即焚：重放被拒，重新 rollback.prepare 才能再提交', () async {
    var minted = 0;
    final consumed = <String>{};
    host.onRequest = (op, frame) {
      final phase = frame['phase'];
      if (op == 'install' && phase == 'rollback.prepare') {
        minted += 1;
        return host.result(frame, rollbackPrepareBody(token: 'apt_rb_$minted'));
      }
      if (op == 'install' && phase == 'rollback') {
        final token = frame['approval_token'];
        if (token is! String || consumed.contains(token)) {
          return host.error(frame, kAppErrorApprovalRequired, '确认令牌已消费或过期');
        }
        consumed.add(token);
        return host.result(frame, rollbackBody());
      }
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    final first = await service.rollbackPrepare(appId: 'com.example.todo');
    await service.rollback(
      appId: 'com.example.todo',
      approvalToken: first.approvalToken,
    );
    await expectLater(
      service.rollback(
        appId: 'com.example.todo',
        approvalToken: first.approvalToken,
      ),
      throwsA(
        isA<MiniAppInstallException>().having(
          (e) => e.code,
          'code',
          kAppErrorApprovalRequired,
        ),
      ),
    );
    final second = await service.rollbackPrepare(appId: 'com.example.todo');
    expect(second.approvalToken, isNot(first.approvalToken));
    await service.rollback(
      appId: 'com.example.todo',
      approvalToken: second.approvalToken,
    );
    expect(consumed, <String>{first.approvalToken, second.approvalToken});
  });

  test('uninstall 用 detail 签发的 manage 令牌，重放被拒需重新 detail', () async {
    var minted = 0;
    final consumed = <String>{};
    host.onRequest = (op, frame) {
      if (op == 'get') {
        minted += 1;
        return host.result(frame, detailBody(token: 'apt_get_$minted'));
      }
      if (op == 'uninstall') {
        final token = frame['approval_token'];
        if (token is! String || consumed.contains(token)) {
          return host.error(frame, kAppErrorApprovalRequired, '确认令牌已消费或过期');
        }
        consumed.add(token);
        return host.result(frame, const <String, Object?>{
          'ok': true,
          'app_id': 'com.example.todo',
          'status': 'uninstalled',
        });
      }
      return host.result(frame, const <String, Object?>{'ok': true});
    };
    final first = await service.detail('com.example.todo');
    await service.uninstall(
      appId: 'com.example.todo',
      approvalToken: first.approvalToken,
    );
    expect(host.lastFrame()['op'], 'uninstall');
    expect(host.lastFrame()['approval_token'], 'apt_get_1');
    await expectLater(
      service.uninstall(
        appId: 'com.example.todo',
        approvalToken: first.approvalToken,
      ),
      throwsA(
        isA<MiniAppInstallException>().having(
          (e) => e.code,
          'code',
          kAppErrorApprovalRequired,
        ),
      ),
    );
    final second = await service.detail('com.example.todo');
    expect(second.approvalToken, isNot(first.approvalToken));
    await service.uninstall(
      appId: 'com.example.todo',
      approvalToken: second.approvalToken,
    );
    expect(consumed, <String>{first.approvalToken, second.approvalToken});
  });

  test('get 回包里的 draft_id:null 不会被当成升级 prepare 回包', () async {
    // 主机 get 永远带 draft_id 键，首次安装时它是 null；previous_version
    // 也是 null。旧实现会因 containsKey('draft_id') 把当前版本伪造成
    // previous_version，面板据此启用根本不可用的回滚按钮。
    host.onRequest = (op, frame) => host.result(
          frame,
          detailBody(previousVersion: '', dataVersion: 1),
        );
    final info = await service.lifecycleInfo('com.example.todo');
    expect(info.installedVersion, '0.1.1');
    expect(info.hasPreviousVersion, isFalse);
    expect(info.draftId, isEmpty);
  });

  test('self 生命周期 commit 回包丢失标记结果未知且带 requestId', () async {
    host.dropReplyForPhases.add('commit');
    final timed = MiniAppInstallService(
      send: host.send,
      peerId: 'host-p12',
      events: host.events,
      installTimeout: const Duration(milliseconds: 5),
    );
    await expectLater(
      timed.commit(
        approvalToken: 'apt_upgrade_1',
        grants: const <String, bool>{'storage.read': true},
      ),
      throwsA(
        isA<MiniAppInstallException>()
            .having((e) => e.unknownOutcome, 'unknownOutcome', isTrue)
            .having((e) => e.isUnknownOutcome, 'isUnknownOutcome', isTrue)
            .having((e) => e.requestId, 'requestId', isNotNull),
      ),
    );
    expect(host.frames.where((f) => f['phase'] == 'commit'), hasLength(1));
  });
}
