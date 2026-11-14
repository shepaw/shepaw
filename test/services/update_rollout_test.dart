import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shepaw/services/update_service.dart';

/// R3#11 跨端契约夹具：三端必须都是
/// `sha256(UTF8(installId))` 前 4 字节按大端 u32 解释后 `% 100`。
/// Dart 侧算法锁定在此，不改成前 8 字节 u64 / 小端 / hex 取模。
void main() {
  test('固定输入锁死分桶数值（4 字节大端 u32）', () {
    const installId = 'rollout-contract-device';
    final digest = sha256.convert(utf8.encode(installId)).bytes;
    // 独立展开，防止测试跟着实现一起错。
    final u32 = (digest[0] << 24) |
        (digest[1] << 16) |
        (digest[2] << 8) |
        digest[3];
    expect(digest.sublist(0, 4), <int>[0x89, 0x86, 0x04, 0x88]);
    expect(u32, 2307261576);
    expect(u32 % 100, 76);
    expect(UpdateService.rolloutBucket(installId), 76);

    // 前 8 字节 u64 口径会得到 64（Python 侧独立核对），用 BigInt 避免
    // Dart 64 位 int 左移溢出；这个断言把 4 字节宽度锁死。
    final u64 = BigInt.parse(
      digest
          .sublist(0, 8)
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join(),
      radix: 16,
    );
    expect((u64 % BigInt.from(100)).toInt(), 64);
    expect(UpdateService.rolloutBucket(installId), isNot(64));
  });

  test('第二、第三个夹具覆盖不同输入与确定性', () {
    expect(UpdateService.rolloutBucket('test-install-id'), 76);
    expect(UpdateService.rolloutBucket('device-0'), 22);
    expect(
      UpdateService.rolloutBucket('device-0'),
      UpdateService.rolloutBucket('device-0'),
    );
    expect(UpdateService.rolloutBucket(''), isIn(List<int>.generate(100, (i) => i)));
  });
}
