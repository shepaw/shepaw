import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/screens/miniapps/miniapp_preview_route.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';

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
