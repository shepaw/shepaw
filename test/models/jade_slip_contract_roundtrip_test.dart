import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/jade_slip.dart';

void main() {
  test('所有主机新契约字段 fromJson → toJson 原值保留', () {
    final raw = _fullContractJson();
    final slip = JadeSlip.fromJson(raw);

    // 整份 JSON 逐字段深比较：新增字段、审计字段、嵌套对象、未知字段都在。
    expect(slip.toJson(), raw);

    expect(slip.inputs.length, 2);
    expect(slip.inputs.first.name, 'design');
    expect(slip.inputs.first.version, 4);
    expect(slip.inputs.first.fromSlipId, 'slip-up');
    expect(slip.deliverables.length, 2);
    expect(slip.deliverables.first.kind, JadeSlipDeliverableKind.doc);
    expect(slip.deliverables.first.requiredByDefault, isTrue);
    expect(slip.deliverables.last.isRequired, isFalse);
    expect(slip.handoffs.length, 2);
    expect(slip.handoffs.first.wakeStatus, JadeSlipWakeStatus.sent);
    expect(slip.handoffs.first.wakeChannelId, 'chan-2');
    expect(slip.handoffs.first.inputs.first.fromSlipId, isNull);
    expect(slip.handoffs.last.inputs.single.isLegacy, isTrue);
    expect(slip.blockedBySlipIds, ['slip-a', 'slip-b']);
    expect(slip.blockedBySlipId, 'slip-a');
    expect(slip.allBlockedBySlipIds, ['slip-a', 'slip-b']);
    expect(slip.items.single.submissions.length, 2);
    expect(slip.items.single.submission!.contractVersion, 7);

    // 真正过一次 JSON 序列化（落盘就是这条路径）也不能丢字段。
    final stored =
        jsonDecode(jsonEncode(slip.toJson())) as Map<String, dynamic>;
    expect(JadeSlip.fromJson(stored).toJson(), raw);
  });

  test('空的可选字段不写占位键，旧记录仍可读', () {
    final raw = <String, dynamic>{
      'id': 'old',
      'title': '旧玉简',
      'status': 'open',
      'priority': 'none',
      'items': <Object>[],
      'device_id': 'dev',
      'created_at': 1,
      'updated_at': 2,
    };
    final out = JadeSlip.fromJson(raw).toJson();
    for (final key in const [
      'inputs',
      'deliverables',
      'handoffs',
      'blocked_by',
      'extra',
      'future_slip_field',
    ]) {
      expect(out.containsKey(key), isFalse, reason: key);
    }
    final itemOut = JadeSlipItem.fromJson(const {
      'id': 'i1',
      'text': 'x',
    }).toJson();
    for (final key in const [
      'submissions',
      'acted_by_role',
      'human_confirmed',
      'extra',
    ]) {
      expect(itemOut.containsKey(key), isFalse, reason: key);
    }
  });

  test('完全未知的未来字段经过 fromJson / copyWith / toJson 仍在', () {
    final raw = _fullContractJson()
      ..['future_host_only'] = <String, dynamic>{
        'nested': <Object>[
          1,
          <String, dynamic>{'deep': 'keep'},
        ],
        'null_value': null,
      };
    final slip = JadeSlip.fromJson(raw);
    final edited = slip.copyWith(title: '人改过的标题');
    final out = edited.toJson();

    expect(out['future_host_only'], raw['future_host_only']);
    expect(out['future_slip_field'], raw['future_slip_field']);
    expect(out['future_slip_flag'], raw['future_slip_flag']);
    // 嵌套对象里的未知字段（item / event / submission / evidence / handoff…）
    // 同样要活过一次编辑写回。
    final item = (out['items'] as List).first as Map<String, dynamic>;
    expect(item['item_future'], {'x': 1});
    final sub = item['submission'] as Map<String, dynamic>;
    expect(sub['submission_future'], ['keep']);
    final evidence = (sub['evidence'] as List).first as Map<String, dynamic>;
    expect(evidence['sub_future'], 'x');
    final event = (out['events'] as List).first as Map<String, dynamic>;
    expect(event['event_future'], isTrue);
    expect(event['action'], 'accept'); // 主机写的旧事件字段也不能被抹掉
    final handoff = (out['handoffs'] as List).first as Map<String, dynamic>;
    expect(handoff['handoff_future'], {
      'a': [1]
    });
    expect((out['flow_binding'] as Map)['binding_future'], isTrue);

    // copyWith 能显式清空 raw map，且清空后不留空占位。
    final cleared = edited.copyWith(clearExtra: true).toJson();
    expect(cleared.containsKey('future_host_only'), isFalse);
    expect(cleared.containsKey('future_slip_field'), isFalse);
    expect(cleared['title'], '人改过的标题');
  });

  test('建模字段永远赢过 raw 里的陈旧同名字段', () {
    final slip = JadeSlip.fromJson(_fullContractJson()).copyWith(
      title: '人改的新标题',
      extra: <String, dynamic>{
        'title': '陈旧标题',
        'status': 'archived',
        'blocked_by': '陈旧依赖',
        'goal': '陈旧目标',
        'future_keep': 7,
      },
    );
    final out = slip.toJson();
    expect(out['title'], '人改的新标题');
    expect(out['status'], 'needs_review');
    expect(out['blocked_by'], ['slip-a', 'slip-b']);
    expect(out['goal'], '交付 v2');
    expect(out['future_keep'], 7);

    final item = JadeSlipItem.fromJson(<String, dynamic>{
      'id': 'i1',
      'text': '原文本',
      'state': 'open',
      'done': false,
      'item_future': 1,
    }).copyWith(
      text: '新文本',
      extra: <String, dynamic>{'text': '陈旧文本', 'item_future_2': 2},
    );
    expect(item.toJson()['text'], '新文本');
    expect(item.toJson()['item_future_2'], 2);

    final event = JadeSlipEvent.fromJson(<String, dynamic>{
      'id': 'e1',
      'kind': 'accepted',
      'text': 'x',
      'created_at': 1,
    }).copyWith(
      kind: 'returned',
      extra: <String, dynamic>{'kind': 'stale', 'event_future': 3},
    );
    expect(event.toJson()['kind'], 'returned');
    expect(event.toJson()['event_future'], 3);
  });

  test('blocked_by 既接受单字符串也接受数组，两种都原样写回', () {
    final single = <String, dynamic>{
      'id': 's1',
      'title': 't',
      'status': 'open',
      'priority': 'none',
      'items': <Object>[],
      'blocked_by': 'slip-old',
      'device_id': 'd',
      'created_at': 1,
      'updated_at': 1,
    };
    final parsedSingle = JadeSlip.fromJson(single);
    expect(parsedSingle.blockedBySlipId, 'slip-old');
    expect(parsedSingle.blockedBySlipIds, isEmpty);
    expect(parsedSingle.allBlockedBySlipIds, ['slip-old']);
    expect(parsedSingle.toJson()['blocked_by'], 'slip-old');

    final multi = Map<String, dynamic>.from(single)
      ..['blocked_by'] = <String>['slip-a', 'slip-b', 'slip-c'];
    final parsedMulti = JadeSlip.fromJson(multi);
    expect(parsedMulti.blockedBySlipIds, ['slip-a', 'slip-b', 'slip-c']);
    expect(parsedMulti.blockedBySlipId, 'slip-a');
    expect(parsedMulti.toJson()['blocked_by'], ['slip-a', 'slip-b', 'slip-c']);
    // 普通编辑（withDerivedStatus / mergeCopies 走的也是这条）不能把数组压扁。
    expect(parsedMulti.copyWith(updatedAt: 2).toJson()['blocked_by'],
        ['slip-a', 'slip-b', 'slip-c']);
    expect(parsedMulti.withDerivedStatus(updatedAt: 3).toJson()['blocked_by'],
        ['slip-a', 'slip-b', 'slip-c']);
    // 人显式改成单值依赖时，才切回字符串形态。
    final edited = parsedMulti.copyWith(blockedBySlipId: 'slip-new');
    expect(edited.toJson()['blocked_by'], 'slip-new');
    expect(edited.blockedBySlipIds, isEmpty);
  });

  test('事件 / 事项 / 决定 / 验收 / 结论的 acted_by_role 与 human_confirmed', () {
    final raw = _fullContractJson();
    final slip = JadeSlip.fromJson(raw);
    final out = slip.toJson();

    final event = slip.events.single;
    expect(event.actedByRole, JadeSlipActedByRole.sheProxy);
    expect(event.humanConfirmed, isFalse);
    expect(event.needsHumanConfirmation, isTrue);
    final eventOut = (out['events'] as List).single as Map<String, dynamic>;
    expect(eventOut['acted_by_role'], 'she_proxy');
    expect(eventOut['human_confirmed'], isFalse);

    final item = slip.items.single;
    expect(item.actedByRole, JadeSlipActedByRole.sheProxy);
    expect(item.humanConfirmed, isFalse);
    expect(item.needsHumanConfirmation, isTrue);
    final itemOut = (out['items'] as List).single as Map<String, dynamic>;
    expect(itemOut['acted_by_role'], 'she_proxy');
    expect(itemOut['human_confirmed'], isFalse);

    final decision = slip.decisions.single;
    expect(decision.actedByRole, JadeSlipActedByRole.human);
    expect(decision.humanConfirmed, isTrue);
    expect(decision.needsHumanConfirmation, isFalse);
    final acceptance = item.acceptance!;
    expect(acceptance.actedByRole, JadeSlipActedByRole.human);
    expect(acceptance.humanConfirmed, isTrue);
    final conclusion = slip.currentConclusion!;
    expect(conclusion.actedByRole, JadeSlipActedByRole.human);
    expect(conclusion.humanConfirmed, isTrue);
    expect(slip.comments.single.needsHumanConfirmation, isTrue);

    // copyWith 要带走这两个字段，不能被下一次编辑清空。
    final editedItem = item.copyWith(text: '改一下文本');
    expect(editedItem.actedByRole, 'she_proxy');
    expect(editedItem.humanConfirmed, isFalse);
    final editedEvent = event.copyWith(text: '改一下动态');
    expect(editedEvent.humanConfirmed, isFalse);
    final confirmed = editedItem.copyWith(
      actedByRole: JadeSlipActedByRole.human,
      humanConfirmed: true,
    );
    expect(confirmed.needsHumanConfirmation, isFalse);
    expect(confirmed.toJson()['human_confirmed'], isTrue);
    // 审计字段落在未建模的 submission 快照上时走 raw 保留，也不能丢。
    final snapshot = JadeSlipSubmission.fromJson(<String, dynamic>{
      'rev': 9,
      'summary': 'x',
      'acted_by_role': 'she_proxy',
      'human_confirmed': false,
    });
    expect(snapshot.toJson()['acted_by_role'], 'she_proxy');
    expect(snapshot.toJson()['human_confirmed'], isFalse);
  });

  test('item.submissions 保留历史快照，item.submission 仍指向最新一条', () {
    final raw = _fullContractJson();
    final item = JadeSlip.fromJson(raw).items.single;

    expect(item.submissions.length, 2);
    expect(item.submissions.map((s) => s.rev).toList(), [1, 2]);
    expect(item.submission, isNotNull);
    expect(item.submission!.rev, 2);
    expect(item.latestSubmission!.rev, 2);
    expect(item.submissions.last.toJson(), item.submission!.toJson());

    final latest = item.submission!;
    expect(latest.contractVersion, 7);
    expect(latest.changed, ['lib/a.dart', 'lib/b.dart']);
    expect(latest.verify, ['flutter test']);
    expect(latest.gaps, ['缺真机']);
    expect(latest.codeRefs, ['worktree@abc']);
    expect(latest.supersedesRev, 1);
    expect(latest.evidence.single.uri, 'pouch://p/slip:x/files/r2.md');
    expect(latest.evidence.single.version, 2);
    expect(item.evidence.single.hash, 'abc123');
    expect(item.evidence.single.label, '实现报告');

    // copyWith 带走历史，clearSubmissions 能显式清空。
    expect(item.copyWith(text: '改一下').submissions.length, 2);
    expect(item.copyWith(clearSubmissions: true).submissions, isEmpty);
    final out = JadeSlip.fromJson(raw).toJson();
    final itemOut = (out['items'] as List).single as Map<String, dynamic>;
    final history = itemOut['submissions'] as List;
    expect(history.length, 2);
    expect((history.first as Map)['rev'], 1);
    expect((history.last as Map)['rev'], 2);
    expect((history.last as Map)['contract_version'], 7);
    expect(itemOut['submission'], history.last);
    expect((itemOut['evidence'] as List).single as Map,
        (raw['items'] as List).single['evidence'][0]);
  });

  test('derive_status 向量与主机一致，withDerivedStatus 也带走 raw', () {
    // 与 test/models/jade_slip_test.dart 的 P2 status vectors 同一组用例。
    const cases = <(List<JadeSlipItemState>, List<String>, JadeSlipStatus)>[
      (
        [JadeSlipItemState.accepted, JadeSlipItemState.cancelled],
        ['', 'why'],
        JadeSlipStatus.done
      ),
      (
        [JadeSlipItemState.cancelled, JadeSlipItemState.cancelled],
        ['why', 'why'],
        JadeSlipStatus.done
      ),
      ([JadeSlipItemState.cancelled], [''], JadeSlipStatus.inProgress),
      (
        [JadeSlipItemState.accepted, JadeSlipItemState.blocked],
        ['', ''],
        JadeSlipStatus.blocked
      ),
      (
        [JadeSlipItemState.open, JadeSlipItemState.submitted],
        ['', ''],
        JadeSlipStatus.inProgress
      ),
      (
        [JadeSlipItemState.submitted, JadeSlipItemState.accepted],
        ['', ''],
        JadeSlipStatus.needsReview
      ),
      (
        [JadeSlipItemState.open, JadeSlipItemState.open],
        ['', ''],
        JadeSlipStatus.open
      ),
      (
        [JadeSlipItemState.accepted, JadeSlipItemState.accepted],
        ['', ''],
        JadeSlipStatus.done
      ),
      (
        [JadeSlipItemState.cancelled, JadeSlipItemState.submitted],
        ['why', ''],
        JadeSlipStatus.needsReview
      ),
    ];
    for (final (states, reasons, expected) in cases) {
      final slip = JadeSlip(
        id: 'v',
        title: 'v',
        deviceId: 'd',
        createdAt: 1,
        updatedAt: 1,
        extra: const {'future_vector_field': 1},
        items: [
          for (var i = 0; i < states.length; i++)
            JadeSlipItem(
              id: 'i$i',
              text: 'x',
              state: states[i],
              cancelledReason: reasons[i],
            ),
        ],
      );
      final derived = slip.withDerivedStatus(updatedAt: 200);
      expect(derived.status, expected, reason: 'states=$states');
      expect(derived.toJson()['future_vector_field'], 1, reason: '状态派生不能丢未知字段');
    }

    // flow 状态锁与归档分支（jade_slip_flow_test.dart 的同一组语义）。
    JadeSlip base({
      required List<JadeSlipItem> items,
      JadeSlipStatus status = JadeSlipStatus.open,
      String flowStatus = '',
    }) =>
        JadeSlip(
          id: 'f',
          title: 'f',
          deviceId: 'd',
          createdAt: 1,
          updatedAt: 1,
          status: status,
          flowStatus: flowStatus,
          items: items,
          extra: const {'future_lock_field': 'keep'},
        );

    final locked = base(
      items: const [JadeSlipItem(id: 'i1', text: '一件')],
      status: JadeSlipStatus.needsReview,
      flowStatus: 'needs_review',
    ).withDerivedStatus(updatedAt: 200);
    expect(locked.status, JadeSlipStatus.needsReview);
    expect(locked.flowStatus, 'needs_review');

    final settled = base(
      items: const [
        JadeSlipItem(id: 'i1', text: '一件', state: JadeSlipItemState.accepted),
      ],
      status: JadeSlipStatus.needsReview,
      flowStatus: 'needs_review',
    ).withDerivedStatus(updatedAt: 300);
    expect(settled.status, JadeSlipStatus.needsReview);
    expect(
        settled
            .copyWith(status: JadeSlipStatus.done)
            .withDerivedStatus(updatedAt: 400)
            .status,
        JadeSlipStatus.done);
    expect(
        settled
            .copyWith(flowStatus: '')
            .withDerivedStatus(updatedAt: 500)
            .status,
        JadeSlipStatus.done);

    final archived = base(
      items: const [JadeSlipItem(id: 'i1', text: '一件')],
      status: JadeSlipStatus.archived,
      flowStatus: 'needs_review',
    ).withDerivedStatus(updatedAt: 200);
    expect(archived.status, JadeSlipStatus.archived);
    expect(archived.flowStatus, '');
    expect(archived.toJson()['future_lock_field'], 'keep');

    final itemless = base(items: []).withDerivedStatus(updatedAt: 200);
    expect(itemless.status, JadeSlipStatus.open);
  });
}

