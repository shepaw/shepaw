import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';
import 'package:shepaw/storage/store_protocol.dart';

import 'memory_scope_transport.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

SlipScopeDocuments _docs(MemoryScopeTransport transport) => SlipScopeDocuments(
      store: PouchScopeStore(transport: transport, pouchId: 'p1'),
      deviceId: 'host-1',
    );

void main() {
  test('列表走 app:com.shepaw.slip records(slips) 一次返回并缓存读取', () async {
    final transport = MemoryScopeTransport();
    final docs = _docs(transport);
    await docs.writeBytes(StoreSpace.slips, 'sl_1.json', _bytes('{"id":"sl_1","title":"A"}'));
    await docs.writeBytes(StoreSpace.slips, 'sl_2.json', _bytes('{"id":"sl_2","title":"B"}'));

    final entries = await docs.list(StoreSpace.slips);
    expect(entries.map((e) => e.path).toList(), ['sl_1.json', 'sl_2.json']);

    final raw = await docs.read(StoreSpace.slips, 'sl_1.json');
    expect(jsonDecode(utf8.decode(raw!))['title'], 'A');
  });

  test('记录与附件映射到 app:com.shepaw.slip records 与 data/slips/<id>/files/', () async {
    final transport = MemoryScopeTransport();
    final docs = _docs(transport);

    await docs.writeBytes(
      StoreSpace.slips,
      'sl_9.json',
      _bytes('{"id":"sl_9","title":"迁移"}'),
    );
    await docs.writeBytes(
      StoreSpace.slips,
      'sl_9/files/a.txt',
      _bytes('hello'),
    );

    expect(
      transport.records.containsKey('app:com.shepaw.slip|slips|sl_9'),
      isTrue,
    );
    expect(
      transport.files.containsKey('app:com.shepaw.slip/data/slips/sl_9/files/a.txt'),
      isTrue,
    );
    expect(
      utf8.decode((await docs.read(StoreSpace.slips, 'sl_9/files/a.txt'))!),
      'hello',
    );
  });

  test('地址是 v4 三段式：记录与附件两个形状', () {
    final docs = _docs(MemoryScopeTransport());
    expect(
      docs.uri(StoreSpace.slips, 'sl_1.json'),
      'pouch://p1/app:com.shepaw.slip/records/slips/sl_1',
    );
    expect(
      docs.uri(StoreSpace.slips, 'sl_1/files/doc.pdf'),
      'pouch://p1/app:com.shepaw.slip/data/slips/sl_1/files/doc.pdf',
    );
  });

  test('删除记录走 record.delete，删除后读不到', () async {
    final transport = MemoryScopeTransport();
    final docs = _docs(transport);
    await docs.writeBytes(StoreSpace.slips, 'sl_3.json', _bytes('{"id":"sl_3"}'));
    await docs.delete(StoreSpace.slips, 'sl_3.json');
    expect(await docs.read(StoreSpace.slips, 'sl_3.json'), isNull);
  });
}
