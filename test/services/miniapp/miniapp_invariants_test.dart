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
        () =>
            evalMiniAppBinding('', const {}, scope: MiniAppBindingScope.local),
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
      expect(classifyMiniAppBinding(r'${state.a}'), MiniAppSlotKind.path);
      expect(classifyMiniAppBinding(r'${state.a + 1}'), MiniAppSlotKind.local);
      expect(
        classifyMiniAppBinding(r'${host.storage.x}'),
        MiniAppSlotKind.host,
      );
    });

    test('local scope 拒绝主机根与 env.uuid', () {
      expect(
        () => evalMiniAppBinding(
            r'${host.storage.x}',
            const {
              'host': <String, Object?>{},
            },
            scope: MiniAppBindingScope.local),
        _bindingError('E_BINDING_INVALID'),
      );
      expect(
        () => evalMiniAppBinding(
            r'${env.uuid}',
            const {
              'env': <String, Object?>{'uuid': 'u-1'},
            },
            scope: MiniAppBindingScope.local),
        _bindingError('E_BINDING_INVALID'),
      );
    });
  });

  group('runtime 边界与不变量', () {
    test('同一用例重复运行结果逐字段一致', () async {
      final testCase = <String, Object?>{
        'initial': <String, Object?>{
          'page': 'home',
          'state': <String, Object?>{'count': 0},
        },
        'events': <Object?>[
          <String, Object?>{
            'type': 'setData',
            'patch': <String, Object?>{'count': 1},
          },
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
      final first = jsonEncode(await runRuntimeConformanceCase(testCase));
      final second = jsonEncode(await runRuntimeConformanceCase(testCase));
      expect(second, first);
    });

    test('关闭后的事件不改变状态、不产生诊断', () async {
      final runtime = _runtime();
      await runtime.ready;
      await runtime.applyEvent(const MiniAppBackEvent());
      final output = await runtime.applyEvent(
        const MiniAppSetDataEvent(patch: <String, Object?>{'a': 1}),
      );
      expect(output.snapshot.closed, isTrue);
      expect(output.diagnostics, isEmpty);
      expect(output.snapshot.state, isEmpty);
    });

    test('gcRequests 以第一次时钟为锚点，满 10 分钟才淘汰', () async {
      final runtime = _runtime(
        results: <String, MiniAppHostOutcome>{
          'r1': const MiniAppHostOutcome(statePatch: <String, Object?>{'a': 1}),
        },
      );
      await runtime.ready;
      await runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      expect(runtime.requestRecord('r1'), isNotNull);
      runtime.gcRequests(1000);
      expect(runtime.requestRecord('r1'), isNotNull);
      runtime.gcRequests(1000 + miniAppRequestTtlMs);
      expect(runtime.requestRecord('r1'), isNull);
    });

    test('列表 key 重复时展开失败并清空 keys / nodeIds', () async {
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
      await runtime.ready;
      expect(runtime.snapshot.keys, isEmpty);
      expect(runtime.snapshot.nodeIds, isEmpty);
      expect(
        runtime.initOutput.diagnostics.map((item) => item.code),
        contains('E_PAGE_NODE_INVALID'),
      );
      expect(runtime.initOutput.diagnostics.single.index, -1);
    });

    test('同一页面多个 list 的 keys / nodeIds 都会展开', () async {
      final runtime = MiniAppRuntime(
        config: const MiniAppRuntimeConfig(
          rootPage: 'home',
          pages: <String, MiniAppPageDef>{
            'home': MiniAppPageDef(
              lists: <MiniAppListSpec>[
                MiniAppListSpec(
                  nodeId: 'openList',
                  itemsPath: 'open',
                  keyPath: 'id',
                ),
                MiniAppListSpec(
                  nodeId: 'doneList',
                  itemsPath: 'done',
                  keyPath: 'id',
                ),
              ],
            ),
          },
          rootState: <String, Object?>{
            'open': <Object?>[
              <String, Object?>{'id': '1'},
            ],
            'done': <Object?>[
              <String, Object?>{'id': '1'},
            ],
          },
        ),
        executor: MockMiniAppHostExecutor(const {}),
      );
      await runtime.ready;
      expect(runtime.snapshot.keys, <String>['1', '1']);
      expect(runtime.snapshot.nodeIds, hasLength(2));
    });

    test('列表路径优先匹配含点字面 key，并支持嵌套路径', () async {
      Future<List<String>> keysFor(
        Map<String, Object?> state,
        String path,
      ) async {
        final runtime = MiniAppRuntime(
          config: MiniAppRuntimeConfig(
            rootPage: 'home',
            pages: <String, MiniAppPageDef>{
              'home': MiniAppPageDef(
                lists: <MiniAppListSpec>[
                  MiniAppListSpec(
                    nodeId: 'list',
                    itemsPath: path,
                    keyPath: 'meta.id',
                  ),
                ],
              ),
            },
            rootState: state,
          ),
          executor: MockMiniAppHostExecutor(const {}),
        );
        await runtime.ready;
        return runtime.snapshot.keys;
      }

      expect(
        await keysFor(
          <String, Object?>{
            'a.b': <Object?>[
              <String, Object?>{
                'meta': <String, Object?>{'id': 'literal'},
              },
            ],
            'a': <String, Object?>{
              'b': <Object?>[
                <String, Object?>{
                  'meta': <String, Object?>{'id': 'nested'},
                },
              ],
            },
          },
          'a.b',
        ),
        <String>['literal'],
      );
      expect(
        await keysFor(
          <String, Object?>{
            'a': <String, Object?>{
              'b': <Object?>[
                <String, Object?>{
                  'meta': <String, Object?>{'id': 'nested'},
                },
              ],
            },
          },
          'a.b',
        ),
        <String>['nested'],
      );
    });

    test('未声明页面的注册表拒绝未知页面', () async {
      final runtime = MiniAppRuntime(
        config: const MiniAppRuntimeConfig(
          rootPage: 'home',
          openPages: false,
          pages: <String, MiniAppPageDef>{'home': MiniAppPageDef()},
        ),
        executor: MockMiniAppHostExecutor(const {}),
      );
      await runtime.ready;
      final output = await runtime.applyEvent(
        const MiniAppNavigateEvent(page: 'missing'),
      );
      expect(output.diagnostics.single.code, 'E_PAGE_NOT_FOUND');
      expect(output.snapshot.stack, <String>['home']);
    });

    test('重放事件不重复发出 effect', () async {
      const effect = MiniAppRuntimeEffect(call: 'ui.toast');
      final runtime = _runtime(
        results: <String, MiniAppHostOutcome>{
          'r1': const MiniAppHostOutcome(
            statePatch: <String, Object?>{'count': 1},
            effects: <MiniAppRuntimeEffect>[effect],
          ),
        },
      );
      await runtime.ready;
      final first = await runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      final second = await runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      expect(first.effects, hasLength(1));
      expect(second.replayed, isTrue);
      expect(second.effects, isEmpty);
      expect(second.committed, isFalse);
    });

    test('renderPatch 可以把节点替换成标量', () async {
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
      await runtime.ready;
      final output = await runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      final tree = output.snapshot.tree! as Map;
      expect((tree['children']! as List).first, 42);
    });

    test('根节点被替换成 null 时 tree 是 null 而不是空对象', () async {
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
      await runtime.ready;
      final output = await runtime.applyEvent(
        const MiniAppInvokeEvent(action: 'x', requestId: 'r1'),
      );
      expect(output.snapshot.tree, isNull);
    });
  });
  group('大整数与主机 jsonutil / slots 同口径', () {
    test('2^53 以上的相邻整数不相等，1 与 1.0 仍相等', () {
      expect(miniAppJsonEquals(1, 1.0), isTrue);
      expect(miniAppJsonEquals(9007199254740992, 9007199254740993), isFalse);
      expect(
        miniAppJsonEquals(<String, Object?>{'n': 9007199254740992},
            <String, Object?>{'n': 9007199254740993}),
        isFalse,
      );
    });

    test('大整数 list key 各自独立，不误报重复键', () async {
      final page = MiniAppPageDef(
        tree: <String, Object?>{'type': 'column'},
        list: MiniAppListSpec(
          nodeId: 'item',
          itemsPath: 'todos',
          keyPath: 'id',
        ),
      );
      final runtime = MiniAppRuntime(
        config: MiniAppRuntimeConfig(
          rootPage: 'home',
          openPages: false,
          pages: <String, MiniAppPageDef>{'home': page},
          rootState: <String, Object?>{
            'todos': <Object?>[
              <String, Object?>{'id': 9007199254740992},
              <String, Object?>{'id': 9007199254740993},
            ],
          },
        ),
        executor: MockMiniAppHostExecutor(const {}),
      );
      await runtime.ready;
      expect(runtime.snapshot.keys,
          <String>['9007199254740992', '9007199254740993']);
      expect(runtime.snapshot.nodeIds, hasLength(2));
      expect(runtime.initOutput.diagnostics, isEmpty);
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
