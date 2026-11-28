import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/storage/store_protocol.dart';

void main() {
  test('a v4 uri splits into pouch id, scope and path', () {
    final uri = PouchV2Uri.tryParse(
      'pouch://a95b5782-4d50-45d2-83e1-8e40954d1239/agent:a1:session:s_1/files/x.md',
    );
    expect(uri, isNotNull);
    expect(uri!.pouchId, 'a95b5782-4d50-45d2-83e1-8e40954d1239');
    expect(uri.scope, 'agent:a1:session:s_1');
    expect(uri.path, 'files/x.md');
    expect(uri.hasPath, isTrue);
    expect(uri.format(), contains('/agent:a1:session:s_1/files/x.md'));
  });

  test('a scope-only uri has an empty path', () {
    final uri = PouchV2Uri.tryParse('pouch://pouch-a/group:g1');
    expect(uri, isNotNull);
    expect(uri!.scope, 'group:g1');
    expect(uri.hasPath, isFalse);
  });

  test('junk and placeholders are not v4 uris', () {
    expect(PouchV2Uri.tryParse('pouch://pouch-a'), isNull);
    expect(PouchV2Uri.tryParse('file:///tmp/a.md'), isNull);
    expect(PouchV2Uri.tryParse('pouch://<pouch_id>/<scope>/<path>'), isNull);
    expect(PouchV2Uri.tryParse('pouch://pouch a/files/x.md'), isNull);
  });

  test('parseStoreUri refuses to treat a pouch id as a space', () {
    expect(
      () => parseStoreUri(
        'pouch://a95b5782-4d50-45d2-83e1-8e40954d1239/files/x.md',
      ),
      throwsFormatException,
    );
    expect(parseStoreUri('pouch://files/x.md').space, 'files');
  });

  test('workflow and app scopes keep their segment in v4 uris', () {
    const iid = 'in_0123456789abcdef';
    for (final scope in [
      'flow:$iid',
      'app:com.shepaw.flow',
      'app:com.shepaw.slip',
    ]) {
      final raw = 'pouch://pouch-a/$scope/files/x.md';
      final uri = PouchV2Uri.tryParse(raw);
      expect(uri, isNotNull, reason: raw);
      expect(uri!.scope, scope, reason: raw);
      expect(uri.path, 'files/x.md', reason: raw);
      expect(uri.format(), contains('/$scope/files/x.md'), reason: raw);
    }
  });

  test('malformed or >2-depth scopes are not v4 uris', () {
    for (final scope in [
      'flow:',
      'run:',
      'flow:fl_1:instance',
      'flow:fl_1:instance:in_1:run:run_1',
      'group:g1:shared',
      'group:g1:session:s1:task:t1',
      'flow:fl_1::in_1',
    ]) {
      final raw = 'pouch://pouch-a/$scope/files/x.md';
      expect(PouchV2Uri.tryParse(raw), isNull, reason: raw);
      expect(() => PouchV2Uri.parse(raw), throwsFormatException, reason: raw);
    }
  });
}
