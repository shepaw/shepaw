/// AI 应用页面运行时的数据类型（P0-8，Dart 镜像）。
///
/// 字段语义与主机 Rust 端 `shepaw-app-runtime` 的 `model.rs` 一一对应；
/// JSON 键沿用语料 / 线协议的 camelCase。纯数据，不含状态机。
library;

import 'miniapp_capability_contract.dart';

/// 一次页面加载或动作调用内冻结的环境值（D2 / D18）。
class MiniAppRuntimeEnv {
  const MiniAppRuntimeEnv({
    this.now,
    this.timezone,
    this.uuid,
    this.platform,
    this.locale,
    this.theme,
  });

  factory MiniAppRuntimeEnv.fromJson(Object? json) {
    if (json is! Map) return const MiniAppRuntimeEnv();
    String? text(String key) {
      final value = json[key];
      return value is String ? value : null;
    }

    return MiniAppRuntimeEnv(
      now: text('now'),
      timezone: text('timezone'),
      uuid: text('uuid'),
      platform: text('platform'),
      locale: text('locale'),
      theme: text('theme'),
    );
  }

  final String? now;
  final String? timezone;
  final String? uuid;
  final String? platform;
  final String? locale;
  final String? theme;

  Map<String, Object?> toJson() => <String, Object?>{
        if (now != null) 'now': now,
        if (timezone != null) 'timezone': timezone,
        if (uuid != null) 'uuid': uuid,
        if (platform != null) 'platform': platform,
        if (locale != null) 'locale': locale,
        if (theme != null) 'theme': theme,
      };
}

/// 绑定槽位种类（D10 / Spec §1.6）。
enum MiniAppBindingKind { path, local, host }

class MiniAppBinding {
  const MiniAppBinding({
    required this.kind,
    required this.expr,
    required this.deps,
    required this.type,
  });

  factory MiniAppBinding.fromJson(Map<String, Object?> json) {
    return MiniAppBinding(
      kind: switch (json['kind']) {
        'path' => MiniAppBindingKind.path,
        'host' => MiniAppBindingKind.host,
        _ => MiniAppBindingKind.local,
      },
      expr: json['expr'] as String? ?? '',
      deps: _stringList(json['deps']),
      type: json['type'] as String? ?? '',
    );
  }

  final MiniAppBindingKind kind;
  final String expr;
  final List<String> deps;
  final String type;
}

/// 列表展开规格（v0 约定，见设计 §7）。
class MiniAppListSpec {
  const MiniAppListSpec({
    required this.nodeId,
    required this.itemsPath,
    required this.keyPath,
  });

  factory MiniAppListSpec.fromJson(Map<String, Object?> json) {
    return MiniAppListSpec(
      nodeId: json['nodeId'] as String? ?? '',
      itemsPath: json['itemsPath'] as String? ?? '',
      keyPath: json['keyPath'] as String? ?? '',
    );
  }

  final String nodeId;
  final String itemsPath;
  final String keyPath;
}

class MiniAppLifecycleHandler {
  const MiniAppLifecycleHandler({required this.resultRequestId});

  factory MiniAppLifecycleHandler.fromJson(Map<String, Object?> json) {
    return MiniAppLifecycleHandler(
      resultRequestId: json['resultRequestId'] as String? ?? '',
    );
  }

  final String resultRequestId;
}

class MiniAppEventHandler {
  const MiniAppEventHandler({required this.navigate, required this.params});

  factory MiniAppEventHandler.fromJson(Map<String, Object?> json) {
    return MiniAppEventHandler(
      navigate: json['navigate'] as String? ?? '',
      params: _objectMap(json['params']),
    );
  }

  final String navigate;
  final Map<String, Object?> params;
}

/// 编译后的页面定义。
class MiniAppPageDef {
  const MiniAppPageDef({
    this.data = const <String, Object?>{},
    this.onLoad,
    this.onShow,
    this.onHide,
    this.onUnload,
    this.onEvent = const <String, MiniAppEventHandler>{},
    this.tree,
    this.bindings = const <String, MiniAppBinding>{},
    this.derived = const <String, Object?>{},
    this.list,
    this.lists = const <MiniAppListSpec>[],
  });

