import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_mock_host.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';

import '../../widgets/miniapp/miniapp_test_session.dart';

class _EvalExecutor implements MiniAppHostExecutor {
  final List<List<String>> evals = <List<String>>[];

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async {
    evals.add(request.changedPaths);
    return const MiniAppHostOutcome(
      derivedPatch: <String, Object?>{'s1': 'recomputed'},
    );
  }
}

class _HandlerExecutor implements MiniAppHostExecutor, MiniAppHandlerExecutor {
  int calls = 0;
  int evalCalls = 0;

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async {
    evalCalls++;
    return const MiniAppHostOutcome();
  }

  @override
  Future<MiniAppHostOutcome> executeHandler(MiniAppHostHandler request) async {
    calls++;
    return const MiniAppHostOutcome(
      effects: <MiniAppRuntimeEffect>[
        MiniAppRuntimeEffect(
          call: 'ui.toast',
          args: <String, Object?>{'text': 'host step'},
        ),
      ],
    );
  }
}

class _CapturingExecutor implements MiniAppHostExecutor {
  _CapturingExecutor({this.firstErrorCode = 'E_OFFLINE'});

  final String firstErrorCode;
  MiniAppHostInvoke? lastInvoke;
  final List<String> requestIds = <String>[];
  int _calls = 0;

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async {
    lastInvoke = request;
    requestIds.add(request.requestId);
    if (_calls++ == 0) {
      return MiniAppHostOutcome(
        ok: false,
        error: MiniAppRuntimeError(code: firstErrorCode, message: 'retry'),
      );
    }
    return const MiniAppHostOutcome();
  }

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      const MiniAppHostOutcome();
}

