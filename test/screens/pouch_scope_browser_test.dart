import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/store_attachment_ref.dart';
import 'package:shepaw/screens/pouch_scope_browser_screen.dart';
import 'package:shepaw/storage/group_shared_files.dart';
import 'package:shepaw/storage/local_store.dart';
import 'package:shepaw/storage/pouch_scope.dart';
import 'package:shepaw/storage/pouch_scope_label.dart';
import 'package:shepaw/storage/pouch_scope_store.dart';
import 'package:shepaw/storage/storage_folder_label.dart';
import 'package:shepaw/storage/store_protocol.dart';

class _Transport implements PouchScopeTransport {
  _Transport({this.scopeIds = const <String>[], this.entries, this.error});

  final List<String> scopeIds;
  final List<StoreEntry>? entries;
  final StoreException? error;
  final deletes = <({String scope, String path})>[];

  @override
  Future<List<String>> scopes({
    required String pouchId,
    required String prefix,
  }) async {
    final failure = error;
    if (failure != null) throw failure;
    return scopeIds;
  }

  @override
  Future<PouchFileMeta?> meta({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async =>
      null;

  @override
  Future<PouchListPage> list({
    required String pouchId,
    required PouchScope scope,
    String? prefix,
    int limit = 1000,
    String? cursor,
  }) async {
    final failure = error;
    if (failure != null) throw failure;
    return PouchListPage(entries: entries ?? const <StoreEntry>[]);
  }

  @override
  Future<Uint8List?> read({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async =>
      null;

  @override
  Future<void> write({
    required String pouchId,
    required PouchScope scope,
    required String path,
    required Uint8List bytes,
    int? expectedVersion,
  }) async {}

  @override
  Future<void> delete({
    required String pouchId,
    required PouchScope scope,
    required String path,
  }) async {
    deletes.add((scope: scope.id, path: path));
  }
}

Widget _screen(
  PouchScopeStore store, {
  PouchScope? initialScope,
  bool lockToInitialScope = false,
  String initialPath = '',
  bool Function(PouchScope scope)? scopeFilter,
  bool pickForAttachment = false,
  int maxPickCount = 9,
  Future<List<PouchScope>> Function()? scopeLoader,
  Future<PouchScopeLabel?> Function(PouchScope scope)? scopeLabelResolver,
  Future<StorageFolderLabel> Function(String name)? folderLabelResolver,
  Map<String, String> attachmentNames = const <String, String>{},
}) =>
    MaterialApp(
      // 页面文案走 l10n，测试树必须自己装上委托，否则 AppLocalizations.of
      // 拿不到值（见 pouch_scope_browser_screen 的提示词与按钮文案）。
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PouchScopeBrowserScreen(
        store: store,
        initialScope: initialScope,
        lockToInitialScope: lockToInitialScope,
        initialPath: initialPath,
        scopeFilter: scopeFilter,
        scopeLoader: scopeLoader,
        scopeLabelResolver: scopeLabelResolver,
        folderLabelResolver: folderLabelResolver,
        attachmentNames: attachmentNames,
        pickForAttachment: pickForAttachment,
        maxPickCount: maxPickCount,
      ),
    );

/// 测试用 scope 名称：按 ownerId 查表，命中才返回可读标签。
Future<PouchScopeLabel?> Function(PouchScope scope) _scopeNames(
  Map<String, String> names,
) =>
    (scope) async {
      final name = names[scope.ownerId];
      if (name == null) return null;
      return PouchScopeLabel(title: name, subtitle: scope.kind.label);
    };

/// 文件页的一条假数据：docs 下两层 + 根目录一个文件 + 一个内部占位文件。
List<StoreEntry> _fileEntries() => <StoreEntry>[
      StoreEntry(
          path: 'docs/report.pdf', size: 1200, sha256: '', mtimeMs: 3000),
      StoreEntry(path: 'note.md', size: 10, sha256: '', mtimeMs: 1000),
      StoreEntry(path: 'docs/sub/old.md', size: 5, sha256: '', mtimeMs: 500),
      StoreEntry(path: '.keep', size: 0, sha256: '', mtimeMs: 9000),
    ];

void _setViewport(WidgetTester tester, {required double w, required double h}) {
  tester.view.physicalSize = Size(w, h);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('顶层列 scope：只留能直接看文件的那些，会话不占位', (tester) async {
    // 顶层是一整页 ListView：把视口拉高，最后几组（技能/玉简）才会被 build。
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = PouchScopeStore(
      transport: _Transport(
        scopeIds: <String>[
          'agent:agent_a',
          'group:group_a',
          'group:group_a:shared',
          'group:group_a:session:s_1',
          'skill:writer',
          'slip:sl_1',
        ],
      ),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(
      store,
      scopeLabelResolver: _scopeNames(const {
        'agent_a': '阿尔法',
        'group_a': '产品群',
        'writer': '写作助手',
        'sl_1': '周记',
      }),
    ));
    await tester.pumpAndSettle();

    expect(find.text('周记'), findsOneWidget);
    expect(find.text('阿尔法'), findsOneWidget);
    expect(find.text('产品群'), findsNWidgets(2));
    expect(find.text('写作助手'), findsOneWidget);
    // 原始 scope id 不再露给用户。
    expect(find.textContaining('agent_a'), findsNothing);
    expect(find.textContaining('group_a'), findsNothing);
    expect(find.textContaining('sl_1'), findsNothing);
    // 会话不占顶层。
    expect(find.textContaining('s_1'), findsNothing);
  });

  testWidgets('从聊天直接进 scope 根：不再叠第二层导航条', (tester) async {
    _setViewport(tester, w: 500, h: 1000);
    final store = PouchScopeStore(
      transport: _Transport(entries: <StoreEntry>[
        StoreEntry(path: 'notes/a.md', size: 3, sha256: '', mtimeMs: 100),
      ]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(
      _screen(
        store,
        initialScope: PouchScope.agent('a1'),
        scopeLabelResolver: _scopeNames(const {'a1': '阿尔法'}),
      ),
    );
    await tester.pumpAndSettle();

    // 标题栏一份 scope 名、一个返回键就够了；根目录的路径栏只是重复这两样。
    expect(find.text('阿尔法'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'notes'), findsOneWidget);

    // 进了子目录面包屑和返回入口还在，能照旧回上级。
    await tester.tap(find.widgetWithText(ListTile, 'notes'));
    await tester.pumpAndSettle();
    expect(find.text('阿尔法'), findsOneWidget);
    expect(find.text('阿尔法 / notes'), findsOneWidget);
    expect(find.text('notes'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNWidgets(2));
  });

  testWidgets('工作流组头显示模板 / 实例 / 运行数量', (tester) async {
    _setViewport(tester, w: 1200, h: 3000);
    final store = PouchScopeStore(
      transport: _Transport(scopeIds: <String>[
        'flow:fl_1',
        'flow:fl_1:instance:in_1',
        'flow:fl_1:instance:in_1:run:run_1',
        'run:old_run',
      ]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(store));
    await tester.pumpAndSettle();

    expect(find.textContaining('模板 1 · 实例 1 · 运行 2'), findsOneWidget);
  });

  testWidgets('群目录与聊天附件显示可读名，不展示原始 id', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final hash = 'a' * 64;
    final store = PouchScopeStore(
      transport: _Transport(entries: <StoreEntry>[
        StoreEntry(
            path: 'group_g1/inside.md', size: 3, sha256: '', mtimeMs: 100),
        StoreEntry(path: 'chat/$hash', size: 1024, sha256: '', mtimeMs: 200),
      ]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(
      store,
      initialScope: PouchScope.files,
      lockToInitialScope: true,
      folderLabelResolver: (name) async => name == 'group_g1'
          ? const StorageFolderLabel(
              label: '产品群',
              avatar: '',
              isGroup: true,
              resolved: true,
            )
          : StorageFolderLabel.unresolved(name),
    ));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, '产品群'), findsOneWidget);
    expect(find.text('group_g1'), findsNothing);
    expect(find.widgetWithText(ListTile, '聊天附件'), findsOneWidget);

    await tester.tap(find.widgetWithText(ListTile, '产品群'));
    await tester.pumpAndSettle();
    // 面包屑同样用群名。
    expect(find.text('产品群'), findsOneWidget);
    expect(find.text('inside.md'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '聊天附件'));
    await tester.pumpAndSettle();
    // 聊天附件在袋子里只按 sha256 存：至少给出类型 + 短 hash，而不是整串 id。
    expect(find.textContaining('聊天文件'), findsOneWidget);
    expect(find.text(hash), findsNothing);
  });

  testWidgets('会话 attachments 下的 hash 用消息里的原始文件名', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final hash = 'b' * 64;
    final store = PouchScopeStore(
      transport: _Transport(entries: <StoreEntry>[
        StoreEntry(
            path: 'attachments/$hash', size: 2048, sha256: '', mtimeMs: 200),
      ]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(
      store,
      initialScope: PouchScope.agentSession('a1', 's1'),
      lockToInitialScope: true,
      initialPath: 'attachments',
      attachmentNames: <String, String>{hash: '会议截图.png'},
    ));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, '会议截图.png'), findsOneWidget);
    expect(find.text(hash), findsNothing);
  });

  testWidgets('附件原名参与列表排序，不按 hash 排', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final zHash = 'd' * 64;
    final aHash = 'e' * 64;
    final store = PouchScopeStore(
      transport: _Transport(entries: <StoreEntry>[
        StoreEntry(
            path: 'attachments/$zHash', size: 1, sha256: '', mtimeMs: 100),
        StoreEntry(
            path: 'attachments/$aHash', size: 1, sha256: '', mtimeMs: 200),
      ]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(
      store,
      initialScope: PouchScope.agentSession('a1', 's1'),
      lockToInitialScope: true,
      initialPath: 'attachments',
      attachmentNames: <String, String>{
        zHash: 'z-报告.pdf',
        aHash: 'a-会议.png',
      },
    ));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('a-会议.png')).dy,
      lessThan(tester.getTopLeft(find.text('z-报告.pdf')).dy),
    );
  });

  testWidgets('v3 搜索在当前 scope 内匹配文件名和附件原名', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final hash = 'c' * 64;
    final store = PouchScopeStore(
      transport: _Transport(entries: <StoreEntry>[
        StoreEntry(
            path: 'docs/报告.pdf', size: 1200, sha256: '', mtimeMs: 100),
        StoreEntry(
            path: 'attachments/$hash', size: 2048, sha256: '', mtimeMs: 200),
      ]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(
      store,
      initialScope: PouchScope.files,
      lockToInitialScope: true,
      attachmentNames: <String, String>{hash: '会议截图.png'},
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('pouch-search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '会议');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(
      find.byKey(ValueKey<String>('pouch-search-attachments/$hash')),
      findsOneWidget,
    );
    expect(find.text('会议截图.png'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '报告');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('报告.pdf'), findsOneWidget);
  });

  testWidgets('空 scope 说「还没有文件」，不是报错', (tester) async {
    final store = PouchScopeStore(
      transport: _Transport(entries: const <StoreEntry>[]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.groupShared('group_a')),
    );
    await tester.pumpAndSettle();

    expect(find.text('这个位置还没有文件'), findsOneWidget);
    expect(find.textContaining('acl_denied'), findsNothing);
  });

  testWidgets('读不到时给错误码，不显示成空列表', (tester) async {
    final store = PouchScopeStore(
      transport: _Transport(
        error: StoreException(StoreError.aclDenied, 'acl_denied'),
      ),
      pouchId: 'p1',
    );
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.groupShared('group_a')),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('acl_denied'), findsOneWidget);
    expect(find.text('这个位置还没有文件'), findsNothing);
  });

  testWidgets('scope 名单读不到时给错误码，固定四个分区照常显示', (tester) async {
    final store = PouchScopeStore(
      transport: _Transport(
        error: StoreException(StoreError.notPaired, 'not_paired'),
      ),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(store));
    await tester.pumpAndSettle();

    expect(find.textContaining('not_paired'), findsOneWidget);
    expect(find.text('文件'), findsOneWidget);
  });

  testWidgets('给了旧数据入口就显示 space 页的入口', (tester) async {
    _setViewport(tester, w: 800, h: 1000);
    final store = PouchScopeStore(
      transport: _Transport(),
      pouchId: 'p1',
    );
    var opened = 0;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PouchScopeBrowserScreen(
        store: store,
        onOpenLegacy: () => opened++,
      ),
    ));
    await tester.pumpAndSettle();
    final legacy = find.text('旧数据（space 目录）');
    await tester.scrollUntilVisible(
      legacy,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(legacy, findsOneWidget);
    await tester.tap(legacy);
    expect(opened, 1);
  });

  test('上传落点：子目录保持不动，scope 根按布局选约定目录', () {
    expect(
      PouchScopeBrowserScreen.uploadDirFor(PouchScope.slip('sl1'), ''),
      'files',
    );
    expect(
      PouchScopeBrowserScreen.uploadDirFor(
        PouchScope.agentSession('a1', 's1'),
        '',
      ),
      'attachments',
    );
    expect(
      PouchScopeBrowserScreen.uploadDirFor(PouchScope.agent('a1'), ''),
      'files/attachments',
    );
    expect(
      PouchScopeBrowserScreen.uploadDirFor(PouchScope.groupShared('g1'), '/'),
      '',
      reason: '群共享的 files/ 前缀由 GroupSharedFiles 加',
    );
    expect(
      PouchScopeBrowserScreen.uploadDirFor(
          PouchScope.slip('sl1'), 'files/docs'),
      'files/docs',
    );
  });

  testWidgets('群共享删文件走 GroupSharedFiles：带 files/ 前缀', (tester) async {
    final transport = _Transport(entries: <StoreEntry>[
      StoreEntry(path: 'files/a.md', size: 3, sha256: '', mtimeMs: 0),
    ]);
    final store = PouchScopeStore(transport: transport, pouchId: 'p1');
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PouchScopeBrowserScreen(
        store: store,
        initialScope: PouchScope.groupShared('g1'),
        initialPath: GroupSharedFiles.filesDir,
        sharedFiles: GroupSharedFiles(scopes: store),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('a.md'), findsOneWidget);
    // 删除不在行尾了：长按出操作菜单，删除在菜单里。
    await tester.longPress(find.widgetWithText(ListTile, 'a.md'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(transport.deletes, [
      (scope: 'group:g1:shared', path: 'files/a.md'),
    ]);
  });

  testWidgets('普通 scope 删文件：按当前目录的相对路径删', (tester) async {
    final transport = _Transport(entries: <StoreEntry>[
      StoreEntry(path: 'notes/a.md', size: 3, sha256: '', mtimeMs: 0),
    ]);
    final store = PouchScopeStore(transport: transport, pouchId: 'p1');
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PouchScopeBrowserScreen(
        store: store,
        initialScope: PouchScope.agent('a1'),
        initialPath: 'notes',
      ),
    ));
    await tester.pumpAndSettle();

    // 桌面右键也出同一个菜单。
    await tester.tap(
      find.widgetWithText(ListTile, 'a.md'),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(find.text('打开'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(transport.deletes, [
      (scope: 'agent:a1', path: 'notes/a.md'),
    ]);
  });

  testWidgets('长按出操作菜单，删除要确认，取消就不删', (tester) async {
    final transport = _Transport(entries: <StoreEntry>[
      StoreEntry(path: 'notes/a.md', size: 3, sha256: '', mtimeMs: 0),
    ]);
    final store = PouchScopeStore(transport: transport, pouchId: 'p1');
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: PouchScopeBrowserScreen(
        store: store,
        initialScope: PouchScope.agent('a1'),
        initialPath: 'notes',
      ),
    ));
    await tester.pumpAndSettle();

    // 行尾不再挂删除按钮。
    expect(find.byTooltip('删除'), findsNothing);

    await tester.longPress(find.widgetWithText(ListTile, 'a.md'));
    await tester.pumpAndSettle();
    expect(find.text('打开'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    // 确认框：取消就什么都不删。
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(transport.deletes, isEmpty);

    await tester.longPress(find.widgetWithText(ListTile, 'a.md'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    expect(transport.deletes, [
      (scope: 'agent:a1', path: 'notes/a.md'),
    ]);
  });

  testWidgets('批量操作：勾上复选框，一次删掉选中的几项', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final transport = _Transport(entries: <StoreEntry>[
      StoreEntry(path: 'a.md', size: 1, sha256: '', mtimeMs: 100),
      StoreEntry(path: 'b.md', size: 1, sha256: '', mtimeMs: 200),
      StoreEntry(path: 'docs', size: 0, sha256: '', mtimeMs: 300, kind: 'dir'),
    ]);
    final store = PouchScopeStore(transport: transport, pouchId: 'p1');
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.files, lockToInitialScope: true),
    );
    await tester.pumpAndSettle();

    // 平时没有复选框。
    expect(find.byType(Checkbox), findsNothing);

    await tester.tap(find.byTooltip('批量操作'));
    await tester.pumpAndSettle();

    // 批量操作按钮换成取消 / 删除，标题变成已选条数。
    expect(find.byTooltip('批量操作'), findsNothing);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('已选 0 项'), findsOneWidget);
    // 目录不给勾（删不掉），只有两个文件有复选框。
    expect(find.byType(Checkbox), findsNWidgets(2));

    await tester.tap(find.widgetWithText(ListTile, 'a.md'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 项'), findsOneWidget);

    // 批量模式下点行只勾不选，不会打开文件。
    await tester.tap(find.widgetWithText(ListTile, 'b.md'));
    await tester.pumpAndSettle();
    expect(find.text('已选 2 项'), findsOneWidget);

    await tester.tap(find.text('删除 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(transport.deletes, [
      (scope: 'files', path: 'a.md'),
      (scope: 'files', path: 'b.md'),
    ]);
    // 删完退出批量模式。
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byTooltip('批量操作'), findsOneWidget);
  });

  testWidgets('批量操作可以取消，复选框收起来', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final transport = _Transport(entries: <StoreEntry>[
      StoreEntry(path: 'a.md', size: 1, sha256: '', mtimeMs: 100),
      StoreEntry(path: 'b.md', size: 1, sha256: '', mtimeMs: 200),
    ]);
    final store = PouchScopeStore(transport: transport, pouchId: 'p1');
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.files, lockToInitialScope: true),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('批量操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'a.md'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 项'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(find.byType(Checkbox), findsNothing);
    expect(find.byTooltip('批量操作'), findsOneWidget);
    expect(transport.deletes, isEmpty);
    // 退出后点行又是打开文件，不是勾选。
    expect(find.text('已选 0 项'), findsNothing);
  });

  test('recentScopeFiles：新→旧，丢掉目录和点开头的文件，按 limit 截断', () {
    final entries = <StoreEntry>[
      StoreEntry(path: 'a.md', size: 1, sha256: '', mtimeMs: 100),
      StoreEntry(path: '.keep', size: 0, sha256: '', mtimeMs: 900),
      StoreEntry(path: 'docs', size: 0, sha256: '', mtimeMs: 800, kind: 'dir'),
      StoreEntry(path: 'b.md', size: 1, sha256: '', mtimeMs: 300),
      StoreEntry(path: 'c.md', size: 1, sha256: '', mtimeMs: 200),
    ];
    expect(
      recentScopeFiles(entries).map((e) => e.path).toList(),
      ['b.md', 'c.md', 'a.md'],
    );
    expect(
      recentScopeFiles(entries, limit: 2).map((e) => e.path).toList(),
      ['b.md', 'c.md'],
    );
  });

  testWidgets('文件页左栏只放位置，根目录文件夹只在右栏出现', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final store = PouchScopeStore(
      transport: _Transport(entries: _fileEntries()),
      pouchId: 'p1',
    );
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.files, lockToInitialScope: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('最近'), findsOneWidget);
    // 左栏一份、右栏面包屑一份。
    expect(find.text('全部文件'), findsNWidgets(2));
    // 左栏不再重复根目录下的文件夹。
    expect(find.text('文件夹'), findsNothing);
    expect(find.widgetWithText(ListTile, 'docs'), findsOneWidget);
  });

