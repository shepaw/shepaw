import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/card_status.dart';
import 'package:shepaw/peer/peer_approval_payload.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';

import '../storage/test_harness.dart';

/// 卡片有效性查询与提交回执：这两条是「打开会话查一次 / 15 秒复查」
/// 以及「主机拒收时不标已答」的协议底座。
///
/// 同一 isolate 内共用 `PeerAgentClientService.instance`：用例结束要清在途回合
/// 和卡片账簿，并发提交用例也不再用墙钟定时器跟 `pumpEventQueue()` 赛跑。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(StorageTestHarness.init);

  const channelId = 'dm_remote-agent_user_1';
  final svc = PeerAgentClientService.instance;
  final touchedApprovals = <String>{};

  tearDown(() async {
    svc.debugSendControlOverride = null;
    svc.debugExpectCardAck = false;
    svc.debugExpectCardStatus = false;
    svc.debugCardStatusTimeout = const Duration(seconds: 5);
    for (final approvalId in touchedApprovals) {
      svc.debugInjectControlForTest(
        'agent_interaction_closed',
        {'approval_id': approvalId, 'reason': 'timeout'},
        peerId: 'peer-1',
      );
    }
    touchedApprovals.clear();
    svc.debugClearPendingForTest();
    await pumpEventQueue();
  });

  Map<String, dynamic> formFrame(String requestId, String approvalId) => {
        'request_id': requestId,
        'approval_id': approvalId,
        'agent_id': 'remote-agent',
        'channel_id': channelId,
        'title': '选一个',
        'fields': [
          {
            'field_id': 'question_0',
            'type': 'text_input',
            'label': '选哪个',
          }
        ],
      };

  test('按 request_id 收状态回包，alive / 跨端回答 / gone 都能区分', () async {
    svc.debugExpectCardStatus = true;
    final sent = <Map<String, dynamic>>[];
    svc.debugSendControlOverride = (peerId, json) async {
      sent.add(json);
      if (json['type'] == 'agent_card_status_req') {
        svc.debugInjectControlForTest(
          'agent_card_status_resp',
          {
            'type': 'agent_card_status_resp',
            'request_id': json['request_id'],
            'channel_id': json['channel_id'],
            'cards': [
              {'id': 'c-alive', 'state': 'alive'},
              {'id': 'c-answered', 'state': 'answered_elsewhere'},
              {'id': 'c-gone', 'state': 'gone'},
              {'id': 'ix-1', 'state': 'answered_elsewhere'},
            ],
          },
          peerId: peerId,
        );
      }
      return true;
    };

    final entries = await svc.checkCardStatus(
      peerId: 'peer-1',
      channelId: channelId,
      cardIds: const ['c-alive', 'c-answered', 'c-gone'],
      interactionIds: const ['ix-1'],
    );

    expect(sent, hasLength(1));
    expect(sent.single['type'], 'agent_card_status_req');
    expect(sent.single['channel_id'], channelId);
    expect(sent.single['card_ids'], ['c-alive', 'c-answered', 'c-gone']);
    expect(entries, hasLength(4));
    expect(entries[0].isAlive, isTrue);
    expect(entries[1].isAnsweredElsewhere, isTrue);
    expect(entries[2].isGone, isTrue);
    expect(entries[3].isAnsweredElsewhere, isTrue);
  });

  test('没有回包时返回空列表（不能因为网络抖动删卡片）', () async {
    svc.debugExpectCardStatus = true;
    svc.debugCardStatusTimeout = const Duration(milliseconds: 30);
    svc.debugSendControlOverride = (_, __) async => true;
    final entries = await svc.checkCardStatus(
      peerId: 'peer-1',
      channelId: channelId,
      cardIds: const ['c-1'],
    );
    expect(entries, isEmpty);
  });

  test('主机回 ok=false 时 submitForm 抛错，卡片不会被标成已答', () async {
    const requestId = 'req-card-ack';
    const approvalId = 'ack-rejected';
    touchedApprovals.add(approvalId);
    final turn = svc.debugSeedPendingTurn(
      requestId: requestId,
      peerId: 'peer-1',
      channelId: channelId,
    );
    turn.then((_) {}, onError: (_) {});
    svc.attachPendingHandlers(requestId, onForm: (_) {});
    addTearDown(() => svc.cancelInflightTurnsForChannel(channelId));

    svc.debugInjectControlForTest(
      'agent_form_req',
      formFrame(requestId, approvalId),
      peerId: 'peer-1',
    );
    await pumpEventQueue();

    svc.debugExpectCardAck = true;
    svc.debugSendControlOverride = (peerId, json) async {
      if (json['type'] == 'agent_form_resp') {
        expect(json['channel_id'], channelId);
        svc.debugInjectControlForTest(
          'agent_card_resp_ack',
          {
            'type': 'agent_card_resp_ack',
            'approval_id': json['approval_id'],
            'ok': false,
            'reason': 'session_mismatch',
          },
          peerId: peerId,
        );
      }
      return true;
    };

    await expectLater(
      svc.submitForm(
        peerId: 'peer-1',
        approvalId: approvalId,
        values: const {'question_0': '选 A'},
        hostChannelId: channelId,
      ),
      throwsA(isA<PeerCardRejectedException>()),
    );
  });

  test('终态拒收按「已失效」处理，不会被通用回滚复活', () {
    expect(
      PeerApprovalExpiredException.matches(
        const PeerCardRejectedException('expired'),
      ),
      isTrue,
    );
    expect(
      PeerApprovalExpiredException.matches(
        const PeerCardRejectedException('answered_elsewhere'),
      ),
      isTrue,
    );
    // 跨会话 / 答案没送达到不是终态：卡还活着，应该能回滚重试。
    expect(
      PeerApprovalExpiredException.matches(
        const PeerCardRejectedException('session_mismatch'),
      ),
      isFalse,
    );
    expect(
      PeerApprovalExpiredException.matches(
        const PeerCardRejectedException('answer_pending'),
      ),
      isFalse,
    );
  });

  test('同一张卡并发提交时两个等待位都收到同一条回执', () async {
    const requestId = 'req-card-ack-double';
    const approvalId = 'ack-double';
    touchedApprovals.add(approvalId);

    // 不造在途回合，改走孤儿卡路径：避免 pending / frame 频道不一致，
    // 也避免 unawaited 的孤儿卡发布在单例里留下跨用例状态。
    svc.debugInjectControlForTest(
      'agent_form_req',
      formFrame(requestId, approvalId),
      peerId: 'peer-1',
    );
    await pumpEventQueue();
    expect(
      svc.debugIsOrphanFormBuffered(approvalId),
      isTrue,
      reason: '两次 submitForm 都必须认得这张卡',
    );

    svc.debugExpectCardAck = true;
    var responses = 0;
    var ackSent = false;
    svc.debugSendControlOverride = (peerId, json) async {
      if (json['type'] == 'agent_form_resp') {
        responses++;
        expect(json['approval_id'], approvalId);
        expect(json['channel_id'], channelId);
        if (responses == 2 && !ackSent) {
          // 第二条发帧证明两个 ack 等待位都已登记，同步放行一条回执。
          // 不用 Future.delayed：异常处理器必须在任何 await 之前就挂好。
          ackSent = true;
          svc.debugInjectControlForTest(
            'agent_card_resp_ack',
            {
              'approval_id': approvalId,
              'ok': false,
              'reason': 'session_mismatch',
            },
            peerId: peerId,
          );
        }
      }
      return true;
    };

    final first = svc.submitForm(
      peerId: 'peer-1',
      approvalId: approvalId,
      values: const {'question_0': '选 A'},
      hostChannelId: channelId,
    );
    final second = svc.submitForm(
      peerId: 'peer-1',
      approvalId: approvalId,
      values: const {'question_0': '选 B'},
      hostChannelId: channelId,
    );
    final rejected = throwsA(
      isA<PeerCardRejectedException>()
          .having((e) => e.reason, 'reason', 'session_mismatch'),
    );
    final firstCheck = expectLater(first, rejected);
    final secondCheck = expectLater(second, rejected);

    await firstCheck;
    await secondCheck;
    expect(responses, 2, reason: '两次提交都要真的走到发帧');
    expect(ackSent, isTrue, reason: '一条回执要解掉两个等待位');
  });
}
