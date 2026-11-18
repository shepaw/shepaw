import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/diagnostic_event.dart';

void main() {
  group('diagnosticUtcStamp', () {
    test('always UTC with millisecond precision', () {
      final stamp = diagnosticUtcStamp(DateTime.utc(2026, 11, 18, 14, 3, 22, 123));
      expect(stamp, '2026-11-18T14:03:22.123Z');
      expect(stamp.endsWith('Z'), isTrue);
    });
  });

  group('DiagnosticRedactor', () {
    test('masks secrets but keeps every ID field and valid JSON', () {
      const raw =
          '{"api_key":"sk-live-ABCDEFGH1234","token":"abc123",'
          '"request_id":"cffafeb8-1111-2222-3333-444444444444",'
          '"channel_id":"psess_dm_she_user_1794927124123",'
          '"message_id":"peerhist_9adfe8b5-031a-4891",'
          '"call_id":"c_343d0e0c92294605a9bbd9ad050f126e"}';
      final out = DiagnosticRedactor.redact(raw);

      expect(out, isNot(contains('sk-live')));
      expect(out, isNot(contains('abc123')));
      expect(out, contains('<redacted>'));
      expect(out, contains('cffafeb8-1111-2222-3333-444444444444'));
      expect(out, contains('psess_dm_she_user_1794927124123'));
      expect(out, contains('peerhist_9adfe8b5-031a-4891'));
      expect(out, contains('c_343d0e0c92294605a9bbd9ad050f126e'));

      final decoded = jsonDecode(out) as Map;
      expect(decoded['request_id'], 'cffafeb8-1111-2222-3333-444444444444');
      expect(decoded['api_key'], '<redacted>');
    });

    test('masks bearer tokens, provider keys and sha256 hex, not UUIDs', () {
      final out = DiagnosticRedactor.redact(
        'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9 '
        'ghp_abcdefghijklmnopqrstuvwxyz0123456789 '
        '${'a' * 64} '
        'request_id=19c31901-d6ff-4999-ba64-12dd277e4b57',
      );
      expect(out, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(out, isNot(contains('ghp_')));
      expect(out, isNot(contains('a' * 64)));
      expect(out, contains('19c31901-d6ff-4999-ba64-12dd277e4b57'));
    });

    test('spaced / quoted / null secret values stay valid JSON and do not leak',
        () {
      final cases = <String>[
        '{"password":"correct horse battery staple","request_id":"req-1"}',
        '{"api_key":"abc,def","channel_id":"ch-1"}',
        '{"token": null,"message_id":"m-1"}',
        '{"authorization":{"type":"x"},"trace_id":"tr-1"}',
        '{"client_secret":"a b c","build_id":"cli/0.1+${'a' * 64}"}',
      ];
      for (final raw in cases) {
        final out = DiagnosticRedactor.redact(raw);
        expect(() => jsonDecode(out), returnsNormally, reason: raw);
        final decoded = jsonDecode(out) as Map;
        expect(decoded['request_id'] ?? decoded['channel_id'] ??
                decoded['message_id'] ?? decoded['trace_id'] ??
                decoded['build_id'],
            isNotNull,
            reason: 'ID fields must survive: $raw');
      }
      expect(
        DiagnosticRedactor.redact('{"password":"correct horse battery staple"}'),
        isNot(contains('correct horse')),
      );
      expect(DiagnosticRedactor.redact('{"api_key":"abc,def"}'),
          isNot(contains('abc,def')));
      // null / 对象值也必须换成合法 JSON 字符串，而不是裸 <redacted>。
      expect(jsonDecode(DiagnosticRedactor.redact('{"token": null}')),
          isA<Map>());
      expect(DiagnosticRedactor.redact('{"authorization":{"type":"x"}}'),
          isNot(contains('"type"')));
    });

    test('text form redacts the whole value and preserves following IDs', () {
      final out = DiagnosticRedactor.redact(
        'password=hunter2 request_id=req-42 '
        'Authorization: Bearer abcdefgh+ijklmnop== channel_id=ch-9',
      );
      expect(out, isNot(contains('hunter2')));
      expect(out, isNot(contains('abcdefgh')));
      expect(out, contains('req-42'));
      expect(out, contains('ch-9'));
      expect(DiagnosticRedactor.redact('api_key = myPlainSecret123'),
          isNot(contains('myPlainSecret123')));
      expect(DiagnosticRedactor.redact('api_key="a b c"'),
          isNot(contains('a b c')));
    });

    test('a 64-hex build id survives, a bare 64-hex secret does not', () {
      final hex = 'a' * 64;
      final event = DiagnosticEvent.now(
        level: DiagLevel.info,
        event: 'app.info.build',
        message: 'build_id=cli/0.1+$hex',
        buildId: 'cli/0.1+$hex',
      );
      expect(event.buildId, contains(hex));
      expect(DiagnosticRedactor.redact('build_id=cli/0.1+$hex'),
          contains(hex));
      expect(DiagnosticRedactor.redact('trace_id=$hex channel_id=ch-1'),
          contains(hex),
          reason: '64-hex ID values must not be masked');
      expect(DiagnosticRedactor.redact('leaked $hex here'),
          isNot(contains(hex)));

      // 「附近出现过 hash / build_id」不能成为放过真密钥的理由。
      for (final raw in [
        'build_id=cli/1.0 leaked_secret=$hex',
        'hash check failed: $hex',
        'api_key_hash=$hex',
      ]) {
        expect(DiagnosticRedactor.redact(raw), isNot(contains(hex)),
            reason: raw);
      }
      // JSON 里的 ID 值也必须原样保留。
      final jsonId = DiagnosticRedactor.redact('{"trace_id":"$hex"}');
      expect(jsonDecode(jsonId)['trace_id'], hex);
      // 但 ID 字段里被误塞了密钥时，不能因为是 ID 就整段放行。
      for (final raw in [
        '{"request_id":"Bearer abcdefghijklmnop"}',
        '{"request_id":"api_key=supersecret-123"}',
      ]) {
        final out = DiagnosticRedactor.redact(raw);
        expect(out, isNot(contains('abcdefghijklmnop')));
        expect(out, isNot(contains('supersecret-123')));
        expect(() => jsonDecode(out), returnsNormally);
      }
    });

    test('clip does not split a surrogate pair', () {
      const text = 'abc\u{1F600}def';
      final clipped = DiagnosticRedactor.clip(text, 4);
      // 第 4 个 code unit 是 emoji 的高代理，必须回退到 3。
      expect(clipped, 'abc…');
      expect(clipped.codeUnits.any((c) => c >= 0xD800 && c <= 0xDBFF),
          isFalse);
      expect(DiagnosticRedactor.clip(text, 5), 'abc\u{1F600}…');
    });
  });

  group('DiagnosticEvent', () {
    test('v1 fields round-trip and carry the join keys', () {
      final event = DiagnosticEvent.now(
        level: DiagLevel.error,
        event: 'app.error.flutter',
        message: 'boom\nsecond line',
        requestId: 'req-42',
        channelId: 'psess_dm_x',
        traceId: 'trace-7',
        buildId: 'app/1.2.3+45',
        error: StateError('bad'),
        at: DateTime.utc(2026, 11, 18, 14, 3, 22, 123),
      );
      final json = event.toJson();
      expect(json['v'], 1);
      expect(json['ts'], '2026-11-18T14:03:22.123Z');
      expect(json['level'], 'error');
      expect(json['request_id'], 'req-42');
      expect(json['channel_id'], 'psess_dm_x');
      expect(json['trace_id'], 'trace-7');
      expect(json['build_id'], 'app/1.2.3+45');
      expect(json['message'], contains('\\n'));

      final parsed = DiagnosticEvent.tryParse(event.encode());
      expect(parsed, isNotNull);
      expect(parsed!.requestId, 'req-42');
      expect(parsed.isProblem, isTrue);
    });

    test('tryParse ignores garbage lines', () {
      expect(DiagnosticEvent.tryParse('not json'), isNull);
      expect(DiagnosticEvent.tryParse('{"ts":"x"}'), isNull);
      expect(DiagnosticEvent.tryParse(''), isNull);
    });
  });
}
