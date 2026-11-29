import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/miniapp/miniapp_launch.dart';

void main() {
  test('解析草稿预览深链', () {
    final launch = MiniAppDeepLink.parse(
      'shepaw://app/com.example.todo/preview?draft=draft-1',
    );
    expect(launch, isNotNull);
    expect(launch!.appId, 'com.example.todo');
    expect(launch.draftId, 'draft-1');
    expect(launch.page, 'home');
    expect(launch.isPreview, true);
  });

  test('workspace 预览带 session', () {
    final launch = MiniAppDeepLink.parse(
      'shepaw://app/com.example.todo/preview?source=workspace&session=psess-1&page=detail',
    );
    expect(launch, isNotNull);
    expect(launch!.workspace, true);
    expect(launch.sessionId, 'psess-1');
    expect(launch.page, 'detail');
    expect(launch.isPreview, true);
  });

  test('普通打开不带 draft', () {
    final launch = MiniAppDeepLink.parse('shepaw://app/com.example.todo');
    expect(launch, isNotNull);
    expect(launch!.draftId, isNull);
    expect(launch.isPreview, false);
  });

  test('preview 路径即使没有 draft 也算预览', () {
    final launch = MiniAppDeepLink.parse(
      'shepaw://app/com.example.todo/preview',
    );
    expect(launch, isNotNull);
    expect(launch!.draftId, isNull);
    expect(launch.isPreview, true);
  });

  test('非应用深链返回 null', () {
    expect(MiniAppDeepLink.parse('https://example.com/app/x/preview'), isNull);
    expect(MiniAppDeepLink.parse('shepaw://peer/pair?x=1'), isNull);
    expect(MiniAppDeepLink.parse('not a uri'), isNull);
  });
}
