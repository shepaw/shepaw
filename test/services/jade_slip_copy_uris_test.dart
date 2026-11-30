import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/services/jade_slip_service.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/slip_scope_documents.dart';

import '../storage/memory_scope_transport.dart';

/// 复制玉简时要一次拿到 Pouch v4 记录 URI + 全部附件 URI：每个附件重解一次
/// 登录态（安全存储 / 数据库）既慢，又可能在会话切换时拼出不同袋子 id 的地址。
void main() {
  late int resolves;

  setUp(() {
    resolves = 0;
    JadeSlipService.instance.debugDocuments = () {
      resolves++;
      return SlipScopeDocuments(
        store: PouchScopeStore(
          transport: MemoryScopeTransport(),
          pouchId: 'test-pouch',
        ),
        deviceId: 'aaaaaaaaaaaaaaaa',
      );
    };
  });

  tearDown(() {
    JadeSlipService.instance.debugDocuments = null;
  });

  test('copyUris 只解析一次读写面，返回 v4 记录和每个附件的地址', () async {
    const slip = JadeSlip(
      id: 'slip-1',
      title: '带附件',
      deviceId: 'aaaaaaaaaaaaaaaa',
      createdAt: 1,
      updatedAt: 1,
      attachments: [
        JadeSlipAttachment(id: 'a1', name: 'a.log', path: 'slip-1/files/a.log'),
        JadeSlipAttachment(id: 'a2', name: 'b.log', path: 'slip-1/files/b.log'),
        JadeSlipAttachment(id: 'a3', name: 'c.log', path: 'slip-1/files/c.log'),
      ],
    );

    final uris = await JadeSlipService.instance.copyUris(slip);

    expect(resolves, 1, reason: '不能每个附件都重解一次登录态');
    expect(
      uris.recordUri,
      'pouch://test-pouch/app:com.shepaw.slip/records/slips/slip-1',
    );
    expect(uris.attachmentUris.length, 3);
    expect(
      uris.attachmentUris['a1'],
      'pouch://test-pouch/app:com.shepaw.slip/data/slips/slip-1/files/a.log',
    );
    expect(
      uris.attachmentUris['a2'],
      'pouch://test-pouch/app:com.shepaw.slip/data/slips/slip-1/files/b.log',
    );
    expect(
      uris.attachmentUris['a3'],
      'pouch://test-pouch/app:com.shepaw.slip/data/slips/slip-1/files/c.log',
    );
    expect(uris.urisByPath.length, 3);
    expect(
      uris.urisByPath['slip-1/files/a.log'],
      'pouch://test-pouch/app:com.shepaw.slip/data/slips/slip-1/files/a.log',
    );
    // 地址都出自同一次解析，袋子 id 必须一致。
    final pouchId = uris.recordUri.split('/')[2];
    for (final uri in uris.attachmentUris.values) {
      expect(uri.split('/')[2], pouchId);
    }
  });

  test('一条旧格式附件 path 不会把 v4 记录地址和其他附件一起丢掉', () async {
    const slip = JadeSlip(
      id: 'slip-1',
      title: '混合附件',
      deviceId: 'aaaaaaaaaaaaaaaa',
      createdAt: 1,
      updatedAt: 1,
      attachments: [
        JadeSlipAttachment(
            id: 'old', name: 'a.log', path: 'slip-1/attachments/a.log'),
        JadeSlipAttachment(id: 'ok', name: 'b.log', path: 'slip-1/files/b.log'),
      ],
    );

    final uris = await JadeSlipService.instance.copyUris(slip);

    expect(resolves, 1);
    expect(
      uris.recordUri,
      'pouch://test-pouch/app:com.shepaw.slip/records/slips/slip-1',
    );
    expect(uris.attachmentUris.containsKey('old'), isFalse);
    expect(
      uris.attachmentUris['ok'],
      'pouch://test-pouch/app:com.shepaw.slip/data/slips/slip-1/files/b.log',
    );
    expect(uris.urisByPath.containsKey('slip-1/attachments/a.log'), isFalse);
  });

  test('重复 attachment.id 的旧记录：按 path 能拿到各自的 v4 地址', () async {
    const slip = JadeSlip(
      id: 'slip-1',
      title: '重复 id',
      deviceId: 'aaaaaaaaaaaaaaaa',
      createdAt: 1,
      updatedAt: 1,
      attachments: [
        JadeSlipAttachment(
            id: 'dup', name: 'a.log', path: 'slip-1/files/a.log'),
        JadeSlipAttachment(
            id: 'dup', name: 'b.log', path: 'slip-1/files/b.log'),
      ],
    );

    final uris = await JadeSlipService.instance.copyUris(slip);

    expect(resolves, 1);
    // 按 id 的 map 会折叠（模型/toAgentPrompt 本来就按 id 取），
    // 但按 path 的 map 必须两条都在，工作流派发用它。
    expect(uris.attachmentUris.length, 1);
    expect(uris.urisByPath.length, 2);
    expect(
      uris.urisByPath['slip-1/files/a.log'],
      'pouch://test-pouch/app:com.shepaw.slip/data/slips/slip-1/files/a.log',
    );
    expect(
      uris.urisByPath['slip-1/files/b.log'],
      'pouch://test-pouch/app:com.shepaw.slip/data/slips/slip-1/files/b.log',
    );
  });
}
