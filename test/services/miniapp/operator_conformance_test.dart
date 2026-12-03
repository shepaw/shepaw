/// P2-E2-9：operator 四份 schema 与官方样例进 App 侧 CI。
///
/// 单一来源是本仓库 `docs/schemas/operator-*.schema.json` 与
/// `docs/examples/operator/`；主机仓库 `spec/operator/` 保留副本并在那边
/// 再校验一次。这里用一个受限 draft-07 子集校验器锁住结构与必填字段，
/// 覆盖四份 schema 实际用到的关键字，不追求完整 JSON Schema 实现。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _schemas = <String>[
  'operator-observation.schema.json',
  'operator-action.schema.json',
  'operator-result.schema.json',
  'operator-confirmation.schema.json',
];

const _examples = <String, String>{
  'observe-todo.json': 'operator-observation.schema.json',
  'act-invoke.json': 'operator-action.schema.json',
  'act-set-value.json': 'operator-action.schema.json',
  'result-applied.json': 'operator-result.schema.json',
  'result-confirmation.json': 'operator-result.schema.json',
  'confirmation.json': 'operator-confirmation.schema.json',
};

void main() {
  test('operator schema 与官方样例必须全部通过结构校验', () {
    final problems = <String>[];
    final schemaDir = Directory('docs/schemas');
    final exampleDir = Directory('docs/examples/operator');

    final schemas = <String, Map<String, dynamic>>{};
    for (final name in _schemas) {
      final file = File('${schemaDir.path}/$name');
      if (!file.existsSync()) {
        problems.add('$name 不存在');
        continue;
      }
      final decoded = _decode(file, problems);
      if (decoded == null) continue;
      if (decoded is! Map<String, dynamic>) {
        problems.add('$name 顶层不是对象');
        continue;
      }
      if (decoded[r'$schema'] != 'http://json-schema.org/draft-07/schema#') {
        problems.add('$name 未声明 draft-07');
      }
      schemas[name] = decoded;
    }

    // §16.3：operator-action 顶层 oneOf 必须同时覆盖 observe / act / close。
    final action = schemas['operator-action.schema.json'];
    if (action != null) {
      final refs = _collectRefs(action);
      for (final request in const [
        '#/definitions/observeRequest',
        '#/definitions/actRequest',
        '#/definitions/closeRequest',
      ]) {
        if (!refs.contains(request)) {
          problems.add('operator-action 的 oneOf 缺少 $request');
        }
      }
    }

    // §16.3：跨文件 $ref 必须有 registry（这里要求目标文件真实存在）。
    for (final entry in schemas.entries) {
      for (final ref in _externalRefs(entry.value)) {
        if (!schemas.containsKey(ref)) {
          problems.add('${entry.key} 引用了不存在的 $ref：$ref');
        }
      }
    }

    for (final entry in _examples.entries) {
      final schema = schemas[entry.value];
      if (schema == null) continue;
      final file = File('${exampleDir.path}/${entry.key}');
      if (!file.existsSync()) {
        problems.add('${entry.key} 不存在');
        continue;
      }
      final example = _decode(file, problems);
      if (example == null) continue;
      try {
        _OperatorSchemaValidator(schema, baseDir: schemaDir).validate(example);
      } on Object catch (error) {
        problems.add('${entry.key} 不符合 ${entry.value}: $error');
      }
    }

    expect(
      problems,
      isEmpty,
      reason: '${problems.join('; ')}。需要同步 App 源与主机 spec/operator 副本。',
    );
  });
}

Object? _decode(File file, List<String> problems) {
  try {
    return jsonDecode(file.readAsStringSync());
  } on Object catch (error) {
    problems.add('${file.path} 不是合法 JSON: $error');
    return null;
  }
}

