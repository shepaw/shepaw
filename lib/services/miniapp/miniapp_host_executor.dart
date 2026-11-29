/// 主机能力执行器接口（P0-8）。
///
/// 运行时只负责构造请求、应用返回的 patch、校验 effect 末尾性。动作 steps、
/// 能力网关、storage / pouch / net / agent / flow 都在 executor 实现里执行。
/// 生产实现由 `MiniAppBridge` 提供（转成 `app` 帧并等待 `app_result`），
/// 语料 runner 换成 `MockMiniAppHostExecutor`；运行时本身不因 executor 不同而分叉。
library;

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