void main() {
  test('action 的 toast / clipboard effect 交给会话', () async {
    final effects = <MiniAppRuntimeEffect>[];
    final host = MiniAppMockHost();
    final session = MiniAppSession(
      runtime: host.buildRuntime(),
      launch: const MiniAppLaunch(appId: 'com.example.todo'),
      onEffect: effects.add,
    );
    addTearDown(session.dispose);

    await session.ready;
    await session.invoke('addTodo', <String, Object?>{'text': '买牛奶'});
    expect(session.toast, '已添加');
    expect(effects.map((effect) => effect.call), contains('ui.toast'));
  });

  test('根页面 ui.back 触发关闭回调', () async {
    var closed = false;
    final host = MiniAppMockHost();
    final session = MiniAppSession(
      runtime: host.buildRuntime(),
      launch: const MiniAppLaunch(appId: 'com.example.todo'),
      onCloseRequested: () => closed = true,
    );
    addTearDown(session.dispose);

    await session.ready;
    expect(session.canGoBack, isFalse);
    await session.back();
    expect(closed, isTrue);
    expect(session.snapshot.closed, isTrue);
  });

  test('navigate / back 保留页面栈', () async {
    final host = MiniAppMockHost();
    final session = MiniAppSession(
      runtime: host.buildRuntime(),
      launch: const MiniAppLaunch(appId: 'com.example.todo'),
    );
    addTearDown(session.dispose);

    await session.ready;
    await session.navigate('detail');
    expect(session.snapshot.stack, <String>['home', 'detail']);
    expect(session.canGoBack, isTrue);
    await session.back();
    expect(session.snapshot.stack, <String>['home']);
    expect(session.canGoBack, isFalse);
  });

  test('本地 setData 命中 host 槽位后防抖 eval', () async {
    final executor = _EvalExecutor();
    const page = MiniAppPageDef(
      data: <String, Object?>{'count': 0},
      tree: <String, Object?>{
        'type': 'text',
        'text': <String, Object?>{r'$slot': 's1'},
      },
      bindings: <String, MiniAppBinding>{
        's1': MiniAppBinding(
          kind: MiniAppBindingKind.host,
          expr: 'host.storage.x',
          deps: <String>['state.count'],
          type: 'any',
        ),
      },
      derived: <String, Object?>{'s1': 'old'},
    );
    final runtime = MiniAppRuntime(
      config: const MiniAppRuntimeConfig(
        appId: 'test',
        rootPage: 'home',
        pages: <String, MiniAppPageDef>{'home': page},
      ),
      executor: executor,
    );
    final session = MiniAppSession(
      runtime: runtime,
      launch: const MiniAppLaunch(appId: 'test'),
      evalDebounce: const Duration(milliseconds: 10),
    );
    addTearDown(session.dispose);

    await session.ready;
    await session.setData(<String, Object?>{'count': 1});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(executor.evals, <List<String>>[
      <String>['count'],
    ]);
    expect(session.snapshot.derived['s1'], 'recomputed');
    expect(
      session.resolveNode(<String, Object?>{r'$slot': 's1'}),
      'recomputed',
    );
  });

  test('主机的错误位置通过 MiniAppIssueSource 传给浮层', () async {
    final host = MiniAppMockHost()
      ..failNextInvoke = const MiniAppIssue(
        code: 'E_INPUT_INVALID',
        message: '输入不合法',
        path: 'actions/add_todo.json',
        line: 9,
      );
    final session = MiniAppSession(
      runtime: host.buildRuntime(),
      launch: const MiniAppLaunch(appId: 'com.example.todo'),
    );
    addTearDown(session.dispose);

    await session.ready;
    await session.invoke('addTodo', <String, Object?>{'text': ''});
    expect(session.issue, isNotNull);
    expect(session.issue!.code, 'E_INPUT_INVALID');
    expect(session.issue!.location, 'actions/add_todo.json:9');
  });

  test('schema 允许的字符串 navigate 与含绑定的 input 可派发', () async {
    final session = testSession(
      tree: <String, Object?>{'type': 'card'},
      data: <String, Object?>{'page': 'detail', 'id': 't1'},
    );
    addTearDown(session.dispose);
    await session.ready;

    await session.dispatchHandler(<String, Object?>{
      'navigate': r'${state.page}',
      'params': <String, Object?>{'id': r'${state.id}'},
    });
    expect(session.snapshot.stack, <String>['home', 'detail']);
    expect(session.state['id'], 't1');
  });

  test('bare call handler 交给主机步骤执行器', () async {
    final executor = _HandlerExecutor();
    final runtime = MiniAppRuntime(
      config: const MiniAppRuntimeConfig(rootPage: 'home'),
      executor: executor,
    );
    final session = MiniAppSession(
      runtime: runtime,
      launch: const MiniAppLaunch(appId: 'test'),
    );
    addTearDown(session.dispose);
    await session.ready;

    await session.dispatchHandler(<String, Object?>{
      'call': 'storage.get',
      'args': <String, Object?>{'key': 'x'},
    }, nodeId: 'node-1', eventName: 'onTap');
    expect(executor.calls, 1);
    expect(session.toast, 'host step');
  });

  test('toast 与 modal UI shortcut 不再静默忽略', () async {
    final effects = <MiniAppRuntimeEffect>[];
    final executor = _HandlerExecutor();
    final runtime = MiniAppRuntime(
      config: const MiniAppRuntimeConfig(rootPage: 'home'),
      executor: executor,
    );
    final session = MiniAppSession(
      runtime: runtime,
      launch: const MiniAppLaunch(appId: 'test'),
      onEffect: effects.add,
    );
    addTearDown(session.dispose);
    await session.ready;

    await session.dispatchHandler(<String, Object?>{'toast': 'hi'});
    await session.dispatchHandler(<String, Object?>{
      'modal': <String, Object?>{'title': 'Title', 'content': 'Body'},
    });
    await session.dispatchHandler(<String, Object?>{'refresh': true});
    expect(effects.map((effect) => effect.call), <String>[
      'ui.toast',
      'ui.modal',
    ]);
    expect(session.toast, 'hi');
    expect(executor.evalCalls, 1);
  });

  test('handler 字符串支持内嵌模板插值', () async {
    final executor = _HandlerExecutor();
    final session = MiniAppSession(
      runtime: MiniAppRuntime(
        config: const MiniAppRuntimeConfig(rootPage: 'home'),
        executor: executor,
      ),
      launch: const MiniAppLaunch(appId: 'test'),
    );
    addTearDown(session.dispose);
    await session.ready;

    await session.dispatchHandler(
      <String, Object?>{'toast': r'已选 ${item.text}'},
      item: <String, Object?>{'text': '牛奶'},
    );
    expect(session.toast, '已选 牛奶');
  });

  test('用户输入中的绑定字面量不会被二次求值', () async {
    final executor = _CapturingExecutor();
    final runtime = MiniAppRuntime(
      config: const MiniAppRuntimeConfig(
        rootPage: 'home',
        rootState: <String, Object?>{'draft': r'${1+1}'},
        actions: <String, MiniAppActionDef>{
          'save': MiniAppActionDef(type: MiniAppActionType.declarative),
        },
      ),
      executor: executor,
    );
    final session = MiniAppSession(
      runtime: runtime,
      launch: const MiniAppLaunch(appId: 'test'),
    );
    addTearDown(session.dispose);
    await session.ready;

    await session.dispatchHandler(<String, Object?>{
      'action': 'save',
      'input': <String, Object?>{'text': r'${state.draft}'},
    });
    // The first action intentionally fails in _CapturingExecutor.
    final requestId = executor.requestIds.single;
    await session.retry();
    expect(executor.requestIds, <String>[requestId, requestId]);
    expect((executor.lastInvoke!.input as Map)['text'], r'${1+1}');
  });

  test('retry 复用首次 invoke 的 request_id', () async {
    final executor = _CapturingExecutor();
    final runtime = MiniAppRuntime(
      config: const MiniAppRuntimeConfig(
        rootPage: 'home',
        actions: <String, MiniAppActionDef>{
          'save': MiniAppActionDef(type: MiniAppActionType.declarative),
        },
      ),
      executor: executor,
    );
    final session = MiniAppSession(
      runtime: runtime,
      launch: const MiniAppLaunch(appId: 'test'),
    );
    addTearDown(session.dispose);
    await session.ready;

    await session.invokeWithRequestId(
      'fixed-action',
      'save',
      const <String, Object?>{},
    );
    await session.retry();
    expect(executor.requestIds, <String>['fixed-action', 'fixed-action']);
  });

  test('E_CONFLICT 不进入客户端幂等账本，可按原 request_id 重试', () async {
    final executor = _CapturingExecutor(firstErrorCode: 'E_CONFLICT');
    final runtime = MiniAppRuntime(
      config: const MiniAppRuntimeConfig(
        rootPage: 'home',
        actions: <String, MiniAppActionDef>{
          'save': MiniAppActionDef(type: MiniAppActionType.declarative),
        },
      ),
      executor: executor,
    );
    final session = MiniAppSession(
      runtime: runtime,
      launch: const MiniAppLaunch(appId: 'test'),
    );
    addTearDown(session.dispose);
    await session.ready;

    await session.invokeWithRequestId(
      'conflict-action',
      'save',
      const <String, Object?>{},
    );
    await session.retry();
    expect(
      executor.requestIds,
      <String>['conflict-action', 'conflict-action'],
    );
  });
}