Set<String> _collectRefs(Object? value) {
  final refs = <String>{};
  void walk(Object? node) {
    if (node is Map<String, dynamic>) {
      final ref = node[r'$ref'];
      if (ref is String) refs.add(ref);
      for (final child in node.values) {
        walk(child);
      }
    } else if (node is List) {
      for (final child in node) {
        walk(child);
      }
    }
  }

  walk(value);
  return refs;
}

Iterable<String> _externalRefs(Object? value) => _collectRefs(value)
    .where((ref) => !ref.startsWith('#'))
    .map((ref) => ref.split('#').first)
    .where((ref) => ref.isNotEmpty);

/// 受限 draft-07 子集校验器，关键字与主机 `tests/support/schema.rs` 对齐：
/// 本地 / 同目录 `$ref`、type、required、properties、additionalProperties、
/// items、enum、const、oneOf / anyOf / allOf、not、if / then，以及长度 /
/// 数量 / 数值上下界。`pattern` 与 `format` 有意不实现。
class _OperatorSchemaValidator {
  _OperatorSchemaValidator(this.root, {this.baseDir});

  final Map<String, dynamic> root;
  final Directory? baseDir;

  void validate(Object? instance) => _validate(root, instance, r'$');

  void _validate(Object? schema, Object? instance, String path) {
    if (schema is bool) {
      if (!schema) throw '$path: schema 禁止任何值';
      return;
    }
    if (schema is! Map<String, dynamic>) return;

    final ref = schema[r'$ref'];
    if (ref is String && ref.isNotEmpty) {
      if (ref.startsWith('#/definitions/')) {
        final name = ref.substring('#/definitions/'.length);
        final definitions = root['definitions'];
        if (definitions is Map<String, dynamic> &&
            definitions[name] is Map<String, dynamic>) {
          _validate(definitions[name], instance, path);
          return;
        }
        return;
      }
      final relative = ref.split('#').first;
      if (relative.isNotEmpty) {
        final external = _loadExternal(relative);
        if (external != null) {
          _OperatorSchemaValidator(
            external,
            baseDir: baseDir,
          )._validate(external, instance, path);
        }
        return;
      }
    }

    final types = schema['type'];
    if (types != null) {
      final ok = switch (types) {
        String name => _typeMatches(name, instance),
        List<dynamic> names => names.any(
            (name) => name is String && _typeMatches(name, instance),
          ),
        _ => true,
      };
      if (!ok) throw '$path: 类型不匹配，期望 $types';
    }

    final allowed = schema['enum'];
    if (allowed is List<dynamic> &&
        !allowed.any((e) => _jsonEquals(e, instance))) {
      throw '$path: 值不在 enum 中';
    }
    if (schema.containsKey('const') &&
        !_jsonEquals(schema['const'], instance)) {
      throw '$path: 值不等于 const ${schema['const']}';
    }

    final required = schema['required'];
    if (required is List<dynamic>) {
      if (instance is! Map<String, dynamic>) {
        throw '$path: required 要求对象';
      }
      for (final name in required.whereType<String>()) {
        if (!instance.containsKey(name)) {
          throw '$path: 缺少必填字段 $name';
        }
      }
    }

    final properties = schema['properties'];
    if (properties is Map<String, dynamic>) {
      if (instance is! Map<String, dynamic>) {
        throw '$path: properties 要求对象';
      }
      for (final entry in properties.entries) {
        if (instance.containsKey(entry.key)) {
          _validate(entry.value, instance[entry.key], '$path.${entry.key}');
        }
      }
    }

    if (schema['additionalProperties'] == false &&
        instance is Map<String, dynamic>) {
      final declared =
          properties is Map<String, dynamic> ? properties : const {};
      for (final name in instance.keys) {
        if (!declared.containsKey(name)) {
          throw '$path: 出现未声明字段 $name';
        }
      }
    }

    final items = schema['items'];
    if (items != null && instance is List<dynamic>) {
      for (var index = 0; index < instance.length; index++) {
        _validate(items, instance[index], '$path[$index]');
      }
    }

    final allOf = schema['allOf'];
    if (allOf is List<dynamic>) {
      for (var index = 0; index < allOf.length; index++) {
        _validate(allOf[index], instance, '$path(allOf[$index])');
      }
    }
    final anyOf = schema['anyOf'];
    if (anyOf is List<dynamic>) {
      final errors = <Object>[];
      for (final option in anyOf) {
        try {
          _validate(option, instance, '$path(anyOf)');
          return;
        } on Object catch (error) {
          errors.add(error);
        }
      }
      throw '$path: anyOf 没有匹配项: ${errors.join('; ')}';
    }
    final oneOf = schema['oneOf'];
    if (oneOf is List<dynamic>) {
      var matched = 0;
      for (final option in oneOf) {
        try {
          _validate(option, instance, '$path(oneOf)');
          matched += 1;
        } on Object {
          // 不匹配的分支是正常的。
        }
      }
      if (matched != 1) {
        throw '$path: oneOf 要求恰好 1 个匹配，实际 $matched';
      }
    }

    final notSchema = schema['not'];
    if (notSchema != null) {
      try {
        _validate(notSchema, instance, '$path(not)');
        throw '$path: 命中 not 子 schema';
      } on Object catch (error) {
        if (error.toString().contains('命中 not')) rethrow;
      }
    }
    final condition = schema['if'];
    if (condition != null && schema.containsKey('then')) {
      var matches = true;
      try {
        _validate(condition, instance, '$path(if)');
      } on Object {
        matches = false;
      }
      if (matches) _validate(schema['then'], instance, '$path(then)');
    }

    if (instance is String) {
      final length = instance.runes.length;
      final max = schema['maxLength'];
      if (max is num && length > max) {
        throw '$path: 字符串长度 $length 超过 $max';
      }
      final min = schema['minLength'];
      if (min is num && length < min) {
        throw '$path: 字符串长度 $length 小于 $min';
      }
    }
    if (instance is List<dynamic>) {
      final max = schema['maxItems'];
      if (max is num && instance.length > max) {
        throw '$path: 数组长度 ${instance.length} 超过 $max';
      }
      final min = schema['minItems'];
      if (min is num && instance.length < min) {
        throw '$path: 数组长度 ${instance.length} 小于 $min';
      }
    }
    if (instance is Map<String, dynamic>) {
      final max = schema['maxProperties'];
      if (max is num && instance.length > max) {
        throw '$path: 对象字段数 ${instance.length} 超过 $max';
      }
    }
    if (instance is num) {
      final min = schema['minimum'];
      if (min is num && instance < min) {
        throw '$path: $instance 小于 $min';
      }
      final max = schema['maximum'];
      if (max is num && instance > max) {
        throw '$path: $instance 大于 $max';
      }
    }
  }

  Map<String, dynamic>? _loadExternal(String relative) {
    final dir = baseDir;
    if (dir == null) return null;
    final file = File('${dir.path}/$relative');
    if (!file.existsSync()) throw '读不到外部 schema $relative';
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map<String, dynamic>) {
      throw '外部 schema $relative 顶层不是对象';
    }
    return decoded;
  }
}

bool _typeMatches(String expected, Object? value) {
  return switch (expected) {
    'null' => value == null,
    'boolean' => value is bool,
    'object' => value is Map,
    'array' => value is List,
    'string' => value is String,
    'number' => value is num,
    'integer' => value is int ||
        (value is double &&
            value.isFinite &&
            value == value.truncateToDouble()),
    _ => true,
  };
}

bool _jsonEquals(Object? left, Object? right) {
  if (left is Map && right is Map) {
    if (left.length != right.length) return false;
    for (final key in left.keys) {
      if (!right.containsKey(key) || !_jsonEquals(left[key], right[key])) {
        return false;
      }
    }
    return true;
  }
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (!_jsonEquals(left[index], right[index])) return false;
    }
    return true;
  }
  return left == right;
}
