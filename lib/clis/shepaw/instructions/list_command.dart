import '../../cli_base.dart';
import '../../../services/instruction_set_service.dart';
import 'instructions_namespace.dart';

/// `shepaw instructions list [--owner <agent_id>]`
///
/// 只返回当前 Agent 可见的指令：公共 + 指定给自己的私有指令。
class ListInstructionsCommand extends CliCommand {
  final _service = InstructionSetService.instance;

  @override
  String get name => 'list';

  @override
  String get description =>
      'List instructions visible to the current agent (public + its own '
      'private ones). Optionally filter by --owner';

  @override
  String get usage => 'shepaw instructions list [--owner <agent_id>]';

  @override
  Future<Map<String, dynamic>> execute(Map<String, String> flags) async {
    // `--agent` 是主机 CLI 的别名，两边保持一致。
    final rawOwner = (flags['owner'] ?? flags['agent'])?.trim() ?? '';
    final owner = rawOwner.isEmpty
        ? null
        : await instructionCanonicalOwner(rawOwner);
    final list = await _service.list(
      ownerAgentId: owner,
      viewerAgentId: await instructionViewerId(),
      includeContent: false,
    );
    return {
      'count': list.length,
      'instructions': [
        for (final item in list)
          {
            'name': item.name,
            'description': item.description ?? '',
            'visibility': item.isPublic ? 'public' : 'private',
            'owner_agent_id': item.ownerAgentId,
            'owner_agent_name': item.ownerAgentName,
            'updated_at': item.updatedAt,
          },
      ],
    };
  }
}
