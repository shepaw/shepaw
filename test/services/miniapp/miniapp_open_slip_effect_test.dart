import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';
import 'package:shepaw/services/miniapp/miniapp_session.dart';

/// 固定的 host 步骤执行器：把预设的 effect 原样回给运行时。
class _StubExecutor implements MiniAppHostExecutor, MiniAppHandlerExecutor {
  const _StubExecutor([this.effects = const <MiniAppRuntimeEffect>[]]);

  final List<MiniAppRuntimeEffect> effects;

  @override
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> eval(MiniAppHostEval request) async =>
      const MiniAppHostOutcome();

  @override
  Future<MiniAppHostOutcome> executeHandler(
    MiniAppHostHandler request,
  ) async => MiniAppHostOutcome(effects: effects);
}

/// 通过声明式动作的末尾性校验，反推 `_isTerminalEffect` / `_isValueReturning`。
Future<List<String>> _codesForSteps(List<MiniAppActionStep> steps) async {
  final runtime = MiniAppRuntime(
    config: MiniAppRuntimeConfig(
      rootPage: 'home',
      actions: <String, MiniAppActionDef>{
        'open': MiniAppActionDef(
          type: MiniAppActionType.declarative,
          steps: steps,
        ),
      },
    ),
    executor: const _StubExecutor(),
  );
  await runtime.ready;
  final output = await runtime.applyEvent(
    const MiniAppInvokeEvent(action: 'open', requestId: 'r-open'),
  );
  return output.diagnostics.map((diagnostic) => diagnostic.code).toList();
}

void main() {
  test('ui.openSlip 是 terminal effect，且不是回值调用', () async {
    const openSlip = MiniAppActionStep(
      call: 'ui.openSlip',
      args: <String, Object?>{'slipId': 'slip-1'},
    );

    // 回值调用（VALUE_EFFECTS 一类）出现在 steps 里会被 E_EFFECT_NOT_TERMINAL
    // 拦掉；ui.openSlip 单独出现必须放行。
    expect(await _codesForSteps(<MiniAppActionStep>[openSlip]), isEmpty);
    expect(
      await _codesForSteps(const <MiniAppActionStep>[
        MiniAppActionStep(call: 'ui.modal'),
      ]),
      <String>['E_EFFECT_NOT_TERMINAL'],
    );

    // terminal：它之后只能继续接 terminal effect。
    expect(
      await _codesForSteps(const <MiniAppActionStep>[
        openSlip,
        MiniAppActionStep(call: 'ui.toast'),
      ]),
      isEmpty,
    );
    expect(
      await _codesForSteps(const <MiniAppActionStep>[
        openSlip,
        MiniAppActionStep(call: 'slips.get'),
      ]),
      <String>['E_EFFECT_NOT_TERMINAL'],
    );
  });

  test('MiniAppSession._consume 转发 ui.openSlip，不转发 ui.navigate', () async {
    const effects = <MiniAppRuntimeEffect>[
      MiniAppRuntimeEffect(
        call: 'ui.openSlip',
        args: <String, Object?>{'slipId': 'slip-1'},
      ),
      MiniAppRuntimeEffect(
        call: 'ui.navigate',
        args: <String, Object?>{'page': 'detail'},
      ),
      MiniAppRuntimeEffect(
        call: 'ui.toast',
        args: <String, Object?>{'text': '已打开'},
      ),
    ];
    final forwarded = <MiniAppRuntimeEffect>[];
    final session = MiniAppSession(
      runtime: MiniAppRuntime(
        config: const MiniAppRuntimeConfig(rootPage: 'home'),
        executor: const _StubExecutor(effects),
      ),
      launch: const MiniAppLaunch(appId: 'test'),
      onEffect: forwarded.add,
    );
    addTearDown(session.dispose);

    await session.ready;
    await session.dispatchHandler(
      const <String, Object?>{'call': 'slips.get'},
      nodeId: 'node-1',
      eventName: 'onTap',
    );

    expect(forwarded.map((effect) => effect.call), <String>[
      'ui.openSlip',
      'ui.toast',
    ]);
    expect(forwarded.first.args['slipId'], 'slip-1');
    // ui.navigate 仍由运行时自己吃掉并改页面栈，不交给宿主壳。
    expect(session.snapshot.stack, <String>['home', 'detail']);
    expect(session.toast, '已打开');
  });
}
