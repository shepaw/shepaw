/// AI 应用页面里 `path` / `local` 槽位的纯表达式求值器（P0-8）。
///
/// 语义镜像主机 Rust 端 `shepaw-app-expr::binding`：严格类型（不做 truthy
/// 转换、`+` 只做数字运算）、白名单函数、`path` / `local` / `host` 槽位分类，
/// 以及 4KB 表达式 / 256 AST 节点 / 10k 求值步数的上限（Spec §1.3、D2、
/// D10、D18、D24 第 5 条）。
///
/// 纯 Dart：只用 `dart:convert` / `dart:math` / 纯集合。不读时钟、不生成
/// UUID、不碰平台能力；时间 / UUID / 时区只使用调用方冻结的
/// [MiniAppFrozenEnv]。
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// 槽位求值作用域。`local` 拒绝主机根与 `env.uuid`。
enum MiniAppBindingScope { local, host }

/// 槽位种类（D10 / Spec §1.6）。
enum MiniAppSlotKind { path, local, host }

/// 求值失败。`code` 取 Spec §11.2 的错误码。
class MiniAppBindingError implements Exception {
  const MiniAppBindingError(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

/// 表达式长度 / AST 节点 / 求值步数上限。
class MiniAppEvalLimits {
  const MiniAppEvalLimits({
    this.maxBytes = 4 * 1024,
    this.maxNodes = 256,
    this.maxSteps = 10000,
  });

  static const MiniAppEvalLimits spec = MiniAppEvalLimits();

  final int maxBytes;
  final int maxNodes;
  final int maxSteps;

  MiniAppEvalLimits copyWith({int? maxBytes, int? maxNodes, int? maxSteps}) {
    return MiniAppEvalLimits(
      maxBytes: maxBytes ?? this.maxBytes,
      maxNodes: maxNodes ?? this.maxNodes,
      maxSteps: maxSteps ?? this.maxSteps,
    );
  }
}

/// 一次页面加载或动作调用开始时冻结的非确定值。
class MiniAppFrozenEnv {
  const MiniAppFrozenEnv({this.now, this.uuid, this.timezone});

  /// 从上下文里的 `env` 抄一份；字符串才抄。
  factory MiniAppFrozenEnv.fromContext(Map<String, Object?> context) {
    final env = context['env'];
    String? text(String key) {
      if (env is! Map) return null;
      final value = env[key];
      return value is String ? value : null;
    }

    return MiniAppFrozenEnv(
      now: text('now'),
      uuid: text('uuid'),
      timezone: text('timezone'),
    );
  }

  final String? now;
  final String? uuid;
  final String? timezone;
}

/// 求值选项。`extraRoots` 用来放动作 `as` 绑出来的名字。
class MiniAppEvalOptions {
  const MiniAppEvalOptions({
    required this.scope,
    this.env,
    this.extraRoots = const <String>[],
    this.limits = MiniAppEvalLimits.spec,
  });

  final MiniAppBindingScope scope;
  final MiniAppFrozenEnv? env;
  final List<String> extraRoots;
  final MiniAppEvalLimits limits;
}

/// 求一个 `${...}` 表达式（或裸表达式），返回值已是 JSON 可序列化形态；
/// 缺失路径规范化为 `null`。
Object? evalMiniAppBinding(
  String expr,
  Map<String, Object?> context, {
  required MiniAppBindingScope scope,
  MiniAppFrozenEnv? env,
  List<String> extraRoots = const <String>[],
  MiniAppEvalLimits limits = MiniAppEvalLimits.spec,
}) {
  return _evalWith(
    expr,
    context,
    MiniAppEvalOptions(
      scope: scope,
      env: env,
      extraRoots: extraRoots,
      limits: limits,
    ),
  );
}

/// 把文本模板里的 `${...}` 换成求值结果（Spec §1.3 字符串插值）。
String interpolateMiniAppBinding(
  String template,
  Map<String, Object?> context, {
  required MiniAppBindingScope scope,
  MiniAppFrozenEnv? env,
  List<String> extraRoots = const <String>[],
  MiniAppEvalLimits limits = MiniAppEvalLimits.spec,
}) {
  return _interpolateWith(
    template,
    context,
    MiniAppEvalOptions(
      scope: scope,
      env: env,
      extraRoots: extraRoots,
      limits: limits,
    ),
  );
}

/// 判断槽位种类。未知根、超限和语法错误会失败；主机引用本身不是错误。
MiniAppSlotKind classifyMiniAppBinding(
  String expr, {
  List<String> extraRoots = const <String>[],
}) {
  if (utf8.encode(expr).length > MiniAppEvalLimits.spec.maxBytes) {
    throw _invalid('表达式超过 ${MiniAppEvalLimits.spec.maxBytes} 字节');
  }
  final source = _sourceOf(expr);
  final parsed = _Parser.parse(source, MiniAppEvalLimits.spec.maxNodes);
  return _analyze(parsed.expr, extraRoots).kind;
}

// ---------------------------------------------------------------------------
// 入口与上限
// ---------------------------------------------------------------------------

Object? _evalWith(
  String expr,
  Map<String, Object?> context,
  MiniAppEvalOptions options,
) {
  final limit = options.limits;
  if (utf8.encode(expr).length > limit.maxBytes) {
    throw _invalid('表达式超过 ${limit.maxBytes} 字节');
  }
  final env = options.env ?? MiniAppFrozenEnv.fromContext(context);
  final counters = _Counters();
  final value = _evalSlot(
    expr,
    context,
    options.scope,
    env,
    options.extraRoots,
    counters,
    limit,
  );
  return value.toJson();
}

String _interpolateWith(
  String template,
  Map<String, Object?> context,
  MiniAppEvalOptions options,
) {
  final limit = options.limits;
  if (utf8.encode(template).length > limit.maxBytes) {
    throw _invalid('表达式超过 ${limit.maxBytes} 字节');
  }
  final env = options.env ?? MiniAppFrozenEnv.fromContext(context);
  final counters = _Counters();
  final codePoints = template.runes.toList();
  final out = StringBuffer();
  var at = 0;
  while (at < codePoints.length) {
    if (codePoints[at] == 0x24 &&
        at + 1 < codePoints.length &&
        codePoints[at + 1] == 0x7B) {
      final end = _matchingBrace(codePoints, at + 1);
      if (end == null) {
        throw _invalid('插值没有收尾的 `}`');
      }
      final slot = String.fromCharCodes(codePoints.sublist(at, end + 1));
      final value = _evalSlot(
        slot,
        context,
        options.scope,
        env,
        options.extraRoots,
        counters,
        limit,
      );
      out.write(_stringifyScalar(value));
      at = end + 1;
    } else {
      out.writeCharCode(codePoints[at]);
      at += 1;
    }
  }
  return out.toString();
}

_Val _evalSlot(
  String expr,
  Map<String, Object?> context,
  MiniAppBindingScope scope,
  MiniAppFrozenEnv env,
  List<String> extraRoots,
  _Counters counters,
  MiniAppEvalLimits limits,
) {
  final source = _sourceOf(expr);
  final remainingNodes = math.max(0, limits.maxNodes - counters.nodes);
  if (remainingNodes == 0) {
    throw _invalid('表达式 AST 超过 ${limits.maxNodes} 个节点');
  }
  final parsed = _Parser.parse(source, remainingNodes);
  counters.nodes += parsed.usedNodes;
  final analysis = _analyze(parsed.expr, extraRoots);
  if (scope == MiniAppBindingScope.local && analysis.usesUuid) {
    throw _invalid('local 槽位不能使用 env.uuid');
  }
  if (scope == MiniAppBindingScope.local && analysis.host) {
    throw _invalid('local 槽位不能引用主机数据');
  }
  final evaluator = _Evaluator(
    context: context,
    scope: scope,
    env: env,
    counters: counters,
    maxSteps: limits.maxSteps,
  );
  return evaluator.eval(parsed.expr);
}

String _sourceOf(String input) {
  final trimmed = input.trim();
  if (trimmed.startsWith(r'${')) {
    final codePoints = trimmed.runes.toList();
    final end = _matchingBrace(codePoints, 1);
    if (end == null) {
      throw _invalid(r'`${` 没有收尾的 `}`');
    }
    if (end + 1 != codePoints.length) {
      throw _invalid(r'`${` 后面还有多余的内容');
    }
    return String.fromCharCodes(codePoints.sublist(2, end)).trim();
  }
  return trimmed;
}

/// `openAt` 指向 `{`。字符串里的括号不算。
int? _matchingBrace(List<int> text, int openAt) {
  var depth = 0;
  int? inString;
  var escape = false;
  for (var i = openAt; i < text.length; i += 1) {
    final ch = text[i];
    if (inString != null) {
      if (escape) {
        escape = false;
        continue;
      }
      if (ch == 0x5C) {
        escape = true;
        continue;
      }
      if (ch == inString) {
        inString = null;
      }
      continue;
    }
    if (ch == 0x27 || ch == 0x22) {
      inString = ch;
    } else if (ch == 0x7B) {
      depth += 1;
    } else if (ch == 0x7D) {
      depth -= 1;
      if (depth == 0) return i;
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// 中间值
// ---------------------------------------------------------------------------

enum _ValKind { undef, nul, boolean, number, string, array, object }

class _Val {
  const _Val(this.kind, this.value);

  final _ValKind kind;
  final Object? value;

  static const _Val undef = _Val(_ValKind.undef, null);
  static const _Val nul = _Val(_ValKind.nul, null);

  bool get isNullish => kind == _ValKind.undef || kind == _ValKind.nul;

  static _Val fromJson(Object? json) {
    if (json == null) return nul;
    if (json is bool) return _Val(_ValKind.boolean, json);
    if (json is num) return _Val(_ValKind.number, json.toDouble());
    if (json is String) return _Val(_ValKind.string, json);
    if (json is List) {
      return _Val(_ValKind.array, json.map<Object?>((item) => item).toList());
    }
    if (json is Map) {
      return _Val(
        _ValKind.object,
        json.map<String, Object?>(
          (key, value) => MapEntry(key.toString(), value),
        ),
      );
    }
    return undef;
  }

  Object? toJson() {
    switch (kind) {
      case _ValKind.undef:
      case _ValKind.nul:
        return null;
      case _ValKind.boolean:
      case _ValKind.string:
        return value;
      case _ValKind.number:
        return _numJson(value! as double);
      case _ValKind.array:
      case _ValKind.object:
        return value;
    }
  }
}

/// 整数去掉无意义的 `.0`（D18）。`-0.0` 规范化为 `0`。
Object? _numJson(double number) {
  if (!number.isFinite) return null;
  if (number == 0.0) return 0;
  if (number == number.truncateToDouble()) {
    // Dart int 是有符号 64 位；超出范围时留在 double，避免 toInt 截断。
    if (number > 0 && number < 9223372036854775808.0) return number.toInt();
    if (number < 0 && number >= -9223372036854775808.0) return number.toInt();
  }
  return number;
}

/// 最短往返十进制文本，去掉无意义的 `.0`，不使用科学计数法（Spec §1.3）。
String _numString(double number) {
  if (!number.isFinite) throw _ty('数字不是有限值');
  if (number == 0.0) return '0';
  var raw = number.toString();
  if (raw.contains('e') || raw.contains('E')) {
    raw = _expandScientific(raw);
  }
  return _stripTrailingDotZero(raw);
}

String _expandScientific(String raw) {
  var body = raw;
  var negative = false;
  if (body.startsWith('-')) {
    negative = true;
    body = body.substring(1);
  }
  final marker = body.toLowerCase().indexOf('e');
  final mantissa = body.substring(0, marker);
  final exponent = int.tryParse(body.substring(marker + 1)) ?? 0;
  final dot = mantissa.indexOf('.');
  final intPart = dot < 0 ? mantissa : mantissa.substring(0, dot);
  final fracPart = dot < 0 ? '' : mantissa.substring(dot + 1);
  final digits = '$intPart$fracPart';
  final decimalPosition = intPart.length + exponent;
  final out = StringBuffer();
  if (negative) out.write('-');
  if (decimalPosition <= 0) {
    out.write('0.');
    for (var i = 0; i < -decimalPosition; i += 1) {
      out.write('0');
    }
    out.write(digits);
  } else if (decimalPosition >= digits.length) {
    out.write(digits);
    for (var i = 0; i < decimalPosition - digits.length; i += 1) {
      out.write('0');
    }
  } else {
    out.write(digits.substring(0, decimalPosition));
    out.write('.');
    out.write(digits.substring(decimalPosition));
  }
  return out.toString();
}

String _stripTrailingDotZero(String text) {
  var out = text;
  if (out.contains('.')) {
    while (out.endsWith('0')) {
      out = out.substring(0, out.length - 1);
    }
    if (out.endsWith('.')) {
      out = out.substring(0, out.length - 1);
    }
  }
  if (out == '-0') return '0';
  return out;
}

String _stringifyScalar(_Val value) {
  switch (value.kind) {
    case _ValKind.undef:
    case _ValKind.nul:
      return '';
    case _ValKind.boolean:
      return (value.value! as bool) ? 'true' : 'false';
    case _ValKind.number:
      return _numString(value.value! as double);
    case _ValKind.string:
      return value.value! as String;
    case _ValKind.array:
    case _ValKind.object:
      throw _ty('数组或对象不能转为字符串');
  }
}

bool _isInt(double number) {
  return number.isFinite &&
      number == number.truncateToDouble() &&
      number >= -9223372036854775808.0 &&
      number < 9223372036854775808.0;
}

/// 标量严格相等。对象 / 数组返回类型错误，不做深比较。
///
/// 缺失路径（`Undef`）与 JSON `null` 是**不同**的值：`state.missing ==
/// state.null` 为 `false`（与 Rust `strict_eq` 一致）。`??` / `coalesce`
/// 才把两者都当作空。
bool _strictEquals(_Val left, _Val right) {
  if (left.kind == _ValKind.array ||
      left.kind == _ValKind.object ||
      right.kind == _ValKind.array ||
      right.kind == _ValKind.object) {
    throw _ty('对象或数组不能比较');
  }
  if (left.kind != right.kind) return false;
  switch (left.kind) {
    case _ValKind.undef:
    case _ValKind.nul:
      return true;
    case _ValKind.boolean:
    case _ValKind.number:
    case _ValKind.string:
      return left.value == right.value;
    case _ValKind.array:
    case _ValKind.object:
      throw _ty('对象或数组不能比较');
  }
}

double _expectNumber(_Val value, String what) {
  if (value.kind == _ValKind.number) {
    final number = value.value! as double;
    if (number.isFinite) return number;
    throw _ty('$what的结果不是有限数字');
  }
  throw _ty('$what必须是数字');
}

bool _expectBool(_Val value, String what) {
  if (value.kind == _ValKind.boolean) return value.value! as bool;
  throw _ty('$what必须是布尔值');
}

String _expectString(_Val value, String what) {
  if (value.kind == _ValKind.string) return value.value! as String;
  throw _ty('$what必须是字符串');
}

List<Object?> _expectArray(_Val value, String what) {
  if (value.kind == _ValKind.array) return value.value! as List<Object?>;
  throw _ty('$what必须是数组');
}

_Val _fieldOf(_Val value, String name) {
  if (value.kind == _ValKind.object) {
    final map = value.value! as Map<String, Object?>;
    if (map.containsKey(name)) return _Val.fromJson(map[name]);
    return _Val.undef;
  }
  return _Val.undef;
}

_Val _indexOf(_Val value, _Val index) {
  if (value.kind == _ValKind.array) {
    final items = value.value! as List<Object?>;
    final at = _expectIndex(index);
    if (at >= items.length) return _Val.undef;
    return _Val.fromJson(items[at]);
  }
  if (value.kind == _ValKind.object) {
    final map = value.value! as Map<String, Object?>;
    String key;
    if (index.kind == _ValKind.string) {
      key = index.value! as String;
    } else if (index.kind == _ValKind.number &&
        _isInt(index.value! as double)) {
      key = _numString(index.value! as double);
    } else {
      throw _ty('对象下标必须是字符串');
    }
    if (map.containsKey(key)) return _Val.fromJson(map[key]);
    return _Val.undef;
  }
  return _Val.undef;
}

int _expectIndex(_Val index) {
  if (index.kind == _ValKind.number) {
    final number = index.value! as double;
    if (_isInt(number) && number >= 0) return number.toInt();
  }
  throw _ty('数组下标必须是非负整数');
}

// ---------------------------------------------------------------------------
// 语法树
// ---------------------------------------------------------------------------

enum _BinOp { add, sub, mul, div, eq, ne, lt, le, gt, ge, and, or }

sealed class _Expr {
  const _Expr();
}

class _Lit extends _Expr {
  const _Lit(this.value);
  final Object? value;
}

class _Root extends _Expr {
  const _Root(this.name);
  final String name;
}

class _Member extends _Expr {
  const _Member(this.base, this.field);
  final _Expr base;
  final String field;
}

class _Index extends _Expr {
  const _Index(this.base, this.index);
  final _Expr base;
  final _Expr index;
}

class _Not extends _Expr {
  const _Not(this.inner);
  final _Expr inner;
}

class _Neg extends _Expr {
  const _Neg(this.inner);
  final _Expr inner;
}

class _Binary extends _Expr {
  const _Binary(this.op, this.left, this.right);
  final _BinOp op;
  final _Expr left;
  final _Expr right;
}

class _Coalesce extends _Expr {
  const _Coalesce(this.left, this.right);
  final _Expr left;
  final _Expr right;
}

class _Ternary extends _Expr {
  const _Ternary(this.condition, this.yes, this.no);
  final _Expr condition;
  final _Expr yes;
  final _Expr no;
}

class _Call extends _Expr {
  const _Call(this.name, this.args);
  final String name;
  final List<_Expr> args;
}

class _Array extends _Expr {
  const _Array(this.elements);
  final List<_Elem> elements;
}

class _Object extends _Expr {
  const _Object(this.fields);
  final List<MapEntry<String, _Expr>> fields;
}

sealed class _Elem {
  const _Elem();
}

class _ItemElem extends _Elem {
  const _ItemElem(this.value);
  final _Expr value;
}

class _SpreadElem extends _Elem {
  const _SpreadElem(this.value);
  final _Expr value;
}

const List<String> _localRoots = <String>[
  'state',
  'item',
  'event',
  'input',
  'env',
  'app',
  'user',
];

const List<String> _hostRoots = <String>[
  'host',
  'storage',
  'pouch',
  'net',
  'agent',
  'flow',
];

const List<String> _functions = <String>[
  'len',
  'count',
  'sum',
  'avg',
  'min',
  'max',
  'join',
  'split',
  'upper',
  'lower',
  'trim',
  'format',
  'date',
  'groupBy',
  'sortBy',
  'filter',
  'map',
  'without',
  'concat',
  'default',
  'coalesce',
  'round',
  'abs',
];

class _Analysis {
  const _Analysis({
    required this.kind,
    required this.host,
    required this.usesUuid,
  });

  final MiniAppSlotKind kind;
  final bool host;
  final bool usesUuid;
}

void _walk(_Expr expr, void Function(_Expr node) visit) {
  visit(expr);
  switch (expr) {
    case _Lit() || _Root():
      break;
    case _Member(base: final base):
      _walk(base, visit);
    case _Index(base: final base, index: final index):
      _walk(base, visit);
      _walk(index, visit);
    case _Not(inner: final inner) || _Neg(inner: final inner):
      _walk(inner, visit);
    case _Binary(left: final left, right: final right) ||
          _Coalesce(left: final left, right: final right):
      _walk(left, visit);
      _walk(right, visit);
    case _Ternary(
        condition: final condition,
        yes: final yes,
        no: final no,
      ):
      _walk(condition, visit);
      _walk(yes, visit);
      _walk(no, visit);
    case _Call(args: final args):
      for (final arg in args) {
        _walk(arg, visit);
      }
    case _Array(elements: final elements):
      for (final element in elements) {
        switch (element) {
          case _ItemElem(value: final value):
            _walk(value, visit);
          case _SpreadElem(value: final value):
            _walk(value, visit);
        }
      }
    case _Object(fields: final fields):
      for (final field in fields) {
        _walk(field.value, visit);
      }
  }
}

/// 整棵树只是一条路径（字段或字面下标），没有运算和函数。
bool _isPurePath(_Expr expr) {
  switch (expr) {
    case _Root():
      return true;
    case _Member(base: final base):
      return _isPurePath(base);
    case _Index(base: final base, index: final index):
      return _isPurePath(base) && index is _Lit;
    default:
      return false;
  }
}

bool _isRoot(_Expr expr, String name) {
  return expr is _Root && expr.name == name;
}

bool _isEnvUuid(_Expr expr) {
  switch (expr) {
    case _Member(base: final base, field: final field):
      return field == 'uuid' && _isRoot(base, 'env');
    case _Index(base: final base, index: final index):
      return _isRoot(base, 'env') &&
          index is _Lit &&
          index.value is String &&
          index.value == 'uuid';
    default:
      return false;
  }
}

_Analysis _analyze(_Expr expr, List<String> extraRoots) {
  var host = false;
  var usesUuid = false;
  String? invalid;
  _walk(expr, (node) {
    if (invalid != null) return;
    if (_isEnvUuid(node)) usesUuid = true;
    if (node is _Root) {
      if (_hostRoots.contains(node.name)) {
        host = true;
      } else if (!_localRoots.contains(node.name) &&
          !extraRoots.contains(node.name)) {
        invalid = '未知变量 `${node.name}`';
      }
    }
  });
  if (invalid != null) {
    throw _invalid(invalid!);
  }
  final kind = (host || usesUuid)
      ? MiniAppSlotKind.host
      : (_isPurePath(expr) ? MiniAppSlotKind.path : MiniAppSlotKind.local);
  return _Analysis(kind: kind, host: host, usesUuid: usesUuid);
}

// ---------------------------------------------------------------------------
// 词法与语法分析
// ---------------------------------------------------------------------------

const int _maxParseDepth = 64;

enum _TokType { ident, number, string, punct, eof }

class _Tok {
  const _Tok(this.type, {this.text, this.number});

  final _TokType type;
  final String? text;
  final double? number;
}

class _Source {
  _Source(String text) : _chars = text.runes.map(String.fromCharCode).toList();

  final List<String> _chars;
  int _at = 0;

  bool get atEnd => _at >= _chars.length;

  String? peek([int ahead = 0]) {
    final index = _at + ahead;
    return index < _chars.length ? _chars[index] : null;
  }

  String? next() => atEnd ? null : _chars[_at++];
}

class _Parser {
  _Parser._(this._tokens, this._maxNodes);

  static ({_Expr expr, int usedNodes}) parse(String source, int maxNodes) {
    final tokens = _tokenize(source);
    final parser = _Parser._(tokens, maxNodes);
    if (parser._atEnd) {
      throw _invalid('表达式是空的');
    }
    final expr = parser._ternary();
    if (!parser._atEnd) {
      throw _invalid('表达式后面还有多余的内容');
    }
    return (expr: expr, usedNodes: parser._nodes);
  }

  final List<_Tok> _tokens;
  final int _maxNodes;
  int _at = 0;
  int _nodes = 0;
  int _depth = 0;

  _Tok get _peek => _at < _tokens.length ? _tokens[_at] : const _Tok(_TokType.eof);

  bool get _atEnd => _peek.type == _TokType.eof;

  bool _atPunct(String text) {
    final token = _peek;
    return token.type == _TokType.punct && token.text == text;
  }

  bool _eatPunct(String text) {
    if (_atPunct(text)) {
      _at += 1;
      return true;
    }
    return false;
  }

  void _expectPunct(String text, String hint) {
    if (!_eatPunct(text)) throw _invalid(hint);
  }

  _Tok _take() {
    final token = _peek;
    if (token.type != _TokType.eof) _at += 1;
    return token;
  }

  void _bump() {
    _nodes += 1;
    if (_nodes > _maxNodes) {
      throw _invalid('表达式 AST 超过 $_maxNodes 个节点');
    }
  }

  void _enter() {
    _depth += 1;
    if (_depth > _maxParseDepth) {
      throw _invalid('表达式嵌套层数超过 $_maxParseDepth');
    }
  }

  void _leave() {
    _depth -= 1;
  }

  _Expr _ternary() {
    _enter();
    try {
      final condition = _coalesce();
      if (!_eatPunct('?')) return condition;
      _bump();
      final yes = _ternary();
      _expectPunct(':', '三元表达式缺少 `:`');
      final no = _ternary();
      return _Ternary(condition, yes, no);
    } finally {
      _leave();
    }
  }

  _Expr _coalesce() {
    var left = _orExpr();
    while (_eatPunct('??')) {
      _bump();
      final right = _orExpr();
      left = _Coalesce(left, right);
    }
    return left;
  }

  _Expr _orExpr() {
    var left = _andExpr();
    while (_eatPunct('||')) {
      _bump();
      final right = _andExpr();
      left = _Binary(_BinOp.or, left, right);
    }
    return left;
  }

  _Expr _andExpr() {
    var left = _equality();
    while (_eatPunct('&&')) {
      _bump();
      final right = _equality();
      left = _Binary(_BinOp.and, left, right);
    }
    return left;
  }

  _Expr _equality() {
    final left = _relational();
    _BinOp? op;
    if (_atPunct('==')) {
      op = _BinOp.eq;
    } else if (_atPunct('!=')) {
      op = _BinOp.ne;
    }
    if (op == null) return left;
    _at += 1;
    _bump();
    final right = _relational();
    return _Binary(op, left, right);
  }

  _Expr _relational() {
    final left = _additive();
    _BinOp? op;
    if (_atPunct('<')) {
      op = _BinOp.lt;
    } else if (_atPunct('<=')) {
      op = _BinOp.le;
    } else if (_atPunct('>')) {
      op = _BinOp.gt;
    } else if (_atPunct('>=')) {
      op = _BinOp.ge;
    }
    if (op == null) return left;
    _at += 1;
    _bump();
    final right = _additive();
    return _Binary(op, left, right);
  }

  _Expr _additive() {
    var left = _multiplicative();
    while (true) {
      _BinOp op;
      if (_eatPunct('+')) {
        op = _BinOp.add;
      } else if (_eatPunct('-')) {
        op = _BinOp.sub;
      } else {
        return left;
      }
      _bump();
      final right = _multiplicative();
      left = _Binary(op, left, right);
    }
  }

  _Expr _multiplicative() {
    var left = _unary();
    while (true) {
      _BinOp op;
      if (_eatPunct('*')) {
        op = _BinOp.mul;
      } else if (_eatPunct('/')) {
        op = _BinOp.div;
      } else {
        return left;
      }
      _bump();
      final right = _unary();
      left = _Binary(op, left, right);
    }
  }

  _Expr _unary() {
    if (_eatPunct('!')) {
      _bump();
      _enter();
      try {
        return _Not(_unary());
      } finally {
        _leave();
      }
    }
    if (_eatPunct('-')) {
      _bump();
      _enter();
      try {
        return _Neg(_unary());
      } finally {
        _leave();
      }
    }
    return _primary();
  }

  _Expr _primary() {
    if (_eatPunct('(')) {
      final inner = _ternary();
      _expectPunct(')', '括号没有配对，缺少 `)`');
      return _postfix(inner);
    }
    if (_eatPunct('[')) {
      return _postfix(_arrayBody());
    }
    if (_eatPunct('{')) {
      return _postfix(_objectBody());
    }
    final token = _take();
    switch (token.type) {
      case _TokType.string:
        return _postfix(_lit(token.text));
      case _TokType.number:
        return _postfix(_lit(_numJson(token.number!)));
      case _TokType.ident:
        final name = token.text!;
        if (name == 'true') return _postfix(_lit(true));
        if (name == 'false') return _postfix(_lit(false));
        if (name == 'null') return _postfix(_lit(null));
        if (_atPunct('(')) {
          if (!_functions.contains(name)) {
            throw _invalid('未知函数 `$name`');
          }
          _bump();
          final args = _arguments();
          return _postfix(_Call(name, args));
        }
        _bump();
        return _postfix(_Root(name));
      case _TokType.punct:
        throw _invalid('这里不该出现 `${token.text}`，写一个路径、字面量或函数调用');
      case _TokType.eof:
        throw _invalid('表达式写到一半就结束了');
    }
  }

  _Expr _postfix(_Expr initial) {
    var expr = initial;
    while (true) {
      if (_eatPunct('.')) {
        final token = _take();
        if (token.type != _TokType.ident) {
          throw _invalid('`.` 后面要跟字段名');
        }
        _bump();
        expr = _Member(expr, token.text!);
        continue;
      }
      if (_eatPunct('[')) {
        _bump();
        final index = _ternary();
        _expectPunct(']', '下标没有收尾，缺少 `]`');
        expr = _Index(expr, index);
        continue;
      }
      return expr;
    }
  }

  List<_Expr> _arguments() {
    _expectPunct('(', '函数后面要跟 `(`');
    final args = <_Expr>[];
    if (_eatPunct(')')) return args;
    while (true) {
      args.add(_ternary());
      if (_eatPunct(',')) {
        if (_atPunct(')')) {
          _at += 1;
          break;
        }
        continue;
      }
      _expectPunct(')', '函数参数没有收尾，缺少 `)`');
      break;
    }
    return args;
  }

  _Expr _arrayBody() {
    _bump();
    final elements = <_Elem>[];
    if (_eatPunct(']')) return _Array(elements);
    while (true) {
      if (_eatPunct('...')) {
        elements.add(_SpreadElem(_ternary()));
      } else {
        elements.add(_ItemElem(_ternary()));
      }
      if (_eatPunct(',')) {
        if (_atPunct(']')) {
          _at += 1;
          break;
        }
        continue;
      }
      _expectPunct(']', '数组没有收尾，缺少 `]`');
      break;
    }
    return _Array(elements);
  }

  _Expr _objectBody() {
    _bump();
    final fields = <MapEntry<String, _Expr>>[];
    if (_eatPunct('}')) return _Object(fields);
    while (true) {
      final token = _take();
      String key;
      if (token.type == _TokType.ident) {
        key = token.text!;
      } else if (token.type == _TokType.string) {
        key = token.text!;
      } else {
        throw _invalid('对象字段名必须是标识符或字符串');
      }
      _expectPunct(':', '对象字段名后面要跟 `:`');
      fields.add(MapEntry(key, _ternary()));
      if (_eatPunct(',')) {
        if (_atPunct('}')) {
          _at += 1;
          break;
        }
        continue;
      }
      _expectPunct('}', '对象没有收尾，缺少 `}`');
      break;
    }
    return _Object(fields);
  }

  _Expr _lit(Object? value) {
    _bump();
    return _Lit(value);
  }
}

List<_Tok> _tokenize(String source) {
  final src = _Source(source);
  final tokens = <_Tok>[];
  while (true) {
    final ch = src.next();
    if (ch == null) break;
    if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') continue;
    if (ch == '(' ||
        ch == ')' ||
        ch == '[' ||
        ch == ']' ||
        ch == '{' ||
        ch == '}' ||
        ch == ',' ||
        ch == ':' ||
        ch == '+' ||
        ch == '-' ||
        ch == '*' ||
        ch == '/') {
      tokens.add(_Tok(_TokType.punct, text: ch));
      continue;
    }
    if (ch == '.') {
      if (src.peek() == '.') {
        src.next();
        if (src.peek() == '.') {
          src.next();
          tokens.add(const _Tok(_TokType.punct, text: '...'));
        } else {
          throw _invalid('展开要写成 `...`');
        }
      } else {
        tokens.add(const _Tok(_TokType.punct, text: '.'));
      }
      continue;
    }
    if (ch == '?') {
      if (src.peek() == '?') {
        src.next();
        tokens.add(const _Tok(_TokType.punct, text: '??'));
      } else {
        tokens.add(const _Tok(_TokType.punct, text: '?'));
      }
      continue;
    }
    if (ch == '!') {
      if (src.peek() == '=') {
        src.next();
        tokens.add(const _Tok(_TokType.punct, text: '!='));
      } else {
        tokens.add(const _Tok(_TokType.punct, text: '!'));
      }
      continue;
    }
    if (ch == '=') {
      if (src.peek() == '=') {
        src.next();
        tokens.add(const _Tok(_TokType.punct, text: '=='));
      } else {
        throw _invalid('想写相等要用 `==`');
      }
      continue;
    }
    if (ch == '<') {
      if (src.peek() == '=') {
        src.next();
        tokens.add(const _Tok(_TokType.punct, text: '<='));
      } else {
        tokens.add(const _Tok(_TokType.punct, text: '<'));
      }
      continue;
    }
    if (ch == '>') {
      if (src.peek() == '=') {
        src.next();
        tokens.add(const _Tok(_TokType.punct, text: '>='));
      } else {
        tokens.add(const _Tok(_TokType.punct, text: '>'));
      }
      continue;
    }
    if (ch == '&') {
      if (src.peek() == '&') {
        src.next();
        tokens.add(const _Tok(_TokType.punct, text: '&&'));
      } else {
        throw _invalid('想写并且要用 `&&`');
      }
      continue;
    }
    if (ch == '|') {
      if (src.peek() == '|') {
        src.next();
        tokens.add(const _Tok(_TokType.punct, text: '||'));
      } else {
        throw _invalid('想写或者要用 `||`');
      }
      continue;
    }
    if (ch == "'" || ch == '"') {
      tokens.add(_Tok(_TokType.string, text: _readString(src, ch)));
      continue;
    }
    if (_isDigit(ch)) {
      tokens.add(_Tok(_TokType.number, number: _readNumber(src, ch)));
      continue;
    }
    if (_isIdentStart(ch)) {
      final buffer = StringBuffer(ch);
      while (true) {
        final next = src.peek();
        if (next != null && _isIdentContinue(next)) {
          buffer.write(next);
          src.next();
        } else {
          break;
        }
      }
      tokens.add(_Tok(_TokType.ident, text: buffer.toString()));
      continue;
    }
    throw _invalid("表达式里有不认识的字符 '$ch'");
  }
  tokens.add(const _Tok(_TokType.eof));
  return tokens;
}

String _readString(_Source src, String quote) {
  final buffer = StringBuffer();
  while (true) {
    final ch = src.next();
    if (ch == null) {
      throw _invalid('字符串没有收尾的引号');
    }
    if (ch == quote) return buffer.toString();
    if (ch != r'\') {
      buffer.write(ch);
      continue;
    }
    final escaped = src.next();
    if (escaped == null) {
      throw _invalid('转义写了一半');
    }
    if (escaped == 'n') {
      buffer.write('\n');
    } else if (escaped == 't') {
      buffer.write('\t');
    } else if (escaped == 'r') {
      buffer.write('\r');
    } else if (escaped == r'\' ||
        escaped == "'" ||
        escaped == '"' ||
        escaped == '/') {
      buffer.write(escaped);
    } else if (escaped == 'u') {
      var hex = '';
      for (var i = 0; i < 4; i += 1) {
        final digit = src.next();
        if (digit == null || !_isHex(digit)) {
          throw _invalid('`\\u` 后面要跟 4 位十六进制');
        }
        hex += digit;
      }
      final code = int.tryParse(hex, radix: 16);
      if (code == null) throw _invalid('转义写错了');
      if (code >= 0xD800 && code <= 0xDFFF) {
        throw _invalid('转义不是合法的码点');
      }
      buffer.writeCharCode(code);
    } else {
      throw _invalid('不认识的转义 `\\$escaped`');
    }
  }
}

double _readNumber(_Source src, String first) {
  final buffer = StringBuffer(first);
  while (true) {
    final ch = src.peek();
    if (ch == null) break;
    if (_isDigit(ch)) {
      buffer.write(ch);
      src.next();
      continue;
    }
    if (ch == '.') {
      final next = src.peek(1);
      if (next == '.') break;
      if (next != null && _isDigit(next)) {
        buffer.write('.');
        src.next();
        continue;
      }
      break;
    }
    if (ch == 'e' || ch == 'E') {
      buffer.write(ch);
      src.next();
      final sign = src.peek();
      if (sign == '+' || sign == '-') {
        buffer.write(sign);
        src.next();
      }
      var digits = false;
      while (true) {
        final digit = src.peek();
        if (digit != null && _isDigit(digit)) {
          digits = true;
          buffer.write(digit);
          src.next();
        } else {
          break;
        }
      }
      if (!digits) {
        throw _invalid('数字写错了：$buffer');
      }
      break;
    }
    break;
  }
  final text = buffer.toString();
  final number = double.tryParse(text);
  if (number == null) {
    throw _invalid('数字写错了：$text');
  }
  if (!number.isFinite) {
    throw _ty('数字超出有限范围：$text');
  }
  return number;
}

bool _isDigit(String ch) {
  final code = ch.codeUnitAt(0);
  return code >= 0x30 && code <= 0x39;
}

bool _isHex(String ch) {
  final code = ch.codeUnitAt(0);
  return (code >= 0x30 && code <= 0x39) ||
      (code >= 0x41 && code <= 0x46) ||
      (code >= 0x61 && code <= 0x66);
}

final RegExp _letterPattern = RegExp(r'^\p{L}$', unicode: true);

bool _isIdentStart(String ch) {
  final code = ch.codeUnitAt(0);
  if (code == 0x5F) return true;
  if (code >= 0x41 && code <= 0x5A) return true;
  if (code >= 0x61 && code <= 0x7A) return true;
  if (code < 0x80) return false;
  return _letterPattern.hasMatch(ch);
}

bool _isIdentContinue(String ch) {
  if (ch.codeUnitAt(0) < 0x80) {
    return _isIdentStart(ch) || _isDigit(ch);
  }
  return _letterPattern.hasMatch(ch) || _digitPattern.hasMatch(ch);
}

final RegExp _digitPattern = RegExp(r'^\p{N}$', unicode: true);

// ---------------------------------------------------------------------------
// 求值
// ---------------------------------------------------------------------------

class _Counters {
  int nodes = 0;
  int steps = 0;
}

class _Evaluator {
  _Evaluator({
    required this.context,
    required this.scope,
    required this.env,
    required this.counters,
    required this.maxSteps,
  });

  final Map<String, Object?> context;
  final MiniAppBindingScope scope;
  final MiniAppFrozenEnv env;
  final _Counters counters;
  final int maxSteps;

  _Val eval(_Expr expr) {
    counters.steps += 1;
    if (counters.steps > maxSteps) {
      throw _invalid('求值步数超过 $maxSteps');
    }
    switch (expr) {
      case _Lit(value: final value):
        return _Val.fromJson(value);
      case _Root(name: final name):
        return _root(name);
      case _Member(base: final base, field: final field):
        if (scope == MiniAppBindingScope.local &&
            field == 'uuid' &&
            _isRoot(base, 'env')) {
          throw _invalid('local 槽位不能使用 env.uuid');
        }
        return _fieldOf(eval(base), field);
      case _Index(base: final base, index: final index):
        final indexValue = eval(index);
        if (scope == MiniAppBindingScope.local &&
            _isRoot(base, 'env') &&
            indexValue.kind == _ValKind.string &&
            indexValue.value == 'uuid') {
          throw _invalid('local 槽位不能使用 env.uuid');
        }
        return _indexOf(eval(base), indexValue);
      case _Not(inner: final inner):
        return _Val(_ValKind.boolean,
            !_expectBool(eval(inner), '逻辑非的对象'));
      case _Neg(inner: final inner):
        return _finite(-_expectNumber(eval(inner), '负号后面'));
      case _Binary(op: final op, left: final left, right: final right):
        return _binary(op, left, right);
      case _Coalesce(left: final left, right: final right):
        final value = eval(left);
        return value.isNullish ? eval(right) : value;
      case _Ternary(
          condition: final condition,
          yes: final yes,
          no: final no,
        ):
        return _expectBool(eval(condition), '三元表达式的条件')
            ? eval(yes)
            : eval(no);
      case _Call(name: final name, args: final args):
        return _call(name, args);
      case _Array(elements: final elements):
        final out = <Object?>[];
        for (final element in elements) {
          switch (element) {
            case _ItemElem(value: final value):
              out.add(eval(value).toJson());
            case _SpreadElem(value: final value):
              final spread = eval(value);
              if (spread.kind != _ValKind.array) {
                throw _ty('只能展开数组');
              }
              for (final item in spread.value! as List<Object?>) {
                counters.steps += 1;
                if (counters.steps > maxSteps) {
                  throw _invalid('求值步数超过 $maxSteps');
                }
                out.add(item);
              }
          }
        }
        return _Val(_ValKind.array, out);
      case _Object(fields: final fields):
        final map = <String, Object?>{};
        for (final field in fields) {
          map[field.key] = eval(field.value).toJson();
        }
        return _Val(_ValKind.object, map);
    }
  }

  _Val _root(String name) {
    if (name == 'env') return _envObject();
    if (context.containsKey(name)) return _Val.fromJson(context[name]);
    return _Val.undef;
  }

  _Val _envObject() {
    final map = <String, Object?>{};
    final contextEnv = context['env'];
    if (contextEnv is Map) {
      contextEnv.forEach((key, value) => map[key.toString()] = value);
    }
    if (env.now != null) {
      map['now'] = env.now;
    } else {
      map.remove('now');
    }
    if (env.uuid != null && scope != MiniAppBindingScope.local) {
      map['uuid'] = env.uuid;
    } else {
      map.remove('uuid');
    }
    if (env.timezone != null) {
      map['timezone'] = env.timezone;
    } else {
      map.remove('timezone');
    }
    return _Val(_ValKind.object, map);
  }

  _Val _binary(_BinOp op, _Expr leftExpr, _Expr rightExpr) {
    switch (op) {
      case _BinOp.and:
        final left = _expectBool(eval(leftExpr), '「并且」的左边');
        if (!left) return const _Val(_ValKind.boolean, false);
        return _Val(
          _ValKind.boolean,
          _expectBool(eval(rightExpr), '「并且」的右边'),
        );
      case _BinOp.or:
        final left = _expectBool(eval(leftExpr), '「或者」的左边');
        if (left) return const _Val(_ValKind.boolean, true);
        return _Val(
          _ValKind.boolean,
          _expectBool(eval(rightExpr), '「或者」的右边'),
        );
      case _BinOp.eq:
      case _BinOp.ne:
        final left = eval(leftExpr);
        final right = eval(rightExpr);
        final same = _strictEquals(left, right);
        return _Val(_ValKind.boolean, op == _BinOp.eq ? same : !same);
      case _BinOp.lt:
      case _BinOp.le:
      case _BinOp.gt:
      case _BinOp.ge:
        final left = eval(leftExpr);
        final right = eval(rightExpr);
        final comparison = _compare(left, right);
        final result = switch (op) {
          _BinOp.lt => comparison < 0,
          _BinOp.le => comparison <= 0,
          _BinOp.gt => comparison > 0,
          _BinOp.ge => comparison >= 0,
          _ => false,
        };
        return _Val(_ValKind.boolean, result);
      case _BinOp.add:
      case _BinOp.sub:
      case _BinOp.mul:
      case _BinOp.div:
        final left = _expectNumber(eval(leftExpr), '算术的左边');
        final right = _expectNumber(eval(rightExpr), '算术的右边');
        if (op == _BinOp.div && right == 0.0) {
          throw _ty('除数不能为 0');
        }
        final number = switch (op) {
          _BinOp.add => left + right,
          _BinOp.sub => left - right,
          _BinOp.mul => left * right,
          _BinOp.div => left / right,
          _ => 0.0,
        };
        return _finite(number);
    }
  }

  int _compare(_Val left, _Val right) {
    if (left.kind == _ValKind.number && right.kind == _ValKind.number) {
      return (left.value! as double).compareTo(right.value! as double);
    }
    if (left.kind == _ValKind.string && right.kind == _ValKind.string) {
      return _compareCodePoints(
        left.value! as String,
        right.value! as String,
      );
    }
    throw _ty('比较的两边必须同为数字或字符串');
  }

  _Val _call(String name, List<_Expr> args) {
    final values = <_Val>[];
    for (final arg in args) {
      values.add(eval(arg));
    }
    switch (name) {
      case 'len':
      case 'count':
        return _lenOf(name, values);
      case 'sum':
      case 'avg':
      case 'min':
      case 'max':
        return _aggregate(name, values);
      case 'join':
        return _join(values);
      case 'split':
        return _split(values);
      case 'upper':
      case 'lower':
      case 'trim':
        return _stringOp(name, values);
      case 'format':
        return _format(values);
      case 'date':
        return _date(values);
      case 'groupBy':
        return _groupBy(values);
      case 'sortBy':
        return _sortBy(values);
      case 'filter':
        return _filter(values, false);
      case 'without':
        return _filter(values, true);
      case 'map':
        return _mapField(values);
      case 'concat':
        return _concat(values);
      case 'default':
        return _default(values);
      case 'coalesce':
        return _coalesce(values);
      case 'round':
        return _round(values);
      case 'abs':
        return _abs(values);
      default:
        throw _invalid('未知函数 `$name`');
    }
  }

  void _step() {
    counters.steps += 1;
    if (counters.steps > maxSteps) {
      throw _invalid('求值步数超过 $maxSteps');
    }
  }

  _Val _lenOf(String name, List<_Val> args) {
    _arity(name, args.length, 1, 1);
    final value = args[0];
    if (value.kind == _ValKind.array) {
      return _Val(_ValKind.number, (value.value! as List<Object?>).length.toDouble());
    }
    if (value.kind == _ValKind.string) {
      return _Val(
        _ValKind.number,
        (value.value! as String).runes.length.toDouble(),
      );
    }
    throw _ty('$name 只能用于数组或字符串');
  }

  _Val _aggregate(String name, List<_Val> args) {
    _arity(name, args.length, 1, 2);
    final items = _expectArray(args[0], name);
    final field = args.length == 2 ? _expectString(args[1], '$name 的字段') : null;
    final numbers = <double>[];
    for (final item in items) {
      _step();
      final value = _Val.fromJson(item);
      if (value.isNullish) continue;
      double number;
      if (field != null) {
        if (value.kind != _ValKind.object) {
          throw _ty('$name 的元素必须是对象');
        }
        final map = value.value! as Map<String, Object?>;
        final got = map.containsKey(field) ? _Val.fromJson(map[field]) : _Val.undef;
        if (got.isNullish) continue;
        number = _expectNumber(got, name);
      } else {
        number = _expectNumber(value, name);
      }
      numbers.add(number);
    }
    switch (name) {
      case 'sum':
        return _finite(numbers.fold<double>(0, (a, b) => a + b));
      case 'avg':
        if (numbers.isEmpty) return _Val.nul;
        final total = numbers.fold<double>(0, (a, b) => a + b);
        return _finite(total / numbers.length);
      case 'min':
        return _extreme(numbers, (a, b) => a < b);
      case 'max':
        return _extreme(numbers, (a, b) => a > b);
      default:
        throw _invalid('未知函数 `$name`');
    }
  }

  _Val _join(List<_Val> args) {
    _arity('join', args.length, 2, 2);
    final items = _expectArray(args[0], 'join');
    final separator = _expectString(args[1], 'join 的分隔符');
    final parts = <String>[];
    for (final item in items) {
      _step();
      if (item is String) {
        parts.add(item);
      } else {
        throw _ty('join 的元素必须是字符串');
      }
    }
    return _Val(_ValKind.string, parts.join(separator));
  }

  _Val _split(List<_Val> args) {
    _arity('split', args.length, 2, 2);
    final text = _expectString(args[0], 'split 的字符串');
    final separator = _expectString(args[1], 'split 的分隔符');
    final parts = <Object?>[];
    if (separator.isEmpty) {
      for (final rune in text.runes) {
        _step();
        parts.add(String.fromCharCode(rune));
      }
    } else {
      for (final part in text.split(separator)) {
        _step();
        parts.add(part);
      }
    }
    return _Val(_ValKind.array, parts);
  }

  _Val _concat(List<_Val> args) {
    _arity('concat', args.length, 1, 0x7fffffff);
    final hasArray = args.any((value) => value.kind == _ValKind.array);
    if (hasArray) {
      if (args.any((value) => value.kind != _ValKind.array)) {
        throw _ty('concat 不能把数组和其它类型混在一起');
      }
      final out = <Object?>[];
      for (final value in args) {
        for (final item in value.value! as List<Object?>) {
          _step();
          out.add(item);
        }
      }
      return _Val(_ValKind.array, out);
    }
    final buffer = StringBuffer();
    for (final value in args) {
      _step();
      buffer.write(_stringifyScalar(value));
    }
    return _Val(_ValKind.string, buffer.toString());
  }

  _Val _groupBy(List<_Val> args) {
    _arity('groupBy', args.length, 2, 3);
    final items = _expectArray(args[0], 'groupBy');
    final field = _expectString(args[1], 'groupBy 的字段');
    final valueField =
        args.length == 3 ? _expectString(args[2], 'groupBy 的值字段') : null;
    final groups = <_Group>[];
    for (final item in items) {
      _step();
      final value = _Val.fromJson(item);
      if (value.kind != _ValKind.object) {
        throw _ty('groupBy 的元素必须是对象');
      }
      final map = value.value! as Map<String, Object?>;
      final key = map.containsKey(field) ? map[field] : null;
      if (key is List || key is Map) {
        throw _ty('groupBy 的键必须是标量');
      }
      var index = groups.indexWhere((group) => _jsonSame(group.key, key));
      if (index < 0) {
        groups.add(_Group(key: key));
        index = groups.length - 1;
      }
      groups[index].count += 1;
      if (valueField != null) {
        final got = map.containsKey(valueField)
            ? _Val.fromJson(map[valueField])
            : _Val.undef;
        if (got.isNullish) continue;
        groups[index].sum += _expectNumber(got, 'groupBy');
        if (!groups[index].sum.isFinite) {
          throw _ty('groupBy 求和结果不是有限数字');
        }
      }
    }
    final out = <Object?>[];
    for (final group in groups) {
      final value = valueField != null
          ? _numJson(group.sum)
          : _numJson(group.count.toDouble());
      out.add(<String, Object?>{'key': group.key, 'value': value});
    }
    return _Val(_ValKind.array, out);
  }

  _Val _sortBy(List<_Val> args) {
    _arity('sortBy', args.length, 3, 3);
    final items = _expectArray(args[0], 'sortBy');
    final field = _expectString(args[1], 'sortBy 的字段');
    final direction = _expectString(args[2], 'sortBy 的方向');
    final bool descending;
    if (direction == 'asc') {
      descending = false;
    } else if (direction == 'desc') {
      descending = true;
    } else {
      throw _ty("sortBy 的方向只能是 'asc' 或 'desc'");
    }
    final keyed = <_KeyedItem>[];
    _SortKind? kind;
    for (final item in items) {
      _step();
      final value = _Val.fromJson(item);
      if (value.kind != _ValKind.object) {
        throw _ty('sortBy 的元素必须是对象');
      }
      final map = value.value! as Map<String, Object?>;
      final key = map.containsKey(field) ? map[field] : null;
      if (key != null) {
        if (key is num) {
          kind = _setSortKind(kind, _SortKind.number);
        } else if (key is String) {
          kind = _setSortKind(kind, _SortKind.string);
        } else {
          throw _ty('sortBy 只能按数字或字符串排序');
        }
      }
      keyed.add(_KeyedItem(key, item));
    }
    final indexed = <_IndexedKeyed>[
      for (var i = 0; i < keyed.length; i += 1) _IndexedKeyed(i, keyed[i]),
    ];
    indexed.sort((left, right) {
      final comparison = _compareKeys(left.item.key, right.item.key, descending);
      if (comparison != 0) return comparison;
      return left.index.compareTo(right.index);
    });
    return _Val(
      _ValKind.array,
      indexed.map<Object?>((entry) => entry.item.value).toList(),
    );
  }

  _Val _filter(List<_Val> args, bool invert) {
    final name = invert ? 'without' : 'filter';
    _arity(name, args.length, 3, 3);
    final items = _expectArray(args[0], name);
    final field = _expectString(args[1], '$name 的字段');
    final want = args[2];
    if (want.kind == _ValKind.array || want.kind == _ValKind.object) {
      throw _ty('$name 的比较值必须是标量');
    }
    final out = <Object?>[];
    for (final item in items) {
      _step();
      final value = _Val.fromJson(item);
      final got = value.kind == _ValKind.object
          ? (value.value! as Map<String, Object?>).containsKey(field)
              ? _Val.fromJson((value.value! as Map<String, Object?>)[field])
              : _Val.undef
          : _Val.undef;
      final same = _strictEquals(got, want);
      if (same != invert) out.add(item);
    }
    return _Val(_ValKind.array, out);
  }

  _Val _mapField(List<_Val> args) {
    _arity('map', args.length, 2, 2);
    final items = _expectArray(args[0], 'map');
    final field = _expectString(args[1], 'map 的字段');
    final out = <Object?>[];
    for (final item in items) {
      _step();
      final value = _Val.fromJson(item);
      if (value.kind == _ValKind.object) {
        final map = value.value! as Map<String, Object?>;
        out.add(map.containsKey(field) ? map[field] : null);
      } else {
        out.add(null);
      }
    }
    return _Val(_ValKind.array, out);
  }

  _Val _format(List<_Val> args) {
    _arity('format', args.length, 2, 2);
    final pattern = _expectString(args[1], 'format 的格式');
    if (pattern.isEmpty) {
      throw _ty('format 的格式不能为空');
    }
    final instant = _instantOf(args[0], 'format 的时间');
    int year;
    int month;
    int day;
    int hour;
    int minute;
    int second;
    final zoneName = env.timezone;
    if (zoneName != null) {
      _ensureTimeZones();
      tz.Location location;
      try {
        location = tz.getLocation(zoneName);
      } catch (_) {
        throw _ty('未知时区 `$zoneName`');
      }
      final zoned = tz.TZDateTime.from(instant, location);
      year = zoned.year;
      month = zoned.month;
      day = zoned.day;
      hour = zoned.hour;
      minute = zoned.minute;
      second = zoned.second;
    } else {
      final utc = instant.toUtc();
      year = utc.year;
      month = utc.month;
      day = utc.day;
      hour = utc.hour;
      minute = utc.minute;
      second = utc.second;
    }
    return _Val(
      _ValKind.string,
      _renderPattern(pattern, year, month, day, hour, minute, second),
    );
  }

  _Val _date(List<_Val> args) {
    _arity('date', args.length, 1, 1);
    final text = _expectString(args[0], 'date');
    final instant = _parseRfc3339(text, 'date 的参数不是合法的 ISO-8601');
    return _finite(instant.millisecondsSinceEpoch.toDouble());
  }

  _Val _default(List<_Val> args) {
    _arity('default', args.length, 2, 2);
    return args[0].kind == _ValKind.undef ? args[1] : args[0];
  }

  _Val _coalesce(List<_Val> args) {
    _arity('coalesce', args.length, 2, 0x7fffffff);
    for (final value in args) {
      if (!value.isNullish) return value;
    }
    return _Val.nul;
  }

  _Val _round(List<_Val> args) {
    _arity('round', args.length, 1, 2);
    final number = _expectNumber(args[0], 'round');
    int digits;
    if (args.length == 2) {
      final raw = _expectNumber(args[1], 'round 的位数');
      if (!_isInt(raw) || raw < 0 || raw > 100) {
        throw _ty('round 的位数必须是 0 到 100 的整数');
      }
      digits = raw.toInt();
    } else {
      digits = 0;
    }
    if (digits == 0) {
      return _finite(number.round().toDouble());
    }
    final factor = math.pow(10, digits).toDouble();
    final scaled = number * factor;
    if (!scaled.isFinite) {
      return _finite(number);
    }
    return _finite(scaled.round() / factor);
  }

  _Val _abs(List<_Val> args) {
    _arity('abs', args.length, 1, 1);
    return _finite(_expectNumber(args[0], 'abs').abs());
  }

  _Val _stringOp(String name, List<_Val> args) {
    _arity(name, args.length, 1, 1);
    final text = _expectString(args[0], name);
    final String out;
    switch (name) {
      case 'upper':
        out = text.toUpperCase();
      case 'lower':
        out = text.toLowerCase();
      case 'trim':
        out = text.trim();
      default:
        throw _invalid('未知函数 `$name`');
    }
    return _Val(_ValKind.string, out);
  }
}

class _Group {
  _Group({required this.key});

  final Object? key;
  double sum = 0;
  int count = 0;
}

class _KeyedItem {
  const _KeyedItem(this.key, this.value);

  final Object? key;
  final Object? value;
}

class _IndexedKeyed {
  const _IndexedKeyed(this.index, this.item);

  final int index;
  final _KeyedItem item;
}

enum _SortKind { number, string }

_SortKind _setSortKind(_SortKind? current, _SortKind next) {
  if (current == null) return next;
  if (current == next) return current;
  throw _ty('sortBy 的字段类型必须一致');
}

int _compareKeys(Object? left, Object? right, bool descending) {
  final leftNull = left == null;
  final rightNull = right == null;
  if (leftNull && rightNull) return 0;
  if (leftNull) return 1;
  if (rightNull) return -1;
  int comparison;
  if (left is num && right is num) {
    comparison = left.toDouble().compareTo(right.toDouble());
  } else if (left is String && right is String) {
    comparison = _compareCodePoints(left, right);
  } else {
    comparison = 0;
  }
  return descending ? -comparison : comparison;
}

int _compareCodePoints(String left, String right) {
  final a = left.runes.toList();
  final b = right.runes.toList();
  final length = math.min(a.length, b.length);
  for (var i = 0; i < length; i += 1) {
    if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
  }
  return a.length.compareTo(b.length);
}

_Val _extreme(List<double> numbers, bool Function(double, double) better) {
  if (numbers.isEmpty) return _Val.nul;
  var best = numbers.first;
  for (final number in numbers.skip(1)) {
    if (better(number, best)) best = number;
  }
  return _finite(best);
}

_Val _finite(double number) {
  if (!number.isFinite) {
    throw _ty('运算结果不是有限数字');
  }
  return _Val(_ValKind.number, number == 0.0 ? 0.0 : number);
}

void _arity(String name, int got, int min, int max) {
  if (got >= min && got <= max) return;
  final expected = min == max ? '$min 个参数' : '$min 到 $max 个参数';
  throw _invalid('$name 需要 $expected，这里给了 $got 个');
}

bool _jsonSame(Object? left, Object? right) {
  try {
    return _strictEquals(_Val.fromJson(left), _Val.fromJson(right));
  } on MiniAppBindingError {
    return false;
  }
}

DateTime _instantOf(_Val value, String what) {
  if (value.kind == _ValKind.string) {
    return _parseRfc3339(value.value! as String, '$what不是合法的 ISO-8601');
  }
  if (value.kind == _ValKind.number && _isInt(value.value! as double)) {
    return DateTime.fromMillisecondsSinceEpoch(
      (value.value! as double).toInt(),
      isUtc: true,
    );
  }
  throw _ty('$what必须是 ISO-8601 字符串或毫秒');
}

final RegExp _rfc3339Pattern = RegExp(
  r'^\d{4}-\d{2}-\d{2}[Tt ]\d{2}:\d{2}:\d{2}(\.\d+)?([Zz]|[+-]\d{2}:\d{2})$',
);

DateTime _parseRfc3339(String text, String message) {
  if (!_rfc3339Pattern.hasMatch(text)) {
    throw _ty(message);
  }
  final parsed = DateTime.tryParse(text);
  if (parsed == null) throw _ty(message);
  return parsed;
}

String _renderPattern(
  String pattern,
  int year,
  int month,
  int day,
  int hour,
  int minute,
  int second,
) {
  final codePoints = pattern.runes.toList();
  final out = StringBuffer();
  var at = 0;
  bool startsWith(String token) {
    final tokenPoints = token.codeUnits;
    if (at + tokenPoints.length > codePoints.length) return false;
    for (var i = 0; i < tokenPoints.length; i += 1) {
      if (codePoints[at + i] != tokenPoints[i]) return false;
    }
    return true;
  }

  String two(int value) => value.toString().padLeft(2, '0');
  while (at < codePoints.length) {
    if (startsWith('YYYY')) {
      out.write(year.toString().padLeft(4, '0'));
      at += 4;
    } else if (startsWith('MM')) {
      out.write(two(month));
      at += 2;
    } else if (startsWith('DD')) {
      out.write(two(day));
      at += 2;
    } else if (startsWith('HH')) {
      out.write(two(hour));
      at += 2;
    } else if (startsWith('mm')) {
      out.write(two(minute));
      at += 2;
    } else if (startsWith('ss')) {
      out.write(two(second));
      at += 2;
    } else {
      out.writeCharCode(codePoints[at]);
      at += 1;
    }
  }
  return out.toString();
}

bool _timeZonesReady = false;

void _ensureTimeZones() {
  if (_timeZonesReady) return;
  tz_data.initializeTimeZones();
  _timeZonesReady = true;
}

// ---------------------------------------------------------------------------
// 错误构造
// ---------------------------------------------------------------------------

MiniAppBindingError _invalid(String message) {
  return MiniAppBindingError('E_BINDING_INVALID', message);
}

MiniAppBindingError _ty(String message) {
  return MiniAppBindingError('E_BINDING_TYPE', message);
}
