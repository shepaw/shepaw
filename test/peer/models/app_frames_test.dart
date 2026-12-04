import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';

void main() {
  group('AppFrameType', () {
    test('四个 wire name 与主机 / schema 一致', () {
      expect(
        AppFrameType.values.map((e) => e.wireName).toList(),
        ['app', 'app_result', 'app_error', 'app_event'],
      );
      for (final type in AppFrameType.values) {
        expect(AppFrameType.fromWire(type.wireName), type);
        expect(AppFrameType.isAppFrame(type.wireName), isTrue);
      }
    });

    test('不认识的 type 返回 null', () {
      expect(AppFrameType.fromWire('nope'), isNull);
      expect(AppFrameType.fromWire(null), isNull);
      expect(AppFrameType.fromWire(42), isNull);
      expect(AppFrameType.isAppFrame('agent_chat'), isFalse);
    });
  });

  group('parseAppFrame', () {
    test('四种帧都能解析，未知字段原样保留', () {
      final request = buildAppEchoRequest(
        requestId: 'r1',
        payload: {'seq': 1, 'text': '你好', 'nested': [1, null, true]},
      );
      final parsed = parseAppFrame(request)!;
      expect(parsed.type, AppFrameType.app);
      expect(parsed.op, kAppEchoOp);
      expect(parsed.requestId, 'r1');
      expect(parsed.protocolVersion, kAppProtocolVersion);
      expect(parsed.appId, 'com.shepaw.spike');
      expect(parsed.isEcho, isTrue);
      expect(parsed.payload, request['payload']);
      expect(parsed.toJson(), request);

      final result = buildAppResultFrame(
        requestId: 'r1',
        op: kAppEchoOp,
        result: {'payload': request['payload']},
      )..['revision'] = 7;
      final parsedResult = parseAppFrame(result)!;
      expect(parsedResult.type, AppFrameType.appResult);
      expect(parsedResult.raw['revision'], 7);
      expect(parsedResult.type.isResponse, isTrue);

      final error = buildAppErrorFrame(
        requestId: 'r2',
        op: 'invoke',
        code: kAppErrorCapabilityUnsupported,
        message: 'not implemented',
      );
      final parsedError = parseAppFrame(error)!;
      expect(parsedError.type, AppFrameType.appError);
      expect(parsedError.errorCode, kAppErrorCapabilityUnsupported);
      expect(parsedError.errorMessage, 'not implemented');

      final event = buildAppEventFrame(
        appId: 'app-1',
        event: 'draft_changed',
        payload: {'snapshot_id': 's1'},
      );
      final parsedEvent = parseAppFrame(event)!;
      expect(parsedEvent.type, AppFrameType.appEvent);
      expect(parsedEvent.event, 'draft_changed');
      expect(parsedEvent.requestId, '');
      expect(parsedEvent.type.isResponse, isFalse);
    });

    test('构造器默认不带令牌，也可以只带一种', () {
      expect(buildAppResultFrame(requestId: 'r', op: 'echo'), isNot(containsPair(
        'preview_session_token',
        anything,
      )));
      expect(buildAppErrorFrame(
        requestId: 'r',
        op: 'echo',
        code: kAppErrorInputInvalid,
        message: 'x',
      ).containsKey('install_session_token'), isFalse);
      expect(buildAppEventFrame(appId: 'a', event: 'e')
          .containsKey('preview_session_token'), isFalse);
      expect(
        buildAppEventFrame(
          appId: 'a',
          event: 'e',
          tokenKind: AppSessionTokenKind.install,
          token: 'i',
        )['install_session_token'],
        'i',
      );
    });

    test('非 app 帧返回 null，不误收进聊天消息', () {
      expect(parseAppFrame({'type': 'agent_chat', 'request_id': 'r'}), isNull);
      expect(parseAppFrame({'type': 'message'}), isNull);
      expect(parseAppFrame(<String, dynamic>{}), isNull);
    });

    test('四种帧的必填字段缺失都抛异常，不静默降级', () {
      void expectInvalid(Map<String, dynamic> frame) {
        expect(
          () => parseAppFrame(frame),
          throwsA(isA<AppFrameException>()
              .having((e) => e.code, 'code', kAppErrorInputInvalid)),
        );
      }

      final goodRequest = buildAppEchoRequest(requestId: 'r', payload: {'a': 1});
      for (final key in ['op', 'request_id', 'protocolVersion']) {
        expectInvalid(Map<String, dynamic>.from(goodRequest)..remove(key));
      }

      final goodResult = buildAppResultFrame(requestId: 'r', op: kAppEchoOp);
      for (final key in ['request_id', 'op', 'result']) {
        expectInvalid(Map<String, dynamic>.from(goodResult)..remove(key));
      }

      final goodError = buildAppErrorFrame(
        requestId: 'r',
        op: 'echo',
        code: kAppErrorInputInvalid,
        message: 'x',
      );
      for (final key in ['request_id', 'op', 'error']) {
        expectInvalid(Map<String, dynamic>.from(goodError)..remove(key));
      }

      final goodEvent = buildAppEventFrame(appId: 'a', event: 'e');
      for (final key in ['app_id', 'event', 'payload']) {
        expectInvalid(Map<String, dynamic>.from(goodEvent)..remove(key));
      }
    });

    test('字段类型不对抛 AppFrameException；空串只在错误响应里合法', () {
      expect(
        () => parseAppFrame({'type': 'app', 'op': 7}),
        throwsA(isA<AppFrameException>()),
      );
      expect(
        () => parseAppFrame({
          'type': 'app',
          'op': 'echo',
          'protocolVersion': '1',
          'request_id': 'r',
        }),
        throwsA(isA<AppFrameException>()),
      );
      expect(
        () => parseAppFrame({'type': 'app_error', 'error': 'oops'}),
        throwsA(isA<AppFrameException>()),
      );
      final malformedReply = buildAppErrorFrame(
        requestId: '',
        op: '',
        code: kAppErrorInputInvalid,
        message: 'bad request',
      );
      expect(parseAppFrame(malformedReply)!.errorCode, kAppErrorInputInvalid);
      expect(
        () => parseAppFrame(buildAppResultFrame(requestId: '', op: 'echo')),
        throwsA(isA<AppFrameException>()),
      );
    });

    test('error.code / error.message 安全 cast，非法类型返回 null', () {
      final frame = AppFrame.parse({
        'type': 'app_error',
        'request_id': 'r',
        'op': 'echo',
        'error': {'code': 7, 'message': ['not', 'a', 'string']},
      });
      expect(frame.errorCode, isNull);
      expect(frame.errorMessage, isNull);
      expect(parseAppFrame(frame.toJson())!.errorCode, isNull);
    });
  });

  group('D24 第 2 条令牌矩阵', () {
    test('带且只带一种才合法，非法值（含 key 存在但类型错）一律判非法', () {
      expect(
        appSessionTokenKind({'preview_session_token': 'p'}),
        AppSessionTokenKind.preview,
      );
      expect(
        appSessionTokenKind({'install_session_token': 'i'}),
        AppSessionTokenKind.install,
      );
      expect(appSessionTokenKind({}), isNull);
      expect(
        appSessionTokenKind({
          'preview_session_token': 'p',
          'install_session_token': 'i',
        }),
        isNull,
      );
      for (final bad in <Object?>[null, '', 42, true, 'a' * 513]) {
        expect(
          appSessionTokenKind({'preview_session_token': bad}),
          isNull,
          reason: 'key 存在但值不是合法 token: $bad',
        );
        expect(
          appSessionTokenKind({
            'preview_session_token': bad,
            'install_session_token': 'i',
          }),
          isNull,
          reason: '非法 key 与合法 key 同时存在也不能算合法: $bad',
        );
      }
      expect(appSessionTokenKind({'preview_session_token': 'a' * 512}),
          AppSessionTokenKind.preview);
      expect(
        appSessionTokenKind({'install_session_token': '你' * 171}),
        isNull,
        reason: '按 UTF-8 字节算，171 个汉字 = 513 字节',
      );
    });

    test('validateAppRequest 顺序：大小 → 版本 → 形状 → 令牌矩阵 → op', () {
      final good = buildAppEchoRequest(requestId: 'r', payload: {'seq': 1});
      expect(validateAppRequest(good), isNull);

      final oversized = buildAppEchoRequest(
        requestId: 'r',
        payload: 'x' * (kAppFrameMaxBytes + 1),
      );
      expect(validateAppRequest(oversized), kAppErrorPayloadTooLarge,
          reason: '大小检查必须排在最前');

      // protocolVersion 必填且必须是 int 1。
      for (final version in <Object?>[null, '1', 2, 0, 1.0]) {
        final frame = Map<String, dynamic>.from(good);
        if (version == null) {
          frame.remove('protocolVersion');
        } else {
          frame['protocolVersion'] = version;
        }
        expect(validateAppRequest(frame), kAppErrorClientUnsupported,
            reason: 'protocolVersion=$version');
      }

      for (final entry in <Map<String, Object?>>[
        {'op': null},
        {'op': ''},
        {'op': 7},
        {'request_id': null},
        {'request_id': ''},
        {'request_id': 7},
      ]) {
        final frame = Map<String, dynamic>.from(good);
        final key = entry.keys.single;
        final value = entry[key];
        if (value == null) {
          frame.remove(key);
        } else {
          frame[key] = value;
        }
        expect(validateAppRequest(frame), kAppErrorInputInvalid,
            reason: '$key=$value');
      }
      expect(
        validateAppRequest(Map<String, dynamic>.from(good)..['type'] = 'app_result'),
        kAppErrorInputInvalid,
      );

      final both = Map<String, dynamic>.from(good)
        ..['install_session_token'] = 'i';
      expect(validateAppRequest(both), kAppErrorSessionTokenKind);
      final neither = Map<String, dynamic>.from(good)
        ..remove('preview_session_token');
      expect(validateAppRequest(neither), kAppErrorSessionTokenKind);
      final badToken = Map<String, dynamic>.from(good)
        ..['preview_session_token'] = 42;
      expect(validateAppRequest(badToken), kAppErrorSessionTokenKind);
    });

    test('P1-2 管理 op 的令牌矩阵与运行 op 分开（D24 第 2 条）', () {
      final good = buildAppEchoRequest(requestId: 'r', payload: {'seq': 1});
      // 管理 op 不带任何会话令牌才合法，靠 approval_token 授权。
      final management = Map<String, dynamic>.from(good)
        ..['op'] = 'install'
        ..remove('preview_session_token');
      expect(validateAppRequest(management), isNull);
      // 反过来带任何一种会话令牌都是口径冲突。
      for (final kind in AppSessionTokenKind.values) {
        final withToken = Map<String, dynamic>.from(management)
          ..[kind.fieldName] = 'i';
        expect(validateAppRequest(withToken), kAppErrorSessionTokenKind);
      }
      // 非管理 op 仍然必须带且只带一种会话令牌。
      final noToken = Map<String, dynamic>.from(good)
        ..remove('preview_session_token');
      expect(validateAppRequest(noToken), kAppErrorSessionTokenKind);
      final installWithInstallToken = Map<String, dynamic>.from(noToken)
        ..['install_session_token'] = 'i';
      expect(validateAppRequest(installWithInstallToken), isNull);
    });

    test('echo payload 上限 16 KiB，超限回 E_INPUT_INVALID', () {
      final atLimit = buildAppEchoRequest(
        requestId: 'r',
        payload: 'x' * (kAppEchoPayloadMaxBytes - 2),
      );
      expect(appValueBytes(atLimit['payload']), kAppEchoPayloadMaxBytes);
      expect(validateAppRequest(atLimit), isNull);
      final over = buildAppEchoRequest(
        requestId: 'r',
        payload: 'x' * (kAppEchoPayloadMaxBytes - 1),
      );
      expect(validateAppRequest(over), kAppErrorInputInvalid);
    });

    test('超过 192 KiB 在发送前就能被拦下', () {
      final oversized = buildAppEchoRequest(
        requestId: 'r',
        payload: 'x' * (kAppFrameMaxBytes + 1),
      );
      expect(appFrameBytes(oversized), greaterThan(kAppFrameMaxBytes));
      expect(validateAppRequest(oversized), kAppErrorPayloadTooLarge);
    });
  });

  group('凭据键 denylist 与主机同源', () {
    test('privateKey / private-key 等紧凑写法也要拒绝', () {
      for (final key in <String>[
        'private_key',
        'privateKey',
        'private-key',
        'PRIVATE-KEY',
        'INSTALL_SESSION_TOKEN',
      ]) {
        expect(isAppCredentialKey(key), isTrue, reason: key);
      }
      expect(isAppCredentialKey('operator_session_id'), isFalse);
      expect(isAppCredentialKey('page_id'), isFalse);
      expect(
        validateAppEventPayload(<String, Object?>{'privateKey': 'x'}),
        kAppErrorInputInvalid,
      );
    });
  });

  group('帧大小按 UTF-8 字节算', () {
    test('多字节字符不被当成一个字节', () {
      final ascii = buildAppEchoRequest(requestId: 'r', payload: 'x' * 100);
      final cjk = buildAppEchoRequest(requestId: 'r', payload: '你' * 100);
      expect(
        appFrameBytes(cjk) - appFrameBytes(ascii),
        200,
        reason: '每个汉字 3 字节，比 ASCII 多 2 字节',
      );
      expect(
        appFrameBytes(ascii),
        utf8.encode(jsonEncode(ascii)).length,
      );
    });
  });
}
