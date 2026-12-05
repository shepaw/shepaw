import '../models/remote_agent.dart';
import '../services/she_service.dart';
import 'services/peer_inflight_turn.dart';

/// 主机上的惜宝不在 `agents.json` 里。`agent_chat` 只认引擎实例，
/// 会回「主机上没有这个 Agent」。她的对话走储物袋回合。
bool relaysHostSheTurn(RemoteAgent agent) {
  if (!agent.isPeerAgent) return false;
  return SheService.isSheIdentity(agent.id, agent.metadata) ||
      SheService.isSheIdentity(agent.remoteAgentId, null);
}

/// 主机回放这条消息时会不会给它套 `peerhist_` 前缀。
///
/// 主机现在有两条 emit 路径，命名还不是一套：agent 会话（`AgentSessionStore`）
/// 发 `peerhist_{message_id}`，惜宝/群那条（She 会话日志）发裸 id。所以只有
/// 「非惜宝的 peer agent」的 DM 才按主机形态铸本机 id。主机侧收敛成一套之后，
/// 这个函数退化成 `agent.isPeerAgent`。
bool hostWrapsMessageId(RemoteAgent? agent) {
  if (agent == null || !agent.isPeerAgent) return false;
  return !relaysHostSheTurn(agent);
}

/// 本机给这条用户消息落库时该用的 id。
///
/// 主机回包叫 `peerhist_<id>` 的那种 agent，本机得先按同一个形态落库，主机回包
/// 才是同一条（否则本机行要被删了重建，引用悬空）。其余（惜宝、群、本机 LLM）
/// 主机就是裸 id，本机也保持裸 id。
String localUserMessageIdFor(RemoteAgent? agent, String rawId) =>
    hostWrapsMessageId(agent) ? peerhistMessageId(rawId) : rawId;

/// 聊天框主模型用本机已添加的列表。主机惜宝不跟 Hub 的默认模型目录。
bool chatUsesRegistryMainModel(RemoteAgent agent) =>
    agent.isLocal || relaysHostSheTurn(agent);

/// 点模型 chip 时用本机注册表里的名单。
///
/// 主机惜宝的名单在储物袋里，各端共用，电脑和手机都不退回本机注册表。
/// 别的 agent 只有在上游还没给名单时才退回本机注册表。
bool composerUsesRegistryMenu({
  required bool hostShe,
  required bool hasPeerModels,
}) =>
    !hostShe && !hasPeerModels;

/// 上游模型带了 Fast / Context 这类参数时，打开 Cursor 面板，而不是平铺下拉。
bool composerOpensCursorModelPanel({
  required bool useRegistry,
  required bool hasModelOptions,
}) =>
    !useRegistry && hasModelOptions;

/// 惜宝能不能开聊。主机惜宝看 Hub 名单里的 `has_main_model`，密钥不在客户端。
bool sheHasMainModel(RemoteAgent agent) {
  if (agent.isLocal) return true;
  if (!relaysHostSheTurn(agent)) return false;
  return agent.metadata['has_main_model'] == true;
}

/// 交给主机时用主机上的 id。本机行 id 和它不一致时，用远端 id。
String hostSheTurnAgentId(RemoteAgent agent) {
  final remote = agent.remoteAgentId?.trim() ?? '';
  if (remote.isNotEmpty) return remote;
  return agent.id;
}

/// 把 Hub 公布的主模型与大脑状态写进本机缓存。不含密钥。
void applyHostSheModelMetadata(
  Map<String, dynamic> metadata,
  Map<String, dynamic> hub,
) {
  metadata.remove('main_model_id');
  metadata.remove('llm_provider');
  metadata.remove('llm_model');
  metadata.remove('llm_api_base');
  metadata.remove('llm_api_key');
  if (hub.containsKey('backend')) {
    final rawBackend = hub['backend'];
    if (rawBackend is Map) {
      metadata['she_backend'] = Map<String, dynamic>.from(rawBackend);
    } else {
      metadata.remove('she_backend');
    }
  }
  if (hub['has_main_model'] != true) {
    metadata.remove('has_main_model');
    metadata.remove('she_model');
    metadata.remove('she_base_url');
    return;
  }
  metadata['has_main_model'] = true;
  final model = (hub['model'] as String?)?.trim() ?? '';
  final base = (hub['base_url'] as String?)?.trim() ?? '';
  if (model.isNotEmpty) {
    metadata['she_model'] = model;
  } else {
    metadata.remove('she_model');
  }
  if (base.isNotEmpty) {
    metadata['she_base_url'] = base;
  } else {
    metadata.remove('she_base_url');
  }
}

