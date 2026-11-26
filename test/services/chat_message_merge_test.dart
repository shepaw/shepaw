import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/message.dart';
import 'package:shepaw/services/chat_service.dart';

void main() {
  Message text(String id, String content, int at) {
    return Message(
      id: id,
      from: MessageFrom(id: 'u', type: 'user', name: '我'),
      type: MessageType.text,
      content: content,
      timestampMs: at,
    );
  }

  test('主机没有记录时保留本机聊天', () {
    final local = [text('m1', '你好', 1), text('m2', '在', 2)];
    expect(mergeHostAndLocalMessages(local, const []), local);
  });

  test('同一回合在两边各写一行时只留本机', () {
    Message line(String id, String who, String content, int at) {
      return Message(
        id: id,
        from: MessageFrom(id: who, type: who == 'u' ? 'user' : 'agent', name: who),
        type: MessageType.text,
        content: content,
        timestampMs: at,
      );
    }

    final local = [line('local-u', 'u', 'nihao', 1000), line('local-a', 'she', '你好', 3000)];
    final host = [line('host-u', 'u', 'nihao', 1000), line('host-a', 'she', '你好', 1100)];
    final merged = mergeHostAndLocalMessages(local, host);
    expect(merged.map((message) => message.id), ['local-u', 'local-a']);
  });

  test('提问和回复同一个时间戳时，回复不会排到提问上面', () {
    Message line(String id, String type, int at) {
      return Message(
        id: id,
        from: MessageFrom(id: type, type: type, name: type),
        type: MessageType.text,
        content: id,
        timestampMs: at,
      );
    }

    // 超过 32 条，List.sort 不再走插入排序，平局的先后会被打乱。
    final local = [
      for (var i = 0; i < 60; i++) ...[
        line('u$i', 'user', i * 1000),
        line('a$i', 'agent', i * 1000),
      ],
    ];
    final host = [line('extra', 'agent', 999999)];
    final merged = mergeHostAndLocalMessages(local, host);
    expect(
      merged.map((message) => message.id),
      [...local.map((message) => message.id), 'extra'],
    );
  });

  test('同一条消息不重复，主机上多出来的接在后面', () {
    final local = [text('m1', '你好', 1)];
    final host = [text('m1', '你好', 1), text('m3', '新的', 3)];
    final merged = mergeHostAndLocalMessages(local, host);
    expect(merged.map((message) => message.id), ['m1', 'm3']);
  });

  test('主机回放丢掉附件引用时，留下本机已经记下的', () {
    final refs = [
      {
        'pouch_uri': 'pouch://pouch-1/agent:a1:session:s1/attachments/shot.jpg',
        'file_name': 'shot.jpg',
        'type': 'image',
        'size': 12,
      },
    ];
    final local = Message(
      id: 'm1',
      from: MessageFrom(id: 'u', type: 'user', name: '我'),
      type: MessageType.text,
      content: '看这张',
      timestampMs: 1,
      metadata: {'attachments': refs, 'client_device_form': 'mobile'},
    );
    final host = Message(
      id: 'm1',
      from: MessageFrom(id: 'u', type: 'user', name: '我'),
      type: MessageType.text,
      content: '看这张',
      timestampMs: 1,
    );
    final merged = mergeHostAndLocalMessages([local], [host]);
    expect(merged, hasLength(1));
    expect(merged.single.metadata?['attachments'], refs);
  });
}
