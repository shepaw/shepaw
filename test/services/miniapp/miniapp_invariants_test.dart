/// P0-8：语料之外的边界与不变量（纯 Dart，无平台插件）。
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_binding_eval.dart';
import 'package:shepaw/services/miniapp/miniapp_runtime.dart';

import 'mock_host_executor.dart';

void main() {
  group('binding evaluator 边界', () {
    test('空表达式与未收尾的 \${...} 都是 E_BINDING_INVALID', () {
      expect(
        () => evalMiniAppBinding('', const {}, scope: MiniAppBindingScope.local),
        _bindingError('E_BINDING_INVALID'),
      );
      expect(
        () => evalMiniAppBinding(
          r'${state.a',
          const {},
          scope: MiniAppBindingScope.local,
        ),
        _bindingError('E_BINDING_INVALID'),
      );
    });

    test('嵌套超过 64 层是 E_BINDING_INVALID', () {
      final expr = '\${${'(' * 70}1${')' * 70}}';
      expect(
        () => evalMiniAppBinding(
          expr,
          const {},
          scope: MiniAppBindingScope.local,
        ),
        _bindingError('E_BINDING_INVALID'),
      );
    });

    test('默认 4KB 表达式上限生效', () {
      final expr = '\${"${'a' * 5000}"}';
      expect(
        () => evalMiniAppBinding(
          expr,
          const {},
          scope: MiniAppBindingScope.local,
        ),
        _bindingError('E_BINDING_INVALID'),
      );
    });

    test('插值里的字符串花括号不参与配对', () {
      expect(
        interpolateMiniAppBinding(
          r"a${'}'}b",
          const {},
          scope: MiniAppBindingScope.local,
        ),
        'a}b',
      );
    });

    test('缺失路径与 JSON null 严格不相等', () {
      final result = evalMiniAppBinding(
        r'${state.missing == state.value}',
        const <String, Object?>{
          'state': <String, Object?>{'value': null},
        },
        scope: MiniAppBindingScope.local,
      );
      expect(result, isFalse);
    });

    test('槽位分类 path / local / host', () {
      expect(
        classifyMiniAppBinding(r'${state.a}'),
        MiniAppSlotKind.path,
      );
      expect(
        classifyMiniAppBinding(r'${state.a + 1}'),
        MiniAppSlotKind.local,
      );
      expect(
        classifyMiniAppBinding(r'${host.storage.x}'),
        MiniAppSlotKind.host,
      );
    });

    test('local scope 拒绝主机根与 env.uuid', () {
      expect(
        () => evalMiniAppBinding(
          r'${host.storage.x}',
          const {'host': <String, Object?>{}},
          scope: MiniAppBindingScope.local,
        ),
        _bindingError('E_BINDING_INVALID'),
      );
      expect(
        () => evalMiniAppBinding(
          r'${env.uuid}',
          const {'env': <String, Object?>{'uuid': 'u-1'}},
          scope: MiniAppBindingScope.local,
        ),
        _bindingError('E_BINDING_INVALID'),
      );
    });
  });

  group('runtime 边界与不变量', () {
    test('同一用例重复运行结果逐字段一致', () {
      final testCase = <String, Object?>{
        'initial': <String, Object?>{
          'page': 'home',
          'state': <String, Object?>{'count': 0},
        },
        'events': <Object?>[
          <String, Object?>{'type': 'setData', 'patch': <String, Object?>{'count': 1}},
          <String, Object?>{
            'type': 'invoke',
            'action': 'inc',
            'requestId': 'r1',
          },
        ],
        'mockResults': <String, Object?>{
          'r1': <String, Object?>{
            'statePatch': <String, Object?>{'count': 2},
          },
        },
      };
      final first = jsonEncode(runRuntimeConformanceCase(testCase));
      final second = jsonEncode(runRuntimeConformanceCase(testCase));
      expect(second, first);
    });

    test('关闭后的事件不改变状态、不产生诊断', () {
      final runtime = _runtime();
      runtime.applyEvent(const MiniAppBackEvent());
      final output = runtime.applyEvent(
        const MiniAppSetDataEvent(patch: <String, Object?>{'a': 1}),
      );
      expect(output.snapshot.closed, isTrue);
      expect(output.diagnostics, isEmpty);
      expect(output.snapshot.state, isEmpty);
    });

    test('gcRequests 以第一次时钟为锚点，满 10 分钟才淘汰', () {
      final runtime = _runtime(
        results: <String, MiniAppHostOutcome>{
          'r1': const MiniAppHostOutcome(
            statePatch: <String, Object?>{'a': 1},
          ),
        },
      );
      runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      expect(runtime.requestRecord('r1'), isNotNull);
      runtime.gcRequests(1000);
      expect(runtime.requestRecord('r1'), isNotNull);
      runtime.gcRequests(1000 + miniAppRequestTtlMs);
      expect(runtime.requestRecord('r1'), isNull);
    });

    test('列表 key 重复时展开失败并清空 keys / nodeIds', () {
      const page = MiniAppPageDef(
        list: MiniAppListSpec(
          nodeId: 'item',
          itemsPath: 'todos',
          keyPath: 'id',
        ),
      );
      final runtime = MiniAppRuntime(
        config: const MiniAppRuntimeConfig(
          rootPage: 'home',
          openPages: false,
          pages: <String, MiniAppPageDef>{'home': page},
          rootState: <String, Object?>{
            'todos': <Object?>[
              <String, Object?>{'id': 'a'},
              <String, Object?>{'id': 'a'},
            ],
          },
        ),
        executor: MockMiniAppHostExecutor(const {}),
      );
      expect(runtime.snapshot.keys, isEmpty);
      expect(runtime.snapshot.nodeIds, isEmpty);
      expect(
        runtime.initOutput.diagnostics.map((item) => item.code),
        contains('E_PAGE_NODE_INVALID'),
      );
      expect(runtime.initOutput.diagnostics.single.index, -1);
    });

    test('未声明页面的注册表拒绝未知页面', () {
      final runtime = MiniAppRuntime(
        config: const MiniAppRuntimeConfig(
          rootPage: 'home',
          openPages: false,
          pages: <String, MiniAppPageDef>{'home': MiniAppPageDef()},
        ),
        executor: MockMiniAppHostExecutor(const {}),
      );
      final output = runtime.applyEvent(
        const MiniAppNavigateEvent(page: 'missing'),
      );
      expect(output.diagnostics.single.code, 'E_PAGE_NOT_FOUND');
      expect(output.snapshot.stack, <String>['home']);
    });

    test('重放事件不重复发出 effect', () {
      const effect = MiniAppRuntimeEffect(call: 'ui.toast');
      final runtime = _runtime(
        results: <String, MiniAppHostOutcome>{
          'r1': const MiniAppHostOutcome(
            statePatch: <String, Object?>{'count': 1},
            effects: <MiniAppRuntimeEffect>[effect],
          ),
        },
      );
      final first = runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      final second = runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      expect(first.effects, hasLength(1));
      expect(second.replayed, isTrue);
      expect(second.effects, isEmpty);
      expect(second.committed, isFalse);
    });

    test('renderPatch 可以把节点替换成标量', () {
      final runtime = MiniAppRuntime(
        config: const MiniAppRuntimeConfig(
          rootPage: 'home',
          pages: <String, MiniAppPageDef>{
            'home': MiniAppPageDef(
              tree: <String, Object?>{
                'type': 'column',
                'children': <Object?>[
                  <String, Object?>{'type': 'text', 'id': 'n2'},
                ],
              },
            ),
          },
        ),
        executor: MockMiniAppHostExecutor(<String, MiniAppHostOutcome>{
          'r1': const MiniAppHostOutcome(
            statePatch: <String, Object?>{'x': 1},
            renderPatch: MiniAppRenderPatch(
              baseRevision: 0,
              nodes: <String, Object?>{'n2': 42},
            ),
          ),
        }),
      );
      final output = runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      final tree = output.snapshot.tree! as Map;
      expect((tree['children']! as List).first, 42);
    });

    test('根节点被替换成 null 时 tree 是 null 而不是空对象', () {
      final runtime = MiniAppRuntime(
        config: const MiniAppRuntimeConfig(
          rootPage: 'home',
          pages: <String, MiniAppPageDef>{
            'home': MiniAppPageDef(
              tree: <String, Object?>{'id': 'n1', 'type': 'text'},
            ),
          },
        ),
        executor: MockMiniAppHostExecutor(<String, MiniAppHostOutcome>{
          'r1': const MiniAppHostOutcome(
            statePatch: <String, Object?>{'x': 1},
            renderPatch: MiniAppRenderPatch(
              baseRevision: 0,
              nodes: <String, Object?>{'n1': null},
            ),
          ),
        }),
      );
      final output = runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      expect(output.snapshot.tree, isNull);
    });
  });
}

MiniAppRuntime _runtime({
  Map<String, Object?>? state,
  Map<String, MiniAppHostOutcome>? results,
}) {
  return MiniAppRuntime(
    config: MiniAppRuntimeConfig(
      rootPage: 'home',
      pages: const <String, MiniAppPageDef>{'home': MiniAppPageDef()},
      rootState: state ?? const <String, Object?>{},
    ),
    executor: MockMiniAppHostExecutor(results ?? const {}),
  );
}

Matcher _bindingError(String code) {
  return throwsA(
    isA<MiniAppBindingError>().having((error) => error.code, 'code', code),
  );
}
