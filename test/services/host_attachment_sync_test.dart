import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/services/messaging/host_attachment_sync.dart';

void main() {
  Map<String, dynamic> ref(String name, int size) => <String, dynamic>{
        'file_id': 'f-$name',
        'pouch_uri': 'pouch://pouch-1/agent:a1:session:s1/attachments/$name',
        'file_name': name,
        'mime_type': 'image/jpeg',
        'size': size,
        'type': 'image',
      };

  Message image(String name, int size) => Message.simple(
        id: 'local-$name',
        channelId: 'c1',
        senderId: 'u',
        senderName: '我',
        content: '📷 Image: $name',
        timestamp: DateTime.fromMillisecondsSinceEpoch(1),
        type: MessageType.image,
        metadata: <String, dynamic>{
          'pouch_uri': 'pouch://runtime/u/c1/attachments/hash-$name',
          'name': name,
          'size': size,
          'type': 'image',
        },
      );

  test('host refs only keep host-minted pouch addresses', () {
    final refs = hostAttachmentRefs([
      ref('a.jpg', 10),
      <String, dynamic>{
        'pouch_uri': 'https://example.com/a.jpg',
        'type': 'image',
      },
      <String, dynamic>{'file_name': 'b.jpg'},
      'not a map',
    ]);
    expect(refs.length, 1);
    expect(refs.single['pouch_uri'].toString().startsWith('pouch://'), isTrue);
    expect(refs.single['file_name'], 'a.jpg');
    expect(hostAttachmentRefs(null), isEmpty);
    expect(hostAttachmentRefs('nope'), isEmpty);
  });

  test('refs are capped', () {
    final many = [for (var i = 0; i < 20; i++) ref('a$i.jpg', i)];
    expect(hostAttachmentRefs(many).length, 8);
  });

  test('image detection covers type and mime', () {
    expect(isImageAttachmentRef(ref('a.jpg', 1)), isTrue);
    expect(
      isImageAttachmentRef(<String, dynamic>{
        'pouch_uri': 'pouch://pouch-1/files/a',
        'mime_type': 'image/png',
      }),
      isTrue,
    );
    expect(
      isImageAttachmentRef(<String, dynamic>{
        'pouch_uri': 'pouch://pouch-1/files/a',
        'type': 'file',
        'mime_type': 'application/pdf',
      }),
      isFalse,
    );
  });

  test('a remote device renders every host attachment', () {
    final raw = [ref('a.jpg', 10), ref('b.jpg', 20)];
    expect(
      hostAttachmentRefsNotShownLocally(raw, const <Message>[]).length,
      2,
    );
    expect(
      hostAttachmentRefsNotShownLocally(raw, [image('other.jpg', 99)]).length,
      2,
    );
  });

  test('the sender does not draw the same photo twice', () {
    final raw = [ref('a.jpg', 10), ref('b.jpg', 20), ref('c.jpg', 30)];
    final local = [image('a.jpg', 10), image('b.jpg', 20)];
    final shown = hostAttachmentRefsNotShownLocally(raw, local);
    expect(shown.length, 1);
    expect(shown.single['file_name'], 'c.jpg');
  });

  test('name-only fallback still dedupes when sizes disagree', () {
    final raw = [ref('a.jpg', 999)];
    final local = [image('a.jpg', 10)];
    expect(hostAttachmentRefsNotShownLocally(raw, local), isEmpty);
  });

  test('an empty name never suppresses a host attachment', () {
    final raw = [
      <String, dynamic>{
        'pouch_uri': 'pouch://pouch-1/files/x',
        'type': 'image',
      },
    ];
    final local = [image('a.jpg', 10)];
    expect(hostAttachmentRefsNotShownLocally(raw, local).length, 1);
  });

  test('strips sender-side captions and dead store links, keeps user text', () {
    const text = '帮我看这两张\n'
        '📷 Image: a.jpg (1.0 KB)\n'
        '[a.jpg](pouch://runtime/u/c1/attachments/hash)\n'
        '📷 Image: b.jpg (2.0 KB)\n'
        '[b.jpg](pouch://runtime/u/c1/attachments/hash2)';
    expect(stripAttachmentCaption(text), '帮我看这两张');
    expect(stripAttachmentCaption('📷 Image: a.jpg (1.0 KB)'), isEmpty);
    expect(stripAttachmentCaption('正常的一句话'), '正常的一句话');
  });

  Map<String, dynamic> row(
    String createdAt,
    List<Map<String, dynamic>> refs,
  ) =>
      <String, dynamic>{
        'created_at': createdAt,
        'metadata': jsonEncode(<String, dynamic>{'attachments': refs}),
      };

  test('runtime browser rows come from host refs, newest first, deduped', () {
    final rows = hostAttachmentRows([
      row('2026-11-14T01:00:00.000Z', [ref('a.jpg', 10)]),
      row('2026-11-14T02:00:00.000Z', [ref('b.jpg', 20), ref('b.jpg', 20)]),
      row('2026-11-14T03:00:00.000Z', [
        <String, dynamic>{
          'pouch_uri': 'https://example.com/bad.jpg',
          'type': 'image',
        },
      ]),
      <String, dynamic>{
        'created_at': '2026-11-14T04:00:00.000Z',
        'metadata': 'not json'
      },
    ]);
    expect(rows.length, 2);
    expect(rows.first.name, 'b.jpg');
    expect(rows.first.size, 20);
    expect(rows.first.mtimeMs,
        DateTime.parse('2026-11-14T02:00:00.000Z').millisecondsSinceEpoch);
    expect(rows.first.uri,
        'pouch://pouch-1/agent:a1:session:s1/attachments/b.jpg');
  });

  test('runtime browser only shows this owner scope', () {
    final other = <String, dynamic>{
      'pouch_uri': 'pouch://pouch-1/agent:other:session:s1/attachments/x.jpg',
      'file_name': 'x.jpg',
      'size': 1,
      'type': 'image',
    };
    final group = <String, dynamic>{
      'pouch_uri': 'pouch://pouch-1/group:g1:shared/files/y.jpg',
      'file_name': 'y.jpg',
      'size': 2,
      'type': 'image',
    };
    expect(
        hostAttachmentRows(
          [
            row('2026-11-14T01:00:00.000Z', [ref('a.jpg', 10), other, group])
          ],
          scopeOwner: 'a1',
        ).map((r) => r.name),
        ['a.jpg']);
    expect(
        hostAttachmentRows(
          [
            row('2026-11-14T01:00:00.000Z', [ref('a.jpg', 10), other, group])
          ],
          scopeOwner: 'g1',
        ).map((r) => r.name),
        ['y.jpg']);
  });

  test('files-scope uploads match by the owner in the path', () {
    final upload = <String, dynamic>{
      'pouch_uri': 'pouch://pouch-1/files/uploads/g1/c1/attachments/abc123',
      'file_name': 'photo.jpg',
      'size': 5,
      'type': 'image',
    };
    expect(
        hostAttachmentRows(
          [
            row('2026-11-14T01:00:00.000Z', [upload])
          ],
          scopeOwner: 'g1',
        ).map((r) => r.name),
        ['photo.jpg']);
    expect(
      hostAttachmentRows(
        [
          row('2026-11-14T01:00:00.000Z', [upload])
        ],
        scopeOwner: 'other',
      ),
      isEmpty,
    );
  });

  test('empty name falls back to the URI tail, and the cap holds', () {
    final rows = hostAttachmentRows([
      row('2026-11-14T01:00:00.000Z', [
        <String, dynamic>{
          'pouch_uri':
              'pouch://pouch-1/agent:a1/files/attachments/photo%20a.jpg',
          'type': 'image',
          'size': 3,
        },
      ]),
      row('2026-11-14T01:00:00.000Z', [
        <String, dynamic>{
          'pouch_uri': 'pouch://pouch-1/agent:a1/files/attachments/z.jpg',
          'type': 'image',
          'size': 4,
        },
      ]),
    ], limit: 1);
    expect(rows.length, 1);
    expect(rows.single.name, 'photo a.jpg');
    expect(hostAttachmentRows(const []), isEmpty);
  });
}
