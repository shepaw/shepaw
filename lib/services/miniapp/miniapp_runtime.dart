/// AI 应用无头页面运行时（P0-8，Dart 镜像）。
///
/// 语义逐条镜像主机 Rust 端 `shepaw-app-runtime`：`setData` 浅合并、
/// `HostOutcome` patch 的应用顺序、导航栈与生命周期、列表 `key` 稳定、
/// per-instance `revision`、`requestId` 幂等、effect 末尾性校验、编译树渲染。
/// 纯 Dart：不读时钟、不做 IO、不碰平台插件；能力只经注入的
/// [MiniAppHostExecutor]。
///
/// 依据 `docs/ai_app_runtime_design.md`（Q1 / Q3 / Q5 = A）。
library;

import 'dart:async';
import 'dart:convert';

import '../local_user_identity.dart';
import 'miniapp_binding_eval.dart';
import 'miniapp_capability_contract.dart';
import 'miniapp_host_executor.dart';
import 'miniapp_runtime_types.dart';

export 'miniapp_host_executor.dart';
export 'miniapp_runtime_types.dart';

const int miniAppRequestTtlMs = 10 * 60 * 1000;

class _PageInstance {
  _PageInstance({
    required this.instanceId,
    required this.pageId,
    required this.state,
    required this.derived,
    required this.tree,
    required this.hasTree,
    required this.bindings,
    required this.lists,
    required this.revision,
  });

  final String instanceId;
  final String pageId;
  Map<String, Object?> state;
  Map<String, Object?> derived;

  /// 编译树。`renderPatch` 可能把节点（包括根）替换成任意 JSON 值，
  /// 所以这里可写；`null` 只有在 [hasTree] 为 false 时才表示「页面没有树」。
  Object? tree;
  bool hasTree;
  Map<String, MiniAppBinding> bindings;
  List<MiniAppListSpec> lists;
  int revision;
  final Set<String> stale = <String>{};
  List<String> keys = <String>[];
  List<String> nodeIds = <String>[];
}

class MiniAppRuntime {
  MiniAppRuntime._({
    required this.appId,
    required this.appSessionId,
    required this.rootPage,
    required this.openPages,
    required this.pages,
    required this.actions,
    required this.env,
    required this.allowedImageHosts,
    required this.networkImagesAllowed,
    required this.executor,
    required this.valueEffectsAllowed,
  });

  /// 构造并完成初始化，第二个元素是初始化 `StepOutput`（设计 §2.3 / §3）。
  factory MiniAppRuntime({
    required MiniAppRuntimeConfig config,
    required MiniAppHostExecutor executor,
    MiniAppRuntimeEnv? env,
  }) {
    final runtime = MiniAppRuntime._(
      appId: config.appId,
      appSessionId: config.appSessionId,
      rootPage: config.rootPage,
      openPages: config.openPages,
      // 复制成可变 map：热更新要能原地替换定义，不能让调用方传进来的
      // const 集合炸掉。
      pages: Map<String, MiniAppPageDef>.from(config.pages),
      actions: config.actions == null
          ? null
          : Map<String, MiniAppActionDef>.from(config.actions!),
      env: env ?? config.env,
      allowedImageHosts: List<String>.unmodifiable(config.allowedImageHosts),
      networkImagesAllowed: config.networkImagesAllowed,
      executor: executor,
      valueEffectsAllowed: config.valueEffectsAllowed,
    );
    runtime._initFuture = runtime._initialize(config);
    return runtime;
  }

  final String appId;
  final String appSessionId;
  final String rootPage;
  final bool openPages;
  final Map<String, MiniAppPageDef> pages;
  Map<String, MiniAppActionDef>? actions;
  final MiniAppRuntimeEnv env;
  // 热更新可以改 app.json 的 network/permissions，字段跟着换树一起更新。
  List<String> allowedImageHosts;
  bool networkImagesAllowed;
  final MiniAppHostExecutor executor;

  /// E1-8：Phase 2 已装会话置 true，放开「需回值 call 出现在 steps 中间」
  /// 并按 §6.5 契约表校验步骤参数；默认 false 保持语料的旧规则。
  final bool valueEffectsAllowed;

  /// 模型层 `onEvent` 键校验结果（系统事件白名单 + 应用自定义事件）。
  List<String> get invalidOnEventKeys => <String>[
        for (final page in pages.values) ...page.invalidOnEventKeys,
      ];

  final List<_PageInstance> _stack = <_PageInstance>[];
  final Map<String, MiniAppRequestRecord> _requests =
      <String, MiniAppRequestRecord>{};
  bool _closed = false;
  int _nextEvent = 0;
  int _nextInstance = 1;
  int? _nowMs;
  late final Future<MiniAppStepOutput> _initFuture;
  MiniAppStepOutput? _initOutput;

  /// 构造时产出的初始化 `StepOutput`。
  Future<MiniAppStepOutput> get ready async =>
      _initOutput ??= await _initFuture;

  MiniAppStepOutput get initOutput {
    final output = _initOutput;
    if (output == null) {
      throw StateError(
        'MiniAppRuntime is not initialized; await runtime.ready',
      );
    }
    return output;
  }

  MiniAppRuntimeSnapshot get snapshot {
    if (_closed || _stack.isEmpty) {
      return MiniAppRuntimeSnapshot.closed();
    }
    final counts = <String, int>{};
    for (final instance in _stack) {
      counts[instance.pageId] = (counts[instance.pageId] ?? 0) + 1;
    }
    final states = <String, Map<String, Object?>>{};
    final revisions = <String, int>{};
    // page_id → 实例的映射只在同名页面唯一时成立。
    for (final instance in _stack) {
      if (counts[instance.pageId] == 1) {
        states[instance.pageId] = Map<String, Object?>.of(instance.state);
        revisions[instance.pageId] = instance.revision;
      }
    }
    final top = _stack.last;
    return MiniAppRuntimeSnapshot(
      page: top.pageId,
      stack: _stack.map((instance) => instance.pageId).toList(),
      state: Map<String, Object?>.of(top.state),
      states: states,
      derived: Map<String, Object?>.of(top.derived),
      tree: _resolvedTree(top),
      revision: top.revision,
      revisions: revisions,
      keys: List<String>.of(top.keys),
      nodeIds: List<String>.of(top.nodeIds),
      stale: (top.stale.toList()..sort()),
      closed: false,
    );
  }

