import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/l10n/app_localizations.dart';
import 'package:shepaw/models/jade_slip.dart';
import 'package:shepaw/widgets/agent_list_avatar.dart';
import 'package:shepaw/widgets/jade_slip_flow_binding.dart';

/// 预设表单的「回显」判断：保存途中的旧绑定不抢走输入，父页面确认之后
/// 外部退回到以前见过的某一版也要照常采纳。
void main() {
  const a = JadeSlipFlowBinding(
    scope: 'lib',
    name: '发布流程',
    inputs: {'goal': 'A'},
  );

  Widget host(JadeSlipFlowBinding binding,
          ValueChanged<JadeSlipFlowBinding> onChanged) =>
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('zh'),
        home: Scaffold(
          body: JadeSlipFlowBindingForm(
            binding: binding,
            inputNames: const ['goal'],
            onChanged: onChanged,
          ),
        ),
      );

  String goalText(WidgetTester tester) => tester
      .widget<TextField>(find.byKey(const ValueKey('slip-flow-input-goal')))
      .controller!
      .text;

  testWidgets('保存途中的旧绑定是回显；确认后外部退回旧版要采纳', (tester) async {
    JadeSlipFlowBinding? emitted;
    await tester.pumpWidget(host(a, (b) => emitted = b));
    expect(goalText(tester), 'A');

    await tester.enterText(
        find.byKey(const ValueKey('slip-flow-input-goal')), 'B');
    await tester.pump();
    expect(emitted?.inputs['goal'], 'B');

    // 父页面保存途中用旧绑定 A 重建：是回显，不抢走正在输入的 B。
    await tester.pumpWidget(host(a, (b) => emitted = b));
    expect(goalText(tester), 'B');

    // 父页面确认收到 B。
    await tester.pumpWidget(host(emitted!, (b) => emitted = b));
    expect(goalText(tester), 'B');

    // 另一台设备 / 主机回写把绑定退回到 A：外部改动，必须采纳。
    await tester.pumpWidget(host(a, (b) => emitted = b));
    expect(goalText(tester), 'A');
  });

  testWidgets('角色行点开是 Agent 选择，选中后写入绑定', (tester) async {
    String? askedRole;
    String? askedCurrent;
    JadeSlipFlowBinding? emitted;
    const binding = JadeSlipFlowBinding(
      scope: 'lib',
      name: '发布流程',
      bindings: {'coder': 'agent-7'},
    );
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: JadeSlipFlowBindingForm(
          binding: binding,
          roles: const ['coder'],
          rolesResolved: true,
          agentLabel: (id) => id == 'agent-9' ? '审阅' : id,
          onPickRole: (role, current) async {
            askedRole = role;
            askedCurrent = current;
            return 'agent-9';
          },
          onChanged: (next) => emitted = next,
        ),
      ),
    ));

    expect(find.text('角色绑定'), findsOneWidget);
    expect(find.text('发布流程'), findsNothing);
    expect(find.text('agent-7'), findsOneWidget);
    expect(
      tester.widget<AgentListAvatar>(
          find.byKey(const ValueKey('slip-flow-role-avatar-coder'))),
      isA<AgentListAvatar>().having((avatar) => avatar.name, 'name', 'agent-7'),
    );
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.byKey(const ValueKey('slip-flow-role-coder')));
    await tester.pump();
    expect(askedRole, 'coder');
    expect(askedCurrent, 'agent-7');
    expect(emitted?.bindings['coder'], 'agent-9');

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: JadeSlipFlowBindingForm(
          binding: emitted!,
          roles: const ['coder'],
          rolesResolved: true,
          agentFace: (id) => id == 'agent-9'
              ? const JadeSlipFlowAgentFace(name: '审阅', avatar: 'face')
              : JadeSlipFlowAgentFace(name: id),
          onPickRole: (role, current) async => 'should-not-pick',
          onChanged: (next) => emitted = next,
        ),
      ),
    ));
    expect(find.text('审阅'), findsOneWidget);
    expect(
      tester.widget<AgentListAvatar>(
          find.byKey(const ValueKey('slip-flow-role-avatar-coder'))),
      isA<AgentListAvatar>()
          .having((avatar) => avatar.name, 'name', '审阅')
          .having((avatar) => avatar.avatar, 'avatar', 'face'),
    );

    await tester.tap(find.byKey(const ValueKey('slip-flow-role-clear-coder')));
    await tester.pump();
    expect(emitted?.bindings.containsKey('coder'), isFalse);
  });

  testWidgets('节点没有使用角色时不出现角色绑定，旧绑定键也不补回来', (tester) async {
    const binding = JadeSlipFlowBinding(
      scope: 'lib',
      name: '发布流程',
      inputs: {'goal': '写完'},
      bindings: {'coder': 'agent-7', 'reviewer': 'agent-8'},
    );
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: JadeSlipFlowBindingForm(
          binding: binding,
          inputNames: const ['goal'],
          roles: const [],
          rolesResolved: true,
          onChanged: (_) {},
        ),
      ),
    ));

    expect(find.text('角色绑定'), findsNothing);
    expect(find.byKey(const ValueKey('slip-flow-role-coder')), findsNothing);
    expect(find.byKey(const ValueKey('slip-flow-role-reviewer')), findsNothing);
    expect(find.byKey(const ValueKey('slip-flow-input-goal')), findsOneWidget);
  });

  testWidgets('定义还没取到时，已保存的角色绑定仍可点开重选', (tester) async {
    String? asked;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('zh'),
      home: Scaffold(
        body: JadeSlipFlowBindingForm(
          binding: const JadeSlipFlowBinding(
            scope: 'lib',
            name: '发布流程',
            bindings: {'coder': 'agent-7'},
          ),
          onPickRole: (role, _) async {
            asked = role;
            return null;
          },
          onChanged: (_) {},
        ),
      ),
    ));

    expect(find.byKey(const ValueKey('slip-flow-role-coder')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('slip-flow-role-coder')));
    await tester.pump();
    expect(asked, 'coder');
  });
}
