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
  HostModelCatalog._();

  static final HostModelCatalog instance = HostModelCatalog._();

  /// 当前设备是不是「模型在别的主机上」的客户端。
  static bool get appliesToThisDevice =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  bool _started = false;
  bool _loading = false;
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

  /// 页面首次进入时调用。
  ///
  /// 登录态可能比页面晚到（冷启动从磁盘恢复），也可能中途换账号；已经
  /// 加载过就只在主机 id 变了时重读，避免一直沿用第一份空会话。
  Future<void> ensureLoaded() async {
    if (_loading) return;
    if (_started) {
      final session = await PouchSessionStore.readActive();
      final hostPeerId = session?.hostPeerId.trim() ?? '';
      if (hostPeerId == _hostPeerId) return;
    }
    _started = true;
    await refresh();
  }

  Future<void> refresh() async {
    if (!appliesToThisDevice || _loading) return;
    _loading = true;
    try {
      final session = await PouchSessionStore.readActive();
      // 通知放到第一次 await 之后：ensureLoaded 可能从 build 里调用，同步
      // notifyListeners 会在 build 中触发重建。
      notifyListeners();
      final hostPeerId = session?.hostPeerId.trim() ?? '';
      _hostPeerId = hostPeerId;
      if (hostPeerId.isEmpty) {
        _models = const [];
        _offline = false;
        return;
      }

      final outcome = await PeerAgentClientService.instance.fetchModelsResult(
        peerId: hostPeerId,
        remoteAgentId: SheService.sheId,
      );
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
    } catch (_) {
      // 会话文件损坏、发送路径异常都别把页面卡在加载中；有旧名单就继续用。
      if (_models == null) _offline = true;
    } finally {
      _loading = false;
      notifyListeners();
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
