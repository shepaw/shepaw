/// Phase 0 的 mock 主机执行器：在内存里跑 todo 示例页面。
///
/// 实现 P0-8 的 [MiniAppHostExecutor]（同步），供预览页 / widget 测试在
/// 没有 `preview_session_token` 时使用；生产链路仍由 `MiniAppBridge` 接
/// `/peer/ws` 的 `app` 帧。
library;

import 'miniapp_runtime.dart';
import 'miniapp_session.dart';

class MiniAppMockHost implements MiniAppHostExecutor, MiniAppIssueSource {
  MiniAppMockHost({
    List<Map<String, Object?>>? todos,
    this.appId = 'com.example.todo',
    this.appTitle = 'AI 待办',
  }) : _todos = <Map<String, Object?>>[
          for (final todo in todos ?? const <Map<String, Object?>>[])
            Map<String, Object?>.from(todo),
        ];

  final String appId;
  final String appTitle;
  final List<Map<String, Object?>> _todos;

  int _seq = 0;
  MiniAppIssue? _lastIssue;

  /// 测试注入：下一次 invoke 直接失败，并附带 path:line。
  MiniAppIssue? failNextInvoke;

  List<Map<String, Object?>> get todos => List.unmodifiable(_todos);

  MiniAppRuntimeConfig config({String? appId, String appSessionId = 'preview'}) {
    final compiled = _compilePage(_todoHomePage);
    final page = MiniAppPageDef(
      data: <String, Object?>{
        'todos': <Object?>[],
        'draft': '',
        'category': '',
      },
      onLoad: const MiniAppLifecycleHandler(resultRequestId: 'onLoad-home'),
      tree: compiled.tree,
      bindings: compiled.bindings,
      list: const MiniAppListSpec(
        nodeId: 'todoList',
        itemsPath: 'todos',
        keyPath: 'id',
      ),
    );
    return MiniAppRuntimeConfig(
      appId: appId ?? this.appId,
      appSessionId: appSessionId,
      rootPage: 'home',
      pages: <String, MiniAppPageDef>{'home': page},
      actions: const <String, MiniAppActionDef>{
        'addTodo': MiniAppActionDef(type: MiniAppActionType.declarative),
        'removeTodo': MiniAppActionDef(type: MiniAppActionType.declarative),
        'askAi': MiniAppActionDef(type: MiniAppActionType.declarative),
      },
      env: MiniAppRuntimeEnv(
        now: DateTime.now().toUtc().toIso8601String(),
        timezone: 'UTC',
        platform: 'flutter',
        locale: 'zh-CN',
        theme: 'light',
      ),
    );
  }

  MiniAppRuntime buildRuntime({String? appId}) =>
      MiniAppRuntime(config: config(appId: appId), executor: this);

  @override
  MiniAppHostOutcome invoke(MiniAppHostInvoke request) {
    // onLoad 是运行时构造时自动发的，不消费测试注入的失败。
    if (request.actionId != 'onLoad') {
      final injected = failNextInvoke;
      if (injected != null) {
        failNextInvoke = null;
        return _failure(injected);
      }
    }
    final input = request.input is Map
        ? Map<String, Object?>.from(request.input as Map)
        : const <String, Object?>{};
    switch (request.actionId) {
      case 'onLoad':
        return MiniAppHostOutcome(
          statePatch: <String, Object?>{'todos': _clone()},
        );
      case 'addTodo':
        return _addTodo(input);
      case 'removeTodo':
        return _removeTodo(input);
      case 'askAi':
        return _askAi(input);
      default:
        return _failure(
          MiniAppIssue(
            code: 'E_ACTION_NOT_FOUND',
            message: 'action "${request.actionId}" not found',
            path: 'app.json',
            line: 1,
          ),
        );
    }
  }

  @override
  MiniAppHostOutcome eval(MiniAppHostEval request) =>
      const MiniAppHostOutcome(data: <String, Object?>{});

  @override
  MiniAppIssue? takeIssue() {
    final issue = _lastIssue;
    _lastIssue = null;
    return issue;
  }

  MiniAppHostOutcome _addTodo(Map<String, Object?> input) {
    final text = input['text'];
    if (text is! String || text.trim().isEmpty) {
      return _failure(
        const MiniAppIssue(
          code: 'E_INPUT_INVALID',
          message: 'input.text must be a non-empty string',
          path: 'actions/add_todo.json',
          line: 1,
        ),
      );
    }
    _todos.add(<String, Object?>{
      'id': 't${++_seq}',
      'text': text,
      'done': false,
    });
    return MiniAppHostOutcome(
      statePatch: <String, Object?>{'draft': '', 'todos': _clone()},
      effects: const <MiniAppRuntimeEffect>[
        MiniAppRuntimeEffect(
          call: 'ui.toast',
          args: <String, Object?>{'text': '已添加'},
        ),
      ],
    );
  }

  MiniAppHostOutcome _removeTodo(Map<String, Object?> input) {
    final id = input['id'];
    if (id is! String || id.isEmpty) {
      return _failure(
        const MiniAppIssue(
          code: 'E_INPUT_INVALID',
          message: 'input.id must be a non-empty string',
          path: 'actions/remove_todo.json',
          line: 1,
        ),
      );
    }
    _todos.removeWhere((todo) => todo['id'] == id);
    return MiniAppHostOutcome(
      statePatch: <String, Object?>{'todos': _clone()},
      effects: const <MiniAppRuntimeEffect>[
        MiniAppRuntimeEffect(
          call: 'ui.toast',
          args: <String, Object?>{'text': '已删除'},
        ),
      ],
    );
  }