/// 读取缓存的惜宝大脑信息（由主机 `agent_list_resp` 或 `she_backend_*_resp` 下发）。
Map<String, dynamic>? sheBackendMetadata(RemoteAgent? agent) {
  if (agent == null) return null;
  final raw = agent.metadata['she_backend'];
  if (raw is Map) {
    return Map<String, dynamic>.from(raw);
  }
  return null;
}

/// 惜宝当前是否正在借用本机 ACP 引擎作为推理大脑。
bool sheUsesLocalEngine(RemoteAgent? agent) {
  final backend = sheBackendMetadata(agent);
  return backend?['kind'] == 'engine';
}

/// 给聊天页和详情页展示的一句话大脑来源标签；无有效大脑时返回 null。
String? sheBackendLabel(RemoteAgent? agent, {required bool isZh}) {
  if (agent == null) return null;
  final backend = sheBackendMetadata(agent);
  if (backend != null) {
    final kind = backend['kind'] as String? ?? '';
    if (kind == 'engine') {
      final engineId = (backend['engine_id'] as String?)?.trim() ?? '';
      final name = _friendlyEngineName(engineId);
      final autoSelected = backend['auto_selected'] == true;
      if (isZh) {
        return autoSelected ? '自动 · 本机 $name' : '本机 $name';
      }
      return autoSelected ? 'Auto · Local $name' : 'Local $name';
    }
    if (kind == 'api') {
      final model = (backend['model'] as String?)?.trim() ??
          (agent.metadata['she_model'] as String?)?.trim() ??
          '';
      if (model.isNotEmpty) {
        return isZh ? 'API · $model' : 'API · $model';
      }
      return isZh ? '直连 API' : 'Direct API';
    }
  }
  final model = (agent.metadata['she_model'] as String?)?.trim() ?? '';
  if (model.isNotEmpty && sheHasMainModel(agent)) {
    return model;
  }
  return null;
}

/// 引擎 id 对应的可读展示名。
String sheEngineDisplayName(String engineId) {
  switch (engineId) {
    case 'claude-code':
      return 'Claude Code';
    case 'tclaude':
      return 'TClaude';
    case 'claude-internal':
      return 'Claude Internal';
    case 'codex':
      return 'Codex';
    case 'tcodex':
      return 'TCodex';
    case 'cursor':
      return 'Cursor';
    case 'gemini':
      return 'Gemini CLI';
    case 'gemini-internal':
      return 'Gemini Internal';
    case 'codebuddy':
      return 'CodeBuddy Code';
    case 'kimi':
      return 'Kimi CLI';
    case 'opencode':
      return 'OpenCode';
    case 'openclaw':
      return 'OpenClaw';
    case 'qoder':
      return 'Qoder';
    case 'qwen-code':
      return 'Qwen Code';
    case 'copilot':
      return 'GitHub Copilot';
    case 'kiro':
      return 'Kiro';
    case 'knot':
      return 'Knot';
    case 'hermes':
      return 'Hermes';
    case 'zcode':
      return 'ZCode';
    case 'pi':
      return 'Pi';
    default:
      return engineId.isEmpty ? 'ACP' : engineId;
  }
}

String _friendlyEngineName(String engineId) => sheEngineDisplayName(engineId);

/// 电脑上的本机名单还没进储物袋时，由这台电脑补进去一次。
///
/// 手机不补。手机上的名单是另一份，写进去会让同一只惜宝在两端看到的不一样。
bool sheCatalogMigratesLocalRegistry({required bool phone}) => !phone;

/// 储物袋名单里已经有同一模型名和地址时，不必再上传。
///
/// 模型名或地址是空的也当成「不用上传」：主机不收这种条目。
bool sheCatalogContains({
  required Iterable<({String model, String baseUrl})> remote,
  required String model,
  required String baseUrl,
}) {
  final wantedModel = model.trim();
  final wantedBase = baseUrl.trim();
  if (wantedModel.isEmpty || wantedBase.isEmpty) return true;
  for (final item in remote) {
    if (item.model.trim() == wantedModel && item.baseUrl.trim() == wantedBase) {
      return true;
    }
  }
  return false;
}

/// 储物袋里这条还没有自己的名字（名字空着，或就等于模型 id）时，
/// 用电脑上同一模型、同一地址的那条名字补上。
///
/// 只改名，不把电脑上多出来的模型写进储物袋。
List<({String displayName, String model, String baseUrl, String apiKey})>
    sheCatalogNamesFromDevice({
  required Iterable<
          ({String displayName, String model, String baseUrl, String apiKey})>
      local,
  required Iterable<({String displayName, String model, String baseUrl})>
      remote,
}) {
  final updates =
      <({String displayName, String model, String baseUrl, String apiKey})>[];
  for (final item in remote) {
    final shown = item.displayName.trim();
    final model = item.model.trim();
    final base = item.baseUrl.trim();
    if (model.isEmpty || base.isEmpty) continue;
    if (shown.isNotEmpty && shown != model) continue;
    for (final localItem in local) {
      if (localItem.model.trim() != model || localItem.baseUrl.trim() != base) {
        continue;
      }
      final name = localItem.displayName.trim();
      if (name.isEmpty || name == model) continue;
      updates.add((
        displayName: name,
        model: model,
        baseUrl: base,
        apiKey: localItem.apiKey,
      ));
      break;
    }
  }
  return updates;
}