  factory MiniAppPageDef.fromJson(Map<String, Object?> json) {
    return MiniAppPageDef(
      data: _objectMap(json['data']),
      onLoad: _lifecycle(json['onLoad']),
      onShow: _lifecycle(json['onShow']),
      onHide: _lifecycle(json['onHide']),
      onUnload: _lifecycle(json['onUnload']),
      onEvent: _eventHandlers(json['onEvent']),
      tree: json['tree'],
      bindings: _bindings(json['bindings']),
      derived: _objectMap(json['derived']),
      list: json['list'] is Map
          ? MiniAppListSpec.fromJson(_objectMap(json['list']))
          : null,
      lists: json['lists'] is List
          ? (json['lists']! as List)
              .whereType<Map>()
              .map((item) => MiniAppListSpec.fromJson(_objectMap(item)))
              .toList(growable: false)
          : const <MiniAppListSpec>[],
    );
  }

  final Map<String, Object?> data;
  final MiniAppLifecycleHandler? onLoad;
  final MiniAppLifecycleHandler? onShow;
  final MiniAppLifecycleHandler? onHide;
  final MiniAppLifecycleHandler? onUnload;
  final Map<String, MiniAppEventHandler> onEvent;
  final Object? tree;

  /// 模型层校验 `onEvent` 键（系统事件白名单 + 应用自定义事件）。
  /// 返回不合法的键；空列表表示全部合法。
  List<String> get invalidOnEventKeys => validateOnEventKeys(onEvent.keys);

  final Map<String, MiniAppBinding> bindings;
  final Map<String, Object?> derived;
  final MiniAppListSpec? list;
  final List<MiniAppListSpec> lists;

  /// 语料把根页的 `tree` / `bindings` / `derived` / `list` 写在 `initial`
  /// 顶层，等价于覆盖根页定义。这里只覆盖显式给出的字段。
  factory MiniAppPageDef.withInitialOverrides(
    MiniAppPageDef base,
    Map<String, Object?> initial,
  ) {
    return MiniAppPageDef(
      data: base.data,
      onLoad: base.onLoad,
      onShow: base.onShow,
      onHide: base.onHide,
      onUnload: base.onUnload,
      onEvent: base.onEvent,
      tree: initial.containsKey('tree') ? initial['tree'] : base.tree,
      bindings: initial['bindings'] is Map
          ? _bindings(initial['bindings'])
          : base.bindings,
      derived: initial['derived'] is Map
          ? _objectMap(initial['derived'])
          : base.derived,
      list: initial['list'] is Map
          ? MiniAppListSpec.fromJson(_objectMap(initial['list']))
          : base.list,
      lists: initial['lists'] is List
          ? (initial['lists']! as List)
              .whereType<Map>()
              .map((item) => MiniAppListSpec.fromJson(_objectMap(item)))
              .toList(growable: false)
          : base.lists,
    );
  }
}

class MiniAppActionStep {
  const MiniAppActionStep({required this.call, this.args = const {}});

  factory MiniAppActionStep.fromJson(Map<String, Object?> json) {
    return MiniAppActionStep(
      call: json['call'] as String? ?? '',
      args: _objectMap(json['args']),
    );
  }

  final String call;
  final Map<String, Object?> args;
}

enum MiniAppActionType { declarative, agent, flow }

class MiniAppActionDef {
  const MiniAppActionDef({
    required this.type,
    this.steps = const <MiniAppActionStep>[],
    this.prompt,
    this.flow,
    this.offline,
    this.confirm = false,
  });

  factory MiniAppActionDef.fromJson(Map<String, Object?> json) {
    final type = switch (json['type']) {
      'agent' => MiniAppActionType.agent,
      'flow' => MiniAppActionType.flow,
      _ => MiniAppActionType.declarative,
    };
    return MiniAppActionDef(
      type: type,
      steps: json['steps'] is List
          ? (json['steps']! as List)
              .whereType<Map>()
              .map((step) => MiniAppActionStep.fromJson(_objectMap(step)))
              .toList()
          : const <MiniAppActionStep>[],
      prompt: json['prompt'] as String?,
      flow: json['flow'] as String?,
      offline: json['offline'] as String?,
      confirm: json['confirm'] == true,
    );
  }