  testWidgets('进到子目录后，点面包屑的「全部文件」回到根目录', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final store = PouchScopeStore(
      transport: _Transport(entries: _fileEntries()),
      pouchId: 'p1',
    );
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.files, lockToInitialScope: true),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ListTile, 'docs'));
    await tester.pumpAndSettle();
    expect(find.text('docs'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'report.pdf'), findsOneWidget);

    // 面包屑在左栏之后，取最后一个「全部文件」。
    await tester.tap(find.text('全部文件').last);
    await tester.pumpAndSettle();
    expect(find.text('report.pdf'), findsNothing);
    expect(find.widgetWithText(ListTile, 'note.md'), findsOneWidget);
  });

  testWidgets('子目录里系统返回先上一级，到根目录才关页', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final store = PouchScopeStore(
      transport: _Transport(entries: _fileEntries()),
      pouchId: 'p1',
    );
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.files, lockToInitialScope: true),
    );
    await tester.pumpAndSettle();

    PopScope<Object?> popScope() =>
        tester.widget<PopScope<Object?>>(find.byType(PopScope<Object?>));
    // 根目录：返回键直接关掉整页。
    expect(popScope().canPop, isTrue);

    await tester.tap(find.widgetWithText(ListTile, 'docs'));
    await tester.pumpAndSettle();
    expect(popScope().canPop, isFalse);

    final navigator =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    // PopScope 吃掉这次返回：didPop=false 的那一路，页面留着、往上走一级。
    final popped = await navigator.maybePop();
    await tester.pumpAndSettle();

    expect(popped, isTrue, reason: '返回被 PopScope 拦下，不再往路由外面冒');
    expect(find.text('report.pdf'), findsNothing, reason: '应该往上走了一级');
    expect(find.text('全部文件'), findsNWidgets(2), reason: '整页还在，没被关掉');
    expect(popScope().canPop, isTrue);
  });

  testWidgets('系统目录换成友好名称，工具栏显示数量摘要', (tester) async {
    _setViewport(tester, w: 1400, h: 1000);
    final store = PouchScopeStore(
      transport: _Transport(entries: <StoreEntry>[
        StoreEntry(path: 'chat/a.png', size: 2048, sha256: '', mtimeMs: 600),
        StoreEntry(path: 'uploads/b.pdf', size: 4096, sha256: '', mtimeMs: 500),
        StoreEntry(path: 'note.md', size: 10, sha256: '', mtimeMs: 100),
      ]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.files, lockToInitialScope: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('聊天附件'), findsOneWidget);
    expect(find.text('我上传的'), findsOneWidget);
    expect(find.text('chat'), findsNothing);
    expect(find.text('uploads'), findsNothing);
    expect(find.text('2 个文件夹 · 1 个文件'), findsOneWidget);
  });

  testWidgets('窄屏根目录顶部有「最近」，查看全部进最近视图', (tester) async {
    _setViewport(tester, w: 500, h: 1000);
    final store = PouchScopeStore(
      transport: _Transport(entries: _fileEntries()),
      pouchId: 'p1',
    );
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.files, lockToInitialScope: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('最近'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'report.pdf'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'old.md'), findsOneWidget);

    await tester.tap(find.text('查看全部'));
    await tester.pumpAndSettle();

    expect(find.text('最近文件'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'note.md'), findsOneWidget);
    // 内部占位文件不进最近。
    expect(find.widgetWithText(ListTile, '.keep'), findsNothing);
    // 路径栏回到「全部文件」的入口还在。
    await tester.tap(find.text('文件'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'docs'), findsOneWidget);
  });

  testWidgets('最近里只剩内部文件时说「最近还没有文件」', (tester) async {
    _setViewport(tester, w: 500, h: 1000);
    final store = PouchScopeStore(
      transport: _Transport(entries: <StoreEntry>[
        StoreEntry(path: '.keep', size: 0, sha256: '', mtimeMs: 9000),
      ]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(
      _screen(store, initialScope: PouchScope.files, lockToInitialScope: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('最近还没有文件'), findsOneWidget);
    // 内部文件只是不进最近，目录里照旧列出来。
    expect(find.widgetWithText(ListTile, '.keep'), findsOneWidget);
  });

  testWidgets('按 owner 过滤时只列这个 agent 的分区', (tester) async {
    _setViewport(tester, w: 1200, h: 3000);
    final store = PouchScopeStore(
      transport: _Transport(scopeIds: <String>[
        'agent:a1',
        'agent:a2',
        'group:g1:shared',
      ]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(
      store,
      scopeLabelResolver: _scopeNames(const {
        'a1': '阿尔法',
        'a2': '贝塔',
        's1': '需求讨论',
      }),
      scopeFilter: (scope) =>
          scope.id == 'agent:a1' || scope.id.startsWith('agent:a1:'),
      // 会话 scope 由聊天页显式补进来，不然顶层会被过滤掉。
      scopeLoader: () async => <PouchScope>[
        PouchScope.agentSession('a1', 's1'),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('阿尔法'), findsOneWidget);
    expect(find.text('贝塔'), findsNothing);
    expect(find.text('共享'), findsNothing);
    expect(find.text('需求讨论'), findsOneWidget);
    expect(find.textContaining('agent:a1'), findsNothing);
  });

  testWidgets('选附件返回带三段式地址的 scoped 引用', (tester) async {
    final store = PouchScopeStore(
      transport: _Transport(entries: <StoreEntry>[
        StoreEntry(path: 'a.jpg', size: 12, sha256: '', mtimeMs: 1),
      ]),
      pouchId: 'p1',
    );
    List<StoreAttachmentRef>? picked;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
          builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    picked = await Navigator.push<List<StoreAttachmentRef>>(
                      context,
                      MaterialPageRoute<List<StoreAttachmentRef>>(
                        builder: (_) => PouchScopeBrowserScreen(
                          store: store,
                          initialScope: PouchScope.agent('a1'),
                          pickForAttachment: true,
                          maxPickCount: 2,
                        ),
                      ),
                    );
                  },
                  child: const Text('go'),
                ),
              )),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('a.jpg'), findsOneWidget);

    await tester.tap(find.text('a.jpg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认 (1)'));
    await tester.pumpAndSettle();

    expect(picked, isNotNull);
    expect(picked!.length, 1);
    expect(picked!.single.isScoped, isTrue);
    expect(picked!.single.storeUri, 'pouch://p1/agent:a1/a.jpg');
  });

  testWidgets('选附件到上限后不再增加，并给出提示', (tester) async {
    final store = PouchScopeStore(
      transport: _Transport(entries: <StoreEntry>[
        StoreEntry(path: 'a.jpg', size: 12, sha256: '', mtimeMs: 2),
        StoreEntry(path: 'b.jpg', size: 13, sha256: '', mtimeMs: 1),
      ]),
      pouchId: 'p1',
    );
    List<StoreAttachmentRef>? picked;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
          builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    picked = await Navigator.push<List<StoreAttachmentRef>>(
                      context,
                      MaterialPageRoute<List<StoreAttachmentRef>>(
                        builder: (_) => PouchScopeBrowserScreen(
                          store: store,
                          initialScope: PouchScope.agent('a1'),
                          pickForAttachment: true,
                          maxPickCount: 1,
                        ),
                      ),
                    );
                  },
                  child: const Text('go'),
                ),
              )),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('a.jpg'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('b.jpg'));
    await tester.pumpAndSettle();

    expect(find.text('确认 (1)'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.tap(find.text('确认 (1)'));
    await tester.pumpAndSettle();
    expect(picked!.length, 1);
    expect(picked!.single.storeUri, 'pouch://p1/agent:a1/a.jpg');
  });

  testWidgets('scope 名单读失败时 initialScope 仍在左栏', (tester) async {
    final store = PouchScopeStore(
      transport: _Transport(
        error: StoreException(StoreError.notPaired, 'not_paired'),
      ),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(
      store,
      initialScope: PouchScope.agent('a1'),
      scopeLabelResolver: _scopeNames(const {'a1': '阿尔法'}),
      scopeFilter: (scope) => scope.id.startsWith('agent:a1'),
    ));
    await tester.pumpAndSettle();

    // hub 返回不了 scope 名单，也不能把入口指定的私有区弄丢。
    expect(find.text('阿尔法'), findsAtLeastNWidgets(1));
  });

  testWidgets('顶层 1 跳能看到用量、回收站和快照，菜单里也能进', (tester) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = PouchScopeStore(
      transport: _Transport(scopeIds: const <String>[]),
      pouchId: 'p1',
    );
    await tester.pumpWidget(_screen(store));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pouch-menu-usage')), findsOneWidget);
    expect(find.byKey(const ValueKey('pouch-menu-recycle')), findsOneWidget);
    expect(find.byKey(const ValueKey('pouch-menu-snapshots')), findsOneWidget);
    expect(find.text('旧数据'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('pouch-bag-menu')));
    await tester.pumpAndSettle();
    expect(find.text('用量'), findsWidgets);
    expect(find.text('回收站'), findsWidgets);
    expect(find.text('备份与恢复'), findsWidgets);
  });
}
