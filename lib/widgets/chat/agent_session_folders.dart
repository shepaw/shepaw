import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/channel.dart';
import '../../peer/models/folded_sessions.dart';
import '../../peer/services/flow_session_open.dart';
import '../../peer/services/hub_folded_sessions.dart';
import '../../peer/services/peer_agent_client_service.dart';
import '../../screens/group_view_screen.dart';
import '../../screens/session_history_screen.dart';
import 'folded_session_open.dart' show flowFoldedSessionId, pushFlowRunScreen;

/// 按主机 + Agent 记住上次问到的折叠组摘要。
///
/// 抽屉收起会拆掉整棵列表。不记住的话，下次打开要等主机回包才把胶囊栏
/// 画出来，列表跟着下移。首帧直接用缓存绘出胶囊栏，回包到了再换。
class FoldedFolderMemory {
  static final Map<String, List<SessionFolderSummary>> _cache = {};

  static String _key(String peerId, String agentId) => '$peerId\n$agentId';

  static List<SessionFolderSummary> read(String peerId, String agentId) =>
      _cache[_key(peerId, agentId)] ?? const [];

  static void write(
    String peerId,
    String agentId,
    List<SessionFolderSummary> folders,
  ) {
    _cache[_key(peerId, agentId)] = List<SessionFolderSummary>.of(folders);
  }

  @visibleForTesting
  static void debugClear() => _cache.clear();
}

/// [AgentSessionFolders] 算好交给列表层的数据与跳转动作。
///
/// 数据源（问主机摘要）与展示（胶囊栏 / 独立来源列表）分开：列表层自己持有
/// `selectedFolder`，切来源只换主体，不重新问主机。
class SessionFolderController {
  const SessionFolderController({
    required this.folders,
    required this.peerId,
    required this.remoteAgentId,
    required this.client,
    required this.openSession,
    required this.viewRun,
    required this.afterFork,
  });

  /// 可展示的非空来源组（已排除主机 `flow` 组，必要时合入本机节点会话组）。
  final List<SessionFolderSummary> folders;
  final String peerId;
  final String remoteAgentId;
  final HubFoldedSessions client;

  final void Function(BuildContext context, FoldedSession session) openSession;
  final void Function(BuildContext context, FoldedSession session) viewRun;

  /// 分叉成功后刷新主机名单与胶囊计数。
  final Future<void> Function(String sessionId) afterFork;

  bool contains(SessionFolderKind kind) =>
      folders.any((folder) => folder.kind == kind);
}

typedef SessionFoldersBuilder = Widget Function(
  BuildContext context,
  SessionFolderController folders,
);

/// 来源组的轻量数据源：自己向主机要摘要，用 [builder] 把胶囊数据与跳转动作
/// 交给会话列表层渲染。组件本身不画任何行 —— 折叠手风琴已换成横向胶囊栏。
///
/// 主机是权威，但主机没回（离线、旧版本不认折叠视图）时不清缓存：首帧先用
/// [FoldedFolderMemory] 里上次的摘要画胶囊栏，避免列表下移，等回包到了再换。
/// 从来没有过摘要的新 Agent 才得到空的 [folders]，调用方直接不画胶囊栏。
///
/// 「工作流」例外：主机那一组列的是运行（开跑时的那句话），运行记录在工作流
/// 页面看。抽屉里这一组改放这个 Agent 自己的节点会话（[flowTasks]）。
class AgentSessionFolders extends StatefulWidget {
  const AgentSessionFolders({
    super.key,
    required this.peerId,
    required this.remoteAgentId,
    required this.builder,
    this.refreshTick,
    this.client,
    this.onForked,
    this.refresh,
    this.flowTasks = const [],
    this.flowLatestTitle = '',
    this.flowTaskTile,
  });

  final String peerId;

  /// 主机上的 Agent id（不是本机的 RemoteAgent.id）。
  final String remoteAgentId;
  final SessionFoldersBuilder builder;
  final Listenable? refreshTick;
  final HubFoldedSessions? client;

  /// 分叉成功：主机上多了一条私聊，调用方刷新平铺名单。
  final void Function(String sessionId)? onForked;

  /// 分叉后把主机名单再对齐一次，让新私聊立刻出现在平铺列表里。
  /// 测试里换成假的；为空时用 [PeerAgentClientService.refreshAgentSessions]。
  final Future<void> Function(String peerId, String remoteAgentId)? refresh;

  /// 这个 Agent 在工作流里的节点会话。非空时合成「工作流」胶囊。
  final List<Channel> flowTasks;

  /// 主机摘要用不上这个字段，仅为构造本机 flow 组的 `latestTitle` 保留。
  final String flowLatestTitle;

  /// 有值才把本机节点会话算成一个来源组（列表层会用同一套行渲染它）。
  final Widget Function(Channel session)? flowTaskTile;

  @override
  State<AgentSessionFolders> createState() => _AgentSessionFoldersState();
}

class _AgentSessionFoldersState extends State<AgentSessionFolders> {
  late final HubFoldedSessions _client = widget.client ?? HubFoldedSessions();
  List<SessionFolderSummary> _folders = const [];