  MiniAppRequestRecord? requestRecord(String requestId) => _requests[requestId];

  /// P0-9：当前栈顶实例的原始（未求值）渲染树。
  ///
  /// 渲染器按节点逐项求值，事件 handler 要等到触发时再带 `event` / `item`
  /// 解析，因此不能直接用 `snapshot.tree`（它已经用页面 state 求过一遍）。
  Object? get rawTree => _stack.isEmpty ? null : _deepCopy(_stack.last.tree);

  /// P1-3 草稿热更新：只换「编译产物」（树 / 绑定 / 列表规格 / 动作定义），
  /// 页面栈、每页 state、derived、revision、幂等记录一律不动。
  /// 这样作者改一句文案时，输入框里的草稿、列表滚动到的位置和已经跑过的
  /// onLoad 结果都还在（§10.1「保留页面状态」）。
  /// 返回 false 表示列表展开失败（新树引用的 state 不是合法列表），
  /// 调用方应当把它当诊断上报，而不是静默留下半棵树。
  bool replaceDefinitions({
    required Map<String, MiniAppPageDef> pages,
    Map<String, MiniAppActionDef>? actions,
    bool fullSnapshot = true,
    List<String>? allowedImageHosts,
    bool? networkImagesAllowed,
  }) {
    if (_closed) return false;
    // 先存旧状态：任何 _resync 失败都要整体回滚，不能留下半应用的新树
    // 还宣称「已保留上一棵树」。
    final oldPages = Map<String, MiniAppPageDef>.from(this.pages);
    final oldActions = this.actions == null
        ? null
        : Map<String, MiniAppActionDef>.from(this.actions!);
    final oldHosts = List<String>.from(this.allowedImageHosts);
    final oldNetworkAllowed = this.networkImagesAllowed;
    final saved = <Map<String, Object?>>[
      for (final instance in _stack)
        <String, Object?>{
          'tree': instance.tree,
          'hasTree': instance.hasTree,
          'bindings': instance.bindings,
          'lists': instance.lists,
          'keys': instance.keys,
          'nodeIds': instance.nodeIds,
        },
    ];
    void rollback() {
      this.pages
        ..clear()
        ..addAll(oldPages);
      // oldActions 允许为 null（opaque actions 会话）；必须无条件写回，
      // 否则「已保留上一棵树」时动作表会残留本次热更新的新注册表。
      this.actions = oldActions;
      this.allowedImageHosts = oldHosts;
      this.networkImagesAllowed = oldNetworkAllowed;
      for (var i = 0; i < _stack.length; i++) {
        final instance = _stack[i];
        final snapshot = saved[i];
        instance.tree = snapshot['tree'];
        instance.hasTree = snapshot['hasTree']! as bool;
        instance.bindings =
            snapshot['bindings']! as Map<String, MiniAppBinding>;
        instance.lists = snapshot['lists']! as List<MiniAppListSpec>;
        instance.keys = snapshot['keys']! as List<String>;
        instance.nodeIds = snapshot['nodeIds']! as List<String>;
      }
    }

    if (fullSnapshot) {
      this.pages.clear();
    }
    this.pages.addAll(pages);
    if (actions != null) this.actions = actions;
    if (allowedImageHosts != null) {
      this.allowedImageHosts = List<String>.unmodifiable(allowedImageHosts);
    }
    if (networkImagesAllowed != null) {
      this.networkImagesAllowed = networkImagesAllowed;
    }
    var ok = true;
    for (final instance in _stack) {
      final def = this.pages[instance.pageId];
      if (def == null) continue;
      instance.tree = def.tree == null ? null : _deepCopy(def.tree);
      instance.hasTree = def.tree != null;
      instance.bindings = def.bindings;
      // 和 _mount 一样用 _pageLists 合并 `list` + `lists` 并去重。
      instance.lists = _pageLists(def);
      if (!_resync(instance)) ok = false;
    }
    if (!ok) rollback();
    return ok;
  }

  /// P0-9：按列表项 / 事件上下文解析一个节点或子树。
  Object? resolveNode(
    Object? node, {
    Map<String, Object?>? item,
    Map<String, Object?>? event,
    Map<String, Object?>? input,
  }) {
    if (_stack.isEmpty) return _deepCopy(node);
    final top = _stack.last;
    return _resolveTree(
      node,
      top.bindings,
      top.state,
      top.derived,
      item: item,
      event: event,
      input: input,
      frozenEnv: MiniAppFrozenEnv(
        now: env.now,
        uuid: env.uuid,
        timezone: env.timezone,
      ),
      extraContext: <String, Object?>{
        'env': <String, Object?>{
          if (env.now != null) 'now': env.now,
          if (env.timezone != null) 'timezone': env.timezone,
          if (env.uuid != null) 'uuid': env.uuid,
          if (env.platform != null) 'platform': env.platform,
          if (env.locale != null) 'locale': env.locale,
          if (env.theme != null) 'theme': env.theme,
        },
        'app': <String, Object?>{'id': appId, 'sessionId': appSessionId},
        'user': <String, Object?>{
          'id': LocalUserIdentity.id,
          'name': LocalUserIdentity.displayName,
        },
      },
    );
  }

  /// 丢弃 10 分钟前的幂等记录。运行时没有时钟，`nowMs` 由调用方提供。
  ///
  /// 第一次调用同时把此前创建、还没有时间戳的记录锚定到 `nowMs`（设计 §8、
  /// Rust `gc_requests` 的 `get_or_insert` 语义），否则 unix 时间戳会把它们
  /// 当成 epoch 直接淘汰。
  void gcRequests(int nowMs) {
    _nowMs = nowMs;
    final kept = <String, MiniAppRequestRecord>{};
    _requests.forEach((requestId, record) {
      final created = record.createdMs ?? nowMs;
      final age = nowMs >= created ? nowMs - created : 0;
      if (age < miniAppRequestTtlMs) {
        kept[requestId] = record.createdMs == null
            ? MiniAppRequestRecord(
                outcome: record.outcome,
                eventIndex: record.eventIndex,
                createdMs: nowMs,
              )
            : record;
      }
    });
    _requests
      ..clear()
      ..addAll(kept);
  }