/// 本机名单里、储物袋还没有的那些。已经在名单里的、以及没有地址的，都不返回。
List<({String displayName, String model, String baseUrl, String apiKey})>
    sheCatalogMissingFromDevice({
  required Iterable<
          ({String displayName, String model, String baseUrl, String apiKey})>
      local,
  required Iterable<({String model, String baseUrl})> remote,
}) {
  final have = [
    for (final item in remote) (model: item.model, baseUrl: item.baseUrl),
  ];
  final missing =
      <({String displayName, String model, String baseUrl, String apiKey})>[];
  for (final item in local) {
    if (sheCatalogContains(
      remote: have,
      model: item.model,
      baseUrl: item.baseUrl,
    )) {
      continue;
    }
    missing.add(item);
    have.add((model: item.model, baseUrl: item.baseUrl));
  }
  return missing;
}

/// 储物袋名单里的一条。密钥明文不在这里，[hasApiKey] 只表示主机有没有保存。
///
/// 旧 Hub 不带这个字段时 [hasApiKey] 为 null。
class SheCatalogEntry {
  final String model;
  final String baseUrl;
  final bool? hasApiKey;

  const SheCatalogEntry({
    required this.model,
    required this.baseUrl,
    this.hasApiKey,
  });
}

/// 添加页该填上的地址，以及密钥能不能留空交给主机沿用。
class SheCatalogAutofill {
  final String baseUrl;
  final bool keepsApiKey;

  const SheCatalogAutofill({
    required this.baseUrl,
    required this.keepsApiKey,
  });
}

/// 输入的模型已经在共享名单里时，用那条的地址。
///
/// 模型名还空着时，选中厂商的默认地址若已在名单里，就用这个地址。
/// 同一条模型留空密钥时主机本来就会保留原密钥。别的模型要沿用，
/// 只有 Hub 明确说这个地址上已经有密钥才行。
SheCatalogAutofill? sheCatalogAutofill({
  required Iterable<SheCatalogEntry> catalog,
  required String model,
  String providerDefaultBase = '',
}) {
  final wanted = model.trim();
  final preset = providerDefaultBase.trim();
  final entries = <SheCatalogEntry>[
    for (final item in catalog)
      if (item.baseUrl.trim().isNotEmpty)
        SheCatalogEntry(
          model: item.model.trim(),
          baseUrl: item.baseUrl.trim(),
          hasApiKey: item.hasApiKey,
        ),
  ];

  String? base;
  if (wanted.isNotEmpty) {
    final matches = [
      for (final item in entries)
        if (item.model == wanted) item,
    ];
    if (matches.isNotEmpty) {
      base = matches
          .firstWhere(
            (item) => preset.isNotEmpty && item.baseUrl == preset,
            orElse: () => matches.first,
          )
          .baseUrl;
    }
  }
  if (base == null && preset.isNotEmpty) {
    for (final item in entries) {
      if (item.baseUrl == preset) {
        base = preset;
        break;
      }
    }
  }
  if (base == null) return null;

  return SheCatalogAutofill(
    baseUrl: base,
    keepsApiKey: _catalogKeepsApiKey(
      entries: entries,
      base: base,
      wanted: wanted,
    ),
  );
}

bool _catalogKeepsApiKey({
  required List<SheCatalogEntry> entries,
  required String base,
  required String wanted,
}) {
  if (wanted.isNotEmpty) {
    final same = [
      for (final item in entries)
        if (item.model == wanted && item.baseUrl == base) item,
    ];
    if (same.isNotEmpty) {
      final told = same.where((item) => item.hasApiKey != null);
      if (told.isEmpty) return true;
      return told.any((item) => item.hasApiKey == true);
    }
  }
  return entries.any((item) => item.baseUrl == base && item.hasApiKey == true);
}

/// 自动填上的地址可以被下一次匹配换掉。用户自己改过的地址留着。
bool sheCatalogShouldWriteBase({
  required String current,
  required String next,
  required String? previousAutofill,
  required String providerDefaultBase,
}) {
  final now = current.trim();
  final wanted = next.trim();
  if (wanted.isEmpty || now == wanted) return false;
  if (now.isEmpty) return true;
  final filled = previousAutofill?.trim() ?? '';
  if (filled.isNotEmpty && now == filled) return true;
  final preset = providerDefaultBase.trim();
  return preset.isNotEmpty && now == preset;
}

