import '../../cli_base.dart';
import '../../../services/instruction_set_service.dart';
import '../../../services/local_user_identity.dart';
import '../../../services/she_service.dart';
import '../chat/chat_agent_scope.dart';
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
      'Save a reusable task instruction. A new instruction is public by '
      'default (all agents can see and run it); pass --agent <id> to make it '
      'private to that agent. Saving an existing name keeps its visibility '
      'unless --agent or --public is given. Call this when the user asks you '
      'to save/summarize a task as an instruction.';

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

    final requestedRaw = (flags['owner'] ?? flags['agent'])?.trim() ?? '';
    final requestedAgent = requestedRaw.isEmpty
        ? ''
        : await instructionCanonicalOwner(requestedRaw);
    // `instructionFlagEnabled(null)` 为 true；这里必须先确认 flag 真的传了，
    // 否则「不传 --public」会被当成要求公开，把已有私有指令直接改公。
    final wantsPublic =
        flags.containsKey('public') && instructionFlagEnabled(flags['public']);
    final hasVisibilityFlag =
        flags.containsKey('public') || flags.containsKey('owner') || flags.containsKey('agent');
    if (wantsPublic && requestedAgent.isNotEmpty) {
      return {'error': 'Use either --agent/--owner or --public, not both.'};
    }
    // 普通 Agent 只能把指令私有给自己（或保持公共），不能冒名指定别的 Agent。
    final actor = ChatAgentScope.agentId.trim();
    final manager = actor.isEmpty ||
        actor == SheService.sheId ||
        actor == LocalUserIdentity.id;
    if (!manager && requestedAgent.isNotEmpty) {
      final self = await instructionCanonicalOwner(actor);
      if (requestedAgent != self) {
        return {'error': 'Cannot assign an instruction to another agent.'};
      }
    }

    final viewer = await instructionViewerId();
    final existing = await _service.getByName(
      name,
      viewerAgentId: viewer,
    );
    if (existing == null) {
      // 可能存在同名的、对当前 Agent 不可见的私有指令：不能覆盖，也不要
      // 泄露它属于谁。
      if (await _service.getByName(name) != null) {
        return {'error': 'Instruction not found: $name'};
      }
    }
    if (existing != null) {
      final changingVisibility = hasVisibilityFlag &&
          (wantsPublic ? !existing.isPublic : requestedAgent.isNotEmpty);
      final denied = await instructionManageError(
        existing,
        visibilityChange: changingVisibility,
      );
      if (denied != null) return {'error': denied};
      // 两个都没传就保持原可见性；--public 清空，--agent 改指定 Agent。
      String? nextOwner;
      if (wantsPublic) {
        nextOwner = '';
      } else if (requestedAgent.isNotEmpty) {
        nextOwner = requestedAgent;
      }
      String? nextOwnerName;
      if (nextOwner != null) {
        nextOwnerName = await instructionOwnerName(nextOwner);
        if (nextOwnerName.isEmpty &&
            nextOwner == existing.ownerAgentId) {
          // 本地没有这个 Agent 的行时保留原来的显示名，别把已有名字擦掉。
          nextOwnerName = existing.ownerAgentName;
        }
      }
      final updated = await _service.update(
        id: existing.id,
        description: flags['desc'],
        content: content,
        ownerAgentId: nextOwner,
        ownerAgentName: nextOwnerName,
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
