/// 作者侧分享结果：二维码文本、链接、来源与权限差异、TOFU 提示。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/miniapp/miniapp_share_models.dart';

class MiniAppShareInviteScreen extends StatelessWidget {
  const MiniAppShareInviteScreen({super.key, required this.invite});

  final MiniAppShareInvite invite;

  @override
  Widget build(BuildContext context) {
    final policy = invite.sourcePolicy;
    final tofu = invite.tofu;
    return Scaffold(
      key: const Key('miniapp-share-invite'),
      appBar: AppBar(title: const Text('分享已发布版本')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: QrImageView(
                data: invite.qrText,
                version: QrVersions.auto,
                size: 200,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            const Text('二维码文本 / 分享链接', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            SelectableText(invite.link, key: const Key('miniapp-share-link-text')),
            const SizedBox(height: 12),
            Row(
              children: [
                ElevatedButton.icon(
                  key: const Key('miniapp-share-copy'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: invite.link));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('分享链接已复制')),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy),
                  label: const Text('复制链接'),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  key: const Key('miniapp-share-system'),
                  onPressed: () => Share.share(
                    invite.link,
                    subject: 'Shepaw 应用分享：${invite.appId} ${invite.version}',
                  ),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('系统分享'),
                ),
              ],
            ),
            const Divider(height: 28),
            Text('来源：${invite.source == 'group' ? 'group（群内分发）' : 'link（链接分发）'}'),
            Text('应用：${invite.appId} · 版本 ${invite.version}'),
            Text('发布者：${invite.publisherId} · keyId ${invite.keyId}'),
            Text('package_hash：${invite.packageHash}'),
            Text('有效期：${DateTime.fromMillisecondsSinceEpoch(invite.expiresAt).toLocal()}'),
            const SizedBox(height: 8),
            Text('权限差异：${_str(policy['permission_difference'], '链接 / 群分发不进公开目录')}'),
            Text('可见范围：${_str(policy['audience'], '仅持有者 / 群成员')}'),
            const Text('channel 提交：未开放；公开目录：未开放'),
            const SizedBox(height: 8),
            Text(
              'TOFU：第二用户确认安装、九步链与安装态全部成功后，commit '
              '才会在 ${_str(tofu['pin_collection'], 'app_share_pins')} 写入 pin；'
              '后续版本 key 不一致会走新应用安装流程。',
            ),
            const SizedBox(height: 8),
            if (invite.packageFilesError != null)
              Text(
                invite.packageFilesError!,
                key: const Key('miniapp-share-invite-package-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const Text('仅 E1-1 app.publish 已冻结签名版本可分享；self 本机自装草稿不可分享。'),
            Text(
              invite.pkgInLink
                  ? '安装包已内联 pkg（${invite.packageFiles.length} 个文件）；第二用户可直接进入安装确认页。'
                  : (invite.packageFiles.isNotEmpty
                      ? '包字节未内联到链接，但主机返回了 package_files'
                        '（${invite.packageFiles.length} 个）；第二用户仍可在确认页内联安装。'
                      : '安装包未内联 pkg：本批需要带外传递；'
                        '${invite.packageHint.isEmpty ? '暂不能完成第二用户安装。' : invite.packageHint}'),
              key: const Key('miniapp-share-invite-package-hint'),
            ),
            const Text('本页不安装、不授权；第二用户点链接进入 P2-E1-4 完整校验与授权确认页。'),
          ],
        ),
      ),
    );
  }
}

String _str(Object? raw, [String fallback = '']) =>
    raw is String ? raw : fallback;
