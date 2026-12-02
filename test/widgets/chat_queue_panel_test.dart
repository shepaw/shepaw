import 'dart:async' show Completer;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/controllers/chat_events.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/queued_message.dart';
import 'package:shepaw/peer/services/session_runtime_mirror.dart';
import 'package:shepaw/widgets/chat/chat_queue_panel.dart';

const _badgeKey = Key('chat_queue_badge');
const _collapsedRowKey = Key('chat_queue_collapsed_row');
const _expandedTitleKey = Key('chat_queue_expanded_title');

/// 只传旧的 4 个回调也必须能编译 / 渲染：新增回调全是可选且有安全缺省。
Widget wrap(
  ValueListenable<SessionState>? state, {
  Key? panelKey,
  List<QueuedMessage> items = const [],
  Set<String> optimisticIds = const <String>{},
  bool compactOnly = false,
  void Function(String, String)? onEdit,
  void Function(String)? onDelete,
  void Function(String, int)? onMove,
  VoidCallback? onClearAll,
  Future<QueueEditResult> Function(String, String)? onEditAsync,
  void Function(String, int)? onReorder,
  void Function(String)? onWithdraw,
  Future<bool> Function(String)? onWithdrawAsync,
}) =>
    MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: ChatQueuePanel(
          key: panelKey,
          items: items,
          state: state,
          optimisticIds: optimisticIds,
          compactOnly: compactOnly,
          onEdit: onEdit ?? (_, __) {},
          onDelete: onDelete ?? (_) {},
          onMove: onMove ?? (_, __) {},
          onClearAll: onClearAll ?? () {},
          onEditAsync: onEditAsync,
          onReorder: onReorder,
          onWithdraw: onWithdraw,
          onWithdrawAsync: onWithdrawAsync,
        ),
      ),
    );

SessionState withQueue(int count, {String content = '排队消息'}) => SessionState(
      sessionKey: 'agent:a:s1',
      revision: 7,
      generation: 3,
      isRunning: true,
      turnId: 't1',
      queue: List<QueuedItem>.generate(
        count,
        (index) => QueuedItem(
          requestId: 't${index + 2}',
          position: index + 1,
          preview: '截断预览',
          content: content,
        ),
        growable: false,
      ),
    );

SessionState withOptimisticQueue() => const SessionState(
      sessionKey: 'agent:a:s1',
      revision: 7,
      generation: 3,
      isRunning: true,
      turnId: 't1',
      queue: <QueuedItem>[
        QueuedItem(
          requestId: 'opt_u1',
          position: 1,
          preview: '还在提交',
          content: '还在提交',
          userMessageId: 'u1',
          optimistic: true,
        ),
      ],
    );

