import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_mock_host.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';

class _EvalExecutor implements MiniAppHostExecutor {
  final List<List<String>> evals = <List<String>>[];

  @override
  MiniAppHostOutcome invoke(MiniAppHostInvoke request) =>
      const MiniAppHostOutcome();

  @override
  MiniAppHostOutcome eval(MiniAppHostEval request) {
    evals.add(request.changedPaths);
    return const MiniAppHostOutcome(
      derivedPatch: <String, Object?>{'s1': 'recomputed'},
    );
  }
}

void main() {
  test('action 的 toast / clipboard effect 交给会话', () {
    final effects = <MiniAppRuntimeEffect>[];
    final host = MiniAppMockHost();
    final session = MiniAppSession(
      runtime: host.buildRuntime(),
      launch: const MiniAppLaunch(appId: 'com.example.todo'),
      onEffect: effects.add,
    );
    addTearDown(session.dispose);

    session.invoke('addTodo', <String, Object?>{'text': '买牛奶'});
    expect(session.toast, '已添加');
    expect(effects.map((effect) => effect.call), contains('ui.toast'));
  });

  test('根页面 ui.back 触发关闭回调', () {
    var closed = false;
    final host = MiniAppMockHost();
    final session = MiniAppSession(
      runtime: host.buildRuntime(),
      launch: const MiniAppLaunch(appId: 'com.example.todo'),
      onCloseRequested: () => closed = true,
    );
    addTearDown(session.dispose);

    expect(session.canGoBack, isFalse);
    session.back();
    expect(closed, isTrue);
    expect(session.snapshot.closed, isTrue);
  });

  test('navigate / back 保留页面栈', () {
    final host = MiniAppMockHost();
    final session = MiniAppSession(
      runtime: host.buildRuntime(),
      launch: const MiniAppLaunch(appId: 'com.example.todo'),
    );
    addTearDown(session.dispose);

    session.navigate('detail');
    expect(session.snapshot.stack, <String>['home', 'detail']);
    expect(session.canGoBack, isTrue);
    session.back();
    expect(session.snapshot.stack, <String>['home']);
    expect(session.canGoBack, isFalse);
  });

  test('本地 setData 命中 host 槽位后防抖 eval', () async {
    final executor = _EvalExecutor();
    final page = MiniAppPageDef(
      data: <String, Object?>{'count': 0},
      tree: <String, Object?>{
        'type': 'text',
        'text': <String, Object?>{r'$slot': 's1'},
      },
      bindings: <String, MiniAppBinding>{
        's1': const MiniAppBinding(
          kind: MiniAppBindingKind.host,
          expr: 'host.storage.x',
          deps: <String>['state.count'],
          type: 'any',
        ),
      },
      derived: <String, Object?>{'s1': 'old'},
    );
    final runtime = MiniAppRuntime(
      config: MiniAppRuntimeConfig(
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

    session.setData(<String, Object?>{'count': 1});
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

  test('主机的错误位置通过 MiniAppIssueSource 传给浮层', () {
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

    session.invoke('addTodo', <String, Object?>{'text': ''});
    expect(session.issue, isNotNull);
    expect(session.issue!.code, 'E_INPUT_INVALID');
    expect(session.issue!.location, 'actions/add_todo.json:9');
  });
}
