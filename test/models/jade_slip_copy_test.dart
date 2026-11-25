import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/models/jade_slip_copy.dart';

JadeSlip _blank() => const JadeSlip(
      id: 'slip-1',
      title: '修好登录超时',
      deviceId: 'aaaaaaaaaaaaaaaa',
      createdAt: 1700000000000,
      updatedAt: 1700000001000,
    );

void main() {
  test('完整信息同时带身份、报错线索和执行提示', () {
    final slip = _blank().copyWith(
      status: JadeSlipStatus.blocked,
      priority: JadeSlipPriority.high,
      goal: '复现并修复登录超时',
      body: '报错：ETIMEDOUT',
      tags: const ['登录', '线上'],
      flowStatus: 'blocked',
      executorKind: JadeSlipExecutorKind.flow,
      flowBinding: const JadeSlipFlowBinding(
        scope: 'group:g1',
        name: '发布流程',
        revision: 3,
        inputs: {'branch': 'main'},
        bindings: {'dev': 'agent-1'},
      ),
      flowRuns: const [
        JadeSlipFlowRun(
          runId: 'run-1',
          startedAt: 1700000002000,
          status: 'failed',
          hostId: 'host-1',
        ),
      ],
      events: const [
        JadeSlipEvent(
          id: 'e1',
          kind: 'flow_run',
          actorName: '工作流',
          text: '工作流运行失败：ETIMEDOUT at step impl',
          createdAt: 1700000003000,
        ),
      ],
      items: const [
        JadeSlipItem(
          id: 'i1',
          text: '定位超时',
          blockedReason: '等主机回日志',
          returnReason: '证据不足',
        ),
      ],
      attachments: const [
        JadeSlipAttachment(id: 'a1', name: 'hub.log', path: 'slip-1/files/hub.log'),
      ],
    );

    final text = buildJadeSlipCopyText(
      slip,
      recordUri: 'pouch://p1/slip:slip-1/slip.json',
      attachmentUris: const {
        'a1': 'pouch://p1/slip:slip-1/files/hub.log',
      },
    );

    // 身份与地址：贴给 Agent 也能自己定位这条玉简。
    expect(text, contains('标题：修好登录超时'));
    expect(text, contains('玉简 ID：slip-1'));
    expect(text, contains('pouch://p1/slip:slip-1/slip.json'));
    expect(text, contains('状态：blocked / 优先级：high / 执行者：flow'));
    expect(text, contains('flow_status：blocked'));
    expect(text, contains('标签：登录、线上'));

    // 报错线索：绑定、运行、动态、异常项都要在，并告诉人去哪里补全文报错。
    expect(text, contains('工作流绑定：group:g1/发布流程@3'));
    expect(text, contains('inputs：branch=main'));
    expect(text, contains('run_id=run-1 status=failed'));
    expect(text, contains('失败 / 取消的运行：run-1(failed)'));
    expect(text, contains('完整报错请到玉简的'));
    expect(text, contains('工作流运行失败：ETIMEDOUT at step impl'));
    expect(text, contains('item=i1：blocked=等主机回日志 / returned=证据不足'));

    // 执行提示：和「执行」入口派发给 Agent 的提示同源。
    expect(text, contains('请 shepaw slip get --id slip-1 现读'));
    expect(text, contains('shepaw slip item --id slip-1'));
    expect(text, contains('复现并修复登录超时'));
    expect(text, contains('pouch://p1/slip:slip-1/files/hub.log'));

    // 原始记录兜底，字段一个不少。
    expect(text, contains('--- 原始记录（JSON） ---'));
    expect(text, contains('"kind": "jade_slip"'));
    expect(text, contains('"body": "报错：ETIMEDOUT"'));
  });

  test('空玉简也能复制，地址取不到时降级', () {
    final text = buildJadeSlipCopyText(_blank());

    expect(text, contains('玉简 ID：slip-1'));
    expect(text, contains('--- 原始记录（JSON） ---'));
    expect(text, contains('--- 交给 Agent 执行 ---'));
    expect(text, isNot(contains('记录地址：')));
    expect(text, isNot(contains('工作流运行（')));
  });

  test('人读的动态摘要只列最近 N 条，原始 JSON 仍保留全量', () {
    final slip = _blank().copyWith(
      events: [
        for (var i = 0; i < 25; i++)
          JadeSlipEvent(
            id: 'e$i',
            kind: 'comment',
            text: '第 $i 条动态',
            createdAt: 1700000000000 + i,
          ),
      ],
    );

    final text = buildJadeSlipCopyText(slip, maxEvents: 5);

    expect(text, contains('最近动态（5/25 条）'));
    expect(text, contains('第 24 条动态'));
    final readable = text.split('--- 原始记录（JSON） ---').first;
    expect(readable, isNot(contains('第 0 条动态')));
    expect(text, contains('"text": "第 0 条动态"'));
  });

  test('原始 JSON 菜单项与落盘格式一致，且和完整信息里嵌的那段同源', () {
    final slip = _blank().copyWith(goal: '目标');
    expect(
      buildJadeSlipCopyJson(slip),
      const JsonEncoder.withIndent('  ').convert(slip.toJson()),
    );
    final embedded = buildJadeSlipCopyText(slip)
        .split('--- 原始记录（JSON） ---')
        .last
        .trim();
    expect(embedded, buildJadeSlipCopyJson(slip));
  });

  test('每次都标明是编辑页快照，不靠状态位猜有没有未落盘编辑', () {
    for (final text in [
      buildJadeSlipCopyText(_blank()),
      buildJadeSlipCopyText(_blank().copyWith(body: '刚敲进去的')),
    ]) {
      expect(text, contains('玉简快照'));
      expect(text, contains('尚未落盘'));
      expect(text, contains('主机上的 slip.json 可能不同'));
    }
  });

  test('执行提示和「执行」入口一致，只列待办；全量清单仍在 JSON 里', () {
    final slip = _blank().copyWith(
      items: const [
        JadeSlipItem(
            id: 'done', text: '已完成的一项', state: JadeSlipItemState.accepted),
        JadeSlipItem(id: 'open', text: '还没做的一项'),
      ],
    );

    final text = buildJadeSlipCopyText(slip);
    final execution = text
        .split('--- 交给 Agent 执行 ---')
        .last
        .split('--- 原始记录（JSON） ---')
        .first;
    expect(execution, contains('checklist（待办 1/2 项'));
    expect(execution, contains('还没做的一项'));
    expect(execution, isNot(contains('已完成的一项')));
    expect(text, contains('"text": "已完成的一项"'));
  });

  test('失败 / 取消的运行全部列给 Agent，不点名唯一该看的那次', () {
    final slip = _blank().copyWith(
      executorKind: JadeSlipExecutorKind.flow,
      flowBinding: const JadeSlipFlowBinding(scope: 'lib', name: '发布流程'),
      flowRuns: const [
        JadeSlipFlowRun(runId: 'run-failed', status: 'failed', startedAt: 1),
        JadeSlipFlowRun(
            runId: 'run-cancelled', status: 'cancelled', startedAt: 2),
        JadeSlipFlowRun(runId: 'run-ok', status: 'succeeded', startedAt: 3),
      ],
    );

    final text = buildJadeSlipCopyText(slip);
    expect(text, contains('run-failed(failed)'));
    expect(text, contains('run-cancelled(cancelled)'));
    expect(text, isNot(contains('完整报错以 run_id=')));
    // toAgentPrompt 仍会写 latest_flow_run，但不与排查段冲突。
    expect(text, contains('latest_flow_run: run-ok succeeded'));
  });

  test('只有成功的运行时不让 Agent 去成功的一跑里找报错', () {
    final slip = _blank().copyWith(
      flowRuns: const [
        JadeSlipFlowRun(runId: 'run-ok', status: 'succeeded', startedAt: 2),
      ],
    );

    final text = buildJadeSlipCopyText(slip);
    expect(text, contains('没有失败 / 取消的运行记录'));
    expect(text, isNot(contains('完整报错以 run_id=run-ok')));
  });

  test('时间戳是带 Z 的 UTC，能和 hub.log 对齐', () {
    final text = buildJadeSlipCopyText(_blank());
    expect(text, contains('创建：2023-11-14T22:13:20.000Z'));
  });

  test('maxEvents 非正数也至少列一条，计数不会变成负数', () {
    final slip = _blank().copyWith(
      events: const [
        JadeSlipEvent(id: 'e1', kind: 'comment', text: '第一条', createdAt: 1),
        JadeSlipEvent(id: 'e2', kind: 'comment', text: '第二条', createdAt: 2),
      ],
    );

    final text = buildJadeSlipCopyText(slip, maxEvents: -1);
    expect(text, contains('最近动态（1/2 条）'));
    expect(text, contains('第二条'));
    expect(text, isNot(contains('最近动态（-1')));
  });
}