  Future<MiniAppStepOutput> applyEvent(MiniAppRuntimeEvent event) async {
    await ready;
    final index = _nextEvent;
    _nextEvent += 1;
    if (_closed || _stack.isEmpty) {
      return _finish(
        diagnostics: const <MiniAppDiagnostic>[],
        effects: const <MiniAppRuntimeEffect>[],
        lifecycle: const <String>[],
        committed: false,
        replayed: false,
      );
    }
    switch (event) {
      case MiniAppSetDataEvent(:final patch):
        return _applySetData(patch, index);
      case MiniAppInvokeEvent(
          :final action,
          :final requestId,
          :final input,
          :final revision,
        ):
        return _applyInvoke(action, requestId, input, revision, index);
      case MiniAppEvalEvent(
          :final requestId,
          :final changedPaths,
          :final revision,
        ):
        return _applyEval(requestId, changedPaths, revision, index);
      case MiniAppNavigateEvent(:final page, :final params):
        return _applyNavigate(page, params, index);
      case MiniAppBackEvent():
        return _applyBack();
      case MiniAppAppEvent(:final name, :final payload):
        return _applyAppEvent(name, payload, index);
      case MiniAppUnknownEvent():
        return _finish(
          diagnostics: <MiniAppDiagnostic>[
            MiniAppDiagnostic(index: index, code: 'E_INPUT_INVALID'),
          ],
          effects: const <MiniAppRuntimeEffect>[],
          lifecycle: const <String>[],
          committed: false,
          replayed: false,
        );
    }
  }

  Future<MiniAppStepOutput> applyHandler(
    String nodeId,
    String eventName,
    String requestId, {
    Map<String, Object?>? item,
    Map<String, Object?>? event,
    Map<String, Object?> input = const <String, Object?>{},
  }) async {
    await ready;
    if (_closed || _stack.isEmpty) {
      return _finish(
        diagnostics: const <MiniAppDiagnostic>[],
        effects: const <MiniAppRuntimeEffect>[],
        lifecycle: const <String>[],
        committed: false,
        replayed: false,
      );
    }
    if (nodeId.isEmpty || eventName.isEmpty) {
      return _finish(
        diagnostics: <MiniAppDiagnostic>[
          MiniAppDiagnostic(index: _nextEvent, code: 'E_INPUT_INVALID'),
        ],
        effects: const <MiniAppRuntimeEffect>[],
        lifecycle: const <String>[],
        committed: false,
        replayed: false,
      );
    }
    final index = _nextEvent;
    _nextEvent += 1;
    if (executor is! MiniAppHandlerExecutor) {
      return _finish(
        diagnostics: <MiniAppDiagnostic>[
          MiniAppDiagnostic(
            index: index,
            code: 'E_CAPABILITY_UNSUPPORTED',
            message: 'host executor does not support event handler steps',
          ),
        ],
        effects: const <MiniAppRuntimeEffect>[],
        lifecycle: const <String>[],
        committed: false,
        replayed: false,
      );
    }
    final handlerExecutor = executor as MiniAppHandlerExecutor;
    final top = _stack.last;
    final outcome = await handlerExecutor.executeHandler(
      MiniAppHostHandler(
        appId: appId,
        appSessionId: appSessionId,
        pageId: top.pageId,
        pageSessionId: top.instanceId,
        instanceId: top.instanceId,
        requestId: requestId,
        nodeId: nodeId,
        eventName: eventName,
        stateSubset: Map<String, Object?>.of(top.state),
        revision: top.revision,
        env: env,
        item: item,
        event: event,
        input: input,
      ),
    );
    return _applyOutcome(outcome, index);
  }

  // -------------------------------------------------------------------------
  // 初始化
  // -------------------------------------------------------------------------

  Future<MiniAppStepOutput> _initialize(MiniAppRuntimeConfig config) async {
    final mounted = await _mount(
      rootPage,
      const <String, Object?>{},
      preset: config.rootState,
      revision: config.rootRevision,
    );
    _stack.add(mounted.instance);
    final diagnostics = <MiniAppDiagnostic>[];
    if (mounted.listError) {
      diagnostics.add(
        const MiniAppDiagnostic(index: -1, code: 'E_PAGE_NODE_INVALID'),
      );
    }
    final lifecycle = <String>['$rootPage.onLoad', '$rootPage.onShow'];
    return _finish(
      diagnostics: diagnostics,
      effects: List<MiniAppRuntimeEffect>.of(config.rootEffects),
      lifecycle: lifecycle,
      committed: false,
      replayed: false,
    );
  }

  // -------------------------------------------------------------------------
  // 事件
  // -------------------------------------------------------------------------

  MiniAppStepOutput _applySetData(Map<String, Object?> patch, int index) {
    final top = _stack.length - 1;
    final beforeState = Map<String, Object?>.of(_stack[top].state);
    final beforeDerived = Map<String, Object?>.of(_stack[top].derived);
    final beforeTree = _resolvedTree(_stack[top]);
    _applyPatch(_stack[top].state, patch);
    final keys = _changedKeys(beforeState, _stack[top].state);
    _markStale(top, keys);
    final diagnostics = <MiniAppDiagnostic>[];
    if (keys.isNotEmpty && !_resyncList(top)) {
      diagnostics.add(
        MiniAppDiagnostic(index: index, code: 'E_PAGE_NODE_INVALID'),
      );
    }
    final changed = _instanceChanged(
      top,
      beforeState,
      beforeDerived,
      beforeTree,
    );
    if (changed) _stack[top].revision += 1;
    return _finish(
      diagnostics: diagnostics,
      effects: const <MiniAppRuntimeEffect>[],
      lifecycle: const <String>[],
      committed: changed,
      replayed: false,
    );
  }

