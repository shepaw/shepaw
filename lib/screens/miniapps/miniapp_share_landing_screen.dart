/// 第二用户落地页：解析载荷后展示 manifest / 版本信息 / 签名包引用 / pin 判定。
///
/// 不调用 install.commit，不写 `app_installs`；完整安装链是 P2-E1-4。
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/miniapp/miniapp_install_service.dart';
import '../../services/miniapp/miniapp_launch.dart';
import '../../services/miniapp/miniapp_share_models.dart';
import '../../services/miniapp/miniapp_share_service.dart';

class MiniAppShareLandingScreen extends StatefulWidget {
  const MiniAppShareLandingScreen({
    super.key,
    required this.link,
    required this.source,
    this.service,
    this.initialResolution,
  });

  final String link;
  final String source;
  final MiniAppShareService? service;
  final MiniAppShareResolution? initialResolution;

  @override
  State<MiniAppShareLandingScreen> createState() =>
      _MiniAppShareLandingScreenState();
}

class _MiniAppShareLandingScreenState
    extends State<MiniAppShareLandingScreen> {
  late final MiniAppShareService _service;
  late final bool _ownsService;
  String? _parseError;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.service == null;
    _service = widget.service ?? MiniAppShareService();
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
      if (mounted) {
        setState(() => _localError = '${error.code}: ${error.message}');
      }
    }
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
    final diff = resolution.permissionDiff.isEmpty
        ? const <Object?>['无权限差异（以 manifest 声明为准）']
        : resolution.permissionDiff;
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
          const Text('权限差异', style: TextStyle(fontWeight: FontWeight.bold)),
          ...diff.map((item) => Text('· $item')),
          const SizedBox(height: 8),
          Text('可见范围：${_str(policy['audience'], '仅持有者 / 群成员')}'),
          Text('权限差异说明：${_str(policy['permission_difference'], '不进公开目录')}'),
          Text('channel 提交：未开放；公开目录：未开放'),
          const Divider(height: 24),
          Text(
            resolution.firstTrust
                ? 'TOFU 首次信任：主机已按 (app_id, publisher_id, key_id) 写入 ${resolution.pinCollection}；pin=${resolution.pinId}'
                : 'TOFU：已命中 ${resolution.pinCollection} 的 (app_id, publisher_id, key_id) pin；状态=${resolution.pinStatus}',
            key: const Key('miniapp-share-tofu'),
          ),
          Text('pin 记录：${resolution.pinTuple}'),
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
          Text('安装状态：${_str(resolution.install['deferred_to'], 'P2-E1-4')} 接手；本页不安装、不授权。'),
          const SizedBox(height: 8),
          const Text('缺签名 / 过期 / 篡改一律拒绝，不会回退无条件信任；key 不一致走新应用安装流程。'),
        ],
      ),
    );
  }
}

String _str(Object? raw, [String fallback = '']) =>
    raw is String ? raw : fallback;
