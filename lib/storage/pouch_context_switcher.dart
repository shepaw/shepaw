import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../peer/pouch_turn_relay.dart';
import '../peer/services/hub_event_client.dart';
import '../peer/services/hub_group_registry.dart';
import '../peer/services/peer_agent_client_service.dart';
import '../peer/services/peer_connection_manager.dart';
import '../peer/services/peer_storage_service.dart';
import '../peer/services/session_runtime_mirror.dart';
import '../peer/services/warm_ready_registry.dart';
import '../service_locator.dart';
import '../services/agent_memory_db_service.dart';
import '../services/agent_memory_store_service.dart';
import '../services/approval/pending_approval_hub.dart';
import '../services/chat_service.dart';
import '../services/composer_draft_service.dart';
import '../services/contacts_directory.dart';
import '../services/event/event_bus.dart';
import '../services/event/peer_event_provider.dart';
import '../services/event/setup_event_bus.dart';
import '../services/instruction_set_service.dart';
import '../services/jade_slip_service.dart';
import '../services/local_agent_tools_migration.dart';
import '../services/local_database_service.dart';
import '../services/minds_database_service.dart';
import '../services/remote_agent_service.dart';
import '../services/session/last_activated_session_store.dart';
import '../services/she_memory_db_service.dart';
import '../services/she_profile_database_service.dart';
import '../services/she_service.dart';
import '../services/tool_result_database_service.dart';
import '../services/trace_database_service.dart';
import 'runtime_mirror_service.dart';
import 'pouch_isolation_migration.dart';
import 'pouch_login.dart';
import 'pouch_session.dart';
import 'pouch_sqlite.dart';
import 'store_service.dart';

/// 登录、切主机、退出时把业务库、内存态和自动重连收口到当前这只袋子。
class PouchContextSwitcher {
  PouchContextSwitcher._();

  static bool _runtimeReady = false;
  static String? _boundPouch;
  static Future<void>? _tail;

  /// 启动流程把数据库和 P2P 服务拉起来之后调用。
  /// 在这之前的 [adopt] 只切目录，不重启还没启动的服务。
  static void markRuntimeReady() {
    _runtimeReady = true;
  }

  @visibleForTesting
  static void debugResetForTest() {
    _runtimeReady = false;
    _boundPouch = null;
    _tail = null;
  }

  /// 切到 [session] 的袋子，装上通道密钥，再恢复同步。
  static Future<void> install(PouchSession session) =>
      _chain(() => _adopt(session, bindChannel: true));

  static Future<void> adopt(PouchSession session) =>
      _chain(() => _adopt(session));

  static Future<void> release() => _chain(_release);

  static Future<void> _chain(Future<void> Function() action) {
    final previous = _tail ?? Future<void>.value();
    final next = previous.catchError((Object _) {}).then((_) => action());
    _tail = next.catchError((Object _) {});
    return next;
  }

  static Future<void> _adopt(
    PouchSession session, {
    bool bindChannel = false,
  }) async {
    final pouch = session.pouchId.trim();
    final host = session.hostPeerId.trim();
    if (pouch.isEmpty || host.isEmpty) return;
    final changed = _boundPouch != pouch || PouchSqlite.activePouchId != pouch;
    if (changed) {
      if (_runtimeReady) await _suspend();
      await _closeDatabases();
    }
    if (PouchSqlite.activePouchId != pouch) {
      PouchSqlite.setActivePouchId(pouch);
    }
    if (changed) {
      await PouchIsolationMigration.adopt(pouchId: pouch, hostPeerId: host);
    }
    _boundPouch = pouch;
    await PeerConnectionManager.instance.setActiveHostPeerId(host);
    // 恢复同步之前先装上这一只袋子的密钥，避免读到上一只或空通道。
    if (bindChannel) PouchChannel.install(session);
    if (changed && _runtimeReady) await _resume();
  }

  static Future<void> _release() async {
    if (_runtimeReady) await _suspend();
    await _closeDatabases();
    PouchSqlite.setActivePouchId(null);
    _boundPouch = null;
    await PeerConnectionManager.instance.setActiveHostPeerId(null);
  }

  static Future<void> _suspend() async {
    final drafts = getIt.isRegistered<ComposerDraftService>()
        ? getIt<ComposerDraftService>()
        : null;
    if (drafts != null) {
      try {
        await drafts.flush();
      } catch (_) {}
    }
    PouchChannel.clear();
    PeerAgentClientService.instance.stop();
    if (getIt.isRegistered<HubEventClient>()) {
      await getIt<HubEventClient>().dispose();
    }
    ChatService().resetForPouchSwitch();
    PendingApprovalHub.instance.resetForPouchSwitch();
    if (getIt.isRegistered<ContactsDirectory>()) {
      getIt<ContactsDirectory>().resetForPouchSwitch();
    }
    JadeSlipService.instance.resetForPouchSwitch();
    InstructionSetService.instance.resetForPouchSwitch();
    StoreService.instance.resetScopeCache();
    if (getIt.isRegistered<SessionRuntimeMirror>()) {
      getIt<SessionRuntimeMirror>().resetForPouchSwitch();
    }
    PouchTurnRelay.instance.resetForPouchSwitch();
    if (getIt.isRegistered<LastActivatedSessionStore>()) {
      getIt<LastActivatedSessionStore>().resetVolatile();
    }
    PeerStorageService().resetPouchTables();
    WarmReadyRegistry.instance.clearAll();
    LocalAgentToolsMigration.resetForPouchSwitch();
    RuntimeMirrorService.instance.invalidateManifestCache();
    if (getIt.isRegistered<EventBus>()) {
      final bus = getIt<EventBus>();
      bus.resetRuntimeState();
      PeerEventProvider.seedSheInboundSubscription(bus);
    }
  }

  static Future<void> _resume() async {
    await _ensureLocalStorage();
    await PeerAgentClientService.instance.start();
    if (getIt.isRegistered<HubEventClient>()) {
      getIt<HubEventClient>().start();
    }
    if (getIt.isRegistered<HubGroupRegistry>()) {
      getIt<HubGroupRegistry>().start();
    }
    if (getIt.isRegistered<ComposerDraftService>()) {
      await getIt<ComposerDraftService>().reloadForActivePouch();
    }
    if (getIt.isRegistered<RemoteAgentService>()) {
      getIt<RemoteAgentService>().notifyAgentsChanged();
    }
    try {
      await ChatService().restorePeerInflightTurns();
    } catch (_) {}
    if (getIt.isRegistered<ContactsDirectory>()) {
      final directory = getIt<ContactsDirectory>()..start();
      unawaited(directory.refresh());
    }
    unawaited(LocalAgentToolsMigration.ensure());
  }

  static Future<void> _ensureLocalStorage() async {
    if (PouchSqlite.activePouchId == null) return;
    await LocalDatabaseService().database;
    try {
      await SheService.instance.ensureSheExists();
    } catch (_) {}
    if (getIt.isRegistered<EventBus>()) {
      try {
        await setupEventBusAfterDb(bus: getIt<EventBus>());
      } catch (_) {}
    }
  }

  static Future<void> _closeDatabases() async {
    await LocalDatabaseService().close();
    await SheProfileDatabaseService().close();
    await SheMemoryDbService.instance.close();
    await MindsDatabaseService().close();
    await ToolResultDatabaseService().close();
    await TraceDatabaseService().close();
    await AgentMemoryDbService.closeAll();
    await AgentMemoryStoreService.closeAll();
    PeerStorageService().resetPouchTables();
  }
}