  Future<MiniAppStepOutput> _applyInvoke(
    String action,
    String requestId,
    Map<String, Object?> input,
    int? revision,
    int index,
  ) async {
    final replay = _replayOrReject(requestId, action, revision, index);
    if (replay != null) return replay;
    final outcome = await _callInvoke(action, requestId, input);
    if (!_isRetryableHostError(outcome.error?.code)) {
      _remember(requestId, index, outcome);
    }
    return _applyOutcome(outcome, index);
  }

  Future<MiniAppStepOutput> _applyEval(
    String requestId,
    List<String> changedPaths,
    int? revision,
    int index,
  ) async {
    final replay = _replayOrReject(requestId, null, revision, index);
    if (replay != null) return replay;
    final outcome = await _callEval(requestId, changedPaths);
    if (!_isRetryableHostError(outcome.error?.code)) {
      _remember(requestId, index, outcome);
    }
    return _applyOutcome(outcome, index);
  }

  MiniAppStepOutput? _replayOrReject(
    String requestId,
    String? action,
    int? revision,
    int index,
  ) {
    if (_requests.containsKey(requestId)) {
      return _finish(
        diagnostics: const <MiniAppDiagnostic>[],
        effects: const <MiniAppRuntimeEffect>[],
        lifecycle: const <String>[],
        committed: false,
        replayed: true,
      );
    }
    if (action != null) {
      final code = _checkAction(action);
      if (code != null) {
        return _finish(
          diagnostics: <MiniAppDiagnostic>[
            MiniAppDiagnostic(index: index, code: code),
          ],
          effects: const <MiniAppRuntimeEffect>[],
          lifecycle: const <String>[],
          committed: false,
          replayed: false,
        );
      }
    }
    if (revision != null) {
      final current = _stack.isEmpty ? 0 : _stack.last.revision;
      if (revision != current) {
        return _finish(
          diagnostics: <MiniAppDiagnostic>[
            MiniAppDiagnostic(index: index, code: 'E_REVISION_STALE'),
          ],
          effects: const <MiniAppRuntimeEffect>[],
          lifecycle: const <String>[],
          committed: false,
          replayed: false,
        );
      }
    }
    return null;
  }

  String? _checkAction(String action) {
    final registry = actions;
    if (registry == null) return null;
    final def = registry[action];
    if (def == null) return 'E_ACTION_NOT_FOUND';
    if (def.type == MiniAppActionType.declarative) {
      // 复审 4 / pinned addendum §G：不在契约表的 call 名（media.session、
      // app.lease.*、device.camera/location/file …）优先于 offline 策略，
      // 返回 E_CAPABILITY_UNSUPPORTED，不能被 offline:"queue" 抢成 E_OFFLINE。
      for (final step in def.steps) {
        final gate = validateCallGate(step.call);
        if (gate != null) return gate;
      }
      // D24 第 12 / 17 条：offline:"queue" → E_OFFLINE；
      // confirm:true + queue → E_INPUT_INVALID（pinned addendum §G）。
      final offlineCode =
          validateOfflinePolicy(def.offline, confirm: def.confirm);
      if (offlineCode != null) return offlineCode;
      if (!_effectsAreTerminal(
        def.steps,
        allowValueEffects: valueEffectsAllowed,
      )) {
        return kMiniAppErrorEffectNotTerminal;
      }
      if (valueEffectsAllowed) {
        // Phase 2 声明期镜像：未知 call / 排除项 / 非法参数一律拦下；
        // `events.emit` 的 name 允许系统白名单或页面 onEvent 声明过的自定义事件。
        final declaredEvents = <String>{
          for (final page in pages.values) ...page.onEvent.keys,
        };
        for (final step in def.steps) {
          final code = validateStepCall(
            step.call,
            step.args,
            declaredEvents: declaredEvents,
          );
          if (code != null) return code;
        }
      }
    }
    return null;
  }

  Future<MiniAppStepOutput> _applyOutcome(
    MiniAppHostOutcome outcome,
    int index,
  ) async {
    final error = outcome.error;
    if (error != null) {
      return _finish(
        diagnostics: <MiniAppDiagnostic>[
          MiniAppDiagnostic(
            index: index,
            code: error.code,
            message: error.message,
          ),
        ],
        effects: const <MiniAppRuntimeEffect>[],
        lifecycle: const <String>[],
        committed: false,
        replayed: false,
      );
    }
    final top = _stack.length - 1;
    final beforeState = Map<String, Object?>.of(_stack[top].state);
    final beforeDerived = Map<String, Object?>.of(_stack[top].derived);
    final beforeTree = _resolvedTree(_stack[top]);

    final statePatch = outcome.statePatch;
    _applyPatch(_stack[top].state, statePatch ?? outcome.data);
    final keys = _changedKeys(beforeState, _stack[top].state);
    _markStale(top, keys);

    final revisionBefore = _stack[top].revision;
    final base = outcome.baseRevision ?? outcome.renderPatch?.baseRevision;
    final diagnostics = <MiniAppDiagnostic>[];
    final discard = base != null && base != revisionBefore;
    if (discard) {
      diagnostics.add(
        MiniAppDiagnostic(index: index, code: 'E_REVISION_STALE'),
      );
    } else {
      final derivedPatch = outcome.derivedPatch;
      if (derivedPatch != null) {
        _applyPatch(_stack[top].derived, derivedPatch);
        for (final key in derivedPatch.keys) {
          _stack[top].stale.remove(key);
        }
      }
      final renderPatch = outcome.renderPatch;
      if (renderPatch != null && _stack[top].hasTree) {
        _stack[top].tree = _replaceNodes(_stack[top].tree, renderPatch.nodes);
      }
    }
    if (keys.isNotEmpty && !_resyncList(top)) {
      diagnostics.add(
        MiniAppDiagnostic(index: index, code: 'E_PAGE_NODE_INVALID'),
      );
    }
    final changed = _instanceChanged(
      top,
      beforeState,
      beforeDerived,
      beforeTree,
    );
    if (changed) _stack[top].revision += 1;

    final nav = await _applyNavEffects(outcome.effects, index);
    diagnostics.addAll(nav.diagnostics);
    return _finish(
      diagnostics: diagnostics,
      effects: outcome.effects,
      lifecycle: nav.lifecycle,
      committed: changed,
      replayed: false,
    );
  }

