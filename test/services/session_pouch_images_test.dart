import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/services/messaging/session_pouch_images.dart';

void main() {
  const shot = SessionPouchFile(
    path: 'attachments/Screenshot_20261125_132741_ShePaw.jpg',
    size: 374797,
    mtimeMs: 1795584536000,
  );
  const linked = SessionPouchFile(
    path: 'attachments/scaled_10250.jpg',
    size: 52521,
    mtimeMs: 1795616810000,
  );

  String uriFor(String path) => 'pouch://pouch-1/agent:a:session:s/$path';

  Message user(String content, {Map<String, dynamic>? metadata}) {
    return Message(
      id: 'm-$content',
      from: MessageFrom(id: 'u', type: 'user', name: '我'),
      type: MessageType.text,
      content: content,
      timestampMs: 1,
      metadata: metadata,
    );
  }

  test('消息没引用的会话附件会补成图片气泡', () {
    final extra = messagesForUnreferencedPouchFiles(
      existing: [user('如何了')],
      files: [shot],
      uriFor: uriFor,
      channelId: 'psess_s',
      userId: 'u',
      userName: '我',
    );
    expect(extra, hasLength(1));
    expect(extra.single.type, MessageType.image);
    expect(extra.single.from.type, 'user');
    expect(
      extra.single.metadata?['pouch_uri'],
      uriFor(shot.path),
    );
    expect(extra.single.metadata?['name'],
        'Screenshot_20261125_132741_ShePaw.jpg');
    expect(extra.single.id.startsWith(pouchAttachmentMessagePrefix), isTrue);
  });

  test('已经挂在消息附件引用上的文件不再补一条', () {
    final extra = messagesForUnreferencedPouchFiles(
      existing: [
        user(
          '看图',
          metadata: {
            'attachments': [
              {
                'pouch_uri': uriFor(linked.path),
                'file_name': 'scaled_10250.jpg',
                'type': 'image',
                'size': linked.size,
              },
            ],
          },
        ),
      ],
      files: [shot, linked],
      uriFor: uriFor,
      channelId: 'psess_s',
      userId: 'u',
      userName: '我',
    );
    expect(extra.map((message) => message.metadata?['name']), [
      'Screenshot_20261125_132741_ShePaw.jpg',
    ]);
  });

  test('正文里已经写了文件名的旧消息不再补', () {
    final extra = messagesForUnreferencedPouchFiles(
      existing: [
        user('📷 Image: scaled_9976.jpg (71.4 KB)'),
      ],
      files: [
        const SessionPouchFile(
          path: 'attachments/scaled_9976.jpg',
          size: 10,
          mtimeMs: 1,
        ),
      ],
      uriFor: uriFor,
      channelId: 'c',
      userId: 'u',
      userName: '我',
    );
    expect(extra, isEmpty);
  });

  test('正文里随便出现的文件名不会把图片藏起来', () {
    final extra = messagesForUnreferencedPouchFiles(
      existing: [
        user('请看 readme.md，另外提一下 Screenshot_20261125_132741_ShePaw.jpg'),
      ],
      files: [shot],
      uriFor: uriFor,
      channelId: 'c',
      userId: 'u',
      userName: '我',
    );
    expect(extra, hasLength(1));
  });

  test('非图片留在储物袋里，不进气泡', () {
    final extra = messagesForUnreferencedPouchFiles(
      existing: const [],
      files: [
        shot,
        const SessionPouchFile(
          path: 'attachments/notes.md',
          size: 12,
          mtimeMs: 1,
        ),
        const SessionPouchFile(
          path: 'attachments/a1b2c3d4e5',
          size: 99,
          mtimeMs: 1,
        ),
      ],
      uriFor: uriFor,
      channelId: 'c',
      userId: 'u',
      userName: '我',
    );
    expect(extra.map((message) => message.metadata?['name']), [
      'Screenshot_20261125_132741_ShePaw.jpg',
    ]);
  });

  test('发送端已有同大小的图片气泡时，不再补哈希文件名的第二份', () {
    final local = Message(
      id: 'local-image',
      from: MessageFrom(id: 'u', type: 'user', name: '我'),
      type: MessageType.image,
      content: '📷 Image: scaled_10250.jpg (51 KB)',
      timestampMs: 1,
      metadata: {
        'name': 'scaled_10250.jpg',
        'size': linked.size,
        'pouch_uri': 'pouch://pouch-1/runtime/cache/scaled_10250.jpg',
      },
    );
    final extra = messagesForUnreferencedPouchFiles(
      existing: [local],
      files: [
        const SessionPouchFile(
          path: 'attachments/abc123.jpg',
          size: 52521,
          mtimeMs: 2,
        ),
        shot,
      ],
      uriFor: uriFor,
      channelId: 'c',
      userId: 'u',
      userName: '我',
    );
    expect(extra.map((message) => message.metadata?['name']), [
      'Screenshot_20261125_132741_ShePaw.jpg',
    ]);
  });

  test('已经对上文件名的图片不占同大小名额', () {
    final local = Message(
      id: 'local-image',
      from: MessageFrom(id: 'u', type: 'user', name: '我'),
      type: MessageType.image,
      content: 'scaled_10250.jpg',
      timestampMs: 1,
      metadata: {
        'name': 'scaled_10250.jpg',
        'size': linked.size,
      },
    );
    final extra = messagesForUnreferencedPouchFiles(
      existing: [local],
      files: [
        linked,
        const SessionPouchFile(
          path: 'attachments/another.jpg',
          size: 52521,
          mtimeMs: 3,
        ),
      ],
      uriFor: uriFor,
      channelId: 'c',
      userId: 'u',
      userName: '我',
    );
    expect(extra.map((message) => message.metadata?['name']), ['another.jpg']);
  });

  test('百分号编码的袋子地址和目录里的原名算同一份', () {
    final extra = messagesForUnreferencedPouchFiles(
      existing: [
        user(
          '看图',
          metadata: {
            'attachments': [
              {
                'pouch_uri':
                    'pouch://pouch-1/agent:a:session:s/attachments/%E6%88%AA%E5%9B%BE.jpg',
                'file_name': '截图.jpg',
                'type': 'image',
              },
            ],
          },
        ),
      ],
      files: [
        const SessionPouchFile(
          path: 'attachments/截图.jpg',
          size: 10,
          mtimeMs: 1,
        ),
      ],
      uriFor: uriFor,
      channelId: 'c',
      userId: 'u',
      userName: '我',
    );
    expect(extra, isEmpty);
  });

  test('中文文件名不会合成同一条气泡', () {
    final extra = messagesForUnreferencedPouchFiles(
      existing: const [],
      files: const [
        SessionPouchFile(path: 'attachments/截图.jpg', size: 1, mtimeMs: 1),
        SessionPouchFile(path: 'attachments/照片.jpg', size: 2, mtimeMs: 2),
      ],
      uriFor: uriFor,
      channelId: 'c',
      userId: 'u',
      userName: '我',
    );
    expect(extra, hasLength(2));
    expect(extra[0].id, isNot(extra[1].id));
  });

  test('还有更早消息时，不把窗口之前的图片补进来', () {
    final extra = messagesForUnreferencedPouchFiles(
      existing: const [],
      files: [shot],
      uriFor: uriFor,
      channelId: 'c',
      userId: 'u',
      userName: '我',
      oldestIncludedMs: shot.mtimeMs + 1,
    );
    expect(extra, isEmpty);
  });

  test('正文里的袋子地址也算已经引用', () {
    final extra = messagesForUnreferencedPouchFiles(
      existing: [
        user('[scaled_10250.jpg](${uriFor(linked.path)})'),
      ],
      files: [linked],
      uriFor: uriFor,
      channelId: 'c',
      userId: 'u',
      userName: '我',
    );
    expect(extra, isEmpty);
  });
}