  /// 并发的摘要请求只认最后一次：refreshTick 与分叉后的 _load() 可能同时在
  /// 飞，旧回包不能覆盖新的计数。
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _folders = FoldedFolderMemory.read(widget.peerId, widget.remoteAgentId);
    widget.refreshTick?.addListener(_load);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant AgentSessionFolders oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTick != widget.refreshTick) {
      oldWidget.refreshTick?.removeListener(_load);
      widget.refreshTick?.addListener(_load);
    }
    if (oldWidget.peerId == widget.peerId &&
        oldWidget.remoteAgentId == widget.remoteAgentId) {
      return;
    }
    _folders = FoldedFolderMemory.read(widget.peerId, widget.remoteAgentId);
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.refreshTick?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    final peerId = widget.peerId;
    final agentId = widget.remoteAgentId;
    final summary = await _client.summary(peerId, agentId);
    if (!mounted || summary == null || generation != _loadGeneration) return;
    if (widget.peerId != peerId || widget.remoteAgentId != agentId) return;
    final next = summary.folders;
    FoldedFolderMemory.write(peerId, agentId, next);
    // 和上次画出来的一样就别 setState：重建会让私聊行抖一下，点下去容易点错。
    if (!_sameFolders(_folders, next)) {
      setState(() => _folders = next);
    }
  }

  bool _sameFolders(
    List<SessionFolderSummary> a,
    List<SessionFolderSummary> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final left = a[i];
      final right = b[i];
      if (left.kind != right.kind ||
          left.count != right.count ||
          left.updatedAt != right.updatedAt ||
          left.latestTitle != right.latestTitle) {
        return false;
      }
    }
    return true;
  }

  /// 分叉出来的新私聊要马上能在平铺列表里看到：主机名单再对齐一次，
  /// 顺手把折叠组的条数也刷一遍（分叉不改折叠组，但时间会变）。
  Future<void> _afterFork(String sessionId) async {
    final refresh = widget.refresh;
    if (refresh == null) {
      await PeerAgentClientService.instance.refreshAgentSessions(
        peerId: widget.peerId,
        remoteAgentId: widget.remoteAgentId,
      );
    } else {
      await refresh(widget.peerId, widget.remoteAgentId);
    }
    await _load();
    // 必须等主机名单镜像进本地库之后才通知调用方重拉平铺名单，
    // 否则 ChatScreen 查到的仍是分叉前的旧列表。
    widget.onForked?.call(sessionId);
  }

  /// 点其中一项 → 打开它的会话。工作流条目有真会话 id 时按私聊打开
  /// （能继续聊 / 停止），旧条目才退回只读的运行视图。
  void _openSession(BuildContext context, FoldedSession session) {
    // A9-3：只有 flow 分支的 `origin.from_agent` 是这个节点的 agent。
    // delegated / history / 群聊条目的 from_agent 是**发起方**（历史数据是
    // 惜宝 id），拿它当会话归属会让历史页 / fork 打不开；它们一律用抽屉
    // 当前选中的 agent。
    final drawerAgent = widget.remoteAgentId;
    final fromAgent = session.fromAgent.trim();
    final sessionAgent = fromAgent.isNotEmpty ? fromAgent : drawerAgent;
    if (session.isFlow && session.runId.isNotEmpty) {
      final sessionId = flowFoldedSessionId(session.sessionId);
      if (sessionId != null) {
        unawaited(openFlowNodeSession(
          peerId: widget.peerId,
          sessionId: sessionId,
          remoteAgentId: sessionAgent,
          title: session.title.isEmpty ? session.sessionId : session.title,
        ));
        return;
      }
      viewRun(context, session);
      return;
    }
    if (session.isGroup && session.groupId.isNotEmpty) {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => GroupViewScreen(
          peerId: widget.peerId,
          agentId: drawerAgent,
          groupId: session.groupId,
          groupSessionId: session.groupSessionId,
          title: session.title,
          foldedSessionId: session.sessionId,
          client: _client,
          onForked: (id) => unawaited(_afterFork(id)),
        ),
      ));
      return;
    }
    // 引擎客户端 / 终端 / 其他 Agent 发起：走主机的会话历史，只读，可分叉。
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SessionHistoryScreen.forFolderSession(
        peerId: widget.peerId,
        agentId: drawerAgent,
        sessionId: session.sessionId,
        title: session.title.isEmpty ? session.sessionId : session.title,
        client: _client,
        onForked: (id) => unawaited(_afterFork(id)),
      ),
    ));
  }

  /// 长按 / 「更多」里的「查看运行」。
  void viewRun(BuildContext context, FoldedSession session) {
    if (session.runId.isEmpty) return;
    pushFlowRunScreen(
      context,
      peerId: widget.peerId,
      runId: session.runId,
      title: session.title,
      // 运行被删掉：节点会话也一起隐藏了，重刷一下条数。
      onDeleted: () => unawaited(_load()),
    );
  }

  /// 主机的「工作流」组是按运行汇总的入口，运行记录不放在这个抽屉里。
  List<SessionFolderSummary> _visibleFolders() {
    final folders = [
      for (final folder in _folders)
        if (folder.kind != SessionFolderKind.flow) folder,
    ];
    if (widget.flowTasks.isEmpty || widget.flowTaskTile == null) return folders;
    final flow = SessionFolderSummary(
      kind: SessionFolderKind.flow,
      count: widget.flowTasks.length,
      updatedAt: 0,
      latestTitle: widget.flowLatestTitle,
    );
    var at = folders.length;
    for (var i = 0; i < folders.length; i++) {
      final kind = folders[i].kind;
      if (kind == SessionFolderKind.ide || kind == SessionFolderKind.terminal) {
        at = i;
        break;
      }
    }
    return [...folders.sublist(0, at), flow, ...folders.sublist(at)];
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(
      context,
      SessionFolderController(
        folders: _visibleFolders(),
        peerId: widget.peerId,
        remoteAgentId: widget.remoteAgentId,
        client: _client,
        openSession: _openSession,
        viewRun: viewRun,
        afterFork: _afterFork,
      ),
    );
  }
}
