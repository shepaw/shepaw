import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/screens/miniapps/miniapp_preview_route.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';

import 'miniapp_share_fake_host.dart';

String _pkgFor(Object? payload) =>
    base64Url.encode(utf8.encode(jsonEncode(payload)));

String _linkWithPkg(String pkg, {String source = 'group'}) =>
    'shepaw://app/com.example.todo/share?source=$source&p=abc-_1234&pkg=$pkg';

void main() {
  test('解析 group/link 分享二维码文本', () {
    final link = MiniAppShareDeepLink.parse(
      'shepaw://app/com.example.todo/share?source=group&p=abc-_1234',
    );
    expect(link, isNotNull);
    expect(link!.appId, 'com.example.todo');
    expect(link.source, 'group');
    expect(link.payloadB64, 'abc-_1234');
    expect(link.raw, contains('source=group'));
    expect(link.packageB64, isNull);
    expect(link.packageFiles, isEmpty);
  });

  test('拒绝 self / channel / 错误路径 / 标准 base64 字符', () {
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/share?source=self&p=abc',
      ),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/share?source=channel&p=abc',
      ),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/preview?source=link&p=abc',
      ),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        'https://app/com.example.todo/share?source=link&p=abc',
      ),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/share?source=link',
      ),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/share?source=link&p=abc+def',
      ),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/share?source=link&p=abc&x=1',
      ),
      isNull,
    );
  });

  test('接受 p 之后的 pkg，并解码成 [rel, b64url] 文件数组', () {
    final link = MiniAppShareDeepLink.parse(shareLinkWithPackageFor('group'));
    expect(link, isNotNull);
    expect(link!.appId, 'com.example.todo');
    expect(link.source, 'group');
    expect(link.payloadB64, 'abc-_1234');
    expect(link.packageB64, samplePackageB64());
    expect(link.packageFiles, samplePackageFiles);
    expect(link.hasInlinePackage, isTrue);
  });

  test('pkg 按 key 解析，放在 p 之前也能读；未知 key 仍拒绝', () {
    final reordered =
        'shepaw://app/com.example.todo/share?source=link'
        '&pkg=${samplePackageB64()}&p=abc-_1234';
    final parsed = MiniAppShareDeepLink.parse(reordered);
    expect(parsed, isNotNull);
    expect(parsed!.packageFiles, samplePackageFiles);
    expect(
      MiniAppShareDeepLink.parse(
        '${shareLinkWithPackageFor('link')}&x=1',
      ),
      isNull,
    );
  });

  test('畸形 pkg 与百分号编码一律拒绝，不把坏数组交给主机', () {
    final malformed = <Object?>[
      'not-an-array',
      <Object?>['app.json'],
      <Object?>[<Object?>['app.json', 42]],
      <Object?>[
        <Object?>['app.json', 'abc'],
        <Object?>['app.json', 'def'],
      ],
      <Object?>[
        <Object?>['app.json', 'abc%2F'],
      ],
    ];
    for (final payload in malformed) {
      expect(
        MiniAppShareDeepLink.parse(_linkWithPkg(_pkgFor(payload))),
        isNull,
        reason: 'payload=$payload',
      );
    }
    expect(
      MiniAppShareDeepLink.parse(_linkWithPkg('abc+def')),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        _linkWithPkg(Uri.encodeComponent(samplePackageB64())),
      ),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/share?source=group&p=abc&pkg=',
      ),
      isNull,
    );
  });

  test('分享深链先走落地页路由，预览深链仍走宿主壳', () {
    final shareRoute = MiniAppPreviewRoute.routeFor(
      'shepaw://app/com.example.todo/share?source=link&p=abc-_1234',
    );
    expect(shareRoute, isNotNull);
    expect(shareRoute!.settings.name, MiniAppPreviewRoute.shareKey);

    final previewRoute = MiniAppPreviewRoute.routeFor(
      'shepaw://app/com.example.todo/preview?draft=draft_1',
    );
    expect(previewRoute, isNotNull);
    expect(previewRoute!.settings.name, MiniAppPreviewRoute.key);
  });
}