Map<String, dynamic> _submissionJson({
  required int rev,
  required String summary,
  int? supersedesRev,
  Object? evidence,
}) =>
    <String, dynamic>{
      'rev': rev,
      'summary': summary,
      'changed': <String>['lib/a.dart', 'lib/b.dart'],
      'verify': <String>['flutter test'],
      'gaps': <String>['缺真机'],
      'code_refs': <String>['worktree@abc'],
      if (evidence != null) 'evidence': evidence,
      'submitted_by': 'agent-1',
      'session_id': 'sess-1',
      'submitted_at': 1700000000020 + rev,
      if (supersedesRev != null) 'supersedes_rev': supersedesRev,
      'contract_version': 7,
      'submission_future': <String>['keep'],
    };

/// 一份「主机 PR4 全字段」玉简 JSON。刻意写成 toJson() 的完整形状，
/// 这样 fromJson → toJson 可以做整份深比较，任何静默丢字段都会立刻暴露。
Map<String, dynamic> _fullContractJson() {
  final latestSubmission = _submissionJson(
    rev: 2,
    summary: '第二轮提交',
    supersedesRev: 1,
    evidence: <Object>[
      <String, dynamic>{
        'uri': 'pouch://p/slip:x/files/r2.md',
        'version': 2,
        'sub_future': 'x',
      },
    ],
  );
  final firstSubmission = _submissionJson(rev: 1, summary: '第一轮提交');
  return <String, dynamic>{
    'kind': 'jade_slip',
    'id': 'slip-contract-1',
    'title': '合同契约简',
    'body': '说明',
    'goal': '交付 v2',
    'constraints': '不破坏旧数据',
    'done_when': '测试全绿',
    'status': 'needs_review',
    'priority': 'high',
    'items': <Object>[
      <String, dynamic>{
        'id': 'i1',
        'text': '实现数据模型',
        'state': 'submitted',
        'done': true,
        'assignee_agent_id': 'agent-1',
        'assignee_agent_name': 'Claude',
        'actor_id': 'agent-1',
        'actor_name': 'Claude',
        'session_id': 'sess-1',
        'child_slip_id': 'child-1',
        'blocked_reason': '等依赖',
        'return_reason': '补测试',
        'evidence': <Object>[
          <String, dynamic>{
            'uri': 'pouch://p/slip:x/files/report.md',
            'version': 7,
            'hash': 'abc123',
            'size': 2048,
            'mtime_ms': 1700000000000,
            'label': '实现报告',
            'attached_at': 1700000000001,
            'evidence_future_key': <String, dynamic>{
              'nested': <Object>[1, 2],
            },
          },
        ],
        'gaps': <Object>[
          <String, dynamic>{
            'id': 'g1',
            'text': '缺真机',
            'child_slip_id': 'c1',
            'gap_future': true,
          },
        ],
        'acceptance': <String, dynamic>{
          'criteria': <String>['测试全绿'],
          'verify': <String>['flutter test'],
          'confirmed_by': 'user',
          'confirmed_at': 1700000000010,
          'acted_by_role': 'human',
          'human_confirmed': true,
          'acceptance_future': 1,
        },
        'submission': latestSubmission,
        'submissions': <Object>[firstSubmission, latestSubmission],
        'updated_at': 1700000000100,
        'acted_by_role': 'she_proxy',
        'human_confirmed': false,
        'item_future': <String, dynamic>{'x': 1},
      },
    ],
    'comments': <Object>[
      <String, dynamic>{
        'id': 'c1',
        'author_id': 'she',
        'author_name': 'She',
        'item_ids': <String>['i1', 'i2'],
        'kind': 'decision',
        'supersedes': 'c0',
        'text': '代记',
        'created_at': 1700000000030,
        'acted_by_role': 'she_proxy',
        'human_confirmed': false,
        'comment_future': 42,
      },
    ],
    'attachments': <Object>[
      <String, dynamic>{
        'id': 'a1',
        'name': 'shot.png',
        'path': 'slip-1/files/a1-shot.png',
        'size': 12,
        'att_future': 'v4',
      },
    ],
    'assignee_agent_id': 'agent-1',
    'assignee_agent_name': 'Claude',
    'due_at': 1700000000999,
    'tags': <String>['contract'],
    'parent_id': 'slip-parent',
    'source_item_id': 'pi1',
    'blocked_by': <String>['slip-a', 'slip-b'],
    'source_instruction_id': 'instr-1',
    'source_channel_id': 'chan-1',
    'events': <Object>[
      <String, dynamic>{
        'id': 'e1',
        'kind': 'accepted',
        'actor_id': 'she',
        'actor_name': 'She',
        'item_id': 'i1',
        'text': '代验收',
        'created_at': 1700000000040,
        'acted_by_role': 'she_proxy',
        'human_confirmed': false,
        'action': 'accept',
        'event_future': true,
      },
    ],
    'removed_items': <String>['old-i'],
    'contract_version': 2,
    'decisions': <Object>[
      <String, dynamic>{
        'id': 'd1',
        'text': '按默认值执行',
        'decided_by': 'user',
        'decided_at': 1700000000050,
        'source_channel_id': 'chan-1',
        'item_ids': <String>['i1'],
        'supersedes': 'd0',
        'acted_by_role': 'human',
        'human_confirmed': true,
        'decision_future': <String, dynamic>{'k': 'v'},
      },
    ],
    'current_conclusion': <String, dynamic>{
      'text': '已交付',
      'by': 'user',
      'at': 1700000000060,
      'evidence': <String>['pouch://p/e.md'],
      'submission_rev': 2,
      'acted_by_role': 'human',
      'human_confirmed': true,
      'conclusion_future': 9,
    },
    'executor_kind': 'flow',
    'flow_binding': <String, dynamic>{
      'scope': 'group:g1',
      'name': '发布流程',
      'revision': 3,
      'inputs': <String, String>{'goal': '上线 v2'},
      'bindings': <String, String>{'coder': 'claude-main'},
      'input_from': <String, String>{'goal': 'slip'},
      'binding_future': true,
    },
    'flow_runs': <Object>[
      <String, dynamic>{
        'run_id': 'run-1',
        'started_at': 1700000000070,
        'status': 'succeeded',
        'host_id': 'hub-1',
        'run_future': 1,
      },
    ],
    'flow_status': 'needs_review',
    'created_by': 'agent-0',
    'inputs': <Object>[
      <String, dynamic>{
        'name': 'design',
        'uri': 'pouch://p/slip:up/files/design.md',
        'version': 4,
        'from_slip_id': 'slip-up',
        'input_future': 'keep',
      },
      <String, dynamic>{
        'name': 'schema',
        'uri': 'pouch://p/slip:up/files/schema.json',
      },
    ],
    'deliverables': <Object>[
      <String, dynamic>{
        'name': '设计文档',
        'kind': 'doc',
        'required': true,
        'deliverable_future': false,
      },
      <String, dynamic>{
        'name': '实现代码',
        'kind': 'code',
        'required': false,
      },
    ],
    'handoffs': <Object>[
      <String, dynamic>{
        'id': 'h1',
        'item_id': 'i1',
        'from_agent': 'agent-1',
        'to_agent': 'agent-2',
        'note': '拿去联调',
        'inputs': <Object>[
          <String, dynamic>{
            'name': 'design',
            'uri': 'pouch://p/x.md',
            'version': 4,
          },
        ],
        'created_at': 1700000000080,
        'wake_status': 'sent',
        'wake_channel_id': 'chan-2',
        'handoff_future': <String, dynamic>{
          'a': <int>[1],
        },
      },
      <String, dynamic>{
        'id': 'h2',
        'from_agent': 'agent-2',
        'to_agent': 'agent-3',
        'note': '收尾',
        'inputs': <String>['pouch://p/x.md'],
        'created_at': 1700000000090,
        'wake_status': 'pending',
      },
    ],
    'device_id': 'dev-1',
    'created_at': 1700000000000,
    'updated_at': 1700000000100,
    'future_slip_field': <String, dynamic>{
      'nested': <Object>[
        'a',
        <String, dynamic>{'b': 3},
      ],
    },
    'future_slip_flag': true,
  };
}
