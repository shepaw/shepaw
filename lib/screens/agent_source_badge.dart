import '../models/agent_node.dart';

/// 工作节点离线。建群等入口用来提示该智能体当前不可达。
bool agentNodeOffline(Map<String, dynamic>? metadata) {
  final node = AgentNodeInfo.fromMetadata(metadata);
  return node.onWorker && !node.online;
}
