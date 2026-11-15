import '../../cli_base.dart';
import '../../../services/instruction_set_service.dart';
import 'instructions_namespace.dart';

/// `shepaw instructions update --name <name> [--new-name <name>]`
/// `[--desc <text>] [--content <text>] [--agent <agent_id> | --public]`
///
/// 仅用户、She 或指定 Agent 可操作。`--agent` 改为私有，`--public` 改为公共。
class UpdateInstructionCommand extends CliCommand {
  final _service = InstructionSetService.instance;

  @override
  String get name => 'update';

  @override
  String get description =>
      'Update an instruction or its visibility (only the user, She, or the '
      'specified agent). --agent makes it private; --public makes it public.';

  @override
  String get usage =>
      'shepaw instructions update --name <name> [--content <text>] '
      '[--desc <text>] [--new-name <name>] [--agent <agent_id> | --public]';

  @override
  Future<Map<String, dynamic>> execute(Map<String, String> flags) async {
    final name = flags['name']?.trim() ?? '';
    if (name.isEmpty) {
      return {'error': 'Missing --name. Usage: $usage'};
    }
    final content = flags['content']?.trim();
    final desc = flags['desc'];
    final newName = flags['new-name']?.trim();
    final requestedAgent = flags['agent']?.trim() ?? '';
    final wantsPublic = flags.containsKey('public');
    if (wantsPublic && requestedAgent.isNotEmpty) {
      return {'error': 'Use either --agent or --public, not both.'};
    }

    if ((content == null || content.isEmpty) &&
        desc == null &&
        (newName == null || newName.isEmpty) &&
        !wantsPublic &&
        requestedAgent.isEmpty) {
      return {
        'error': 'Nothing to update. Provide --content, --desc, --new-name, '
            '--agent, or --public. Usage: $usage',
      };
    }

    final item = await _service.getByName(name);
    if (item == null) {
      return {'error': 'Instruction not found: $name'};
    }
    final denied = await instructionManageError(item);
    if (denied != null) return {'error': denied};

    String? nextOwner;
    if (wantsPublic) {
      nextOwner = '';
    } else if (requestedAgent.isNotEmpty) {
      nextOwner = requestedAgent;
    }
    final updated = await _service.update(
      id: item.id,
      name: newName?.isEmpty == true ? null : newName,
      description: desc,
      content: content,
      ownerAgentId: nextOwner,
      ownerAgentName: nextOwner == null
          ? null
          : await instructionOwnerName(nextOwner),
    );
    return {
      'success': true,
      'id': updated.id,
      'name': updated.name,
      'visibility': updated.isPublic ? 'public' : 'private',
      'owner_agent_id': updated.ownerAgentId,
      'owner_agent_name': updated.ownerAgentName,
    };
  }
}
