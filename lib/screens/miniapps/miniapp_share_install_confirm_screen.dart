/// 第二用户分享安装确认页（P2-E1-4）。
///
/// 主机 `install.prepare` 已经跑完 D24 cl.7 全链并签发一次性
/// `approval_token`；本页只展示主机给回的介绍、TOFU、权限差异、兼容提示与
/// 逐项授权，用户确认后交给 `install.commit`。App 不生成令牌、不验签、
/// 不重算绑定，也不推断来源策略。
library;

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';
import '../../services/miniapp/miniapp_share_models.dart';

class MiniAppShareInstallConfirmScreen extends StatefulWidget {
  const MiniAppShareInstallConfirmScreen({
    super.key,
    required this.service,
    required this.prepare,
    required this.link,
    required this.source,
    required this.packageFiles,
    this.resolution,
  });

  final MiniAppInstallService service;
  final MiniAppSharedPrepare prepare;
  final String link;
  final String source;
  final List<List<String>> packageFiles;
  final MiniAppShareResolution? resolution;

  @override
  State<MiniAppShareInstallConfirmScreen> createState() =>
      _MiniAppShareInstallConfirmScreenState();
}

class _MiniAppShareInstallConfirmScreenState
    extends State<MiniAppShareInstallConfirmScreen> {
  late MiniAppSharedPrepare _prepare;
  late Map<String, bool> _grants;
  bool _busy = false;
  /// 主机确认门的 token 一次即焚；失败后必须重新 prepare 才能再提交。
  bool _needsPrepare = false;
  /// commit 超时 / 断线：主机可能已写入安装态，不能自动换 token 重试。
  bool _unknownOutcome = false;
  String? _prepareError;
  String? _failureDetails;
  String? _lastRequestId;
  String? _lastUnknownToken;
  Map<String, bool>? _lastUnknownGrants;

  @override
  void initState() {
    super.initState();
    _prepare = widget.prepare;
    _grants = widget.prepare.defaultGrants();
  }

  MiniAppShareResolution? get _resolution => widget.resolution;

  /// share.resolve 是只读的，prepare 常报 first_trust=false；落地页的
  /// resolution 才是「这次是不是首次信任」的权威来源。App 不假设 resolve
  /// 已经写入 pin：新 pin 只在用户确认、九步链与安装态全部成功后落盘。
  bool get _showFirstTrustWarning =>
      (_resolution?.firstTrust ?? false) || _prepare.firstTrust;

  String get _name => _prepare.name.isNotEmpty
      ? _prepare.name
      : (_resolution?.name ?? _prepare.appId);

  String get _description => _prepare.description.isNotEmpty
      ? _prepare.description
      : (_resolution?.description ?? '');

  String get _icon => _prepare.icon.isNotEmpty
      ? _prepare.icon
      : (_resolution?.icon ?? '');

  String get _homepage => _prepare.homepage.isNotEmpty
      ? _prepare.homepage
      : (_resolution?.homepage ?? '');

  String get _publisherId => _prepare.publisherId.isNotEmpty
      ? _prepare.publisherId
      : (_resolution?.publisherId ?? '');

  String get _keyId => _prepare.keyId.isNotEmpty
      ? _prepare.keyId
      : (_resolution?.keyId ?? '');

  String get _source =>
      _prepare.source.isNotEmpty ? _prepare.source : widget.source;

  Map<String, Object?> get _sourcePolicy => _prepare.sourcePolicy.isNotEmpty
      ? _prepare.sourcePolicy
      : (_resolution?.sourcePolicy ?? const <String, Object?>{});

  String get _audience => _str(
        _sourcePolicy['audience'],
        _source == 'group' ? '仅群内成员可见' : '持链接者可见',
      );

  String get _sourceLabel =>
      _source == 'group' ? 'group（群内分发）' : 'link（链接分发）';

  Future<void> _submit() => _commit();

  Future<void> _retrySameRequest() {
    if (_busy ||
        _lastRequestId == null ||
        _lastUnknownToken == null ||
        _lastUnknownGrants == null) {
      return Future<void>.value();
    }
    return _commit(
      requestId: _lastRequestId,
      approvalToken: _lastUnknownToken,
      grants: _lastUnknownGrants,
    );
  }

  Future<void> _commit({
    String? requestId,
    String? approvalToken,
    Map<String, bool>? grants,
  }) async {
    if (_busy) return;
    // 主按钮在 _needsPrepare 时走显式「重新准备」；同 request_id 重试是用户
    // 点另一个按钮触发的，允许绕过这个守卫，但绝不自动发生。
    if (_needsPrepare && requestId == null) return;
    final token = approvalToken ?? _prepare.approvalToken;
    if (token.isEmpty) {
      setState(() {
        _needsPrepare = true;
        _prepareError = '主机未签发 approval_token；请重新准备确认令牌';
        _failureDetails = null;
      });
      return;
    }
    final decisions = Map<String, bool>.from(grants ?? _grants);
    setState(() {
      _busy = true;
      _needsPrepare = true;
      _prepareError = null;
      _failureDetails = null;
      _unknownOutcome = false;
    });
    try {
      // 只消费主机 prepare 回包里的令牌；App 不 mint、不续期、不伪造。
      final result = await widget.service.commitShared(
        approvalToken: token,
        grants: decisions,
        link: widget.link,
        source: widget.source,
        packageFiles: widget.packageFiles,
        requestId: requestId,
      );
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      final text = _errorText(error);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('提交失败：$text')),
      );
      final exception =
          error is MiniAppInstallException ? error : null;
      final unknown = exception?.isUnknownOutcome ?? false;
      final errorId = exception?.requestId ?? requestId;
      if (unknown) {
        // 结果未知：不自动 prepare、不自动二次 commit。保留原 request_id /
        // token / grants，让用户显式选择同 id 重试或重新准备。
        setState(() {
          _unknownOutcome = true;
          _lastRequestId = errorId;
          _lastUnknownToken = token;
          _lastUnknownGrants = decisions;
          _failureDetails = text;
          _prepareError = null;
        });
      } else {
        setState(() => _failureDetails = text);
        final refreshed = await _refreshPrepare();
        if (!mounted) return;
        if (refreshed) {
          setState(() {
            _unknownOutcome = false;
            _lastRequestId = null;
            _lastUnknownToken = null;
            _lastUnknownGrants = null;
          });
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _retryPrepare() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final refreshed = await _refreshPrepare();
      if (!mounted) return;
      if (refreshed) {
        setState(() {
          _unknownOutcome = false;
          _lastRequestId = null;
          _lastUnknownToken = null;
          _lastUnknownGrants = null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _refreshPrepare() async {
    try {
      final fresh = await widget.service.prepareShared(
        link: widget.link,
        source: widget.source,
        packageFiles: widget.packageFiles,
        appId: _prepare.appId,
      );
      if (!mounted) return false;
      setState(() {
        _prepare = fresh;
        _grants = _mergeGrants(fresh);
        _needsPrepare = false;
        _prepareError = null;
      });
      return true;
    } catch (error) {
      if (!mounted) return false;
      setState(() => _prepareError = _errorText(error));
      return false;
    }
  }

  Map<String, bool> _mergeGrants(MiniAppSharedPrepare fresh) {
    // 重新 prepare 不能把用户已经关掉的权限悄悄恢复成默认值：
    // 按 permission 键保留旧决策，只补新增项、删已消失项。
    final previous = Map<String, bool>.from(_grants);
    final keys = <String>{for (final item in fresh.permissions) item.permission};
    final next = <String, bool>{
      for (final entry in previous.entries)
        if (keys.contains(entry.key)) entry.key: entry.value,
    };
    for (final item in fresh.permissions) {
      next.putIfAbsent(item.permission, () => item.initiallyAllowed);
    }
    return next;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      key: const Key('miniapp-share-install-confirm'),
      appBar: AppBar(title: const Text('安装确认（分享来源）')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      key: const Key('miniapp-share-install-intro'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _name,
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text('版本 ${_prepare.version} · app_id ${_prepare.appId}'),
                        if (_description.isNotEmpty)
                          Text('简介：$_description'),
                        if (_icon.isNotEmpty) Text('图标：$_icon'),
                        if (_homepage.isNotEmpty) Text('主页：$_homepage'),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '发布者：$_publisherId · keyId $_keyId',
                      key: const Key('miniapp-share-install-publisher'),
                    ),
                    Text(
                      'package_hash：${_prepare.packageHash}',
                      key: const Key('miniapp-share-install-hashes'),
                    ),
                    Text('root_hash：${_prepare.rootHash}'),
                    Text(
                      '来源：$_sourceLabel · 可见范围：$_audience',
                      key: const Key('miniapp-share-install-source'),
                    ),
                    Text('trust_tier：${_prepare.trustTier.isEmpty ? 'self' : _prepare.trustTier}；channel 审核材料不参与本批安装'),
                    if (_showFirstTrustWarning) ...[
                      const SizedBox(height: 12),
                      Container(
                        key: const Key('miniapp-share-tofu-warning'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        color: theme.colorScheme.errorContainer,
                        child: Text(
                          '首次信任（TOFU）警告：share.resolve 是只读的，当前主机'
                          '还没有该发布者与 keyId 的 pin。只有用户确认安装、'
                          '九步校验链与安装态全部成功后，commit 才会写入 '
                          'app_share_pins；请核对发布者身份。',
                          style: TextStyle(color: theme.colorScheme.onErrorContainer),
                        ),
                      ),
                    ],
                    const Divider(height: 24),
                    const Text(
                      '主机校验链（D24 cl.7 顺序）',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (_prepare.chain.isEmpty)
                      const Text('主机未返回校验链明细；以主机确认门结果为准。'),
                    for (final step in _prepare.chain)
                      Text('· ${step.name} (${step.status}) ${step.detail}'),
                    const Divider(height: 24),
                    Column(
                      key: const Key('miniapp-share-permission-diff'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '权限差异',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        for (final row in _prepare.permissionDiffRows)
                          Text('· $row'),
                      ],
                    ),
                    if (_prepare.warnings.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        '主机警告 / 版本兼容提示',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      for (var i = 0; i < _prepare.warnings.length; i++)
                        Text(
                          '· ${_warningText(_prepare.warnings[i])}',
                          key: Key('miniapp-share-install-warning-$i'),
                        ),
                    ],
                    const Divider(height: 24),
                    const Text(
                      '逐项授权',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    for (final item in _prepare.permissions)
                      SwitchListTile(
                        key: Key('miniapp-share-permission-${item.permission}'),
                        value: _grants[item.permission] ?? false,
                        title: Text(item.permission),
                        subtitle: Text(
                          '${item.persistent ? '常驻能力 · ' : ''}'
                          '默认 ${item.defaultDecision}'
                          '${item.current == null ? '' : ' · 当前 ${item.current}'}',
                        ),
                        onChanged: _busy
                            ? null
                            : (value) => setState(
                                  () => _grants[item.permission] = value,
                                ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_failureDetails != null)
                    Padding(
                      key: const Key('miniapp-share-install-chain-error'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _failureDetails!,
                        style: TextStyle(
                          color: theme.colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  if (_unknownOutcome)
                    Padding(
                      key: const Key('miniapp-share-install-unknown-outcome'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '提交结果未知（request_id=${_lastRequestId ?? '未知'}）：'
                        '主机可能已经写入安装态。请先检查「我的应用」，或点'
                        '「用同一 request_id 重试」；不要自动重新 prepare。',
                        style: TextStyle(
                          color: theme.colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  if (_prepareError != null)
                    Padding(
                      key: const Key('miniapp-share-install-prepare-error'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _prepareError!,
                        style: TextStyle(
                          color: theme.colorScheme.error,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  if (_unknownOutcome && _lastRequestId != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: OutlinedButton(
                        key: const Key('miniapp-share-install-retry-same-request'),
                        onPressed: _busy ? null : _retrySameRequest,
                        child: const Text('用同一 request_id 重试'),
                      ),
                    ),
                  FilledButton(
                    key: const Key('miniapp-share-install-submit'),
                    onPressed: _busy
                        ? null
                        : (_needsPrepare ? _retryPrepare : _submit),
                    child: Text(
                      _busy
                          ? '正在提交…'
                          : (_needsPrepare ? '重新准备确认令牌' : '确认安装到本机'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _errorText(Object error) {
  if (error is MiniAppInstallException) {
    final step = error.failingStep;
    final requestId = error.requestId == null
        ? ''
        : ' request_id=${error.requestId}';
    final chain = step == null ? '' : '（失败步骤：$step）';
    return '${error.code}: ${error.message}$requestId$chain';
  }
  return 'E_INPUT_INVALID: $error';
}

String _warningText(Map<String, Object?> warning) {
  final message = _str(warning['message']);
  return message.isNotEmpty
      ? message
      : warning.entries.map((entry) => '${entry.key}=${entry.value}').join('，');
}

String _str(Object? raw, [String fallback = '']) =>
    raw is String ? raw : fallback;
