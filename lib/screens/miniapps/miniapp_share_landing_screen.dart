/// 第二用户落地页：解析载荷后展示 manifest / 版本信息 / 签名包引用 / pin 判定，
/// 并提供进入 P2-E1-4 主机全链 + 用户授权确认页的 CTA。
///
/// 本页不直接写 `app_installs`、不直接授权；包字节与确认令牌都由主机把关。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../peer/models/app_frames.dart';
import '../../services/miniapp/miniapp_install_models.dart';
import '../../services/miniapp/miniapp_install_service.dart';
import '../../services/miniapp/miniapp_launch.dart';
import '../../services/miniapp/miniapp_share_models.dart';
import '../../services/miniapp/miniapp_share_service.dart';
import 'miniapp_preview_route.dart';
import 'miniapp_share_install_confirm_screen.dart';

class MiniAppShareLandingScreen extends StatefulWidget {
  const MiniAppShareLandingScreen({
    super.key,
    required this.link,
    required this.source,
    this.service,
    this.initialResolution,
    this.installService,
    this.clientVersionReader,
    this.sharedTimeout,
  });

  final String link;
  final String source;
  final MiniAppShareService? service;
  final MiniAppShareResolution? initialResolution;
  /// 测试注入：生产留空，由服务默认读取真实 App 版本。
  final MiniAppInstallService? installService;
  final MiniAppClientVersionReader? clientVersionReader;
  final Duration? sharedTimeout;

  @override
  State<MiniAppShareLandingScreen> createState() =>
      _MiniAppShareLandingScreenState();
}

