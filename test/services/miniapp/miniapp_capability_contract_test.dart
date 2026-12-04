/// P2-E1-8 双端共用契约语料（87 例）+ 排除项护栏。
/// fixture 由主会话提供，逐字拷贝，不得改写。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_capability_contract.dart';

void main() {
  test('双端共用 capability-cases 87 例逐条通过', () async {
    final file =
        File('test/services/miniapp/fixtures/p2_e1_8_capability_cases.json');
    expect(file.existsSync(), isTrue, reason: '找不到 ${file.path}');
    final document =
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    expect(document['version'], 1);
    final cases = document['cases'] as List<dynamic>;
    expect(cases.length, 87, reason: '语料必须与主会话提供的 87 例一致');

    final failures = <String>[];
    for (final raw in cases) {
      final testCase = (raw as Map).cast<String, Object?>();
      final id = testCase['id'] as String? ?? '<unnamed>';
      final expected = testCase['expect'] as String? ?? '';
      final kind = testCase['kind'] as String? ?? '';
      late final String actual;
      try {
        switch (kind) {
          case 'args':
            actual = validateArgs(
                  testCase['call'] as String,
                  testCase['args'],
                ) ??
                'ok';
            break;
          case 'result':
            actual = validateResult(
                  testCase['call'] as String,
                  testCase['value'],
                ) ??
                'ok';
            break;
          case 'call':
            final call = testCase['call'] as String;
            actual = knownCall(call) ? 'ok' : 'E_CAPABILITY_UNSUPPORTED';
            break;
          case 'event':
            actual = validateEvent(
                  testCase['event'] as String,
                  testCase['payload'],
                ) ??
                'ok';
            break;
          default:
            actual = 'unknown kind $kind';
        }
      } on Object catch (error) {
        actual = 'runner error: $error';
      }
      if (actual != expected) failures.add('$id: expected $expected, got $actual');
    }
    expect(
      failures,
      isEmpty,
      reason: '${failures.length} / ${cases.length} 例失败：\n${failures.join('\n')}',
    );
  });

  group('§6.5 契约表语义', () {
    test('capability / 事件绑定 / 需回值 effect', () {
      expect(requiredCapability('media.play'), 'media.play');
      expect(requiredCapability('media.control'), 'media.play');
      expect(requiredCapability('media.record'), 'device.microphone');
      expect(requiredCapability('storage.set'), 'storage.write');
      expect(requiredCapability('ui.share'), 'ui.share');
      expect(requiredCapability('clipboard.read'), 'clipboard.read');
      expect(requiredCapability('events.emit'), 'events.emit');
      expect(requiredCapability('ui.modal'), isNull);
      // D24 第 16 条：映射存在但不要求写进 permissions。
      expect(requiresCapabilityDeclaration('storage.set'), isTrue);
      expect(requiresCapabilityDeclaration('ui.share'), isFalse);
      expect(requiresCapabilityDeclaration('events.emit'), isFalse);
      expect(requiresCapabilityDeclaration('ui.modal'), isFalse);
      expect(emittedEvents('media.play'), <String>['media.state']);
      expect(emittedEvents('notification.schedule'),
          <String>['schedule.fired', 'notification.clicked']);
      expect(emittedEvents('background.sync.register'),
          <String>['background.sync']);
      expect(emittedEvents('ui.toast'), isEmpty);
      expect(isValueEffect('ui.modal'), isTrue);
      expect(isValueEffect('clipboard.read'), isTrue);
      expect(isValueEffect('device.gallery.pick'), isTrue);
      expect(isValueEffect('ui.toast'), isFalse);
      expect(isValueEffect('storage.get'), isFalse);
    });

    test('免声明与 capability 映射是两个独立函数（主机同源）', () {
      // 现役扩展：映射存在且必须声明。
      expect(requiredCapability('slips.create'), 'slips.write');
      expect(requiredCapability('slips.list'), 'slips.read');
      expect(requiresCapabilityDeclaration('slips.create'), isTrue);
      expect(requiresCapabilityDeclaration('slips.list'), isTrue);
      // 映射为空但仍须声明（由运行期闸门按 capability 复算），不能因
      // requiredCapability 返回 null 就被当成免声明。
      expect(requiredCapability('storage.unknown'), isNull);
      expect(requiresCapabilityDeclaration('storage.unknown'), isTrue);
      expect(requiredCapability('ui.openSlip'), isNull);
      expect(requiresCapabilityDeclaration('ui.openSlip'), isFalse);
      expect(requiresCapabilityDeclaration('state.set'), isFalse);
      // 表内 ui.* 即使有映射也免声明。
      expect(requiredCapability('ui.share'), 'ui.share');
      expect(requiresCapabilityDeclaration('ui.share'), isFalse);
    });

    test('systemEvents 与 protocol.md §3 / constraints 修订版一致', () {
      expect(systemEvents.length, 19);
      for (final name in const <String>[
        'notification.clicked',
        'media.state',
        'media.remoteCommand',
        'schedule.fired',
        'background.sync',
        'app.resume',
        'app.pause',
        'draft_changed',
        'diagnostics',
        'published',
        'submitted',
        'review_status',
        'update_available',
        'installed',
        'uninstalled',
        'telemetry',
        'operator_mirror',
        'operator_takeover',
        'slip.changed',
      ]) {
        expect(systemEvents.contains(name), isTrue, reason: name);
      }
    });

    test('events.emit 纯函数只认白名单；自定义名字交给上下文校验器', () {
      expect(
        validateArgs('events.emit', <String, Object?>{'name': 'app.resume'}),
        isNull,
      );
      expect(
        validateArgs('events.emit',
            <String, Object?>{'name': 'totally.unknown.event'}),
        'E_INPUT_INVALID',
      );
      expect(
        validateArgs('events.emit', <String, Object?>{'name': 'todo.updated'}),
        'E_INPUT_INVALID',
        reason: 'pinned addendum §F：纯函数不放行自定义名',
      );
      expect(
        validateEmitArgs(
          <String, Object?>{'name': 'todo.updated'},
          declaredEvents: <String>{'todo.updated'},
        ),
        isNull,
      );
      expect(
        validateStepCall(
          'events.emit',
          <String, Object?>{'name': 'todo.updated'},
          declaredEvents: <String>{'todo.updated'},
        ),
        isNull,
      );
      expect(
        validateArgs(
          'events.emit',
          <String, Object?>{
            'name': 'app.resume',
            'payload': <String, Object?>{'preview_session_token': 'leak'},
          },
        ),
        'E_INPUT_INVALID',
      );
    });

    test('onEvent 键：白名单 + 自定义事件，冒用系统命名空间被拒', () {
      expect(validateOnEventKey('slip.changed'), isNull);
      expect(validateOnEventKey('notification.clicked'), isNull);
      expect(validateOnEventKey('todo.updated'), isNull);
      expect(validateOnEventKey('media.unknown'), 'E_INPUT_INVALID');
      expect(validateOnEventKey(''), 'E_INPUT_INVALID');
      expect(validateOnEventKey('install_session_token'), 'E_INPUT_INVALID');
      expect(
        validateOnEventKeys(<String>['app.resume', 'todo.updated', 'media.fake']),
        <String>['media.fake'],
      );
    });

    test('payload：7 个新事件有 16 KiB 上限，现役事件没有；凭据键只查顶层',
        () {
      final oversized = <String, Object?>{'reason': 'x' * (16 * 1024)};
      expect(validateEvent('app.resume', oversized), 'E_INPUT_INVALID');
      expect(validateEvent('app.pause', oversized), 'E_INPUT_INVALID');
      expect(validateEvent('draft_changed', oversized), isNull,
          reason: 'draft_changed 会内联整棵树（pinned addendum §E）');
      expect(validateEvent('slip.changed', oversized), isNull);
      expect(
        validateEvent('slip.changed', <String, Object?>{'slip_id': 'sl_1'}),
        isNull,
      );
      expect(
        validateEvent('operator_mirror', <String, Object?>{
          'operator_session_id': 'o1',
          'page': 'home',
          'revision': 3,
          'state': <String, Object?>{'password': '业务字段，允许'},
        }),
        isNull,
        reason: 'denylist 只查顶层；operator_session_id 不是凭据',
      );
      expect(
        validateEvent('published', <String, Object?>{
          'draft_id': 'd1',
          'version': '0.1.0',
          'root_hash': 'r',
          'package_hash': 'p',
          'review_bundle_path': 'pouch://x',
          'review_bundle_hash': 'h',
          'published_at': 1,
          'visibility': 'private',
          'lifecycle': 'draft',
          'tests': <Object?>[],
        }),
        isNull,
      );
      expect(
        validateArgs(
          'events.emit',
          <String, Object?>{
            'name': 'app.resume',
            'payload': <String, Object?>{'reason': 'x' * (16 * 1024)},
          },
        ),
        'E_INPUT_INVALID',
      );
    });
  });

  group('D24 第 12 条排除项', () {
    test('offline:"queue" → E_OFFLINE；confirm:true+queue → E_INPUT_INVALID', () {
      expect(validateOfflinePolicy('queue'), 'E_OFFLINE');
      expect(validateOfflinePolicy('queue', confirm: true),
          'E_INPUT_INVALID');
      expect(validateOfflinePolicy(null, confirm: true), isNull);
      expect(validateOfflinePolicy('reject'), isNull);
    });

    test('租约 / media.session / camera / location / file 无调用契约', () {
      for (final call in const <String>[
        'app.lease.renew',
        'app.lease.acquire',
        'media.session',
        'media.session.play',
        'device.camera.capture',
        'device.location.get',
        'device.file.read',
      ]) {
        expect(knownCall(call), isFalse, reason: call);
        expect(isExcludedCall(call), isTrue, reason: call);
        expect(validateCallGate(call), 'E_CAPABILITY_UNSUPPORTED',
            reason: call);
        expect(validateArgs(call, <String, Object?>{}),
            'E_CAPABILITY_UNSUPPORTED', reason: call);
      }
    });

    test('离线写 E_OFFLINE、只读不拦；现役扩展不被新表破坏', () {
      expect(validateCallGate('storage.set', hostOnline: false), 'E_OFFLINE');
      expect(validateCallGate('pouch.write', hostOnline: false), 'E_OFFLINE');
      expect(validateCallGate('net.request', hostOnline: false), 'E_OFFLINE');
      expect(validateCallGate('storage.get', hostOnline: false), isNull);
      expect(validateCallGate('ui.openSlip'), isNull);
      expect(validateCallGate('slips.get'), isNull);
      expect(validateStepCall('slips.list', <String, Object?>{}), isNull);
    });
  });
}
