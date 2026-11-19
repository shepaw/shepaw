import '../../cli_base.dart';
import '../../../models/instruction_set.dart';
import '../../../services/instruction_set_service.dart';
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

/// 当前调用者是不是管理侧（用户 / She）。管理侧看全部、可改可见性。
Future<bool> _isInstructionManager() async {
  final actor = ChatAgentScope.agentId.trim();
  return actor.isEmpty ||
      actor == SheService.sheId ||
      actor == LocalUserIdentity.id;
}

/// 指令查询用的 viewer：普通 Agent 是自己的 Hub id，管理侧返回 null
/// （不按 Agent 过滤）。
Future<String?> instructionViewerId() async {
  if (await _isInstructionManager()) return null;
  return InstructionSetService.instance
      .canonicalAgentId(ChatAgentScope.agentId);
}

/// 修改/删除指令的权限校验。
///
/// - 用户 / She：全部允许；
/// - 公共指令：任何 Agent 可以改正文/描述，但不能改可见性或删除；
/// - 私有指令：只有指定的 Agent（按 Hub id 比较）能改或删；
///   看不到的私有指令按「不存在」处理，不泄露存在性。
Future<String?> instructionManageError(
  InstructionSet instruction, {
  bool visibilityChange = false,
  bool delete = false,
}) async {
  if (await _isInstructionManager()) return null;
  final actor = await InstructionSetService.instance
      .canonicalAgentId(ChatAgentScope.agentId);
  if (instruction.isPublic) {
    if (visibilityChange || delete) {
      return 'Permission denied: only the user or She can change a public '
          'instruction\'s visibility or delete it.';
    }
    // 公共指令是共享库，任何 Agent 都可以维护正文。
    return null;
  }
  if (instruction.ownerAgentId == actor) return null;
  return 'Instruction not found';
}

/// 指令要指定的 Agent 显示名。公共指令传空字符串。
Future<String> instructionOwnerName(String agentId) async {
  final id = agentId.trim();
  if (id.isEmpty) return '';
  if (id == SheService.sheId) return SheService.sheName;
  final service = InstructionSetService.instance;
  final localId = await service.localAgentId(id);
  final agent = await LocalDatabaseService().getRemoteAgentById(localId);
  return agent?.name ?? '';
}

/// 把调用方给的 Agent 标识统一成指令里保存的 Hub id。
Future<String> instructionCanonicalOwner(String agentId) =>
    InstructionSetService.instance.canonicalAgentId(agentId);

/// 解析布尔 flag。`--public false` 不能被当成 `--public`。
bool instructionFlagEnabled(String? value) {
  if (value == null) return true;
  final text = value.trim().toLowerCase();
  return text.isEmpty || text == 'true' || text == '1' || text == 'yes';
}
