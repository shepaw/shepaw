import 'dart:io';

import 'package:crypto/crypto.dart';

import '../models/update_model.dart';

/// 校验更新包完整性。清单里的 `checksum` 必须是 `sha256:<64hex>`。
///
/// v2 契约：缺 checksum / 算法前缀不对 / 非 64 hex 一律拒绝，
/// 不再有「缺校验和视为通过」的兼容后门。
class UpdateChecksum {
  /// 兼容旧调用点的常量：v2 起恒为 false。
  static bool get skipWhenMissing => false;

  /// 严格解析 `sha256:<64 hex>`；裸 hex、`md5:`、大写前缀、空串、
  /// 任何首尾空白（尤其 `\n`，Dart 正则的 `$` 会匹配换行之前）一律返回 null。
  ///
  /// 不做 trim / 不做整体大小写归一化：v2 契约的前缀是小写 `sha256:`，
  /// 且 checksum 进签名载荷，宽松解析等于给「看起来合法」的输入开口子。
  static String? parseExpectedHex(String? checksum) {
    if (checksum == null) return null;
    if (!checksum.startsWith('sha256:')) return null;
    final hex = checksum.substring('sha256:'.length);
    if (hex.length != 64) return null;
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hex)) return null;
    return hex.toLowerCase();
  }

  /// 下载前强制检查清单里的 checksum 格式；不合法抛 [UpdateRejected]。
  static void requireValidChecksum(String? checksum) {
    if (parseExpectedHex(checksum) == null) {
      throw UpdateRejected(
        UpdateRejectionReason.checksum,
        '更新清单缺少合法的 sha256:<64hex> checksum: $checksum',
      );
    }
  }

  static String hexOf(Digest digest) => digest.toString();

  static bool matchesBytes(List<int> bytes, String? checksum) {
    final expected = parseExpectedHex(checksum);
    if (expected == null) return false;
    return hexOf(sha256.convert(bytes)) == expected;
  }

  static Future<bool> matchesFile(File file, String? checksum) async {
    final expected = parseExpectedHex(checksum);
    if (expected == null) return false;
    if (!await file.exists()) return false;
    final digest = await sha256.bind(file.openRead()).single;
    return hexOf(digest) == expected;
  }

  /// 同时比对长度与哈希，供下载完成 / 安装前重校验使用。
  ///
  /// [expectedSize] 为 null 时只校验哈希（清单 v2 里 fileSize 是必填，
  /// 这里保留容错以兼容旧 pending 记录）。
  static Future<bool> matchesFileWithSize(
    File file,
    int? expectedSize,
    String? checksum,
  ) async {
    final expected = parseExpectedHex(checksum);
    if (expected == null) return false;
    if (!await file.exists()) return false;
    if (expectedSize != null && await file.length() != expectedSize) {
      return false;
    }
    final digest = await sha256.bind(file.openRead()).single;
    return hexOf(digest) == expected;
  }
}
