import 'dart:convert';

import 'jade_slip.dart';

/// 「人工复制玉简信息」生成的全文快照。
///
/// 两个用途共用一份文本：
/// - 贴给 Agent 排查报错：身份、状态、工作流运行与动态、各项异常原因、
///   原始 JSON 都在，不依赖 Agent 能连上主机或读到袋子；
/// - 贴给 Agent 按清单执行：[JadeSlip.toAgentPrompt] 的目标 / 约束 / 清单 /
///   写回命令都在，和「执行」入口派发给 Agent 的提示是同一份（只交待办）。
///
/// 刻意做成纯函数：记录地址、附件地址都要异步取，取不到就传空，离线时
/// 复制照样能用。返回的是给人看的文本，不做 JSON 转义。
///
/// 人读的「最近动态」只列最近 [maxEvents] 条；末尾的原始 JSON 刻意保留
/// 全量，供 Agent 查完整时间线，不跟着人读的那一段一起截短。
String buildJadeSlipCopyText(
  JadeSlip slip, {
  String recordUri = '',
  Map<String, String> attachmentUris = const {},
  int maxEvents = 20,
}) {
  final buf = StringBuffer()
    ..writeln('玉简信息（人工复制自 Shepaw；可贴给 Agent 排查报错，也可让它按清单执行）')
    ..writeln('标题：${slip.title}')
    ..writeln('玉简 ID：${slip.id}');
  if (recordUri.isNotEmpty) buf.writeln('记录地址：$recordUri');
  // 恒成立的一句话：复制的是编辑页当前持有的玉简快照，不是主机权威副本。
  // 编辑页有防抖保存、也有各自管理草稿的子表单，用状态位去猜「有没有未
  // 落盘的改动」反而会漏；不如每次都说清楚，Agent 也一律按提示现读。
  buf.writeln('注意：这是点击复制时编辑页持有的玉简快照，可能含当时尚未落盘的修改；'
      '主机上的 slip.json 可能不同，执行前请按下面提示现读。');
  buf
    ..writeln('状态：${slip.status.wire} / 优先级：${slip.priority.wire} / '
        '执行者：${slip.executorKind.wire}')
    ..writeln('创建：${_time(slip.createdAt)} / 更新：${_time(slip.updatedAt)}')
    ..writeln('device_id：${slip.deviceId}');
  if (slip.flowStatus.isNotEmpty) {
    buf.writeln('flow_status：${slip.flowStatus}');
  }
  if (slip.assigneeAgentName.isNotEmpty || slip.assigneeAgentId.isNotEmpty) {
    final who = slip.assigneeAgentName.isEmpty
        ? slip.assigneeAgentId
        : slip.assigneeAgentName;
    buf.writeln('指派：$who（id=${slip.assigneeAgentId}）');
  }
  // toAgentPrompt 里的 due 是本地时区，这里显式写 UTC，别看成两个截止时间。
  if (slip.dueAtMs != null) {
    buf.writeln('到期（UTC）：${_time(slip.dueAtMs!)}');
  }
  final origin = <String>[
    if (slip.parentId.isNotEmpty) 'parent_id=${slip.parentId}',
    if (slip.sourceItemId.isNotEmpty) 'source_item_id=${slip.sourceItemId}',
    if (slip.sourceInstructionId.isNotEmpty)
      'source_instruction_id=${slip.sourceInstructionId}',
    if (slip.sourceChannelId.isNotEmpty)
      'source_channel_id=${slip.sourceChannelId}',
    if (slip.blockedBySlipId.isNotEmpty)
      'blocked_by=${slip.blockedBySlipId}',
  ];
  if (origin.isNotEmpty) buf.writeln('来源：${origin.join(' / ')}');
  if (slip.tags.isNotEmpty) buf.writeln('标签：${slip.tags.join('、')}');
  if (slip.currentConclusion != null) {
    buf.writeln('当前结论：${slip.currentConclusion!.text}');
  }
  if (slip.decisions.isNotEmpty) {
    buf.writeln('决定：');
    for (final decision in slip.decisions) {
      buf.writeln('- ${decision.text} (by ${decision.decidedBy})');
    }
  }

  buf
    ..writeln()
    ..writeln('--- 运行与报错线索 ---');
  final binding = slip.flowBinding;
  if (binding != null && !binding.isEmpty) {
    buf.writeln('工作流绑定：${binding.scope}/${binding.name}'
        '${binding.revision == null ? '' : '@${binding.revision}'}');
    if (binding.inputs.isNotEmpty) {
      buf.writeln('inputs：${_entries(binding.inputs)}');
    }
    if (binding.bindings.isNotEmpty) {
      buf.writeln('bindings：${_entries(binding.bindings)}');
    }
    if (binding.inputFrom.isNotEmpty) {
      buf.writeln('input_from：${_entries(binding.inputFrom)}');
    }
  }
  if (slip.flowRuns.isNotEmpty) {
    buf.writeln('工作流运行（${slip.flowRuns.length} 次）：');
    for (final run in slip.flowRuns) {
      buf.writeln('- run_id=${run.runId} status=${run.status} '
          'started_at=${_time(run.startedAt)} host_id=${run.hostId}');
    }
    // 不点名「唯一该看的那次」：旧失败可能已被主机清掉，后来也可能又取消过
    // 一次；这里也不主动去主机拉运行详情（离线会拖住复制）。把所有
    // failed / cancelled 的 run_id 列出来，并告诉人去哪里补全文报错。
    final problemRuns = <String>[
      for (final run in slip.flowRuns)
        if (run.status == 'failed' || run.status == 'cancelled')
          '${run.runId}(${run.status})',
    ];
    if (problemRuns.isNotEmpty) {
      buf.writeln('失败 / 取消的运行：${problemRuns.join('、')}。'
          '玉简动态里的失败摘要被主机截到 300 字；完整报错请到玉简的'
          '「查看运行 → 运行详情」页复制，或提供 hub.log，一并发给 Agent。');
    } else {
      buf.writeln('没有失败 / 取消的运行记录；报错若来自别处，'
          '请附上报错原文或 hub.log。');
    }
  }
  if (slip.events.isNotEmpty) {
    final limit = maxEvents < 1 ? 1 : maxEvents;
    final start =
        slip.events.length > limit ? slip.events.length - limit : 0;
    buf.writeln('最近动态（${slip.events.length - start}/${slip.events.length} 条）：');
    for (final event in slip.events.skip(start)) {
      buf.writeln('- [${_time(event.createdAt)}] ${event.kind} / '
          '${event.displayName}'
          '${event.itemId.isEmpty ? '' : ' / item=${event.itemId}'}：'
          '${event.text}');
    }
  }
  final issues = <String>[];
  for (final item in slip.items) {
    final parts = <String>[
      if (item.blockedReason.isNotEmpty) 'blocked=${item.blockedReason}',
      if (item.returnReason.isNotEmpty) 'returned=${item.returnReason}',
      if (item.cancelledReason.isNotEmpty)
        'cancelled=${item.cancelledReason}',
      if (item.gaps.isNotEmpty)
        'gaps=${item.gaps.map((gap) => gap.text).join('；')}',
    ];
    if (parts.isNotEmpty) {
      issues.add('- item=${item.id}：${parts.join(' / ')}');
    }
  }
  if (issues.isNotEmpty) {
    buf.writeln('清单异常项：');
    for (final issue in issues) {
      buf.writeln(issue);
    }
  }

  buf
    ..writeln()
    ..writeln('--- 交给 Agent 执行 ---')
    // 与「执行」入口一致：只交待办，不让 Agent 对着已完成项重复干活。
    ..write(slip.toAgentPrompt(
      onlyOpenItems: true,
      attachmentUriOf: attachmentUris,
    ))
    ..writeln()
    ..writeln('--- 原始记录（JSON） ---')
    ..write(buildJadeSlipCopyJson(slip));
  return buf.toString().trimRight();
}

/// 「复制 JSON」菜单项：字段与落盘格式一致。内容是编辑页当前屏幕的快照，
/// 可能含尚未落盘的编辑（菜单文案和文本头部已说明），不是主机权威副本。
String buildJadeSlipCopyJson(JadeSlip slip) =>
    const JsonEncoder.withIndent('  ').convert(slip.toJson());

/// hub.log 的时间戳是 UTC；这里也输出带 Z 的 UTC，别让 Agent 按本地时间
/// 去找差 8 小时的日志窗口。
String _time(int ms) => ms > 0
    ? DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String()
    : '-';

String _entries(Map<String, String> values) {
  final keys = values.keys.toList()..sort();
  return [for (final key in keys) '$key=${values[key]}'].join('、');
}