  Future<({List<String> lifecycle, List<MiniAppDiagnostic> diagnostics})>
      _applyNavEffects(List<MiniAppRuntimeEffect> effects, int index) async {
    final lifecycle = <String>[];
    final diagnostics = <MiniAppDiagnostic>[];
    for (final effect in effects) {
      if (effect.call == 'ui.navigate') {
        final page = effect.args['page'];
        final pageName = page is String ? page : '';
        if (pageName.isEmpty) {
          diagnostics.add(
            MiniAppDiagnostic(index: index, code: 'E_INPUT_INVALID'),
          );
          continue;
        }
        final rawParams = effect.args['params'];
        final params = rawParams is Map
            ? rawParams.map<String, Object?>(
                (key, value) => MapEntry(key.toString(), value),
              )
            : const <String, Object?>{};
        final pushed = await _pushPage(pageName, params, index);
        if (pushed.ok) {
          lifecycle.addAll(pushed.lifecycle);
          diagnostics.addAll(pushed.diagnostics);
        } else {
          diagnostics.add(pushed.error!);
        }
      } else if (effect.call == 'ui.back') {
        lifecycle.addAll(_popPage());
      }
    }
    return (lifecycle: lifecycle, diagnostics: diagnostics);
  }

  Future<MiniAppStepOutput> _applyNavigate(
    String page,
    Map<String, Object?> params,
    int index,
  ) async {
    final pushed = await _pushPage(page, params, index);
    if (pushed.ok) {
      return _finish(
        diagnostics: pushed.diagnostics,
        effects: const <MiniAppRuntimeEffect>[],
        lifecycle: pushed.lifecycle,
        committed: false,
        replayed: false,
      );
    }
    return _finish(
      diagnostics: <MiniAppDiagnostic>[pushed.error!],
      effects: const <MiniAppRuntimeEffect>[],
      lifecycle: const <String>[],
      committed: false,
      replayed: false,
    );
  }

  Future<MiniAppStepOutput> _applyBack() async {
    final lifecycle = _popPage();
    return _finish(
      diagnostics: const <MiniAppDiagnostic>[],
      effects: const <MiniAppRuntimeEffect>[],
      lifecycle: lifecycle,
      committed: false,
      replayed: false,
    );
  }

  Future<MiniAppStepOutput> _applyAppEvent(
    String name,
    Map<String, Object?> payload,
    int index,
  ) async {
    // E1-8：未知事件名 / 凭据类 payload / 超限 / 非对象一律忽略并留诊断，
    // 不落聊天、不派发页面处理器（protocol.md §3）。
    final invalid = validateEvent(name, payload);
    if (invalid != null) {
      return _finish(
        diagnostics: <MiniAppDiagnostic>[
          MiniAppDiagnostic(
            index: index,
            code: kMiniAppErrorInputInvalid,
            message: 'ignored app_event "$name": $invalid',
          ),
        ],
        effects: const <MiniAppRuntimeEffect>[],
        lifecycle: const <String>[],
        committed: false,
        replayed: false,
      );
    }
    final pageId = _stack.last.pageId;
    final handler = pages[pageId]?.onEvent[name];
    if (handler != null) {
      return _applyNavigate(handler.navigate, handler.params, index);
    }
    if (name == 'notification.clicked') {
      final link = payload['deepLink'];
      if (link is String) {
        final parsed = _parseDeepLink(link);
        if (parsed != null) {
          return _applyNavigate(parsed.page, parsed.params, index);
        }
      }
    }
    // 声明过处理器的已在上面处理；未声明处理器的已知系统事件静默忽略。
    return _finish(
      diagnostics: const <MiniAppDiagnostic>[],
      effects: const <MiniAppRuntimeEffect>[],
      lifecycle: const <String>[],
      committed: false,
      replayed: false,
    );
  }

  // -------------------------------------------------------------------------
  // 导航栈
  // -------------------------------------------------------------------------

  Future<
      ({
        bool ok,
        List<String> lifecycle,
        List<MiniAppDiagnostic> diagnostics,
        MiniAppDiagnostic? error,
      })> _pushPage(String page, Map<String, Object?> params, int index) async {
    if (!_pageAllowed(page)) {
      return (
        ok: false,
        lifecycle: const <String>[],
        diagnostics: const <MiniAppDiagnostic>[],
        error: MiniAppDiagnostic(index: index, code: 'E_PAGE_NOT_FOUND'),
      );
    }
    final lifecycle = <String>[];
    if (_stack.isNotEmpty) {
      lifecycle.add('${_stack.last.pageId}.onHide');
    }
    final mounted = await _mount(page, params, preset: null, revision: 0);
    lifecycle.add('$page.onLoad');
    lifecycle.add('$page.onShow');
    _stack.add(mounted.instance);
    final diagnostics = mounted.listError
        ? <MiniAppDiagnostic>[
            MiniAppDiagnostic(index: index, code: 'E_PAGE_NODE_INVALID'),
          ]
        : const <MiniAppDiagnostic>[];
    return (
      ok: true,
      lifecycle: lifecycle,
      diagnostics: diagnostics,
      error: null,
    );
  }

  List<String> _popPage() {
    if (_stack.length > 1) {
      final popped = _stack.removeLast();
      final top = _stack.last.pageId;
      return <String>['${popped.pageId}.onUnload', '$top.onShow'];
    }
    if (_stack.isNotEmpty) {
      final root = _stack.removeLast();
      _closed = true;
      return <String>['${root.pageId}.onUnload'];
    }
    return <String>[];
  }

  bool _pageAllowed(String page) {
    return openPages || page == rootPage || pages.containsKey(page);
  }

