import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/storage/chat_storage_open.dart';
import 'package:shepaw/storage/pouch_scope.dart';

void main() {
  test('私聊打开当前会话的附件目录', () {
    final target = resolveChatStorageOpen(
      group: false,
      agentId: 'agent-1',
      channelId: 'channel-1',
    );
    expect(target.scope.id, 'agent:agent-1:session:channel-1');
    expect(target.scope.kind, PouchScopeKind.session);
    expect(target.path, 'attachments');
    expect(target.relatedPrefix, 'agent:agent-1');
  });

  test('私聊还没有会话时打开助手自己的附件目录', () {
    final target = resolveChatStorageOpen(
      group: false,
      agentId: 'agent-1',
      channelId: '',
    );
    expect(target.scope.id, 'agent:agent-1');
    expect(target.path, 'files/attachments');
    expect(target.relatedPrefix, 'agent:agent-1');
  });

  test('群聊没选会话时打开这个频道的共享附件目录', () {
    final target = resolveChatStorageOpen(
      group: true,
      channelId: 'group-1',
    );
    expect(target.scope.id, 'group:group-1:shared');
    expect(target.path, 'files/attachments');
    expect(target.relatedPrefix, 'group:group-1');
  });

  test('群聊打开这一端选过的会话，附件在 uploads 分组下', () {
    final target = resolveChatStorageOpen(
      group: true,
      channelId: 'group-1',
      sessionId: 'sess-1',
    );
    expect(target.scope.id, 'group:group-1:session:sess-1');
    expect(target.path, 'attachments/uploads');
    expect(target.relatedPrefix, 'group:group-1');
  });

  test('会话 id 里的非法字符按主机规则换成下划线，并截到 120', () {
    final target = resolveChatStorageOpen(
      group: false,
      agentId: 'agent-1',
      channelId: 'a b+${'x' * 130}',
    );
    final session = target.scope.id.split(':').last;
    expect(session.startsWith('a_b_'), isTrue);
    expect(session.length, 120);
    expect(target.scope.id, 'agent:agent-1:session:$session');
  });

  test('owner 带 @ 时 scope 不合法，退回 files 上传区', () {
    final target = resolveChatStorageOpen(
      group: false,
      agentId: 'a@b',
      channelId: 'channel-1',
    );
    expect(target.scope, PouchScope.files);
    expect(target.path, 'uploads/a@b/attachments');
    expect(target.relatedPrefix, isEmpty);
  });

  test('主机那条长会话 id 的归一和 pouch_file 一致', () {
    final raw = 'dm_a+special@${'x' * 200}';
    final target = resolveChatStorageOpen(
      group: false,
      agentId: 'a1',
      channelId: raw,
    );
    final session = target.scope.id.split(':').last;
    expect(session.length, 120);
    expect(session.startsWith('dm_a_special_'), isTrue);
    expect(session.contains('@'), isFalse);
    expect(session.contains('+'), isFalse);
    expect(target.scope.id, 'agent:a1:session:$session');
    expect(target.path, 'attachments');
  });

  test('本机回合和主机惜宝保留频道 id，惜宝用主机上的助手 id', () {
    final local = resolveChatStorageIdentity(
      agentId: 'local-1',
      channelId: 'psess_remote-1',
      hostTurn: true,
      hostShe: false,
      remoteAgentId: 'should-not-use',
      hostSheAgentId: 'should-not-use',
    );
    expect(local.agentId, 'local-1');
    expect(local.channelId, 'psess_remote-1');

    final she = resolveChatStorageIdentity(
      agentId: 'row-1',
      channelId: 'dm-1',
      hostTurn: true,
      hostShe: true,
      remoteAgentId: 'she-on-host',
      hostSheAgentId: 'she-on-host',
    );
    expect(she.agentId, 'she-on-host');
    expect(she.channelId, 'dm-1');
  });

  test('peer 引擎用远端助手 id，并剥掉已同步会话的 psess_ 前缀', () {
    final target = resolveChatStorageIdentity(
      agentId: 'row-1',
      channelId: 'psess_sess-9',
      hostTurn: false,
      hostShe: false,
      remoteAgentId: 'engine-9',
    );
    expect(target.agentId, 'engine-9');
    expect(target.channelId, hostSessionIdForChannel('psess_sess-9'));
    expect(target.channelId, 'sess-9');

    final opened = resolveChatStorageOpen(
      group: false,
      agentId: target.agentId,
      channelId: target.channelId,
    );
    expect(opened.scope.id, 'agent:engine-9:session:sess-9');
    expect(opened.path, 'attachments');
  });

  test('会话 id 是关键字时整段退回 files，不改落到助手根', () {
    final target = resolveChatStorageOpen(
      group: false,
      agentId: 'agent-1',
      channelId: 'shared',
    );
    expect(target.scope, PouchScope.files);
    expect(target.path, 'uploads/agent-1/attachments');
    expect(target.relatedPrefix, 'agent:agent-1');
  });
}
