/// 分享二维码扫描页：复用项目已有的 `QrScannerView`，不新增依赖。
library;

import 'package:flutter/material.dart';

import '../../widgets/qr_scanner_view.dart';

class MiniAppShareScanScreen extends StatelessWidget {
  const MiniAppShareScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return QrScannerView(
      title: '扫描分享二维码',
      hint: '对准作者展示的 shepaw://app/.../share 二维码',
      unsupportedBody: const Text(
        '桌面端没有摄像头，请回到上一页粘贴分享链接，或用手机扫码。',
      ),
      onPayload: (raw) async {
        Navigator.of(context).pop(raw);
        return QrScannerOutcome.consumed;
      },
    );
  }
}