  final MiniAppActionType type;
  final List<MiniAppActionStep> steps;
  final String? prompt;
  final String? flow;

  /// D24 第 12 / 17 条：`offline:"queue"` 与 `confirm:true` 都被拒绝。
  final String? offline;
  final bool confirm;
}

class MiniAppRuntimeConfig {
  const MiniAppRuntimeConfig({
    this.appId = 'app',
    this.appSessionId = 'session',
    required this.rootPage,
    this.openPages = true,
    this.pages = const <String, MiniAppPageDef>{},
    this.actions,
    this.rootState,
    this.rootRevision = 0,
    this.env = const MiniAppRuntimeEnv(),
    this.rootEffects = const <MiniAppRuntimeEffect>[],
    this.allowedImageHosts = const <String>[],
    this.networkImagesAllowed = false,
    this.valueEffectsAllowed = false,
  });

  final String appId;
  final String appSessionId;
  final String rootPage;

  /// `true` 时任何页面名都合法，缺失页面用空 `data`（语料 §6.1）。
  final bool openPages;
  final Map<String, MiniAppPageDef> pages;

  /// `null` 表示动作不透明，跳过末尾性校验。
  final Map<String, MiniAppActionDef>? actions;

  /// 已初始化完成的根 state；`null` 时用根页 `data`。
  final Map<String, Object?>? rootState;
  final int rootRevision;
  final MiniAppRuntimeEnv env;
  final List<MiniAppRuntimeEffect> rootEffects;
  final List<String> allowedImageHosts;
  final bool networkImagesAllowed;

  /// E1-8 / D24 第 3 条：**默认 false**（语料 runner / Phase 0–1 预览）保持
  /// 旧的 `E_EFFECT_NOT_TERMINAL` 规则；true（Phase 2 已装应用会话）允许需回值
  /// call 出现在 steps 中间，不回值 effect 仍须构成末尾连续一段。
  /// 同时打开 steps 的 §6.5 契约参数校验（语料里的空 args 步骤不进这条路径）。
  final bool valueEffectsAllowed;
}

class MiniAppRenderPatch {
  const MiniAppRenderPatch({required this.baseRevision, required this.nodes});

  factory MiniAppRenderPatch.fromJson(Map<String, Object?> json) {
    return MiniAppRenderPatch(
      baseRevision: _intValue(json['baseRevision']) ?? 0,
      nodes: _objectMap(json['nodes']),
    );
  }

  final int baseRevision;
  final Map<String, Object?> nodes;
}

class MiniAppRuntimeError {
  const MiniAppRuntimeError({required this.code, this.message});

  factory MiniAppRuntimeError.fromJson(Map<String, Object?> json) {
    return MiniAppRuntimeError(
      code: json['code'] as String? ?? 'E_INPUT_INVALID',
      message: json['message'] as String?,
    );
  }

  final String code;
  final String? message;
}

/// 注入的 executor 对一次 `invoke` / `eval` 的返回。
class MiniAppHostOutcome {
  const MiniAppHostOutcome({
    this.ok = true,
    this.data = const <String, Object?>{},
    this.statePatch,
    this.derivedPatch,
    this.renderPatch,
    this.effects = const <MiniAppRuntimeEffect>[],
    this.error,
    this.baseRevision,
  });

