import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/flow_models.dart';
import 'package:shepaw/peer/services/hub_tasks.dart';
import 'package:shepaw/peer/services/peer_connection.dart';

void main() {
  test('HubTask 解析来源、执行方和结果', () {
    final task = HubTask.fromJson({
      'id': 'tsk_1',
      'brief': '跑测试',
      'status': 'done',
      'origin': {
        'channel_id': 'dm_a',
        'kind': 'dm',
        'starter_peer': 'phone',
      },
      'executor': {
        'kind': 'agent',
        'id': 'claude',
        'name': 'Claude',
        'run_id': '',
      },
      'result': {'summary': '全部通过', 'ref': 'msg:1'},
      'parent_task': 'tsk_0',
      'created_ms': 1,
      'done_ms': 2,
    })!;
    expect(task.id, 'tsk_1');
    expect(task.channelId, 'dm_a');
    expect(task.executorKind, 'agent');
    expect(task.executorName, 'Claude');
    expect(task.summary, '全部通过');
    expect(task.parentTask, 'tsk_0');
    expect(task.running, isFalse);
  });

  test('HubTasks 帧形状与主机一致', () {
    expect(
        HubTasks.listFrame(status: 'done', limit: 5, before: '1:tsk')['type'],
        'task_list_req');
    expect(HubTasks.listFrame(status: 'done')['status'], 'done');
    expect(HubTasks.getFrame('tsk_1')['task_id'], 'tsk_1');
    expect(HubTasks.cancelFrame('tsk_1')['type'], 'task_cancel_req');
  });

  test('委派账本的请求与回帧都走 control 流', () {
    // 回帧不在白名单里会被静默丢掉，HubTasks._request 等 10 秒超时，
    // 「交出去的活」看板便一直报「主机没有回应」。三个回帧类型出自主机
    // crates/api/src/she_tasks.rs，改协议时要同步这里和白名单。
    for (final type in [
      HubTasks.listFrame()['type'],
      HubTasks.getFrame('tsk_1')['type'],
      HubTasks.cancelFrame('tsk_1')['type'],
      'task_list_resp',
      'task_get_resp',
      'task_cancel_resp',
    ]) {
      expect(PeerConnection.isControlFrameType(type), isTrue, reason: '$type');
    }
  });

  test('FlowSummary 解析作者与归档', () {
    final flows = FlowSummary.listFromResponse({
      'success': true,
      'flows': [
        {
          'name': 'weekly',
          'latest': 3,
          'updated_by': 'hub',
          'author': {
            'kind': 'agent',
            'by': 'she-builtin-agent-001',
            'by_name': '惜宝',
          },
          'archived': true,
        },
      ],
    })!;
    expect(flows.single.authorKind, 'agent');
    expect(flows.single.authorName, '惜宝');
    expect(flows.single.archived, isTrue);
  });
}
