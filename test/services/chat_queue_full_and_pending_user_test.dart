import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/pouch_turn_relay.dart';
import 'package:shepaw/peer/services/hub_event_client.dart';
import 'package:shepaw/peer/services/session_runtime_mirror.dart';
import 'package:shepaw/service_locator.dart' show getIt;
import 'package:shepaw/services/chat_service.dart';
import 'package:shepaw/services/messaging/agent_messaging_service.dart';
import 'package:shepaw/services/task/task_models.dart';

/// 队列满拒收的识别（不写系统错误气泡）、pending 用户行正文覆盖规则，
/// 以及竞态 queued 时 ActiveTask 槽位的暂存 / 还原。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('isQueueFullRejection', () {
    test('relay 抛出的 QueueFullException 一律识别', () {
      expect(
        isQueueFullRejection(const QueueFullException('主机会话队列已满')),
        isTrue,
      );
    });

    test('旧链路只留 code 字段时也识别（显式 code，不按文案猜）', () {
      expect(
        isQueueFullRejection(<String, dynamic>{'code': 'queue_full'}),
        isTrue,
      );
      expect(
        isQueueFullRejection(const _CodedError('queue_full')),
        isTrue,
      );
      expect(
        isQueueFullRejection(
          StateError("agent_error{'code': 'queue_full', 'message': '50 条'}"),
        ),
        isTrue,
      );
      expect(
        isQueueFullRejection(StateError('{"code":"queue_full"}')),
        isTrue,
      );
    });

    test('普通错误 / 用户正文里的「队列已满」不误判', () {
      expect(isQueueFullRejection(StateError('queue_full')), isFalse);
      expect(isQueueFullRejection(Exception('主机会话队列已满')), isFalse);
      expect(isQueueFullRejection(Exception('排队已达上限（50 条）')), isFalse);
      expect(
          isQueueFullRejection(Exception('MAX_PENDING_PER_SESSION')), isFalse);
      // 真实误报形态：用户自己发的文本被塞进普通异常 message 里。
      expect(
        isQueueFullRejection(StateError('发送失败：用户问「队列已满怎么办」')),
        isFalse,
      );
      expect(isQueueFullRejection(StateError('无法把回合交给储物袋主机')), isFalse);
      expect(isQueueFullRejection(Exception('主机正忙，请稍后重试')), isFalse);
    });
  });

  group('isPendingHostUserRow', () {
    Map<String, dynamic> row(String metadata) => <String, dynamic>{
          'id': 'u1',
          'metadata': metadata,
        };

    test('activateTurnUi 写的 pending 标记允许主机覆盖正文', () {
      expect(
        isPendingHostUserRow(row('{"$pendingHostUserContentMetaKey":true}')),
        isTrue,
      );
      // 内存里还没序列化成 JSON 的行也要认。
      expect(
        isPendingHostUserRow(<String, dynamic>{
          'id': 'u1',
          'metadata': <String, dynamic>{
            pendingHostUserContentMetaKey: true,
            'attachments': <dynamic>[],
          },
        }),
        isTrue,
      );
    });

    test('旧版 pending / optimistic 标记兼容', () {
      expect(isPendingHostUserRow(row('{"pending":true}')), isTrue);
      expect(isPendingHostUserRow(row('{"optimistic":true}')), isTrue);
    });

    test('覆盖后标记消费、普通用户行与坏 metadata 都不参与覆盖', () {
      expect(
        isPendingHostUserRow(row('{"$pendingHostUserContentMetaKey":false}')),
        isFalse,
      );
      expect(isPendingHostUserRow(row('{"device_id":"d1"}')), isFalse);
      expect(isPendingHostUserRow(row('not-json')), isFalse);
      expect(isPendingHostUserRow(<String, dynamic>{'id': 'u1'}), isFalse);
      expect(isPendingHostUserRow(null), isFalse);
    });
  });

  group('queue_ack 的权威快照收敛', () {
    test('线上帧经 relay 解析出 accepted/changed/removed 并落地权威快照', () async {
      // 不再手搓 QueueMutationAck 再把自己的字段抄回帧里自证。ACK 全部由
      // 真实 `relay.mutateQueue` + `onEvent` 解析出来；removed 门控本地等待
      // 与撤回草稿的行为由 test/controllers/chat_queue_send_path_test.dart 的
      // 'queue_ack not_found 不解开本地等待，ok+affectedIds 才解开'、
      // '老主机 queue_ok 释放本地等待但不回填草稿，v2 ok 才回填' 覆盖。
      final mirror = SessionRuntimeMirror();
      final registeredMirror = !getIt.isRegistered<SessionRuntimeMirror>();
      if (registeredMirror) {
        getIt.registerSingleton<SessionRuntimeMirror>(mirror);
        addTearDown(() => getIt.unregister<SessionRuntimeMirror>());
      }
      final active = registeredMirror ? mirror : getIt<SessionRuntimeMirror>();
      final relay = PouchTurnRelay.instance;
      relay.resetForPouchSwitch();
      addTearDown(() {
        relay.debugSendControlOverride = null;
        relay.resetForPouchSwitch();
      });

      Map<String, dynamic> authoritative(int revision) => <String, dynamic>{
            'session_key': 'queue_ack_effect',
            'revision': revision,
            'state': 'idle',
            'turn_id': '',
            'peer_id': 'peer-x',
            'queue': <Map<String, dynamic>>[
              <String, dynamic>{
                'request_id': 'q1',
                'position': 1,
                'preview': '排队',
                'content': '排队全文',
              },
            ],
            'at': 1000 + revision,
            'hub_id': 'hub-test',
          };

      Future<QueueMutationAck> ackFromWire(
        String status,
        int revision,
        List<String> affectedIds,
      ) {
        relay.debugSendControlOverride = (peerId, frame) async {
          scheduleMicrotask(() => relay.onEvent(<String, dynamic>{
                'request_id': frame['request_id'],
                'kind': 'queue_ack',
                'status': status,
                'affected_ids': affectedIds,
                'snapshot': authoritative(revision),
              }));
          return true;
        };
        return relay.mutateQueue(
          hostPeerId: 'peer-x',
          channelId: 'queue_ack_effect',
          op: 'remove',
          itemId: 'q1',
          itemIds: <String>['q1'],
        );
      }

      // status → accepted / changed / removed。
      final expectations = <String, List<bool>>{
        'already_started': <bool>[true, false, false],
        'not_found': <bool>[true, false, false],
        'noop': <bool>[true, false, false],
        'ok': <bool>[true, true, true],
      };
      var revision = 0;
      for (final entry in expectations.entries) {
        final expected = entry.value;
        final ack = await ackFromWire(
          entry.key,
          ++revision,
          entry.key == 'ok' ? <String>['q1'] : <String>[],
        );
        expect(ack.status, entry.key);
        expect(ack.accepted, expected[0], reason: '${entry.key}: accepted');
        expect(ack.changed, expected[1], reason: '${entry.key}: changed');
        expect(ack.removed, expected[2], reason: '${entry.key}: removed');
      }

      // 真实副作用：随帧权威快照只能经 onEvent 落到镜像（不是 ack 字段自证）。
      expect(active.stateFor('queue_ack_effect').revision, 4);
      expect(active.stateFor('queue_ack_effect').queue.single.requestId, 'q1');
    });
  });

  group('竞态 queued 的 ActiveTask 暂存 / 还原', () {
    final chat = ChatService();

    ActiveTask task(String id) => ActiveTask(
          taskId: 'task-$id',
          agentId: 'a1',
          agentName: 'A1',
          channelId: 'ch-stash',
          userMessageId: id,
          userId: 'u',
          userName: 'U',
        );

    setUp(() {
      chat.debugClearActiveTasks();
      chat.debugReleaseForegroundTask = null;
    });

    tearDown(() {
      chat.debugClearActiveTasks();
      chat.debugReleaseForegroundTask = null;
    });

    test('queued 时把 Q 挂起并还原 P，出队后按 userMessageId 精确提回 Q', () {
      final p = task('p1');
      final q = task('q1');
      var releases = 0;
      chat.debugReleaseForegroundTask = (_) => releases++;
      chat.debugRegisterActiveTask('ch-stash', p);

      chat.stashActiveDmTask('ch-stash', userMessageId: 'q1');
      // 乐观发送登记 Q 顶掉 P。
      chat.debugRegisterActiveTask('ch-stash', q);
      expect(identical(chat.getActiveTask('ch-stash'), q), isTrue);

      chat.deferQueuedAndRestoreActiveDmTask('ch-stash', userMessageId: 'q1');
      expect(
        identical(chat.getActiveTask('ch-stash'), p),
        isTrue,
        reason: 'Stop 必须指向仍在跑的 P',
      );
      expect(releases, 0, reason: '换归属表不能动前台引用计数');

      chat.activateDeferredDmTask('ch-stash', userMessageId: 'q1');
      expect(
        identical(chat.getActiveTask('ch-stash'), q),
        isTrue,
        reason: 'Q 真正开跑后接管槽位',
      );
    });

    test('队列拒收只还原上一轮，不把被拒的回合挂进排队表', () {
      final p = task('p2');
      final q = task('q2');
      chat.debugRegisterActiveTask('ch-stash', p);
      chat.stashActiveDmTask('ch-stash', userMessageId: 'q2');
      chat.debugRegisterActiveTask('ch-stash', q);

      chat.restoreStashedActiveDmTask('ch-stash', userMessageId: 'q2');
      expect(identical(chat.getActiveTask('ch-stash'), p), isTrue);

      // 没有可激活的挂起任务：下一回合不能误把 Q 提成当前任务。
      chat.activateDeferredDmTask('ch-stash', userMessageId: 'q2');
      expect(identical(chat.getActiveTask('ch-stash'), p), isTrue);
    });

    test('没有 queued 分支时丢弃暂存，不泄漏任务引用', () {
      final p = task('p3');
      chat.debugRegisterActiveTask('ch-stash', p);
      chat.stashActiveDmTask('ch-stash', userMessageId: 'q3');
      chat.discardStashedActiveDmTask('ch-stash', userMessageId: 'q3');
      chat.restoreStashedActiveDmTask('ch-stash', userMessageId: 'q3');
      expect(identical(chat.getActiveTask('ch-stash'), p), isTrue);
    });

    test('服务层会无条件还原 previous：控制器必须守卫更新的当前任务', () {
      final p = task('p4');
      final r = task('r4');
      chat.debugRegisterActiveTask('ch-stash', p);
      chat.stashActiveDmTask('ch-stash', userMessageId: 'q4');
      chat.debugRegisterActiveTask('ch-stash', r);
      expect(identical(chat.getActiveTask('ch-stash'), r), isTrue);

      chat.deferQueuedAndRestoreActiveDmTask('ch-stash', userMessageId: 'q4');
      expect(
        identical(chat.getActiveTask('ch-stash'), p),
        isTrue,
        reason: '服务层不改；控制器必须按 current.userMessageId 跳过这次调用',
      );
    });
  });
}

class _CodedError {
  const _CodedError(this.code);
  final String code;

  @override
  String toString() => 'coded error';
}
