import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/agent_memory_db_service.dart';

void main() {
  test('closeAll 在 close 删掉自己时不抛并发修改', () async {
    AgentMemoryDbService.forAgent('a');
    AgentMemoryDbService.forAgent('b');
    await AgentMemoryDbService.closeAll();
    AgentMemoryDbService.forAgent('c');
    await AgentMemoryDbService.closeAll();
  });
}