  factory MiniAppHostOutcome.fromJson(Map<String, Object?> json) {
    return MiniAppHostOutcome(
      ok: json['ok'] is bool ? json['ok']! as bool : true,
      data: _objectMap(json['data']),
      statePatch:
          json['statePatch'] is Map ? _objectMap(json['statePatch']) : null,
      derivedPatch:
          json['derivedPatch'] is Map ? _objectMap(json['derivedPatch']) : null,
      renderPatch: json['renderPatch'] is Map
          ? MiniAppRenderPatch.fromJson(_objectMap(json['renderPatch']))
          : null,
      effects: json['effects'] is List
          ? (json['effects']! as List)
              .whereType<Map>()
              .map((item) => MiniAppRuntimeEffect.fromJson(_objectMap(item)))
              .toList()
          : const <MiniAppRuntimeEffect>[],
      error: json['error'] is Map
          ? MiniAppRuntimeError.fromJson(_objectMap(json['error']))
          : null,
      baseRevision: _intValue(json['baseRevision']),
    );
  }

  final bool ok;
  final Map<String, Object?> data;
  final Map<String, Object?>? statePatch;
  final Map<String, Object?>? derivedPatch;
  final MiniAppRenderPatch? renderPatch;
  final List<MiniAppRuntimeEffect> effects;
  final MiniAppRuntimeError? error;
  final int? baseRevision;
}

class MiniAppRuntimeEffect {
  const MiniAppRuntimeEffect({
    required this.call,
    this.args = const <String, Object?>{},
  });

  factory MiniAppRuntimeEffect.fromJson(Map<String, Object?> json) {
    return MiniAppRuntimeEffect(
      call: json['call'] as String? ?? '',
      args: _objectMap(json['args']),
    );
  }

  final String call;
  final Map<String, Object?> args;

  Map<String, Object?> toJson() => {'call': call, 'args': args};
}

class MiniAppDiagnostic {
  const MiniAppDiagnostic({
    required this.index,
    required this.code,
    this.message,
  });

  final int index;
  final String code;
  final String? message;

  Map<String, Object?> toJson() => {
        'index': index,
        'code': code,
        if (message != null) 'message': message,
      };

  /// 语料只断言 `index` / `code`（设计 §11.2）。
  Map<String, Object?> toConformanceJson() => {'index': index, 'code': code};
}

class MiniAppStepOutput {
  const MiniAppStepOutput({
    required this.snapshot,
    required this.effects,
    required this.lifecycle,
    required this.diagnostics,
    required this.committed,
    required this.replayed,
  });

  final MiniAppRuntimeSnapshot snapshot;

  /// 本事件**新发出**的 effect。
  final List<MiniAppRuntimeEffect> effects;

  /// 本事件**新发出**的生命周期事件（`<page>.<hook>`）。
  final List<String> lifecycle;
  final List<MiniAppDiagnostic> diagnostics;
  final bool committed;
  final bool replayed;
}

class MiniAppRuntimeSnapshot {
  const MiniAppRuntimeSnapshot({
    required this.page,
    required this.stack,
    required this.state,
    required this.states,
    required this.derived,
    required this.tree,
    required this.revision,
    required this.revisions,
    required this.keys,
    required this.nodeIds,
    required this.stale,
    required this.closed,
  });

  factory MiniAppRuntimeSnapshot.closed() {
    return const MiniAppRuntimeSnapshot(
      page: null,
      stack: <String>[],
      state: <String, Object?>{},
      states: <String, Map<String, Object?>>{},
      derived: <String, Object?>{},
      tree: <String, Object?>{},
      revision: 0,
      revisions: <String, int>{},
      keys: <String>[],
      nodeIds: <String>[],
      stale: <String>[],
      closed: true,
    );
  }

  /// 栈顶 page_id；关闭后为 `null`。
  final String? page;

  /// 自底向上的 page_id。
  final List<String> stack;

  /// 栈顶实例 state。
  final Map<String, Object?> state;

  /// 按 page_id 的实例 state（同名页面重复时不收录）。
  final Map<String, Map<String, Object?>> states;
  final Map<String, Object?> derived;
  final Object? tree;
  final int revision;
  final Map<String, int> revisions;
  final List<String> keys;
  final List<String> nodeIds;
  final List<String> stale;
  final bool closed;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'page': page,
      'stack': stack,
      'state': state,
      'states': states,
      'derived': derived,
      'tree': tree,
      'revision': revision,
      'revisions': revisions,
      'keys': keys,
      'nodeIds': nodeIds,
      'stale': stale,
      'closed': closed,
    };
  }
}