class _MiniAppShareLandingScreenState
    extends State<MiniAppShareLandingScreen> {
  late final MiniAppShareService _service;
  late final MiniAppInstallService _installService;
  late final bool _ownsService;
  String? _parseError;
  String? _localError;
  String? _installError;
  MiniAppSharedInstallResult? _installedResult;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.service == null;
    _service = widget.service ?? MiniAppShareService();
    _installService = widget.installService ??
        MiniAppInstallService(
          clientVersionReader: widget.clientVersionReader,
          sharedTimeout: widget.sharedTimeout ?? kMiniAppSharedInstallTimeout,
        );
    final parsed = MiniAppShareDeepLink.parse(widget.link);
    if (parsed == null || parsed.source != widget.source) {
      _parseError = '分享链接无效，或来源与落地页不一致';
    } else if (widget.initialResolution == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_resolve());
      });
    }
  }

  @override
  void dispose() {
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _resolve() async {
    try {
      await _service.resolve(source: widget.source, link: widget.link);
    } on MiniAppInstallException catch (error) {
      if (mounted) setState(() => _localError = _friendlyError(error));
    }
  }

  String _friendlyError(MiniAppInstallException error) {
    if (error.code == kAppErrorPayloadTooLarge) {
      return '包过大，需带外传递 / 本批不支持：${error.code}: ${error.message}';
    }
    return '${error.code}: ${error.message}';
  }

  Future<void> _prepareInstall(MiniAppShareResolution resolution) async {
    final hint = _packageHint(resolution);
    if (hint != null || _busy) {
      setState(() => _installError = hint ?? '正在准备安装');
      return;
    }
    setState(() {
      _busy = true;
      _installError = null;
    });
    try {
      final prepared = await _installService.prepareShared(
        link: widget.link,
        source: widget.source,
        packageFiles: resolution.packageFiles,
        appId: resolution.appId,
      );
      if (!mounted) return;
      final result =
          await Navigator.of(context).push<MiniAppSharedInstallResult>(
        MaterialPageRoute<MiniAppSharedInstallResult>(
          builder: (_) => MiniAppShareInstallConfirmScreen(
            service: _installService,
            prepare: prepared,
            link: widget.link,
            source: widget.source,
            packageFiles: resolution.packageFiles,
            resolution: resolution,
          ),
        ),
      );
      if (!mounted) return;
      if (result != null) {
        setState(() => _installedResult = result);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '安装完成：${result.appId} ${result.installedVersion}',
            ),
          ),
        );
      }
    } on MiniAppInstallException catch (error) {
      if (!mounted) return;
      setState(() => _installError = _friendlyError(error));
    } catch (error) {
      if (!mounted) return;
      setState(() => _installError = 'E_INPUT_INVALID: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 本批只支持链接内联或 resolve 回传的小包；大包走 pouch.write / Phase 2.5
  /// channel zip 之前，必须明确提示，不能让 CTA 静默发出空 package_files。
  String? _packageHint(MiniAppShareResolution resolution) {
    if (resolution.packageFilesError != null) {
      return resolution.packageFilesError!;
    }
    if (resolution.packageFiles.isEmpty) {
      return '包过大，需带外传递 / 本批不支持：安装包文件为空，链接未内联 pkg。'
          '${resolution.packageHint.isEmpty ? '' : ' ${resolution.packageHint}'}';
    }
    if (!resolution.pkgInLink) {
      // 主机可能因链接上限省略 pkg，但 app 帧仍可内联携带 package_files；
      // 只有既没有 pkg 又没有 package_files 才是本批明确不支持的大包路径。
      if (resolution.packageFiles.isNotEmpty) return null;
      return '包过大，需带外传递 / 本批不支持：pkg 未内联到链接，也没有 '
          'package_files；Phase 2.5 channel zip / D18 pouch.write 是后续路径。'
          '${resolution.packageHint.isEmpty ? '' : ' ${resolution.packageHint}'}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('miniapp-share-landing'),
      appBar: AppBar(title: const Text('分享落地页')),
      body: ListenableBuilder(
        listenable: _service,
        builder: (context, _) {
          final resolution = widget.initialResolution ?? _service.resolution;
          final loading = widget.initialResolution == null &&
              _service.status == MiniAppShareStatus.loading;
          final serviceError = _service.status == MiniAppShareStatus.error
              ? '${_service.errorCode}: ${_service.errorMessage}'
              : null;
          final error = _parseError ?? _localError ?? serviceError;
          if (loading) {
            return const Center(
              key: Key('miniapp-share-landing-loading'),
              child: Text('正在解析分享载荷…'),
            );
          }
          if (error != null) {
            return Center(
              key: const Key('miniapp-share-landing-error'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(error),
              ),
            );
          }
          if (resolution == null) {
            return const Center(child: Text('还没有解析结果'));
          }
          return _body(resolution);
        },
      ),
    );
  }

  Widget _body(MiniAppShareResolution resolution) {
    final policy = resolution.sourcePolicy;
    final bundle = resolution.signatureBundle;
    final diff = resolution.permissionDiffRows;
    final packageHint = _packageHint(resolution);
    final installed = _installedResult;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '来源：${resolution.source == 'group' ? 'group（群内分发）' : 'link（链接分发）'}',
            key: const Key('miniapp-share-source'),
          ),
          Text('应用：${resolution.appId} · 版本 ${resolution.version}'),
          Text('发布者：${resolution.publisherId}'),
          Text(
            '发布者 keyId：${resolution.keyId}',
            key: const Key('miniapp-share-key-id'),
          ),
          Text('package_hash：${resolution.packageHash}'),
          Text('root_hash：${resolution.rootHash}'),
          const Divider(height: 24),
          Column(
            key: const Key('miniapp-share-landing-permission-diff'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('权限差异', style: TextStyle(fontWeight: FontWeight.bold)),
              ...diff.map((item) => Text('· $item')),
            ],
          ),
          const SizedBox(height: 8),
          Text('可见范围：${_str(policy['audience'], '仅持有者 / 群成员')}'),
          Text('权限差异说明：${_str(policy['permission_difference'], '不进公开目录')}'),
          const Text('channel 提交：未开放；公开目录：未开放'),
          const Divider(height: 24),
          Text(
            resolution.firstTrust
                ? 'TOFU 首次信任：当前主机还没有 (app_id, publisher_id, key_id) pin；'
                  '只有确认安装、九步链与安装态全部成功后，commit 才会写入 '
                  '${resolution.pinCollection}。'
                : 'TOFU：已命中 ${resolution.pinCollection} 的 (app_id, publisher_id, key_id) pin；状态=${resolution.pinStatus}',
            key: const Key('miniapp-share-tofu'),
          ),
          Text('pin 元组：${resolution.pinTuple}'),
          const SizedBox(height: 8),
          const Text('签名包引用', style: TextStyle(fontWeight: FontWeight.bold)),
          Text('scope：${_str(bundle['scope'])}'),
          Text('package_path：${_str(bundle['package_path'])}'),
          Text('signature_path：${_str(bundle['signature_path'], 'signature.json')}'),
          Text('review_bundle_path：${_str(bundle['review_bundle_path'])}'),
          Text('review_bundle_hash：${_str(bundle['review_bundle_hash'])}'),
          const Divider(height: 24),
          Text('manifest 字段数：${resolution.manifest.length}'),
          Text('版本信息字段数：${resolution.versionInfo.length}'),
          Text(
            '安装包文件：${resolution.packageFiles.length} 个'
            '（${resolution.pkgInLink ? '链接内联 pkg' : '未内联'}）',
          ),
          const Text(
            '完整校验链（P2-E1-4）由主机在确认页执行；本页不直接安装、不直接授权，'
            '点击下方按钮进入确认页。',
          ),
          if (installed != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              key: const Key('miniapp-share-open-installed'),
              onPressed: () => unawaited(
                MiniAppPreviewRoute.open(
                  context,
                  MiniAppLaunch(appId: installed.appId),
                ),
              ),
              child: Text('打开已安装应用 ${installed.installedVersion}'),
            ),
          ],
          if (packageHint != null)
            Padding(
              key: const Key('miniapp-share-package-hint'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                packageHint,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_installError != null)
            Padding(
              key: const Key('miniapp-share-install-error'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                _installError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('miniapp-share-install'),
            onPressed: _busy || packageHint != null
                ? null
                : () => unawaited(_prepareInstall(resolution)),
            child: Text(_busy ? '正在准备安装…' : '安装到本机'),
          ),
          const SizedBox(height: 8),
          const Text('缺签名 / 过期 / 篡改一律拒绝，不会回退无条件信任；key 不一致走新应用安装流程。'),
        ],
      ),
    );
  }
}

String _str(Object? raw, [String fallback = '']) =>
    raw is String ? raw : fallback;
