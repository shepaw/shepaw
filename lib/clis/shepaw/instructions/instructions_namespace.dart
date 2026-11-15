import '../../cli_base.dart';
import '../../../models/instruction_set.dart';
import '../../../services/local_database_service.dart';
import '../../../services/she_service.dart';
import '../../../services/local_user_identity.dart';
import '../chat/chat_agent_scope.dart';
import 'save_command.dart';
import 'list_command.dart';
import 'get_command.dart';
import 'update_command.dart';
import 'delete_command.dart';
import 'run_command.dart';

/// [TOOLING 层] instructions 命名空间 - 可复用的任务指令集
///
/// 指令集是把「对话中执行过的某项任务」沉淀成一条可复用的指令。
/// 默认不指定 Agent = 公共，所有 Agent 可见可用；指定 Agent 后 = 私有，
/// 只有该 Agent 能看到和使用。
///
/// - `save`    保存指令，默认公共；`--agent <id>` 指定 Agent 后转为私有
/// - `list`    列出当前 Agent 可见的指令（可按 `--owner` 精确过滤）
/// - `get`     读取单条指令完整内容（看不到的私有指令按不存在处理）
/// - `update` / `delete` 修改/删除——仅用户、She 或指定 Agent 可操作
/// - `run`     执行指令；公共指令由当前 Agent 执行，私有指令路由给指定 Agent
///
/// 用户在对话中说「帮我生成/保存一个指令」时，agent 应调用 `save`。
class InstructionsNamespace extends CliNamespace {
  static final instance = InstructionsNamespace._();
  InstructionsNamespace._();

  @override
  String get namespace => 'instructions';

  @override
  String get description =>
      'Reusable task instructions: save/list/get/update/delete/run. '
      'No agent = public; --agent restricts it to that agent';

  @override
  String get icon => '📌';

  @override
  Map<String, CliCommand> get commands => {
        'save': SaveInstructionCommand(),
        'list': ListInstructionsCommand(),
        'get': GetInstructionCommand(),
        'update': UpdateInstructionCommand(),
        'delete': DeleteInstructionCommand(),
        'run': RunInstructionCommand(),
      };
}

/// 修改/删除指令的权限校验：用户、She、指令指定的 Agent 可操作；
/// 公共指令没有指定 Agent，任何 Agent 都可维护这条共享指令。
///
/// 返回 null 表示允许；返回 String 为拒绝原因。
Future<String?> instructionManageError(InstructionSet instruction) async {
  final actor = ChatAgentScope.agentId.trim();
  if (actor == SheService.sheId || actor == LocalUserIdentity.id) return null;
  if (instruction.isPublic) return null;
  if (instruction.ownerAgentId == actor) return null;
  final ownerLabel = instruction.ownerAgentName.isNotEmpty
      ? instruction.ownerAgentName
      : instruction.ownerAgentId;
  return 'Permission denied: only the user, She, or the specified agent '
      '($ownerLabel) can modify or delete this instruction.';
}

/// 指令要指定的 Agent 显示名。公共指令传空字符串。
Future<String> instructionOwnerName(String agentId) async {
  final id = agentId.trim();
  if (id.isEmpty) return '';
  if (id == SheService.sheId) return SheService.sheName;
  final agent = await LocalDatabaseService().getRemoteAgentById(id);
  return agent?.name ?? '';
}