/// 运行时事件（语料 §2.2 的 v0 词汇）。
sealed class MiniAppRuntimeEvent {
  const MiniAppRuntimeEvent();

  static MiniAppRuntimeEvent fromJson(Map<String, Object?> json) {
    switch (json['type']) {
      case 'setData':
        return MiniAppSetDataEvent(patch: _objectMap(json['patch']));
      case 'invoke':
        return MiniAppInvokeEvent(
          action: json['action'] as String? ?? '',
          requestId: json['requestId'] as String? ?? '',
          input: _objectMap(json['input']),
          revision: _intValue(json['revision']),
        );
      case 'eval':
        return MiniAppEvalEvent(
          requestId: json['requestId'] as String? ?? '',
          changedPaths: _stringList(json['changedPaths']),
          revision: _intValue(json['revision']),
        );
      case 'navigate':
        return MiniAppNavigateEvent(
          page: json['page'] as String? ?? '',
          params: _objectMap(json['params']),
        );
      case 'back':
        return const MiniAppBackEvent();
      case 'appEvent':
        return MiniAppAppEvent(
          name: json['name'] as String? ?? '',
          payload: _objectMap(json['payload']),
        );
      case 'unknown':
        return MiniAppUnknownEvent(
          name: json['name'] as String? ?? '',
          payload: _objectMap(json['payload']),
        );
      default:
        throw ArgumentError('不认识的事件类型 ${json['type']}');
    }
  }
}

class MiniAppSetDataEvent extends MiniAppRuntimeEvent {
  const MiniAppSetDataEvent({required this.patch});

  final Map<String, Object?> patch;
}

class MiniAppInvokeEvent extends MiniAppRuntimeEvent {
  const MiniAppInvokeEvent({
    required this.action,
    required this.requestId,
    this.input = const <String, Object?>{},
    this.revision,
  });

  final String action;
  final String requestId;
  final Map<String, Object?> input;
  final int? revision;
}

class MiniAppEvalEvent extends MiniAppRuntimeEvent {
  const MiniAppEvalEvent({
    required this.requestId,
    this.changedPaths = const <String>[],
    this.revision,
  });

  final String requestId;
  final List<String> changedPaths;
  final int? revision;
}

class MiniAppNavigateEvent extends MiniAppRuntimeEvent {
  const MiniAppNavigateEvent({
    required this.page,
    this.params = const <String, Object?>{},
  });

  final String page;
  final Map<String, Object?> params;
}

class MiniAppBackEvent extends MiniAppRuntimeEvent {
  const MiniAppBackEvent();
}

class MiniAppAppEvent extends MiniAppRuntimeEvent {
  const MiniAppAppEvent({
    required this.name,
    this.payload = const <String, Object?>{},
  });

  final String name;
  final Map<String, Object?> payload;
}

class MiniAppUnknownEvent extends MiniAppRuntimeEvent {
  const MiniAppUnknownEvent({
    required this.name,
    this.payload = const <String, Object?>{},
  });

  final String name;
  final Map<String, Object?> payload;
}

/// 传给 executor 的动作调用请求。运行时只构造请求，不执行能力。
class MiniAppHostInvoke {
  const MiniAppHostInvoke({
    required this.appId,
    required this.appSessionId,
    required this.pageId,
    required this.pageSessionId,
    required this.instanceId,
    required this.actionId,
    required this.requestId,
    required this.input,
    required this.stateSubset,
    required this.revision,
    required this.env,
  });

  final String appId;
  final String appSessionId;
  final String pageId;
  final String pageSessionId;
  final String instanceId;
  final String actionId;
  final String requestId;
  final Object? input;
  final Object? stateSubset;
  final int revision;
  final MiniAppRuntimeEnv env;
}

/// 传给 executor 的 host 槽位重算请求。
class MiniAppHostEval {
  const MiniAppHostEval({
    required this.appId,
    required this.appSessionId,
    required this.pageId,
    required this.pageSessionId,
    required this.instanceId,
    required this.requestId,
    required this.changedPaths,
    required this.stateSubset,
    required this.revision,
    required this.env,
  });

