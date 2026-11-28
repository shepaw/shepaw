import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/storage/pouch_scope.dart';

void main() {
  test('v4 裸根、一级根、二级子 scope 与应用沙箱往返解析', () {
    const cases = <String>[
      'system',
      'files',
      'group:g1',
      'group:g1:session:s1',
      'agent:a1',
      'agent:a1:session:s2',
      'flow:in_0123456789abcdef',
      'app:com.shepaw.slip',
      'app:com.shepaw.instruction',
      'app:com.shepaw.skill',
      'app:com.shepaw.flow',
      'app:com.example.my-app_2',
      'custom_domain:item-1',
      'custom_domain:item-1:sub:part_2',
    ];
    for (final raw in cases) {
      final scope = PouchScope.parse(raw);
      expect(scope.format(), raw);
      expect(scope.id, raw);
    }
  });

  test('隔离原语、domain、ownerId 与 parentId 与 Rust v4 内核一致', () {
    expect(PouchScope.system.isolation, PouchIsolation.system);
    expect(PouchScope.files.isolation, PouchIsolation.shared);

    final group = PouchScope.group('g1');
    expect(group.isolation, PouchIsolation.workspace);
    expect(group.domain, 'group');
    expect(group.ownerId, 'g1');
    expect(group.parentId, isNull);

    final gSess = PouchScope.groupSession('g1', 's1');
    expect(gSess.isolation, PouchIsolation.workspace);
    expect(gSess.domain, 'session');
    expect(gSess.ownerId, 's1');
    expect(gSess.rootDomain, 'group');
    expect(gSess.rootId, 'g1');
    expect(gSess.parentId, 'group:g1');
    expect(gSess.isSession, isTrue);

    final app = PouchScope.app('com.example.notes');
    expect(app.isolation, PouchIsolation.sandbox);
    expect(app.domain, 'app');
    expect(app.ownerId, 'com.example.notes');
    expect(app.family, PouchScopeFamily.app);
  });

  test('非法形态、超深(>2层)、非法 app_id 与超长 scope 一律拒绝', () {
    const bad = <String>[
      '',
      'pouch',
      'public',
      'system:extra',
      'files:extra',
      'group:',
      'group:g1:shared',
      'group:g1:session:s1:task:t1',
      'flow:fl_1:instance:in_1:run:run_1',
      'app:singlelabel',
      'app:com.example.notes:sub:x',
      'BadUpper:id1',
      'group:g+bad',
      ' group:g1',
      'group:g1 ',
    ];
    for (final raw in bad) {
      expect(PouchScope.tryParse(raw), isNull, reason: 'should reject $raw');
      expect(() => PouchScope.parse(raw), throwsFormatException);
    }
    final tooLong = 'group:${'a' * 200}';
    expect(PouchScope.tryParse(tooLong), isNull);
  });

  test('buildFlowRunScope 兼容 v4 flow:<iid> 与历史三段式归一化', () {
    expect(
      PouchScope.buildFlowRunScope('flow:in_abcd', 'run_1234'),
      'flow:in_abcd',
    );
    expect(
      PouchScope.buildFlowRunScope('flow:fl_1:instance:in_abcd', 'run_1234'),
      'flow:in_abcd',
    );
    expect(PouchScope.buildFlowRunScope('', 'run_1'), isNull);
  });

  test('分组：固定分区(files, system)在前，其余按家族与 id 排序', () {
    final grouped = groupPouchScopes(<PouchScope>[
      PouchScope.system,
      PouchScope.files,
      PouchScope.group('g2'),
      PouchScope.group('g1'),
      PouchScope.agent('a1'),
      PouchScope.slipApp,
      PouchScope.of('plugin', 'p1'),
    ]);
    expect(
      grouped.map((g) => g.family).toList(),
      [
        PouchScopeFamily.fixed,
        PouchScopeFamily.group,
        PouchScopeFamily.agent,
        PouchScopeFamily.app,
        PouchScopeFamily.other,
      ],
    );
    expect(grouped.first.scopes.map((s) => s.id), ['files', 'system']);
    expect(grouped[1].scopes.map((s) => s.id), ['group:g1', 'group:g2']);
  });
}
