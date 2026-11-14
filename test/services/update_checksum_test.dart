import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shepaw/services/update_checksum.dart';

import 'update_test_helpers.dart';

void main() {
  group('UpdateChecksum v2（不再跳过缺 checksum）', () {
    test('skipWhenMissing 恒为 false，缺 checksum / 空串一律拒绝', () {
      expect(UpdateChecksum.skipWhenMissing, isFalse);
      expect(UpdateChecksum.parseExpectedHex(null), isNull);
      expect(UpdateChecksum.parseExpectedHex(''), isNull);
      expect(UpdateChecksum.matchesBytes([1, 2, 3], null), isFalse);
      expect(UpdateChecksum.matchesBytes([1, 2, 3], ''), isFalse);
    });

    test('非 sha256: 前缀 / 非 64 hex / 裸 hex 一律拒绝', () {
      expect(UpdateChecksum.parseExpectedHex('md5:${'a' * 64}'), isNull);
      expect(UpdateChecksum.parseExpectedHex('sha256:abc'), isNull);
      expect(UpdateChecksum.parseExpectedHex('sha256:${'z' * 64}'), isNull);
      expect(UpdateChecksum.parseExpectedHex('a' * 64), isNull);
      expect(UpdateChecksum.matchesBytes([1], 'not-a-hash'), isFalse);
      expect(
        () => UpdateChecksum.requireValidChecksum('md5:abc'),
        throwsA(isA<Exception>()),
      );
    });

    test('小写 sha256: 前缀 + 64 hex 通过；大写前缀、含空白一律拒绝', () {
      const hex =
          '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824';
      expect(
        UpdateChecksum.matchesBytes('hello'.codeUnits, 'sha256:$hex'),
        isTrue,
      );
      // hex 本身大小写不敏感（Python / Rust 同口径），但前缀必须小写。
      expect(
        UpdateChecksum.matchesBytes(
            'hello'.codeUnits, 'sha256:${hex.toUpperCase()}'),
        isTrue,
      );
      expect(
        UpdateChecksum.matchesBytes(
            'hello'.codeUnits, 'SHA256:${hex.toUpperCase()}'),
        isFalse,
      );
      expect(
        UpdateChecksum.matchesBytes('hello'.codeUnits, 'sha256:${'0' * 64}'),
        isFalse,
      );
      // v2 契约：checksum 进签名载荷，任何首尾空白（尤其 \n，Dart RegExp 的
      // `$` 会匹配换行之前）都必须拒绝，不能靠 trim 放宽。
      expect(UpdateChecksum.parseExpectedHex('sha256:$hex\n'), isNull);
      expect(UpdateChecksum.parseExpectedHex(' sha256:$hex'), isNull);
      expect(UpdateChecksum.parseExpectedHex('sha256:$hex '), isNull);
      expect(UpdateChecksum.parseExpectedHex('sha 256:$hex'), isNull);
      expect(
        UpdateChecksum.matchesBytes('hello'.codeUnits, 'sha256:$hex\n'),
        isFalse,
      );
    });

    test('matchesFileWithSize 同时比对长度与哈希', () async {
      final dir = await Directory.systemTemp.createTemp('shepaw-checksum-');
      addTearDown(() => dir.delete(recursive: true));
      final bytes = utf8.encode('secure update payload');
      final file = File('${dir.path}/payload.apk');
      await file.writeAsBytes(bytes);
      final hex = sha256.convert(bytes).toString();
      final checksum = 'sha256:$hex';

      expect(
        await UpdateChecksum.matchesFileWithSize(file, bytes.length, checksum),
        isTrue,
      );
      expect(
        await UpdateChecksum.matchesFileWithSize(
            file, bytes.length + 1, checksum),
        isFalse,
      );
      expect(
        await UpdateChecksum.matchesFileWithSize(
            file, bytes.length, testChecksum),
        isFalse,
      );
      expect(
        await UpdateChecksum.matchesFileWithSize(file, bytes.length, null),
        isFalse,
      );
      expect(
        await UpdateChecksum.matchesFileWithSize(
            File('${dir.path}/missing.apk'), bytes.length, checksum),
        isFalse,
      );
      expect(await UpdateChecksum.matchesFile(file, checksum), isTrue);
    });
  });
}