  // -------------------------------------------------------------------------
  // 挂载与列表
  // -------------------------------------------------------------------------

  Future<_Mounted> _mount(
    String pageId,
    Map<String, Object?> params, {
    required Map<String, Object?>? preset,
    required int revision,
  }) async {
    final def = pages[pageId] ?? const MiniAppPageDef();
    final instanceId = 'i$_nextInstance';
    _nextInstance += 1;
    final state = <String, Object?>{};
    if (preset != null) {
      // 已初始化完成的根 state：原样采用（显式 null 也是有效值）。
      state.addAll(preset);
    } else {
      state.addAll(def.data);
      _applyPatch(state, params);
    }
    final loadRequest = def.onLoad?.resultRequestId;
    if (loadRequest != null) {
      final outcome = await _loadOutcome(
        loadRequest,
        pageId,
        instanceId,
        state,
      );
      if (outcome.error == null) {
        final patch = outcome.statePatch;
        if (patch != null) _applyPatch(state, patch);
      }
    }
    final instance = _PageInstance(
      instanceId: instanceId,
      pageId: pageId,
      state: state,
      derived: Map<String, Object?>.of(def.derived),
      tree: def.tree == null ? null : _deepCopy(def.tree),
      hasTree: def.tree != null,
      bindings: def.bindings,
      lists: _pageLists(def),
      revision: revision,
    );
    final ok = _resync(instance);
    return _Mounted(instance: instance, listError: !ok);
  }

  /// 同一个 `resultRequestId` 在一个 app session 只执行一次；之后同名挂载
  /// 仍把缓存的 `statePatch` 应用到新实例。
  Future<MiniAppHostOutcome> _loadOutcome(
    String requestId,
    String pageId,
    String instanceId,
    Map<String, Object?> state,
  ) async {
    final cached = _requests[requestId]?.outcome;
    if (cached != null) return cached;
    final outcome = await executor.invoke(
      MiniAppHostInvoke(
        appId: appId,
        appSessionId: appSessionId,
        pageId: pageId,
        pageSessionId: instanceId,
        instanceId: instanceId,
        actionId: 'onLoad',
        requestId: requestId,
        input: const <String, Object?>{},
        stateSubset: Map<String, Object?>.of(state),
        revision: 0,
        env: env,
      ),
    );
    final eventIndex = _nextEvent == 0 ? -1 : _nextEvent - 1;
    _remember(requestId, eventIndex, outcome);
    return outcome;
  }

  Future<MiniAppHostOutcome> _callInvoke(
    String action,
    String requestId,
    Map<String, Object?> input,
  ) {
    final top = _stack.last;
    return executor.invoke(
      MiniAppHostInvoke(
        appId: appId,
        appSessionId: appSessionId,
        pageId: top.pageId,
        pageSessionId: top.instanceId,
        instanceId: top.instanceId,
        actionId: action,
        requestId: requestId,
        input: input,
        stateSubset: Map<String, Object?>.of(top.state),
        revision: top.revision,
        env: env,
      ),
    );
  }

  Future<MiniAppHostOutcome> _callEval(
    String requestId,
    List<String> changedPaths,
  ) {
    final top = _stack.last;
    return executor.eval(
      MiniAppHostEval(
        appId: appId,
        appSessionId: appSessionId,
        pageId: top.pageId,
        pageSessionId: top.instanceId,
        instanceId: top.instanceId,
        requestId: requestId,
        changedPaths: changedPaths,
        stateSubset: Map<String, Object?>.of(top.state),
        revision: top.revision,
        env: env,
      ),
    );
  }

  void _remember(String requestId, int index, MiniAppHostOutcome outcome) {
    _requests[requestId] = MiniAppRequestRecord(
      outcome: outcome,
      eventIndex: index,
      createdMs: _nowMs,
    );
  }

  void _markStale(int index, List<String> changed) {
    if (changed.isEmpty) return;
    final bindings = _stack[index].bindings;
    bindings.forEach((slot, binding) {
      if (binding.kind == MiniAppBindingKind.host &&
          binding.deps.any((dep) => _depHits(dep, changed))) {
        _stack[index].stale.add(slot);
      }
    });
  }

  bool _resyncList(int index) => _resync(_stack[index]);

  bool _instanceChanged(
    int index,
    Map<String, Object?> beforeState,
    Map<String, Object?> beforeDerived,
    Object? beforeTree,
  ) {
    final instance = _stack[index];
    return !miniAppMapsEqual(beforeState, instance.state) ||
        !miniAppMapsEqual(beforeDerived, instance.derived) ||
        !miniAppJsonEquals(beforeTree, _resolvedTree(instance));
  }

  MiniAppStepOutput _finish({
    required List<MiniAppDiagnostic> diagnostics,
    required List<MiniAppRuntimeEffect> effects,
    required List<String> lifecycle,
    required bool committed,
    required bool replayed,
  }) {
    return MiniAppStepOutput(
      snapshot: snapshot,
      effects: effects,
      lifecycle: lifecycle,
      diagnostics: diagnostics,
      committed: committed,
      replayed: replayed,
    );
  }
}

class _Mounted {
  const _Mounted({required this.instance, required this.listError});

  final _PageInstance instance;
  final bool listError;
}

// ---------------------------------------------------------------------------
// 编译树渲染
// ---------------------------------------------------------------------------

Object? _resolvedTree(_PageInstance instance) {
  if (!instance.hasTree) return <String, Object?>{};
  return _resolveTree(
    instance.tree,
    instance.bindings,
    instance.state,
    instance.derived,
  );
}

