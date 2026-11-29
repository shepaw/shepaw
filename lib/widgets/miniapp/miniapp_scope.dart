/// 渲染节点的求值作用域：包装 [MiniAppSession]，并携带列表项上下文。
library;

import '../../services/miniapp/miniapp_session.dart';

class MiniAppNodeScope {
  MiniAppNodeScope({required this.session, this.item, this.nodeId});

  final MiniAppSession session;
  final Map<String, Object?>? item;
  final String? nodeId;

  Object? resolve(Object? value) => session.resolveNode(value, item: item);

  Map<String, Object?>? resolveMap(Object? value) {
    final resolved = resolve(value);
    return resolved is Map ? Map<String, Object?>.from(resolved) : null;
  }

  List<Object?>? resolveList(Object? value) {
    final resolved = resolve(value);
    return resolved is List ? resolved.cast<Object?>() : null;
  }

  String? resolveString(Object? value) {
    final resolved = resolve(value);
    if (resolved == null) return null;
    if (resolved is String) return resolved;
    if (resolved is bool) return resolved ? 'true' : 'false';
    if (resolved is num) return resolved.toString();
    return null;
  }

  bool resolveBool(Object? value, {bool fallback = false}) {
    final resolved = resolve(value);
    if (resolved is bool) return resolved;
    if (resolved == null) return fallback;
    throw session.issueFor('expected a boolean, got ${resolved.runtimeType}');
  }

  void dispatch(
    Object? handler, {
    required String eventName,
    Map<String, Object?>? event,
  }) {
    session.dispatchHandler(
      handler,
      item: item,
      event: event,
      nodeId: nodeId,
      eventName: eventName,
    );
  }

  /// 列表项根节点的稳定 key；解析不到时返回 null。
  String? resolveKey(Object? rawKey, {Map<String, Object?>? withItem}) {
    final resolved = session.resolveNode(rawKey, item: withItem ?? item);
    if (resolved == null) return null;
    return resolved.toString();
  }

  MiniAppIssue bindingError(String message) => MiniAppIssue(
        code: 'E_BINDING_TYPE',
        message: message,
        path: session.pagePath,
        line: 1,
      );
}
