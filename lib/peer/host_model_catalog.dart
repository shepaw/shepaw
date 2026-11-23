import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../services/she_service.dart';
import '../storage/pouch_session.dart';
import 'services/peer_agent_client_service.dart';

/// 手机端「模型管理」的数据源：主机上惜宝的共享模型名单。
///
/// 模型跟着主机走：手机上本机注册表是空的，聊天框模型 chip 读的也是这份
/// 储物袋名单。电脑端主机就在本机，仍以 [ModelRegistry] 为准，所以这里
/// 只对 Android / iOS 生效。
class HostModelCatalog extends ChangeNotifier {
  HostModelCatalog._() {
    // 冷启动时登录态可能比页面晚恢复；中途换账号也要换一份名单。
    PouchSessionStore.loggedIn.addListener(_onLoggedInChanged);
  }

  static final HostModelCatalog instance = HostModelCatalog._();

  /// 当前设备是不是「模型在别的主机上」的客户端。
  static bool get appliesToThisDevice =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  bool _started = false;
  bool _loading = false;
  bool _reloadQueued = false;
  bool _readFailed = false;
  String _hostPeerId = '';
  List<PeerAgentModel>? _models;
  bool _offline = false;

  bool get loading => _loading;

  /// 读不到主机时保留最后一份名单；第一次就失败时为 null。
  List<PeerAgentModel>? get models => _models;

  /// 主机连不上，且本机没有缓存可退。
  bool get offline => _offline;

  /// 有主机登录态；没有时页面应退回本机注册表。
  bool get hasHost => _hostPeerId.isNotEmpty;

  /// 登录态读不出来（文件损坏等）。
  ///
  /// 这时不能把手机端退回本机注册表：名单在主机上，写本机也不会同步过去。
  bool get sessionUnavailable => _readFailed;

  void _onLoggedInChanged() {
    if (!appliesToThisDevice) return;
    // 正在进行的那一轮会在提交前重新核对主机 id；这里再排一轮只会白跑。
    if (_loading) return;
    unawaited(refresh());
  }

  /// 页面首次进入时调用。
  ///
  /// 登录态可能比页面晚到（冷启动从磁盘恢复），也可能中途换账号；已经
  /// 加载过就只在主机 id 变了（或上次读失败）时重读，避免一直沿用第一份
  /// 空会话。
  Future<void> ensureLoaded() async {
    if (!appliesToThisDevice || _loading) return;
    if (_started) {
      String hostPeerId;
      try {
        final session = await PouchSessionStore.readActive();
        hostPeerId = session?.hostPeerId.trim() ?? '';
      } catch (_) {
        // 读失败交给 refresh 落到「主机不可用」，别静默留在本机注册表。
        await refresh();
        return;
      }
      if (hostPeerId == _hostPeerId && !_readFailed) return;
    }
    _started = true;
    // 读登录态时可能刚触发了监听里的加载；它会自己核对主机 id，别再排一轮。
    if (_loading) return;
    await refresh();
  }

  /// 重新拉主机名单。
  ///
  /// 加载中再请求不会丢：记下来，当前这轮结束后再跑一轮。写操作后的刷新
  /// 和登录态变化的刷新因此都能落地，也不会被更早的响应盖掉。
  Future<void> refresh() async {
    if (!appliesToThisDevice) return;
    if (_loading) {
      _reloadQueued = true;
      return;
    }
    _loading = true;
    try {
      do {
        _reloadQueued = false;
        await _loadOnce();
      } while (_reloadQueued);
    } catch (_) {
      // 会话文件损坏、发送路径异常都别把页面卡在加载中；有旧名单就继续用。
      _readFailed = true;
      if (_models == null) _offline = true;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> _loadOnce() async {
    String hostPeerId;
    try {
      final session = await PouchSessionStore.readActive();
      hostPeerId = session?.hostPeerId.trim() ?? '';
    } catch (_) {
      _readFailed = true;
      if (_models == null) _offline = true;
      return;
    }
    _readFailed = false;
    _hostPeerId = hostPeerId;
    // 通知放到第一次 await 之后：ensureLoaded 可能从 build 里调用，同步
    // notifyListeners 会在 build 中触发重建。
    notifyListeners();

    if (hostPeerId.isEmpty) {
      if (await _hostChangedSince(hostPeerId)) {
        _reloadQueued = true;
        return;
      }
      _models = const [];
      _offline = false;
      return;
    }

    final outcome = await PeerAgentClientService.instance.fetchModelsResult(
      peerId: hostPeerId,
      remoteAgentId: SheService.sheId,
    );
    // 拉取期间换了账号 / 退出登录：这份名单属于旧主机，不能贴到新会话上。
    if (await _hostChangedSince(hostPeerId)) {
      _reloadQueued = true;
      return;
    }
    if (outcome.completed) {
      _models = List.unmodifiable(outcome.list.models);
      _offline = false;
    } else {
      // 主机离线时先用本机缓存（聊天框写下的那份），没有缓存才算真的读不到。
      if (_models == null) {
        final cached = await PeerAgentClientService.instance
            .cachedModels(SheService.sheId);
        if (cached != null) _models = List.unmodifiable(cached.models);
      }
      _offline = _models == null;
    }
  }

  /// 这一轮读到的登录态还是不是当前的。
  ///
  /// 读不出来按「变了」处理，让下一轮去设置 [sessionUnavailable]。
  Future<bool> _hostChangedSince(String hostPeerId) async {
    try {
      final session = await PouchSessionStore.readActive();
      return (session?.hostPeerId.trim() ?? '') != hostPeerId;
    } catch (_) {
      return true;
    }
  }

  /// 新增（[id] 为空）或更新（[id] 是名单条目 id）一条。
  ///
  /// 密钥留空表示沿用主机上这一条已有的密钥；新增时主机也会复用同一
  /// 地址上已保存的那把。
  Future<({bool ok, String error})> save({
    String id = '',
    required String displayName,
    required String model,
    required String baseUrl,
    required String apiKey,
  }) async {
    final peerId = _hostPeerId;
    if (peerId.isEmpty) return (ok: false, error: '');
    final ok = await PeerAgentClientService.instance.putSheCatalog(
      peerId: peerId,
      id: id,
      displayName: displayName,
      model: model,
      baseUrl: baseUrl,
      apiKey: apiKey,
    );
    if (ok) await refresh();
    return (ok: ok, error: '');
  }

  Future<({bool ok, String error})> remove(String id) async {
    final peerId = _hostPeerId;
    if (peerId.isEmpty) return (ok: false, error: '');
    final result = await PeerAgentClientService.instance.deleteSheCatalog(
      peerId: peerId,
      id: id,
    );
    if (!result.ok) return result;
    // 主机已经删掉了。先本地摘掉，后面刷新失败也不会留着已删的卡片。
    final current = _models;
    if (current != null) {
      _models = List.unmodifiable(current.where((model) => model.value != id));
      notifyListeners();
    }
    await refresh();
    return result;
  }
}