Object? _resolveTree(
  Object? tree,
  Map<String, MiniAppBinding> bindings,
  Map<String, Object?> state,
  Map<String, Object?> derived, {
  Map<String, Object?>? item,
  Map<String, Object?>? event,
  Map<String, Object?>? input,
  MiniAppFrozenEnv? frozenEnv,
  Map<String, Object?>? extraContext,
}) {
  final slot = _asSlot(tree);
  if (slot != null) {
    return _evalSlot(
      slot,
      bindings,
      state,
      derived,
      item: item,
      event: event,
      input: input,
      frozenEnv: frozenEnv,
      extraContext: extraContext,
    );
  }
  if (tree is String && tree.contains(r'${')) {
    final context = <String, Object?>{
      'state': state,
      if (item != null) 'item': item,
      if (event != null) 'event': event,
      if (input != null) 'input': input,
      ...?extraContext,
    };
    try {
      return evalMiniAppBinding(
        tree,
        context,
        scope: MiniAppBindingScope.local,
        env: frozenEnv,
      );
    } on MiniAppBindingError {
      try {
        return interpolateMiniAppBinding(
          tree,
          context,
          scope: MiniAppBindingScope.local,
          env: frozenEnv,
        );
      } on MiniAppBindingError {
        return null;
      }
    }
  }
  if (tree is Map) {
    final out = <String, Object?>{};
    tree.forEach((key, value) {
      out[key.toString()] = _resolveTree(
        value,
        bindings,
        state,
        derived,
        item: item,
        event: event,
        input: input,
        frozenEnv: frozenEnv,
        extraContext: extraContext,
      );
    });
    return out;
  }
  if (tree is List) {
    return tree
        .map<Object?>(
          (value) => _resolveTree(
            value,
            bindings,
            state,
            derived,
            item: item,
            event: event,
            input: input,
            frozenEnv: frozenEnv,
            extraContext: extraContext,
          ),
        )
        .toList();
  }
  return tree;
}

String? _asSlot(Object? value) {
  if (value is! Map || value.length != 1) return null;
  final slot = value[r'$slot'];
  return slot is String ? slot : null;
}

Object? _evalSlot(
  String slot,
  Map<String, MiniAppBinding> bindings,
  Map<String, Object?> state,
  Map<String, Object?> derived, {
  Map<String, Object?>? item,
  Map<String, Object?>? event,
  Map<String, Object?>? input,
  MiniAppFrozenEnv? frozenEnv,
  Map<String, Object?>? extraContext,
}) {
  final binding = bindings[slot];
  if (binding == null) return null;
  if (binding.kind == MiniAppBindingKind.host) {
    return derived.containsKey(slot) ? derived[slot] : null;
  }
  try {
    return evalMiniAppBinding(
      binding.expr,
      <String, Object?>{
        'state': state,
        if (item != null) 'item': item,
        if (event != null) 'event': event,
        if (input != null) 'input': input,
        ...?extraContext,
      },
      scope: MiniAppBindingScope.local,
      env: frozenEnv,
    );
  } on MiniAppBindingError {
    return null;
  }
}

/// 按节点 id / `$slot` 定位并替换子树。替换值可以是任意 JSON 值，
/// 包括标量与 `null`（与 Rust `replace_node` 的 `*node = replacement` 一致）。
/// 主机侧 `serde_json::Map` 未启用 `preserve_order`，键按字典序应用。
Object? _replaceNodes(Object? tree, Map<String, Object?> nodes) {
  var out = tree;
  final keys = nodes.keys.toList()..sort();
  for (final key in keys) {
    out = _replaceNode(out, key, nodes[key]);
  }
  return out;
}

Object? _replaceNode(Object? node, String key, Object? replacement) {
  if (_nodeMatches(node, key)) {
    return replacement;
  }
  if (node is Map) {
    final out = <String, Object?>{};
    node.forEach((childKey, child) {
      out[childKey.toString()] = _replaceNode(child, key, replacement);
    });
    return out;
  }
  if (node is List) {
    return node
        .map<Object?>((child) => _replaceNode(child, key, replacement))
        .toList();
  }
  return node;
}

bool _nodeMatches(Object? node, String key) {
  if (node is! Map) return false;
  if (node['id'] == key) return true;
  return node[r'$slot'] == key;
}

// ---------------------------------------------------------------------------
// 列表展开
// ---------------------------------------------------------------------------

bool _resync(_PageInstance instance) {
  if (instance.lists.isEmpty) {
    instance.keys = <String>[];
    instance.nodeIds = <String>[];
    return true;
  }
  final keys = <String>[];
  final nodeIds = <String>[];
  for (final spec in instance.lists) {
    final expanded = _expandList(spec, instance.state);
    if (expanded == null) {
      instance.keys = <String>[];
      instance.nodeIds = <String>[];
      return false;
    }
    for (final key in expanded.keys) {
      keys.add(key);
    }
    nodeIds.addAll(expanded.nodeIds);
  }
  instance.keys = keys;
  instance.nodeIds = nodeIds;
  return true;
}

/// 网络图片白名单 = manifest 声明的 network.allow ∩ 已授权的 net.request:*。
/// 初次渲染和草稿热更新必须走同一套规则，否则热更新会悄悄放开未授权域名。
List<String> miniAppEffectiveNetworkHosts(
    Object? network, Object? permissions) {
  List<String> strings(Object? value) => value is List
      ? value.whereType<String>().toList(growable: false)
      : const <String>[];
  bool matches(String host, String rule) {
    if (rule.startsWith('*.')) {
      final suffix = rule.substring(1);
      return host.endsWith(suffix) &&
          host.length > suffix.length &&
          !host.substring(0, host.length - suffix.length).contains('.');
    }
    return host == rule;
  }

  final manifestHosts = strings(network is Map ? network['allow'] : null)
      .map((host) => host.toLowerCase())
      .toSet();
  final grantedHosts = strings(permissions)
      .where((permission) => permission.startsWith('net.request:'))
      .map((permission) =>
          permission.substring('net.request:'.length).toLowerCase())
      .where((host) => host.isNotEmpty)
      .toSet();
  final effective = <String>{};
  for (final manifest in manifestHosts) {
    for (final granted in grantedHosts) {
      if (manifest == granted) {
        effective.add(manifest);
      } else if (!manifest.startsWith('*.') && matches(manifest, granted)) {
        effective.add(manifest);
      } else if (!granted.startsWith('*.') && matches(granted, manifest)) {
        effective.add(granted);
      }
    }
  }
  return effective.toList(growable: false);
}

