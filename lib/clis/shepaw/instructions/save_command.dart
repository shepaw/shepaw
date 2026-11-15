import '../../cli_base.dart';
import '../../../services/instruction_set_service.dart';
import 'instructions_namespace.dart';

/// `shepaw instructions save --name <name> --content <text> [--desc <text>]`
/// `[--agent <agent_id> | --public]`
///
/// 默认不指定 Agent（公共），所有 Agent 可见可用。传 `--agent` 后只有该
/// Agent 能看到和使用，`instructions run` 也会路由给它执行。
///
/// 若同名指令已存在则转为更新（受权限约束：仅用户 / She / 指定 Agent）。
class SaveInstructionCommand extends CliCommand {
  final _service = InstructionSetService.instance;

  @override
  String get name => 'save';

  @override
  String get description =>
      'Save a reusable task instruction. By default it is public (all agents '
      'can see and run it); pass --agent <id> to make it private to that '
      'agent. Call this when the user asks you to save/summarize a task as an '
      'instruction.';

  @override
  String get usage =>
      'shepaw instructions save --name "quarterly report" '
      '--content "Summarize Q2 sales, top 3 wins and risks" [--desc "..."] '
      '[--agent <agent_id> | --public]';

  @override
  Future<Map<String, dynamic>> execute(Map<String, String> flags) async {
    final name = flags['name']?.trim() ?? '';
    final content = flags['content']?.trim() ?? '';
    if (name.isEmpty) {
      return {'error': 'Missing --name. Usage: $usage'};
    }
    if (content.isEmpty) {
      return {'error': 'Missing --content. Usage: $usage'};
    }

    final requestedAgent = flags['agent']?.trim() ?? '';
    final wantsPublic = flags.containsKey('public');
    if (wantsPublic && requestedAgent.isNotEmpty) {
      return {'error': 'Use either --agent or --public, not both.'};
    }

    final existing = await _service.getByName(name);
    if (existing != null) {
      final denied = await instructionManageError(existing);
      if (denied != null) return {'error': denied};
      // 两个都没传就保持原可见性；--public 清空，--agent 改指定 Agent。
      String? nextOwner;
      if (wantsPublic) {
        nextOwner = '';
      } else if (requestedAgent.isNotEmpty) {
        nextOwner = requestedAgent;
      }
      final updated = await _service.update(
        id: existing.id,
        description: flags['desc'],
        content: content,
        ownerAgentId: nextOwner,
        ownerAgentName: nextOwner == null
            ? null
            : await instructionOwnerName(nextOwner),
      );
      return {
        'success': true,
        'action': 'updated',
        'id': updated.id,
        'name': updated.name,
        'owner_agent_id': updated.ownerAgentId,
        'owner_agent_name': updated.ownerAgentName,
        'visibility': updated.isPublic ? 'public' : 'private',
        'note': 'Instruction updated. To execute later: '
            'shepaw instructions run --name "${updated.name}"',
      };
    }

    final created = await _service.create(
      name: name,
      description: flags['desc'],
      content: content,
      ownerAgentId: wantsPublic ? '' : requestedAgent,
      ownerAgentName:
          wantsPublic ? '' : await instructionOwnerName(requestedAgent),
    );
    return {
      'success': true,
      'action': 'created',
      'id': created.id,
      'name': created.name,
      'owner_agent_id': created.ownerAgentId,
      'visibility': created.isPublic ? 'public' : 'private',
      'note': created.isPublic
          ? 'Instruction saved (public). Every agent can see and run it: '
              'shepaw instructions run --name "${created.name}"'
          : 'Instruction saved (private to ${created.ownerAgentId}). Only that '
              'agent can see and run it.',
    };
  }
}
