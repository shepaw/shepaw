import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/screens/miniapps/miniapp_preview_route.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';

import 'miniapp_share_fake_host.dart';

String _pkgFor(Object? payload) =>
    base64Url.encode(utf8.encode(jsonEncode(payload)));

String _linkWithPkg(String pkg, {String source = 'group'}) =>
    'shepaw://app/com.example.todo/share?source=$source&p=abc-_1234&pkg=$pkg';

const String _nonEmptyBytes = 'YQ';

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

  test('重复 query key 一律拒绝', () {
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/share?source=group&p=abc&p=def',
      ),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/share?source=group&source=link&p=abc',
      ),
      isNull,
    );
    expect(
      MiniAppShareDeepLink.parse(
        'shepaw://app/com.example.todo/share?source=group&p=abc'
        '&pkg=${samplePackageB64()}&pkg=${samplePackageB64()}',
      ),
      isNull,
    );
  });

  test('stripMiniAppPackageQuery 只删 pkg，保留 p / source 与查询顺序', () {
    final reordered =
        'shepaw://app/com.example.todo/share?source=link'
        '&pkg=${samplePackageB64()}&p=abc-_1234';
    final stripped = stripMiniAppPackageQuery(reordered);
    expect(
      stripped,
      'shepaw://app/com.example.todo/share?source=link&p=abc-_1234',
    );
    final parsed = MiniAppShareDeepLink.parse(stripped);
    expect(parsed, isNotNull);
    expect(parsed!.packageB64, isNull);
    expect(parsed.payloadB64, 'abc-_1234');
  });

  test('pkg 文件数组必须完整：非法字节 / 路径 / 条目数 / 必备文件都拒绝', () {
    final tooMany = <Object?>[
      for (var i = 0; i < 250; i++)
        <Object?>['pages/f$i.json', _nonEmptyBytes],
      <Object?>['app.json', _nonEmptyBytes],
      <Object?>['signature.json', _nonEmptyBytes],
    ];
    final malformed = <Object?>[
      'not-an-array',
      <Object?>['app.json'],
      <Object?>[<Object?>['app.json', 42]],
      <Object?>[
        <Object?>['app.json', _nonEmptyBytes],
        <Object?>['app.json', _nonEmptyBytes],
        <Object?>['signature.json', _nonEmptyBytes],
      ],
      <Object?>[
        <Object?>['app.json', _nonEmptyBytes],
        <Object?>['signature.json', ''],
      ],
      <Object?>[
        <Object?>['app.json', _nonEmptyBytes],
        <Object?>['signature.json', 'abc%2F'],
      ],
      <Object?>[
        <Object?>['app.json', _nonEmptyBytes],
        <Object?>['signature.json', _nonEmptyBytes],
        <Object?>['../evil.json', _nonEmptyBytes],
      ],
      <Object?>[
        <Object?>['app.json', _nonEmptyBytes],
        <Object?>['pages/home.json', _nonEmptyBytes],
      ],
      tooMany,
    ];
    for (final payload in malformed) {
      expect(
        MiniAppShareDeepLink.parse(_linkWithPkg(_pkgFor(payload))),
        isNull,
        reason: 'payload=${payload.runtimeType}',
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
