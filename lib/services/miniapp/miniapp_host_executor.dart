/// 主机能力执行器接口（P0-8）。
///
/// 运行时只负责构造请求、应用返回的 patch、校验 effect 末尾性。动作 steps、
/// 能力网关、storage / pouch / net / agent / flow 都在 executor 实现里执行。
/// 生产实现由 `MiniAppBridge` 提供（转成 `app` 帧并等待 `app_result`），
/// 语料 runner 换成 `MockMiniAppHostExecutor`；运行时本身不因 executor 不同而分叉。
library;

import 'dart:async';

import 'miniapp_runtime_types.dart';

abstract class MiniAppHostExecutor {
  Future<MiniAppHostOutcome> invoke(MiniAppHostInvoke request);

  Future<MiniAppHostOutcome> eval(MiniAppHostEval request);
}

/// Event handlers may contain a bare `{call: ...}` step or a step array.
/// Keeping this as an optional capability preserves the small executor
/// contract used by the pure runtime conformance corpus.
abstract class MiniAppHandlerExecutor {
  Future<MiniAppHostOutcome> executeHandler(MiniAppHostHandler request);
}

abstract class MiniAppHostExecutorLifecycle {
  Future<void> close();
}

/// 预览会话令牌的可选能力。生产 Bridge 在 `openPreview()` 之后才拿到令牌，
/// 开发者模式的存储查看通过 session 转读它，不需要把 Bridge 硬编码进 UI。
abstract class MiniAppSessionTokenSource {
  String get previewSessionToken;
}

/// E1-8：执行器能给出**本会话已解析**的主机 peerId。App 在未启用
/// host scope 时靠 `MiniAppSessionFactory` 的 `connected.length==1` 回退
/// 打开应用，`activeHostPeerId` 可能为空；effect 服务必须按会话绑定
/// 的 peer 过滤来源，不能只依赖 manager 的 activeHostPeerId。
abstract class MiniAppHostPeerSource {
  String get hostPeerId;
}

/// 主机能重新拉一份完整渲染树的可选能力（生产 Bridge 提供）。
/// 事件缺口 / 大树的 requires_render 用它补齐，不需要重建整个会话。
abstract class MiniAppRenderSource {
  Future<Map<String, Object?>> render();
}

/// Bridge 出向帧的日志头。只带帧头白名单：绝不包含
/// `preview_session_token` / `input` / `stateSubset` 等业务正文或凭据。
/// 用广播流而不是全局回调：多个预览并存时不会互相覆盖或强引用对方。
typedef MiniAppFrameHeader = Map<String, dynamic>;

class MiniAppFrameLog {
  static final StreamController<MiniAppFrameHeader> _controller =
      StreamController<MiniAppFrameHeader>.broadcast();

  static Stream<MiniAppFrameHeader> get headers => _controller.stream;

  static void emit(Map<String, dynamic> frame, {required String peerId}) {
    if (_controller.isClosed) return;
    _controller.add(<String, dynamic>{
      'type': frame['type'],
      'op': frame['op'],
      'request_id': frame['request_id'],
      'app_id': frame['app_id'],
      'peer_id': peerId,
    });
  }
}
