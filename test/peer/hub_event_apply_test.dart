import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/hub_event_apply.dart';

HubEvent event(int seq, [String kind = 'message.created']) {
  return HubEvent(
    seq: seq,
    kind: kind,
    channelId: 'dm',
    agentId: 'she',
    origin: 'hub',
    data: const {'id': 'm'},
  );
}

void main() {
  test('序号连续就收下，重复丢掉，中间缺了要补', () {
    expect(cursorStep(0, 1), HubCursorStep.apply);
    expect(cursorStep(4, 5), HubCursorStep.apply);
    expect(cursorStep(5, 5), HubCursorStep.duplicate);
    expect(cursorStep(5, 8), HubCursorStep.gap);
  });

  test('重置后游标跳到这页最后一条', () {
    final page = HubSyncPage(
      events: [event(4), event(5)],
      headSeq: 5,
      reset: true,
    );
    expect(cursorAfterPage(9, page), 5);
    expect(syncCaughtUp(5, 5), isTrue);
    expect(syncCaughtUp(4, 5), isFalse);
  });

  test('正常一页只前进连续的序号', () {
    final page = HubSyncPage(
      events: [event(2), event(3)],
      headSeq: 3,
      reset: false,
    );
    expect(cursorAfterPage(1, page), 3);
  });

  test('同步响应和消息去重', () {
    final page = HubSyncPage.parse({
      'head_seq': 2,
      'reset': false,
      'events': [
        {
          'seq': 2,
          'kind': 'message.created',
          'channel_id': 'dm',
          'data': {'id': 'm2'},
        },
      ],
    });
    expect(page?.events.single.seq, 2);
    expect(page?.headSeq, 2);
    expect(shouldInsertMessage(false), isTrue);
    expect(shouldInsertMessage(true), isFalse);
    expect(liveTurnPlaceholderId('t1'), 'hub-live-t1');
  });

  group('shouldReplaceHubContent', () {
    bool replace({
      required int existingLength,
      required int incomingLength,
      int? existingSeq,
      int? incomingSeq,
      required bool finalSnapshot,
    }) =>
        shouldReplaceHubContent(
          existingLength: existingLength,
          incomingLength: incomingLength,
          existingSeq: existingSeq,
          incomingSeq: incomingSeq,
          finalSnapshot: finalSnapshot,
        );

    test('终态行：新的一代取胜，哪怕正文更短（订正 / 脱敏）', () {
      expect(
        replace(
          existingLength: 500,
          incomingLength: 80,
          existingSeq: 10,
          incomingSeq: 11,
          finalSnapshot: true,
        ),
        isTrue,
      );
    });

    test('终态行：重置后回放的旧一代一律不收，哪怕更长', () {
      expect(
        replace(
          existingLength: 80,
          incomingLength: 5000,
          existingSeq: 100,
          incomingSeq: 3,
          finalSnapshot: true,
        ),
        isFalse,
      );
    });

    test('终态行：同一代重复事件不覆盖（更短的重复帧）', () {
      expect(
        replace(
          existingLength: 500,
          incomingLength: 80,
          existingSeq: 10,
          incomingSeq: 10,
          finalSnapshot: true,
        ),
        isFalse,
      );
    });

    test('durable 进度：新的一代但更短也不回退本机已出字正文', () {
      expect(
        replace(
          existingLength: 500,
          incomingLength: 80,
          existingSeq: 10,
          incomingSeq: 11,
          finalSnapshot: false,
        ),
        isFalse,
      );
      expect(
        replace(
          existingLength: 500,
          incomingLength: 800,
          existingSeq: 10,
          incomingSeq: 11,
          finalSnapshot: false,
        ),
        isTrue,
      );
    });

    test('durable 进度：旧一代更长的快照也不收', () {
      expect(
        replace(
          existingLength: 80,
          incomingLength: 5000,
          existingSeq: 100,
          incomingSeq: 3,
          finalSnapshot: false,
        ),
        isFalse,
      );
    });

    test('缺版本标记（老行 / 旧主机）退回长度口径', () {
      expect(
        replace(
          existingLength: 500,
          incomingLength: 80,
          finalSnapshot: true,
        ),
        isFalse,
      );
      expect(
        replace(
          existingLength: 80,
          incomingLength: 500,
          existingSeq: 10,
          finalSnapshot: true,
        ),
        isTrue,
      );
      expect(
        replace(
          existingLength: 80,
          incomingLength: 500,
          incomingSeq: 10,
          finalSnapshot: false,
        ),
        isTrue,
      );
    });
  });
}