  final String appId;
  final String appSessionId;
  final String pageId;
  final String pageSessionId;
  final String instanceId;
  final String requestId;
  final List<String> changedPaths;
  final Object? stateSubset;
  final int revision;
  final MiniAppRuntimeEnv env;
}

class MiniAppHostHandler {
  const MiniAppHostHandler({
    required this.appId,
    required this.appSessionId,
    required this.pageId,
    required this.pageSessionId,
    required this.instanceId,
    required this.requestId,
    required this.nodeId,
    required this.eventName,
    required this.stateSubset,
    required this.revision,
    required this.env,
    this.item,
    this.event,
    this.input = const <String, Object?>{},
  });

  final String appId;
  final String appSessionId;
  final String pageId;
  final String pageSessionId;
  final String instanceId;
  final String requestId;
  final String nodeId;
  final String eventName;
  final Object? stateSubset;
  final int revision;
  final MiniAppRuntimeEnv env;
  final Map<String, Object?>? item;
  final Map<String, Object?>? event;
  final Map<String, Object?> input;
}

class MiniAppRequestRecord {
  const MiniAppRequestRecord({
    required this.outcome,
    required this.eventIndex,
    this.createdMs,
  });

  final MiniAppHostOutcome outcome;
  final int eventIndex;
  final int? createdMs;
}

/// 对象键无关、数字按 IEEE-754 double 比较的 JSON 深比较（设计 §11.2）。
/// 但两个都是 int 时必须精确比较：Rust `jsonutil::numbers_eq` 先走
/// as_i64 / as_u64，`2^53` 以上的相邻整数一律视为不同；一律转 double
/// 会把它们压成同一个数，导致本该 +1 的 revision 被吞掉。
bool miniAppJsonEquals(Object? left, Object? right) {
  if (left is num && right is num) {
    if (left is int && right is int) return left == right;
    return left.toDouble() == right.toDouble();
  }
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i += 1) {
      if (!miniAppJsonEquals(left[i], right[i])) return false;
    }
    return true;
  }
  if (left is Map && right is Map) {
    if (left.length != right.length) return false;
    for (final entry in left.entries) {
      if (!right.containsKey(entry.key)) return false;
      if (!miniAppJsonEquals(entry.value, right[entry.key])) return false;
    }
    return true;
  }
  return left == right;
}

bool miniAppMapsEqual(Map<String, Object?> left, Map<String, Object?> right) {
  if (left.length != right.length) return false;
  for (final entry in left.entries) {
    if (!right.containsKey(entry.key)) return false;
    if (!miniAppJsonEquals(entry.value, right[entry.key])) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// JSON 解析辅助
// ---------------------------------------------------------------------------

Map<String, Object?> _objectMap(Object? value) {
  if (value is! Map) return <String, Object?>{};
  return value.map<String, Object?>(
    (key, item) => MapEntry(key.toString(), item),
  );
}

List<String> _stringList(Object? value) {
  if (value is! List) return <String>[];
  return value.whereType<String>().toList();
}

Map<String, MiniAppBinding> _bindings(Object? value) {
  if (value is! Map) return const <String, MiniAppBinding>{};
  final out = <String, MiniAppBinding>{};
  value.forEach((key, item) {
    if (item is Map) {
      out[key.toString()] = MiniAppBinding.fromJson(_objectMap(item));
    }
  });
  return out;
}

Map<String, MiniAppEventHandler> _eventHandlers(Object? value) {
  if (value is! Map) return const <String, MiniAppEventHandler>{};
  final out = <String, MiniAppEventHandler>{};
  value.forEach((key, item) {
    if (item is Map) {
      out[key.toString()] = MiniAppEventHandler.fromJson(_objectMap(item));
    }
  });
  return out;
}

MiniAppLifecycleHandler? _lifecycle(Object? value) {
  if (value is! Map) return null;
  return MiniAppLifecycleHandler.fromJson(_objectMap(value));
}

int? _intValue(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}