List<MiniAppListSpec> _pageLists(MiniAppPageDef page) {
  final out = <MiniAppListSpec>[];
  final seen = <String>{};
  for (final spec in <MiniAppListSpec?>[page.list, ...page.lists]) {
    if (spec == null) continue;
    final key = '${spec.nodeId}\u0000${spec.itemsPath}\u0000${spec.keyPath}';
    if (seen.add(key)) out.add(spec);
  }
  return out;
}

({List<String> keys, List<String> nodeIds})? _expandList(
  MiniAppListSpec spec,
  Map<String, Object?> state,
) {
  final raw = _pathValue(state, spec.itemsPath);
  if (identical(raw, _missing)) {
    return (keys: <String>[], nodeIds: <String>[]);
  }
  if (raw is! List) return null;
  final keys = <String>[];
  final nodeIds = <String>[];
  final seen = <String>{};
  for (final item in raw) {
    if (item is! Map) return null;
    final rawKey = _pathValue(item, spec.keyPath);
    if (identical(rawKey, _missing)) return null;
    final key = _stringifyKey(rawKey);
    if (key == null) return null;
    if (!seen.add(key)) return null;
    keys.add(key);
    nodeIds.add('${spec.nodeId}@${_base64NoPad(key)}');
  }
  return (keys: keys, nodeIds: nodeIds);
}

String? _stringifyKey(Object? value) {
  if (value is String) return value;
  // JSON 整数先按整数原样字符串化：和 Rust `slots::stringify_key` 的
  // as_i64 / as_u64 分支一致。先 toDouble() 会让 2^53 以上的相邻 id
  // 变成同一个键，误报重复键并丢掉整张列表。
  if (value is int) return value.toString();
  if (value is double) {
    if (!value.isFinite) return null;
    if (value == value.truncateToDouble()) return value.toInt().toString();
    return null;
  }
  return null;
}

String _base64NoPad(String text) {
  var encoded = base64Encode(utf8.encode(text));
  while (encoded.endsWith('=')) {
    encoded = encoded.substring(0, encoded.length - 1);
  }
  return encoded;
}

// ---------------------------------------------------------------------------
// 浅合并与工具
// ---------------------------------------------------------------------------

/// 顶层浅合并：对象 / 数组整体替换，`null` 删除 key，`"a.b"` 是字面 key。
void _applyPatch(Map<String, Object?> map, Map<String, Object?> patch) {
  patch.forEach((key, value) {
    if (value == null) {
      map.remove(key);
    } else {
      map[key] = value;
    }
  });
}

List<String> _changedKeys(
  Map<String, Object?> before,
  Map<String, Object?> after,
) {
  final keys = <String>{...before.keys, ...after.keys};
  final changed = <String>[];
  for (final key in keys) {
    final left = before;
    final right = after;
    if (!left.containsKey(key) || !right.containsKey(key)) {
      changed.add(key);
      continue;
    }
    if (!miniAppJsonEquals(left[key], right[key])) changed.add(key);
  }
  changed.sort();
  return changed;
}

bool _depHits(String dep, List<String> changed) {
  for (final key in changed) {
    if (dep == key || dep == 'state.$key' || dep.startsWith('state.$key.')) {
      return true;
    }
  }
  return false;
}

bool _isRetryableHostError(String? code) {
  return code == 'E_OFFLINE' || code == 'E_CONFLICT';
}

/// 不回值、可构成 steps 末尾连续一段的 effect（D24 第 3 条）。
bool _isTerminalEffect(String call) {
  return call == 'ui.toast' ||
      call == 'ui.navigate' ||
      call == 'ui.back' ||
      call == 'ui.openSlip' ||
      call == 'clipboard.write';
}

/// pinned addendum §D：与主机 `is_value_effect` 精确集合一致。
/// `events.emit` / `storage.*` / `pouch.*` / `net.*` / `slips.*` 是主机步骤，
/// 不是 effect，不参与末尾性校验。
bool _isValueReturning(String call) => isValueEffect(call);

bool _effectsAreTerminal(
  List<MiniAppActionStep> steps, {
  bool allowValueEffects = false,
}) {
  if (!allowValueEffects && steps.any((step) => _isValueReturning(step.call))) {
    return false;
  }
  final first = steps.indexWhere((step) => _isTerminalEffect(step.call));
  if (first < 0) return true;
  for (var i = first + 1; i < steps.length; i += 1) {
    if (!_isTerminalEffect(steps[i].call)) return false;
  }
  return true;
}

({String page, Map<String, Object?> params})? _parseDeepLink(String link) {
  const prefix = 'shepaw://app/';
  if (!link.startsWith(prefix)) return null;
  final rest = link.substring(prefix.length);
  final question = rest.indexOf('?');
  final path = question < 0 ? rest : rest.substring(0, question);
  final query = question < 0 ? '' : rest.substring(question + 1);
  final segments = path.split('/');
  if (segments.length < 2) return null;
  final page = segments[1].trim();
  if (page.isEmpty) return null;
  final params = <String, Object?>{};
  if (query.isNotEmpty) {
    for (final pair in query.split('&')) {
      if (pair.isEmpty) continue;
      final equals = pair.indexOf('=');
      final key = equals < 0 ? pair : pair.substring(0, equals);
      final value = equals < 0 ? '' : pair.substring(equals + 1);
      if (key.isEmpty) continue;
      params[key] = value;
    }
  }
  return (page: page, params: params);
}

Object? _deepCopy(Object? value) {
  if (value is Map) {
    final out = <String, Object?>{};
    value.forEach((key, item) => out[key.toString()] = _deepCopy(item));
    return out;
  }
  if (value is List) {
    return value.map<Object?>(_deepCopy).toList();
  }
  return value;
}

const Object _missing = Object();

Object? _pathValue(Map<Object?, Object?> root, String path) {
  if (root.containsKey(path)) return root[path];
  Object? current = root;
  for (final part in path.split('.')) {
    if (part.isEmpty || current is! Map || !current.containsKey(part)) {
      return _missing;
    }
    current = current[part];
  }
  return current;
}
