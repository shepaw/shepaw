import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../l10n/app_localizations.dart';
import '../peer/host_model_catalog.dart';
import '../peer/host_she_turn.dart';
import '../peer/services/peer_agent_client_service.dart';
import '../widgets/discard_changes_scope.dart';
import '../widgets/model_icon.dart';
import '../models/llm_provider_config.dart';
import '../models/model_definition.dart';
import '../models/model_routing_config.dart';
import '../models/remote_agent.dart' show repairUtf16Garbled;
import '../services/model_registry.dart';
import '../services/model_usage_service.dart';
import '../services/ollama_service.dart';
import '../services/openai_compatible_models_service.dart';
import '../services/openrouter_service.dart';
import '../services/logger_service.dart';
import '../services/secure_key_manager.dart';
import '../utils/exceptions.dart';
import '../widgets/form_bottom_bar.dart';

/// Dedicated management screen for global model definitions.
class ModelManagementScreen extends StatefulWidget {
  const ModelManagementScreen({super.key});

  @override
  State<ModelManagementScreen> createState() =>
      _ModelManagementScreenState();
}

class _ModelManagementScreenState
    extends State<ModelManagementScreen> {
  /// 手机端：模型名单在主机上，和聊天框的模型 chip 是同一份。
  late final bool _hostMode = HostModelCatalog.appliesToThisDevice;

  bool get _useHostCatalog {
    if (!_hostMode) return false;
    final catalog = HostModelCatalog.instance;
    // 登录态读不出来时也留在主机模式：写本机注册表既不会同步到主机，
    // 也会让用户以为模型已经保存。
    return catalog.hasHost || catalog.sessionUnavailable;
  }

  @override
  void initState() {
    super.initState();
    if (_hostMode) {
      HostModelCatalog.instance.addListener(_onHostCatalogChanged);
      unawaited(HostModelCatalog.instance.ensureLoaded());
    }
  }

  @override
  void dispose() {
    if (_hostMode) {
      HostModelCatalog.instance.removeListener(_onHostCatalogChanged);
    }
    super.dispose();
  }

  void _onHostCatalogChanged() {
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------------------
  // Add / Edit
  // ---------------------------------------------------------------------------

  Future<void> _addOrEdit({ModelDefinition? existing}) async {
    final useHost = _useHostCatalog;
    final catalog = useHost
        ? [
            for (final model in HostModelCatalog.instance.models ??
                const <PeerAgentModel>[])
              SheCatalogEntry(
                model: model.description,
                baseUrl: model.baseUrl,
                hasApiKey: model.hasApiKey,
              ),
          ]
        : const <SheCatalogEntry>[];
    final result = await Navigator.push<ModelDefinition>(
      context,
      MaterialPageRoute(
        builder: (_) => ModelEditScreen(
          existing: existing,
          catalog: catalog,
        ),
      ),
    );
    if (result == null || !mounted) return;

    if (useHost) {
      final saved = await HostModelCatalog.instance.save(
        id: existing?.id ?? '',
        displayName: result.displayName,
        model: result.route.model ?? '',
        baseUrl: result.route.apiBase ?? '',
        apiKey: result.route.apiKey ?? '',
      );
      if (!mounted) return;
      if (!saved.ok) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              saved.error.isNotEmpty
                  ? saved.error
                  : l10n.toolModel_hostSaveFailed,
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
      return;
    }

    if (existing != null) {
      await ModelRegistry.instance.update(result);
    } else {
      await ModelRegistry.instance.add(
        displayName: result.displayName,
        description: result.description,
        route: result.route,
        modelTypes: result.modelTypes,
      );
    }
    setState(() {});
  }

  // ---------------------------------------------------------------------------
  // Delete
  // ---------------------------------------------------------------------------

  Future<void> _delete(ModelDefinition def) async {
    final l10n = AppLocalizations.of(context);
    final useHost = _useHostCatalog;

    // 引用检查：删掉一个仍被 agent 用作主模型 / 场景模型的定义会留下悬空
    // 引用，必须让用户看见是哪些 agent 受影响（对齐 CLI `remove` 的
    // 引用保护，只是这里用显式二次确认代替 `--yes`）。
    // 主机名单的引用在主机上，由主机拒删当前主模型，本机查不到。
    final usage = useHost
        ? null
        : (await ModelUsageService.usageByModelId())[def.id];
    if (!mounted) return;
    final referencingAgents =
        usage == null ? const <String>[] : ModelUsageService.referencedAgentNames(usage);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          referencingAgents.isEmpty
              ? l10n.toolModel_deleteTitle
              : l10n.toolModel_deleteReferencedTitle,
        ),
        content: Text(
          referencingAgents.isEmpty
              ? l10n.toolModel_deleteContent(def.displayName)
              : l10n.toolModel_deleteReferencedContent(
                  def.displayName,
                  referencingAgents.join(l10n.common_listSeparator),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.common_cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              l10n.common_delete,
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    if (useHost) {
      final result = await HostModelCatalog.instance.remove(def.id);
      if (!mounted) return;
      if (!result.ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.error.isNotEmpty
                  ? result.error
                  : l10n.toolModel_hostDeleteFailed,
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.toolModel_deleted(def.displayName)),
          backgroundColor: Colors.green,
        ),
      );
      return;
    }

    await ModelRegistry.instance.delete(def.id);
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.toolModel_deleted(def.displayName)),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final useHost = _useHostCatalog;
    final catalog = HostModelCatalog.instance;
    // 还没读完登录态/主机名单时，先别让用户以为可以按本机注册表新增。
    final hostPending =
        _hostMode && catalog.models == null && !catalog.offline;
    final defs =
        useHost ? _hostDefinitions() : ModelRegistry.instance.definitions;

    Widget body;
    if (useHost && catalog.offline && defs.isEmpty && !catalog.loading) {
      body = _buildOfflineState(colorScheme, l10n);
    } else if (hostPending) {
      body = const Center(child: CircularProgressIndicator());
    } else {
      body = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (useHost) ...[
            Text(
              l10n.toolModel_hostCatalogNote,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (defs.isEmpty)
            _buildEmptyState(colorScheme, l10n)
          else ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                l10n.toolModel_count(defs.length),
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            ...defs.map((def) => _buildCard(def, colorScheme, l10n)),
          ],
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.toolModel_managementTitle),
        centerTitle: true,
        actions: useHost
            ? [
                IconButton(
                  tooltip: l10n.common_refresh,
                  onPressed:
                      catalog.loading ? null : () => catalog.refresh(),
                  icon: const Icon(Icons.refresh),
                ),
              ]
            : null,
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: hostPending || (useHost && catalog.offline)
            ? null
            : () => _addOrEdit(),
        child: const Icon(Icons.add),
      ),
      body: body,
    );
  }

  /// 主机名单转成页面卡片用的 [ModelDefinition]。
  ///
  /// 主机不回密钥，[route.apiKey] 恒为 null；编辑时留空提交由主机沿用旧密钥。
  List<ModelDefinition> _hostDefinitions() {
    final models =
        HostModelCatalog.instance.models ?? const <PeerAgentModel>[];
    return [for (final model in models) _definitionFromPeer(model)];
  }

  ModelDefinition _definitionFromPeer(PeerAgentModel model) {
    final apiBase = model.baseUrl.trim();
    String? provider;
    for (final preset in llmProviders) {
      if (apiBase.isNotEmpty && preset.defaultApiBase == apiBase) {
        provider = preset.providerType;
        break;
      }
    }
    final modelId = model.description.trim();
    return ModelDefinition(
      id: model.value,
      toolName: ModelDefinition.deriveToolName(model.displayName),
      displayName: model.displayName,
      description: '',
      route: ModelRouteConfig(
        provider: provider,
        model: modelId.isEmpty ? null : modelId,
        apiBase: apiBase.isEmpty ? null : apiBase,
        apiKey: null,
        stream: null,
      ),
      modelTypes: const {},
    );
  }

  Widget _buildOfflineState(ColorScheme colorScheme, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: Column(
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 56,
            color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(
            l10n.toolModel_hostOffline,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: HostModelCatalog.instance.refresh,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(l10n.common_retry),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ColorScheme colorScheme, AppLocalizations l10n) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          ModelIcon(
              size: 64,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5)),
          const SizedBox(height: 16),
          Text(
            l10n.toolModel_noModels,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w500,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.toolModel_noModelsHint,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(
    ModelDefinition def,
    ColorScheme colorScheme,
    AppLocalizations l10n,
  ) {
    final l10n = AppLocalizations.of(context);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _addOrEdit(existing: def),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ModelIcon(size: 20, color: colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      def.displayName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.delete_outline,
                        size: 20, color: colorScheme.error),
                    tooltip: l10n.common_delete,
                    onPressed: () => _delete(def),
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(4),
                  ),
                ],
              ),
              if (def.description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  def.description,
                  style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  if (def.route.model != null && def.route.model!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: colorScheme.tertiaryContainer
                            .withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        def.route.model!,
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                ],
              ),
              if (def.modelTypes.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: def.modelTypes.map((t) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer
                            .withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        _modelTypeLabel(t, l10n),
                        style: TextStyle(
                          fontSize: 10,
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _modelTypeLabel(ModelType type, AppLocalizations l10n) {
    final l10n = AppLocalizations.of(context);    switch (type) {
      case ModelType.text:
        return l10n.modelType_text;
      case ModelType.imageUnderstanding:
        return l10n.modelType_imageUnderstanding;
      case ModelType.audioUnderstanding:
        return l10n.modelType_audioUnderstanding;
      case ModelType.videoUnderstanding:
        return l10n.modelType_videoUnderstanding;
      case ModelType.imageGeneration:
        return l10n.modelType_imageGeneration;
      case ModelType.tts:
        return l10n.modelType_tts;
      case ModelType.videoGeneration:
        return l10n.modelType_videoGeneration;
    }
  }
}

// =============================================================================
// Edit screen for a single model definition (public for reuse)
// =============================================================================

class ModelEditScreen extends StatefulWidget {
  final ModelDefinition? existing;

  /// 惜宝储物袋里已经有的模型。手机本机没有这份名单时，用它回填地址。
  final List<SheCatalogEntry> catalog;

  const ModelEditScreen({
    super.key,
    this.existing,
    this.catalog = const [],
  });

  @override
  State<ModelEditScreen> createState() => _ModelEditScreenState();
}

class _ModelEditScreenState extends State<ModelEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _displayNameController;
  late TextEditingController _descriptionController;
  late TextEditingController _providerController;
  late TextEditingController _modelController;
  late TextEditingController _apiBaseController;
  late TextEditingController _apiKeyController;
  late TextEditingController _requestBodyTemplateController;
  late TextEditingController _responseBodyPathController;
  bool _streamEnabled = true;
  bool _obscureApiKey = true;

  /// 上一次按储物袋名单填上的地址。用户改过之后不再覆盖。
  String? _catalogFilledBase;

  /// 主机上已有密钥，输入框留空提交即可沿用。
  bool _catalogKeepsKey = false;

  /// Index into [llmProviders], or -1 for "custom" (no preset selected).
  int _selectedProviderIndex = -1;

  /// Model types selected for this definition (multi-select).
  late Set<ModelType> _selectedModelTypes;

  // ── 远程/本地模型列表相关 ──────────────────────────────
  late OpenRouterService _openRouterService;
  late OllamaService _ollamaService;
  late OpenAiCompatibleModelsService _modelsService;
  bool _loadingModels = false;
  bool _testingOllamaConnection = false;
  String? _modelsError;
  final _discardKey = GlobalKey<DiscardChangesScopeState>();
  String _baseline = '';

  List<TextEditingController> get _draftControllers => [
        _displayNameController,
        _descriptionController,
        _providerController,
        _modelController,
        _apiBaseController,
        _apiKeyController,
        _requestBodyTemplateController,
        _responseBodyPathController,
      ];

  String _formSignature() => [
        ..._draftControllers.map((controller) => controller.text),
        '$_streamEnabled',
        _selectedModelTypes.map((type) => type.name).join(','),
        '$_selectedProviderIndex',
      ].join('\u0001');

  bool get _modelDirty => _formSignature() != _baseline;

  void _onDraftChanged() {
    if (mounted) setState(() {});
  }

  // ── Provider API Key 缓存 ─────────────────────────────
  /// Secure storage key 前缀由 [SecureKeyManager.providerApiKeyStorageKey] 管理

  @override
  void initState() {
    super.initState();
    _openRouterService = OpenRouterService();
    _ollamaService = OllamaService();
    _modelsService = OpenAiCompatibleModelsService();

    final e = widget.existing;
    _displayNameController = TextEditingController(text: e?.displayName ?? '');
    _descriptionController = TextEditingController(text: e?.description ?? '');
    _providerController =
        TextEditingController(text: e?.route.provider ?? '');
    _modelController = TextEditingController(text: e?.route.model ?? '');
    _apiBaseController = TextEditingController(text: e?.route.apiBase ?? '');
    _apiKeyController = TextEditingController(text: e?.route.apiKey ?? '');
    _requestBodyTemplateController =
        TextEditingController(text: e?.route.requestBodyTemplate ?? '');
    _responseBodyPathController =
        TextEditingController(text: e?.route.responseBodyPath ?? '');
    _streamEnabled = e?.route.stream ?? true;
    _selectedModelTypes = Set<ModelType>.from(e?.modelTypes ?? {});
    _apiKeyController.addListener(_repairApiKeyIfGarbled);
    _modelController.addListener(_onCatalogModelChanged);

    // Pre-select provider chip if editing an existing model.
    // Priority: match by apiBase first (exact), then fall back to providerType.
    // This avoids mismatching providers that share the same providerType (e.g.
    // Kimi and OpenAI both use providerType="openai").
    if (e != null) {
      final providerType = e.route.provider;
      final apiBase = e.route.apiBase;
      if (providerType != null || apiBase != null) {
        // 1st pass: exact apiBase match
        if (apiBase != null) {
          for (int i = 0; i < llmProviders.length; i++) {
            if (llmProviders[i].defaultApiBase == apiBase) {
              _selectedProviderIndex = i;
              break;
            }
          }
        }
        // 2nd pass: providerType match (only if no apiBase match found)
        if (_selectedProviderIndex == -1 && providerType != null) {
          for (int i = 0; i < llmProviders.length; i++) {
            if (llmProviders[i].providerType == providerType) {
              _selectedProviderIndex = i;
              break;
            }
          }
        }
      }
    }
    _baseline = _formSignature();
    for (final controller in _draftControllers) {
      controller.addListener(_onDraftChanged);
    }
  }

  void _repairApiKeyIfGarbled() {
    final text = _apiKeyController.text;
    final repaired = repairUtf16Garbled(text);
    if (repaired != text) {
      _apiKeyController.value = TextEditingValue(
        text: repaired,
        selection: TextSelection.collapsed(offset: repaired.length),
      );
    }
  }

  void _selectProvider(int index) {
    final provider = llmProviders[index];
    final fill = sheCatalogAutofill(
      catalog: widget.catalog,
      model: _modelController.text,
      providerDefaultBase: provider.defaultApiBase,
    );
    final base = fill?.baseUrl ?? provider.defaultApiBase;
    setState(() {
      _selectedProviderIndex = index;
      _apiBaseController.text = base;
      _catalogFilledBase = fill == null ? null : base;
      _catalogKeepsKey = fill?.keepsApiKey ?? false;
      _providerController.text = provider.providerType;
      if (!provider.requiresApiKey) {
        _apiKeyController.clear();
      }
      // 清除之前的 OpenRouter 错误信息
      _modelsError = null;
      _loadingModels = false;
    });

    // 如果当前没有 API Key，尝试从本机缓存回填。共享名单里的密钥不拉下来。
    if (_apiKeyController.text.trim().isEmpty) {
      _loadCachedApiKey(base);
    }
  }

  void _onCatalogModelChanged() {
    if (widget.catalog.isEmpty) return;
    final preset = _selectedPreset?.defaultApiBase ?? '';
    final fill = sheCatalogAutofill(
      catalog: widget.catalog,
      model: _modelController.text,
      providerDefaultBase: preset,
    );
    final keeps = fill?.keepsApiKey ?? false;
    final keepsChanged = keeps != _catalogKeepsKey;
    _catalogKeepsKey = keeps;
    var wroteBase = false;
    if (fill != null &&
        sheCatalogShouldWriteBase(
          current: _apiBaseController.text,
          next: fill.baseUrl,
          previousAutofill: _catalogFilledBase,
          providerDefaultBase: preset,
        )) {
      _catalogFilledBase = fill.baseUrl;
      _apiBaseController.text = fill.baseUrl;
      wroteBase = true;
    } else if (fill != null &&
        _apiBaseController.text.trim() == fill.baseUrl) {
      _catalogFilledBase = fill.baseUrl;
    }
    if (!wroteBase && keepsChanged && mounted) setState(() {});
  }

  /// 从安全存储读取该 provider 缓存的 API Key 并回填
  Future<void> _loadCachedApiKey(String apiBase) async {
    // 优先从已有的 ModelDefinition 中找同 apiBase 的 Key
    for (final def in ModelRegistry.instance.definitions) {
      final key = def.route.apiKey ?? '';
      if (def.route.apiBase == apiBase && key.isNotEmpty) {
        if (mounted) setState(() => _apiKeyController.text = key);
        return;
      }
    }

    // 降级：查 SecureKeyManager 缓存
    try {
      final cached = await SecureKeyManager.getSecureValue(
            SecureKeyManager.providerApiKeyStorageKey(apiBase),
          ) ??
          '';
      if (cached.isNotEmpty && mounted) {
        setState(() => _apiKeyController.text = cached);
      }
    } catch (_) {}
  }

  /// 将当前 API Key 缓存到安全存储
  Future<void> _saveApiKeyCache(String apiBase, String apiKey) async {
    if (apiKey.trim().isEmpty) return;
    try {
      await SecureKeyManager.saveSecureValue(
        SecureKeyManager.providerApiKeyStorageKey(apiBase),
        apiKey.trim(),
      );
    } catch (_) {}
  }

  /// 当前选中的预设；-1（自定义）或越界时返回 null。
  LLMProviderConfig? get _selectedPreset {
    final i = _selectedProviderIndex;
    return (i < 0 || i >= llmProviders.length) ? null : llmProviders[i];
  }

  bool get _isOpenRouterSelected => _selectedPreset?.name == 'OpenRouter';

  bool get _isOllamaSelected => _selectedPreset?.name == 'Ollama';

  /// 由预设的 modelsPath 驱动的通用 OpenAI 兼容拉取（OpenRouter/Ollama 走各自专用分支）。
  ///
  /// 这两个预设的 modelsPath 为 null，因此对它们恒为 false。
  bool get _isGenericFetchSelected =>
      !_isOpenRouterSelected &&
      !_isOllamaSelected &&
      (_selectedPreset?.modelsPath ?? '').isNotEmpty;

  bool get _supportsModelFetch =>
      _isOpenRouterSelected || _isOllamaSelected || _isGenericFetchSelected;

  /// 获取 OpenRouter 模型列表
  Future<void> _fetchOpenRouterModels() async {
    final l10n = AppLocalizations.of(context);
    if (_apiKeyController.text.trim().isEmpty) {
      setState(() {
        _modelsError = l10n.toolModel_needOpenRouterKey;
      });
      return;
    }

    setState(() {
      _loadingModels = true;
      _modelsError = null;
    });

    try {
      final models = await _openRouterService.getModels(
        forceRefresh: true,
        apiKey: _apiKeyController.text.trim(),
      );

      setState(() {
        _loadingModels = false;
      });

      if (mounted) {
        _showModelSelectionDialog(
          title: l10n.toolModel_selectOpenRouter,
          models: models
              .map(
                (m) => _PickableModel(
                  id: m.id,
                  name: m.name,
                  subtitle: m.description ?? m.id,
                  tag: m.modality,
                ),
              )
              .toList(),
        );
      }
    } catch (e) {
      setState(() {
        _modelsError = _formatModelFetchError(e, AppLocalizations.of(context));
        _loadingModels = false;
      });
      LoggerService().error(l10n.toolModel_fetchOpenRouterFailed, tag: 'ModelEdit', error: e);
    }
  }

  /// 获取 Ollama 本地模型列表
  Future<void> _fetchOllamaModels() async {
    final l10n = AppLocalizations.of(context);
    final apiBase = _apiBaseController.text.trim();
    if (apiBase.isEmpty) {
      setState(() {
        _modelsError = l10n.toolModel_needOllamaBase;
      });
      return;
    }

    setState(() {
      _loadingModels = true;
      _modelsError = null;
    });

    try {
      final models = await _ollamaService.getModels(
        apiBase: apiBase,
        forceRefresh: true,
      );

      setState(() {
        _loadingModels = false;
      });

      if (models.isEmpty) {
        setState(() {
          _modelsError = l10n.toolModel_ollamaNoModels;
        });
        return;
      }

      if (mounted) {
        _showModelSelectionDialog(
          title: l10n.toolModel_selectOllama,
          models: models
              .map(
                (m) => _PickableModel(
                  id: m.name,
                  name: m.name,
                  subtitle: m.description ?? m.name,
                ),
              )
              .toList(),
        );
      }
    } catch (e) {
      setState(() {
        _modelsError = _formatModelFetchError(e, AppLocalizations.of(context));
        _loadingModels = false;
      });
      LoggerService().error(l10n.toolModel_fetchOllamaFailed, tag: 'ModelEdit', error: e);
    }
  }

  /// 通用 OpenAI 兼容模型列表拉取（预设的 modelsPath 非空时可用，如 TokenHub）。
  Future<void> _fetchGenericModels() async {
    final l10n = AppLocalizations.of(context);
    final preset = _selectedPreset;
    final providerName = preset?.name ?? '';
    final modelsPath = preset?.modelsPath ?? '';
    final apiBase = _apiBaseController.text.trim();

    if (apiBase.isEmpty) {
      setState(() => _modelsError = l10n.toolModel_needProviderBase);
      return;
    }
    if ((preset?.requiresApiKey ?? false) &&
        _apiKeyController.text.trim().isEmpty) {
      setState(() {
        _modelsError = l10n.toolModel_needProviderKey(providerName);
      });
      return;
    }

    setState(() {
      _loadingModels = true;
      _modelsError = null;
    });

    try {
      final models = await _modelsService.getModels(
        apiBase: apiBase,
        modelsPath: modelsPath,
        apiKey: _apiKeyController.text.trim(),
        providerLabel: providerName,
        forceRefresh: true,
      );
      if (!mounted) return;

      setState(() => _loadingModels = false);

      if (models.isEmpty) {
        setState(() {
          _modelsError = l10n.toolModel_providerNoModels(providerName);
        });
        return;
      }

      _showModelSelectionDialog(
        title: l10n.toolModel_selectProviderModel(providerName),
        models: models
            .map(
              (m) => _PickableModel(
                // chat/completions 需要的是精确 id（而非展示名）。
                id: m.id,
                name: m.name ?? m.id,
                subtitle: m.status == null ? m.id : '${m.id} · ${m.status}',
              ),
            )
            .toList(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _modelsError = _formatModelFetchError(e, AppLocalizations.of(context));
        _loadingModels = false;
      });
      LoggerService().error('获取 $providerName 模型列表失败',
          tag: 'ModelEdit', error: e);
    }
  }

  Future<void> _testOllamaConnection() async {
    final l10n = AppLocalizations.of(context);
    final apiBase = _apiBaseController.text.trim();
    if (apiBase.isEmpty) {
      setState(() => _modelsError = l10n.toolModel_needOllamaBase);
      return;
    }

    setState(() {
      _testingOllamaConnection = true;
      _modelsError = null;
    });

    try {
      final count =
          await _ollamaService.testConnection(apiBase: apiBase);
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${l10n.ollama_testConnectionSuccess} ($count)'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.ollama_testConnectionFailed(e.toString())),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _testingOllamaConnection = false);
      }
    }
  }

  String _formatModelFetchError(Object e, AppLocalizations l10n) {
    final l10n = AppLocalizations.of(context);
    if (e is FormatException) return e.message;
    if (e is NetworkException) return e.getUserMessage();
    if (e is AppException) return e.message;
    return l10n.toolModel_fetchFailed(e.toString());
  }

  /// 显示模型选择对话框
  void _showModelSelectionDialog({
    required String title,
    required List<_PickableModel> models,
  }) {
    showDialog(
      context: context,
      builder: (context) => _ModelPickerDialog(
        title: title,
        models: models,
        onSelected: (model) {
          _modelController.text = model.id;
          if (_displayNameController.text.trim().isEmpty) {
            _displayNameController.text = model.name;
          }
        },
      ),
    );
  }


  @override
  void dispose() {
    _apiKeyController.removeListener(_repairApiKeyIfGarbled);
    _modelController.removeListener(_onCatalogModelChanged);
    for (final controller in _draftControllers) {
      controller.removeListener(_onDraftChanged);
    }
    _displayNameController.dispose();
    _descriptionController.dispose();
    _providerController.dispose();
    _modelController.dispose();
    _apiBaseController.dispose();
    _apiKeyController.dispose();
    _requestBodyTemplateController.dispose();
    _responseBodyPathController.dispose();
    _openRouterService.close();
    _ollamaService.close();
    _modelsService.close();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final apiBase = _apiBaseController.text.trim();
    final apiKey = repairUtf16Garbled(_apiKeyController.text.trim());

    // 有 apiBase + apiKey 时，缓存该 provider 的 API Key
    if (apiBase.isNotEmpty && apiKey.isNotEmpty) {
      _saveApiKeyCache(apiBase, apiKey);
    }

    final route = ModelRouteConfig(
      provider: _providerController.text.trim().isEmpty
          ? null
          : _providerController.text.trim(),
      model: _modelController.text.trim().isEmpty
          ? null
          : _modelController.text.trim(),
      apiBase: apiBase.isEmpty ? null : apiBase,
      apiKey: apiKey.isEmpty ? null : apiKey,
      stream: _streamEnabled ? null : false,
      apiPath: null,
      requestBodyTemplate:
          _requestBodyTemplateController.text.trim().isEmpty
              ? null
              : _requestBodyTemplateController.text.trim(),
      responseBodyPath: _responseBodyPathController.text.trim().isEmpty
          ? null
          : _responseBodyPathController.text.trim(),
    );

    final displayName = _displayNameController.text.trim();
    final toolName = widget.existing?.toolName ??
        ModelDefinition.deriveToolName(displayName);

    final result = ModelDefinition(
      id: widget.existing?.id ?? const Uuid().v4(),
      toolName: toolName,
      displayName: displayName,
      description: _descriptionController.text.trim(),
      route: route,
      modelTypes: _selectedModelTypes,
    );

    await _discardKey.currentState?.allowPop();
    if (!mounted) return;
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;
    final isEditing = widget.existing != null;

    // 拉取按钮的动作/文案/图标：Ollama、OpenRouter 走各自专用分支，
    // 其余由预设的 modelsPath 驱动的通用 OpenAI 兼容分支。
    final fetchModelsAction = _isOllamaSelected
        ? _fetchOllamaModels
        : (_isOpenRouterSelected
            ? _fetchOpenRouterModels
            : _fetchGenericModels);
    final fetchModelsLabel = _isOllamaSelected
        ? l10n.toolModel_fetchOllamaList
        : (_isOpenRouterSelected
            ? l10n.toolModel_fetchOpenRouterList
            : l10n.toolModel_fetchProviderList(_selectedPreset?.name ?? ''));
    final fetchModelsIcon =
        _isOllamaSelected ? Icons.storage : Icons.cloud_download;

    return DiscardChangesScope(
      key: _discardKey,
      dirty: _modelDirty,
      child: Scaffold(
      appBar: AppBar(
        title: Text(isEditing
            ? l10n.toolModel_editTitle
            : l10n.toolModel_addTitle),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
              // ── Provider selection ───────────────────────────────────
              Text(
                l10n.toolModel_selectProvider,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: List.generate(llmProviders.length, (index) {
                  final provider = llmProviders[index];
                  final isSelected = _selectedProviderIndex == index;
                  return ChoiceChip(
                    label: Text('${provider.icon} ${provider.name}'),
                    selected: isSelected,
                    onSelected: (selected) {
                      if (selected) {
                        _selectProvider(index);
                      } else {
                        setState(() {
                          _selectedProviderIndex = -1;
                        });
                      }
                    },
                    selectedColor: colorScheme.primaryContainer,
                    showCheckmark: false,
                    avatar: isSelected
                        ? Icon(Icons.check_circle,
                            size: 16, color: colorScheme.primary)
                        : null,
                  );
                }),
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 12),

              // ── Display Name ─────────────────────────────────────────
              TextFormField(
                controller: _displayNameController,
                decoration: InputDecoration(
                  labelText: l10n.toolModel_displayName,
                  hintText: l10n.toolModel_displayNameHint,
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.label),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return l10n.toolModel_displayNameRequired;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),

              // ── Description ──────────────────────────────────────────
              TextFormField(
                controller: _descriptionController,
                decoration: InputDecoration(
                  labelText: l10n.toolModel_description,
                  hintText: l10n.toolModel_descriptionHint,
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.description),
                  alignLabelWithHint: true,
                ),
                maxLines: 3,
                minLines: 2,
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 12),

              // ── Model Types ──────────────────────────────────────────
              Text(
                l10n.modelType_sectionLabel,
                style: TextStyle(
                  fontSize: 12,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                l10n.modelType_sectionHint,
                style: TextStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: ModelType.values.map((type) {
                  final selected = _selectedModelTypes.contains(type);
                  return FilterChip(
                    label: Text(_modelTypeLabel(type, l10n)),
                    selected: selected,
                    showCheckmark: true,
                    onSelected: (val) {
                      setState(() {
                        if (val) {
                          _selectedModelTypes.add(type);
                        } else {
                          _selectedModelTypes.remove(type);
                        }
                      });
                    },
                    selectedColor: colorScheme.primaryContainer,
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 12),

              // ── Model ────────────────────────────────────────────────
              TextFormField(
                controller: _modelController,
                decoration: InputDecoration(
                  labelText: l10n.toolModel_model,
                  hintText: l10n.toolModel_modelHint,
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.memory),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return l10n.toolModel_modelRequired;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),

              // ── 模型列表获取按钮（OpenRouter / Ollama） ─────────────
              if (_supportsModelFetch)
                Column(
                  children: [
                    if (_modelsError != null)
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: colorScheme.errorContainer.withValues(alpha: 0.3),
                          border: Border.all(
                            color: colorScheme.error,
                            width: 0.5,
                          ),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.error_outline,
                                size: 16, color: colorScheme.error),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _modelsError!,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.error,
                                ),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_modelsError != null)
                      const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed:
                            _loadingModels ? null : fetchModelsAction,
                        icon: _loadingModels
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor:
                                      AlwaysStoppedAnimation(colorScheme.primary),
                                ),
                              )
                            : Icon(fetchModelsIcon),
                        label: Text(
                          _loadingModels
                              ? l10n.common_fetching
                              : fetchModelsLabel,
                        ),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),

              // ── API Base ─────────────────────────────────────────────
              TextFormField(
                controller: _apiBaseController,
                decoration: InputDecoration(
                  labelText: l10n.toolModel_apiBase,
                  hintText: l10n.toolModel_apiBaseHint,
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.language),
                ),
                keyboardType: TextInputType.url,
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return l10n.toolModel_apiBaseRequired;
                  }
                  return null;
                },
              ),
              if (_isOllamaSelected) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _testingOllamaConnection
                        ? null
                        : _testOllamaConnection,
                    icon: _testingOllamaConnection
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor:
                                  AlwaysStoppedAnimation(colorScheme.primary),
                            ),
                          )
                        : const Icon(Icons.link),
                    label: Text(l10n.ollama_testConnection),
                  ),
                ),
              ],
              const SizedBox(height: 12),

              // ── API Key ──────────────────────────────────────────────
              TextFormField(
                controller: _apiKeyController,
                decoration: InputDecoration(
                  labelText: l10n.toolModel_apiKey,
                  hintText: _catalogKeepsKey
                      ? l10n.toolModel_apiKeyKeptOnHost
                      : l10n.toolModel_apiKeyHint,
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.key),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureApiKey
                          ? Icons.visibility
                          : Icons.visibility_off,
                    ),
                    onPressed: () {
                      setState(() {
                        _obscureApiKey = !_obscureApiKey;
                      });
                    },
                  ),
                ),
                obscureText: _obscureApiKey,
                enableSuggestions: false,
                autocorrect: false,
              ),
              const SizedBox(height: 12),

              // ── Stream toggle ────────────────────────────────────────
              SwitchListTile(
                title: Text(l10n.modelRouting_enableStreaming),
                value: _streamEnabled,
                dense: true,
                contentPadding: EdgeInsets.zero,
                onChanged: (val) => setState(() => _streamEnabled = val),
              ),

              // ── Non-SSE fields (shown when stream is disabled) ───────
              if (!_streamEnabled) ...[
                const SizedBox(height: 12),

                // Request Body Template
                TextFormField(
                  controller: _requestBodyTemplateController,
                  decoration: InputDecoration(
                    labelText: l10n.modelRouting_requestBodyTemplate,
                    hintText: l10n.modelRouting_requestBodyTemplateHint,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.code),
                    alignLabelWithHint: true,
                  ),
                  maxLines: 4,
                  minLines: 2,
                ),
                const SizedBox(height: 12),

                // Response Body Path
                TextFormField(
                  controller: _responseBodyPathController,
                  decoration: InputDecoration(
                    labelText: l10n.modelRouting_responseBodyPath,
                    hintText: l10n.modelRouting_responseBodyPathHint,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.output),
                  ),
                ),
              ],

              const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
          FormBottomBar(
            child: FormPrimaryButton(
              onPressed: _save,
              icon: Icons.save,
              label: l10n.common_save,
            ),
          ),
        ],
      ),
      ),
    );
  }

  String _modelTypeLabel(ModelType type, AppLocalizations l10n) {
    switch (type) {
      case ModelType.text:
        return l10n.modelType_text;
      case ModelType.imageUnderstanding:
        return l10n.modelType_imageUnderstanding;
      case ModelType.audioUnderstanding:
        return l10n.modelType_audioUnderstanding;
      case ModelType.videoUnderstanding:
        return l10n.modelType_videoUnderstanding;
      case ModelType.imageGeneration:
        return l10n.modelType_imageGeneration;
      case ModelType.tts:
        return l10n.modelType_tts;
      case ModelType.videoGeneration:
        return l10n.modelType_videoGeneration;
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 通用模型选择项 / 对话框（带搜索）
// ─────────────────────────────────────────────────────────────────────────────

class _PickableModel {
  final String id;
  final String name;
  final String? subtitle;
  final String? tag;

  const _PickableModel({
    required this.id,
    required this.name,
    this.subtitle,
    this.tag,
  });
}

class _ModelPickerDialog extends StatefulWidget {
  final String title;
  final List<_PickableModel> models;
  final void Function(_PickableModel) onSelected;

  const _ModelPickerDialog({
    required this.title,
    required this.models,
    required this.onSelected,
  });

  @override
  State<_ModelPickerDialog> createState() => _ModelPickerDialogState();
}

class _ModelPickerDialogState extends State<_ModelPickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  late List<_PickableModel> _filtered;

  @override
  void initState() {
    super.initState();
    _filtered = widget.models;
    _searchController.addListener(_onSearch);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearch);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearch() {
    final query = _searchController.text.trim().toLowerCase();
    setState(() {
      if (query.isEmpty) {
        _filtered = widget.models;
      } else {
        _filtered = widget.models.where((m) {
          return m.id.toLowerCase().contains(query) ||
              m.name.toLowerCase().contains(query) ||
              (m.subtitle?.toLowerCase().contains(query) ?? false);
        }).toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colorScheme = Theme.of(context).colorScheme;

    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── 搜索框 ────────────────────────────────────────────
            TextField(
              controller: _searchController,
              autofocus: true,
              decoration: InputDecoration(
                hintText: l10n.toolModel_searchHint,
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () => _searchController.clear(),
                      )
                    : null,
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                l10n.toolModel_filteredCount(_filtered.length, widget.models.length),
                style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 4),
            // ── 模型列表 ──────────────────────────────────────────
            Flexible(
              child: _filtered.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        l10n.toolModel_noMatch,
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: _filtered.length,
                      itemBuilder: (context, index) {
                        final model = _filtered[index];
                        return ListTile(
                          dense: true,
                          title: Text(
                            model.name,
                            style: const TextStyle(fontSize: 13),
                          ),
                          subtitle: Text(
                            model.subtitle ?? model.id,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: model.tag != null
                              ? Chip(
                                  label: Text(
                                    model.tag!,
                                    style: const TextStyle(fontSize: 9),
                                  ),
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  padding: EdgeInsets.zero,
                                  labelPadding: const EdgeInsets.symmetric(
                                      horizontal: 6),
                                )
                              : null,
                          onTap: () {
                            widget.onSelected(model);
                            Navigator.pop(context);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.common_cancel),
        ),
      ],
    );
  }
}