void main() {
  testWidgets('队列为空时不渲染面板', (tester) async {
    final notifier =
        ValueNotifier<SessionState>(SessionState.empty('agent:a:s1'));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(notifier));
    expect(find.byKey(_badgeKey), findsNothing);
    expect(find.byType(ReorderableListView), findsNothing);
  });

  testWidgets('状态跃迁同帧刷新，不需要整页 setState 或手势', (tester) async {
    final notifier =
        ValueNotifier<SessionState>(SessionState.empty('agent:a:s1'));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(notifier));
    expect(find.byKey(_badgeKey), findsNothing);

    // 模拟主机 session.state / session_ack 到达：只改 notifier，外层没有
    // 任何 setState、没有滚动手势。旧实现会卡旧值直到用户手滑一下。
    notifier.value = withQueue(1);
    await tester.pump();

    expect(find.byKey(_badgeKey), findsOneWidget);
    expect(find.text('排队 1'), findsOneWidget);
  });

  testWidgets('队列清空后立即收起', (tester) async {
    final notifier = ValueNotifier<SessionState>(withQueue(2));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(notifier));
    expect(find.byKey(_badgeKey), findsOneWidget);

    notifier.value = const SessionState(
      sessionKey: 'agent:a:s1',
      revision: 9,
      generation: 3,
      isRunning: false,
      lastTerminal: SessionTerminal(
        turnId: 't1',
        reason: 'end_turn',
        atMs: 2000,
        revision: 9,
      ),
    );
    await tester.pump();
    expect(find.byKey(_badgeKey), findsNothing);
    expect(find.byType(ReorderableListView), findsNothing);
  });

  testWidgets('折叠态预览用完整正文，不拿截断的 preview', (tester) async {
    final long = '这是完整的排队正文，不能被截断' * 10;
    final notifier = ValueNotifier<SessionState>(withQueue(1, content: long));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(notifier));
    expect(find.text(long), findsOneWidget);
    expect(find.text('截断预览'), findsNothing);
  });

  testWidgets('折叠态只有一行、不暴露清空按钮', (tester) async {
    final notifier = ValueNotifier<SessionState>(withQueue(2));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(notifier));

    expect(find.byKey(_badgeKey), findsOneWidget);
    expect(find.text('清空全部'), findsNothing);
    expect(find.byIcon(Icons.delete_sweep_outlined), findsNothing);
    expect(tester.getSize(find.byKey(_collapsedRowKey)).height,
        lessThanOrEqualTo(42));
  });

  testWidgets('单条 × 直接删除，不弹确认框', (tester) async {
    String? deleted;
    var deleteCalls = 0;
    final notifier = ValueNotifier<SessionState>(withQueue(1));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onDelete: (id) {
        deleted = id;
        deleteCalls++;
      },
    ));

    await tester.tap(find.byKey(const Key('chat_queue_collapsed_delete')));
    await tester.pump();

    expect(deleted, 't2');
    expect(deleteCalls, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('删除锁抑制下一轮事件循环的重复 tap，不发第二帧 remove',
      (tester) async {
    final notifier = ValueNotifier<SessionState>(withQueue(1));
    addTearDown(notifier.dispose);
    var deleteCalls = 0;
    await tester.pumpWidget(wrap(notifier, onDelete: (_) => deleteCalls++));

    final deleteButton = find.byKey(const Key('chat_queue_collapsed_delete'));
    await tester.tap(deleteButton);
    await tester.pump();
    expect(deleteCalls, 1);
    // 跨过下一个微任务 / 事件循环：microtask 解锁的老实现会让第二次点击
    // 再发一帧 remove。乐观护盾在真机上通常同帧就移走行，面板这里验证的
    // 只是「重复帧抑制」，不是可见的 loading 态。
    await tester.pump();
    await tester.tap(deleteButton);
    await tester.pump();
    expect(deleteCalls, 1, reason: '同一 id 在锁窗口内不能重复发 remove');
    // 再跨一轮事件循环仍然锁着：15s 兜底之前连点都只发一次。
    await tester.pump(const Duration(milliseconds: 1));
    await tester.tap(deleteButton);
    await tester.pump();
    expect(deleteCalls, 1);

    // 主机把队列清空：锁随权威快照解除，15s 兜底 Timer 一并取消。
    notifier.value = SessionState.empty('agent:a:s1');
    await tester.pump();
    expect(find.byKey(_badgeKey), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('≥2 条时展开态「清空全部」仍要二次确认', (tester) async {
    var cleared = 0;
    final notifier = ValueNotifier<SessionState>(withQueue(2));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(notifier, onClearAll: () => cleared++));

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    expect(find.byKey(_expandedTitleKey), findsOneWidget);
    expect(find.textContaining('回复完成后自动发送'), findsOneWidget);

    await tester.tap(find.text('清空全部'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(cleared, 0);

    await tester.tap(find.widgetWithText(TextButton, '删除'));
    await tester.pumpAndSettle();
    expect(cleared, 1);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('1 条时展开态不显示清空全部', (tester) async {
    final notifier = ValueNotifier<SessionState>(withQueue(1));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(notifier));

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    expect(find.text('清空全部'), findsNothing);
  });

  testWidgets('compactOnly 强制单行折叠并隐藏展开箭头', (tester) async {
    final notifier = ValueNotifier<SessionState>(withQueue(2));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(notifier, compactOnly: true));

    expect(find.byKey(_badgeKey), findsOneWidget);
    expect(find.byTooltip('展开'), findsNothing);
    expect(find.byKey(const Key('chat_queue_expand')), findsNothing);
    // 单行固定 40 高：compactOnly 不能因为停靠卡挤压而变成多行。
    expect(tester.getSize(find.byKey(_collapsedRowKey)).height,
        lessThanOrEqualTo(42));
    await tester.tap(find.byKey(_collapsedRowKey));
    await tester.pumpAndSettle();
    expect(find.byKey(_expandedTitleKey), findsNothing);
    expect(find.byType(ReorderableListView), findsNothing);
    expect(tester.getSize(find.byKey(_collapsedRowKey)).height,
        lessThanOrEqualTo(42));
  });

  testWidgets('ValueKey 切换频道会重置展开态', (tester) async {
    final notifier = ValueNotifier<SessionState>(withQueue(2));
    addTearDown(notifier.dispose);
    await tester
        .pumpWidget(wrap(notifier, panelKey: const ValueKey('queue_ch1')));
    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    expect(find.byKey(_expandedTitleKey), findsOneWidget);

    // 与 chat_screen 相同的 key 变化：flutter 会重建 State，_expanded 归零。
    await tester
        .pumpWidget(wrap(notifier, panelKey: const ValueKey('queue_ch2')));
    await tester.pumpAndSettle();
    expect(find.byKey(_expandedTitleKey), findsNothing);
    expect(find.byKey(_badgeKey), findsOneWidget);
  });

  testWidgets('展开行支持置顶 / 撤回，置顶只发一次 reorder(id, 0)', (tester) async {
    final calls = <(String, int)>[];
    String? withdrawn;
    final notifier = ValueNotifier<SessionState>(withQueue(2));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onReorder: (id, index) => calls.add((id, index)),
      onWithdraw: (id) => withdrawn = id,
    ));

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    expect(find.text('[1]'), findsOneWidget);
    expect(find.text('[2]'), findsOneWidget);
    // 只有非首条有「置顶」。
    expect(find.text('置顶'), findsOneWidget);
    await tester.tap(find.text('置顶'));
    await tester.pump();
    expect(calls, [('t3', 0)]);

    await tester.tap(find.byTooltip('撤回编辑').first);
    await tester.pump();
    expect(withdrawn, isNotNull);
  });

  testWidgets('编辑层用「保存」，同步 onEdit 提交后立即关闭', (tester) async {
    String? editedId;
    String? editedContent;
    final notifier = ValueNotifier<SessionState>(withQueue(1));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onEdit: (id, content) {
        editedId = id;
        editedContent = content;
      },
    ));

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('保存'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '改过的正文');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(editedId, 't2');
    expect(editedContent, '改过的正文');
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('onEditAsync 失败时编辑层不关闭并内联报错', (tester) async {
    final notifier = ValueNotifier<SessionState>(withQueue(1));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onEditAsync: (_, __) async => QueueEditResult.failed,
    ));

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '改过的正文');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(find.text('编辑失败，请重试'), findsOneWidget);
    // 输入与「保存」按钮都还在，用户可以重试。
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
  });

  testWidgets('主机新增元数据字段渲染成轻量 pill', (tester) async {
    // 用 Map 快照走 mirror.apply：不直接构造 QueuedItem，字段尚未落地也能
    // 编译，落地后自动覆盖这些新增字段。
    final mirror = SessionRuntimeMirror();
    final notifier = mirror.notifierFor('agent:a:s1');
    addTearDown(notifier.dispose);
    final applied = mirror.apply({
      'session_key': 'agent:a:s1',
      'state': 'running',
      'turn_id': 't1',
      'revision': 7,
      'queue': [
        {
          'request_id': 't2',
          'position': 1,
          'preview': '截断预览',
          'content': '带附件和引用的排队消息',
          'attachment_count': 2,
          'reply_quote': '上一轮回复的引用',
          'instruction_name': '代码复审',
        },
      ],
    });
    expect(applied, isTrue);

    await tester.pumpWidget(wrap(notifier));
    expect(find.text('📎2'), findsOneWidget);
    expect(find.text('↩ 引用'), findsOneWidget);
    expect(find.textContaining('⚡'), findsOneWidget);
    // 有 pill 抢横向空间时，折叠行里挂的仍是完整 content 而不是截断 preview。
    expect(
      find.descendant(
        of: find.byKey(_collapsedRowKey),
        matching: find.text('带附件和引用的排队消息'),
      ),
      findsOneWidget,
    );
    expect(find.text('截断预览'), findsNothing);
  });

  testWidgets('折叠态带元数据 pill 的长正文仍是完整 content 且保持单行', (tester) async {
    // 直接构造含 §4 增量的 QueuedItem：pill 在场时正文最容易被换成 preview，
    // 用长串让「误用截断摘要」无法靠视觉省略蒙混过去。
    final long = '完整正文不能被 preview 截断' * 8;
    final notifier = ValueNotifier<SessionState>(
      SessionState(
        sessionKey: 'agent:a:s1',
        isRunning: true,
        queue: [
          QueuedItem(
            requestId: 't2',
            position: 1,
            preview: '截断预览',
            content: long,
            attachmentCount: 2,
            replyQuote: '上一轮回复的引用',
            instructionName: '代码复审',
          ),
        ],
      ),
    );
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(notifier));

    expect(find.text('📎2'), findsOneWidget);
    expect(find.text('↩ 引用'), findsOneWidget);
    expect(find.textContaining('⚡'), findsOneWidget);
    final contentFinder = find.descendant(
      of: find.byKey(_collapsedRowKey),
      matching: find.text(long),
    );
    expect(contentFinder, findsOneWidget);
    expect(find.text('截断预览'), findsNothing);
    expect(tester.widget<Text>(contentFinder).maxLines, 1);
  });

  testWidgets('onReorder 向下拖按插入点减一、向上拖不减、原位不发帧', (tester) async {
    final calls = <(String, int)>[];
    // 4 条：目标位置 2 不会被 clamp 到队尾，漏掉减一会实打实变成 3。
    final notifier = ValueNotifier<SessionState>(withQueue(4));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onReorder: (id, index) => calls.add((id, index)),
    ));

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    final list =
        tester.widget<ReorderableListView>(find.byType(ReorderableListView));

    // newIndex 是「插入点」：首条拖到第四条之前 (0 -> 3)，最终绝对位置是 2
    // 而不是 3。
    list.onReorder(0, 3);
    await tester.pump();
    expect(calls, [('t2', 2)]);

    // 向上拖时 newIndex 已经是最终位置，不能再减一。
    list.onReorder(3, 0);
    await tester.pump();
    expect(calls, [
      ('t2', 2),
      ('t5', 0),
    ]);

    // 换算后仍在原位（1 -> 2 得 1）：不该多发一帧 reorder。
    list.onReorder(1, 2);
    await tester.pump();
    expect(calls, hasLength(2));
  });

  testWidgets('拖拽手柄真实拖动触发 onReorder 且只发一次换算后的位置', (tester) async {
    final calls = <(String, int)>[];
    final notifier = ValueNotifier<SessionState>(withQueue(3));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onReorder: (id, index) => calls.add((id, index)),
    ));

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();

    // 用真实指针事件拖 drag_handle，覆盖
    // ReorderableDragStartListener -> ReorderableListView.onReorder 整条链路，
    // 而不是像上面那样直接调回调。
    // 真实指针事件拖 drag_handle，覆盖
    // ReorderableDragStartListener -> ReorderableListView.onReorder 整条链路，
    // 而不是像上面那样直接调回调。分步发送 move 的 timedDrag 才能让
    // ImmediateMultiDragGestureRecognizer 赢下 arena（一次性大步长 drag 抢不过
    // 纵向滚动，根本不会开始拖拽）。
    final handle = find.byIcon(Icons.drag_handle).first;
    final rowHeight =
        tester.getSize(find.byKey(const ValueKey('chat_queue_row_t2'))).height;
    await tester.timedDrag(
      handle,
      Offset(0, rowHeight),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();

    // 首条向下跨过第二条：onReorder(0, 2) 换算成目标位置 1；漏掉减一就成 2。
    expect(calls, [('t2', 1)]);
  });

  testWidgets('onWithdrawAsync 覆盖同步撤回并等 ACK 成功才收口', (tester) async {
    final ack = Completer<bool>();
    final asyncIds = <String>[];
    var syncCalls = 0;
    final notifier = ValueNotifier<SessionState>(withQueue(1));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onWithdraw: (_) => syncCalls++,
      onWithdrawAsync: (id) {
        asyncIds.add(id);
        return ack.future;
      },
    ));

    await tester.tap(find.byKey(const Key('chat_queue_collapsed_withdraw')));
    await tester.pump();
    expect(asyncIds, ['t2']);
    expect(syncCalls, 0);
    // ACK 未回来之前不能提前当作成功、也不能提前报错。
    expect(find.byType(SnackBar), findsNothing);

    ack.complete(true);
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(syncCalls, 0);
  });

  testWidgets('onWithdrawAsync 返回 false 时不走同步 onWithdraw 且保留队列行',
      (tester) async {
    final asyncIds = <String>[];
    var syncCalls = 0;
    final notifier = ValueNotifier<SessionState>(withQueue(1));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onWithdraw: (_) => syncCalls++,
      onWithdrawAsync: (id) async {
        asyncIds.add(id);
        return false;
      },
    ));

    await tester.tap(find.byKey(const Key('chat_queue_collapsed_withdraw')));
    await tester.pumpAndSettle();

    expect(asyncIds, ['t2'], reason: '异步撤回回调收到条目 id');
    expect(syncCalls, 0, reason: '有 onWithdrawAsync 时不能再走同步 onWithdraw');
    // 失败 Toast 由控制器经事件总线发 ShowSnackBarEvent，这个 widget harness
    // 没有该管线，无法在这里断言「Toast 真的出现」；那一侧由
    // test/controllers/chat_queue_send_path_test.dart 的控制器用例覆盖。
    // 所以这里断言面板真正拥有的效果：不抛异常、不卸载、队列行仍在，
    // 且面板不自己叠一条 SnackBar。
    expect(tester.takeException(), isNull);
    expect(find.byType(SnackBar), findsNothing, reason: '面板不重复弹 Toast');
    expect(find.byType(ChatQueuePanel), findsOneWidget);
    expect(find.byKey(_badgeKey), findsOneWidget);
    expect(find.text('排队消息'), findsOneWidget,
        reason: 'ACK 失败时队列行的完整正文仍在');
    expect(
      find.byKey(const Key('chat_queue_collapsed_withdraw')),
      findsOneWidget,
      reason: 'ACK 失败时条目仍在队列里，撤回入口不能消失',
    );
  });

  testWidgets('展开行撤回同样走 onWithdrawAsync，抛错视为 ACK 失败', (tester) async {
    final asyncIds = <String>[];
    final notifier = ValueNotifier<SessionState>(withQueue(1));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onWithdrawAsync: (id) async {
        asyncIds.add(id);
        throw StateError('withdraw nack');
      },
    ));

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('撤回编辑'));
    await tester.pumpAndSettle();

    expect(asyncIds, ['t2']);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('onEditAsync 抛错保留编辑层与输入，ACK 成功重试后关闭', (tester) async {
    final submissions = <(String, String)>[];
    var attempt = 0;
    final notifier = ValueNotifier<SessionState>(withQueue(1));
    addTearDown(notifier.dispose);
    await tester.pumpWidget(wrap(
      notifier,
      onEditAsync: (id, content) async {
        submissions.add((id, content));
        attempt++;
        if (attempt == 1) throw StateError('edit nack');
        return QueueEditResult.applied;
      },
    ));

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '改过的正文');
    await tester.pump();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(submissions, [('t2', '改过的正文')]);
    expect(find.text('编辑失败，请重试'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '改过的正文',
    );
    expect(find.text('保存'), findsOneWidget);

    // 重试拿到 true 才允许关闭编辑层。
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(submissions, [
      ('t2', '改过的正文'),
      ('t2', '改过的正文'),
    ]);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('编辑失败，请重试'), findsNothing);
  });

  testWidgets('0ms 乐观排队行没有删除 / 撤回 / 编辑 / 重排入口', (tester) async {
    final notifier = ValueNotifier<SessionState>(withOptimisticQueue());
    addTearDown(notifier.dispose);
    var deletes = 0;
    var withdraws = 0;
    var edits = 0;
    var reorders = 0;
    await tester.pumpWidget(wrap(
      notifier,
      onDelete: (_) => deletes++,
      onWithdraw: (_) => withdraws++,
      onEdit: (_, __) => edits++,
      onReorder: (_, __) => reorders++,
    ));

    expect(find.byKey(_badgeKey), findsOneWidget);
    expect(find.byKey(const Key('chat_queue_collapsed_delete')), findsNothing);
    expect(
        find.byKey(const Key('chat_queue_collapsed_withdraw')), findsNothing);
    expect(find.text('请稍候'), findsOneWidget);

    await tester.tap(find.byTooltip('展开'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('chat_queue_row_opt_u1')),
      findsOneWidget,
    );
    expect(find.text('编辑'), findsNothing);
    expect(find.byTooltip('撤回编辑'), findsNothing);
    expect(find.byIcon(Icons.drag_handle), findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);

    // 即便 ReorderableListView 直接回调，也不能把合成 id 交出去。
    final list =
        tester.widget<ReorderableListView>(find.byType(ReorderableListView));
    list.onReorder(0, 1);
    await tester.pump();
    expect(reorders, 0);
    expect(deletes, 0);
    expect(withdraws, 0);
    expect(edits, 0);
  });

  testWidgets('旧调用方没有 state 时，opt_ 前缀同样禁用队列操作', (tester) async {
    await tester.pumpWidget(wrap(
      null,
      items: <QueuedMessage>[
        QueuedMessage(id: 'opt_synthetic', content: '还在提交'),
      ],
    ));

    expect(find.byKey(_badgeKey), findsOneWidget);
    expect(find.byKey(const Key('chat_queue_collapsed_delete')), findsNothing);
    expect(
        find.byKey(const Key('chat_queue_collapsed_withdraw')), findsNothing);
    expect(find.text('请稍候'), findsOneWidget);
  });
}