  MiniAppHostOutcome _askAi(Map<String, Object?> input) {
    final text = input['text'];
    final value = text is String ? text : '';
    final category = value.contains('奶') || value.contains('买')
        ? '购物'
        : value.contains('报') || value.contains('写')
            ? '工作'
            : '其他';
    return MiniAppHostOutcome(
      statePatch: <String, Object?>{'category': category},
    );
  }

  MiniAppHostOutcome _failure(MiniAppIssue issue) {
    _lastIssue = issue;
    return MiniAppHostOutcome(
      ok: false,
      error: MiniAppRuntimeError(code: issue.code, message: issue.message),
    );
  }

  List<Map<String, Object?>> _clone() =>
      <Map<String, Object?>>[for (final todo in _todos) Map<String, Object?>.from(todo)];

  // ---- 页面编译 ----

  _CompiledPage _compilePage(Map<String, Object?> page) {
    final bindings = <String, MiniAppBinding>{};
    var serial = 0;

    Object? compile(Object? value) {
      if (value is Map) {
        return <String, Object?>{
          for (final entry in value.entries)
            entry.key.toString(): compile(entry.value),
        };
      }
      if (value is List) {
        return <Object?>[for (final item in value) compile(item)];
      }
      if (value is String) {
        final expr = _singleBinding(value);
        if (expr != null) {
          final id = 's${++serial}';
          bindings[id] = MiniAppBinding(
            kind: _bindingKind(expr),
            expr: expr,
            deps: _depsOf(expr),
            type: 'any',
          );
          return <String, Object?>{r'$slot': id};
        }
      }
      return value;
    }

    return _CompiledPage(
      tree: compile(page['body']),
      bindings: bindings,
    );
  }

  static String? _singleBinding(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith(r'${') || !trimmed.endsWith('}')) return null;
    var depth = 0;
    for (var i = 0; i < trimmed.length; i++) {
      if (i + 1 < trimmed.length &&
          trimmed[i] == r'$' &&
          trimmed[i + 1] == '{') {
        depth++;
        i++;
      } else if (trimmed[i] == '}') {
        depth--;
        if (depth == 0 && i != trimmed.length - 1) return null;
      }
    }
    if (depth != 0) return null;
    return trimmed.substring(2, trimmed.length - 1);
  }

  static MiniAppBindingKind _bindingKind(String expr) {
    final trimmed = expr.trim();
    if (trimmed.startsWith('host.')) return MiniAppBindingKind.host;
    if (_purePath.hasMatch(trimmed)) {
      return MiniAppBindingKind.path;
    }
    if (RegExp(r'\bhost\.').hasMatch(trimmed)) return MiniAppBindingKind.host;
    return MiniAppBindingKind.local;
  }

  static List<String> _depsOf(String expr) {
    final deps = <String>{};
    for (final match in _depPattern.allMatches(expr)) {
      deps.add('${match.group(1)}.${match.group(2)}');
    }
    return deps.toList(growable: false);
  }

  static final _purePath =
      RegExp(r'^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)+$');
  static final _depPattern = RegExp(
      r'\b(state|item|input|event|env|app|user)\.([A-Za-z_][A-Za-z0-9_]*)');

  static final Map<String, Object?> _todoHomePage = <String, Object?>{
    'type': 'page',
    'title': 'AI 待办',
    'data': <String, Object?>{'todos': <Object?>[], 'draft': '', 'category': ''},
    'body': <String, Object?>{
      'type': 'column',
      'padding': 16,
      'gap': 12,
      'children': <Object?>[
        <String, Object?>{
          'type': 'row',
          'gap': 8,
          'children': <Object?>[
            <String, Object?>{
              'type': 'input',
              'id': 'draftInput',
              'flex': 1,
              'value': r'${state.draft}',
              'placeholder': '要做什么？',
              'onInput': <String, Object?>{
                'setData': <String, Object?>{'draft': r'${event.text}'},
              },
            },
            <String, Object?>{
              'type': 'button',
              'id': 'addButton',
              'text': '添加',
              'variant': 'primary',
              'onTap': <String, Object?>{
                'action': 'addTodo',
                'input': <String, Object?>{'text': r'${state.draft}'},
              },
            },
          ],
        },
        <String, Object?>{
          'type': 'row',
          'gap': 8,
          'align': 'center',
          'children': <Object?>[
            <String, Object?>{
              'type': 'button',
              'id': 'suggestButton',
              'text': 'AI 建议分类',
              'variant': 'secondary',
              'onTap': <String, Object?>{
                'action': 'askAi',
                'input': <String, Object?>{'text': r'${state.draft}'},
              },
            },
            <String, Object?>{
              'type': 'text',
              'text': r'${state.category}',
              'color': r'$muted',
            },
          ],
        },
        <String, Object?>{
          'type': 'list',
          'id': 'todoList',
          'items': r'${state.todos}',
          'item': <String, Object?>{
            'type': 'card',
            'id': 'todoItem',
            'key': r'${item.id}',
            'children': <Object?>[
              <String, Object?>{
                'type': 'row',
                'justify': 'between',
                'align': 'center',
                'children': <Object?>[
                  <String, Object?>{
                    'type': 'text',
                    'text': r'${item.text}',
                  },
                  <String, Object?>{
                    'type': 'button',
                    'id': 'removeButton',
                    'text': '删除',
                    'variant': 'text',
                    'onTap': <String, Object?>{
                      'action': 'removeTodo',
                      'input': <String, Object?>{'id': r'${item.id}'},
                    },
                  },
                ],
              },
            ],
          },
          'empty': <String, Object?>{
            'type': 'empty',
            'text': '还没有待办',
          },
        },
      ],
    },
  };
}

class _CompiledPage {
  const _CompiledPage({required this.tree, required this.bindings});

  final Object? tree;
  final Map<String, MiniAppBinding> bindings;
}
