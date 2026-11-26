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
        tokenKind: AppSessionTokenKind.preview,
        token: 'p1',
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

    test('非 app 帧返回 null，不误收进聊天消息', () {
      expect(parseAppFrame({'type': 'agent_chat', 'request_id': 'r'}), isNull);
      expect(parseAppFrame({'type': 'message'}), isNull);
      expect(parseAppFrame(<String, dynamic>{}), isNull);
    });

    test('字段形状不对抛 AppFrameException，不静默降级', () {
      expect(
        () => parseAppFrame({'type': 'app', 'op': 7}),
        throwsA(isA<AppFrameException>()),
      );
      expect(
        () => parseAppFrame({
          'type': 'app',
          'op': 'echo',
          'protocolVersion': '1',
        }),
        throwsA(isA<AppFrameException>()),
      );
      expect(
        () => parseAppFrame({'type': 'app_error', 'error': 'oops'}),
        throwsA(isA<AppFrameException>()),
      );
    });
  });

  group('D24 第 2 条令牌矩阵', () {
    test('带且只带一种才合法', () {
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
      expect(
        appSessionTokenKind({'preview_session_token': ''}),
        isNull,
      );
    });

    test('validateAppRequest 与主机前三道检查一一对应', () {
      final good = buildAppEchoRequest(requestId: 'r', payload: {'seq': 1});
      expect(validateAppRequest(good), isNull);

      final both = Map<String, dynamic>.from(good)
        ..['install_session_token'] = 'i';
      expect(validateAppRequest(both), kAppErrorSessionTokenKind);

      final neither = Map<String, dynamic>.from(good)
        ..remove('preview_session_token');
      expect(validateAppRequest(neither), kAppErrorSessionTokenKind);

      final wrongKind = Map<String, dynamic>.from(good)..['op'] = 'install';
      expect(validateAppRequest(wrongKind), kAppErrorSessionTokenKind);

      final rightKind = Map<String, dynamic>.from(wrongKind)
        ..remove('preview_session_token')
        ..['install_session_token'] = 'i';
      expect(validateAppRequest(rightKind), isNull);

      final badVersion = Map<String, dynamic>.from(good)
        ..['protocolVersion'] = 2;
      expect(validateAppRequest(badVersion), kAppErrorClientUnsupported);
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
