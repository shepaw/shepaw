import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/models/remote_agent.dart';
import 'package:shepaw/peer/host_she_turn.dart';
import 'package:shepaw/peer/services/peer_agent_client_service.dart';
import 'package:shepaw/services/she_service.dart';

RemoteAgent _hostShe(Map<String, dynamic> metadata) {
  return RemoteAgent(
    id: SheService.sheId,
    name: '惜宝',
    token: '',
    endpoint: 'peer://host-1/${SheService.sheId}',
    protocol: ProtocolType.peer,
    connectionType: ConnectionType.websocket,
    metadata: {
      'source_peer_id': 'host-1',
      'remote_agent_id': SheService.sheId,
      ...metadata,
    },
    createdAt: 0,
    updatedAt: 0,
  );
}

void main() {
  group('Host She backend metadata', () {
    test('applyHostSheModelMetadata preserves local engine backend metadata',
        () {
      final meta = <String, dynamic>{};
      applyHostSheModelMetadata(meta, {
        'has_main_model': true,
        'model': 'claude-code',
        'backend': {
          'kind': 'engine',
          'engine_id': 'claude-code',
          'auto_selected': true,
        },
      });

      final she = _hostShe(meta);
      expect(sheHasMainModel(she), isTrue);
      expect(sheUsesLocalEngine(she), isTrue);
      expect(sheBackendLabel(she, isZh: true), '自动 · 本机 Claude Code');
      expect(sheBackendLabel(she, isZh: false), 'Auto · Local Claude Code');
    });

    test('applyHostSheModelMetadata handles direct API backend', () {
      final meta = <String, dynamic>{};
      applyHostSheModelMetadata(meta, {
        'has_main_model': true,
        'model': 'gpt-4o',
        'base_url': 'https://api.example.com/v1',
        'backend': {
          'kind': 'api',
          'model': 'gpt-4o',
          'base_url': 'https://api.example.com/v1',
        },
      });

      final she = _hostShe(meta);
      expect(sheHasMainModel(she), isTrue);
      expect(sheUsesLocalEngine(she), isFalse);
      expect(sheBackendLabel(she, isZh: true), 'API · gpt-4o');
    });

    test('unconfigured host she reports not ready', () {
      final meta = <String, dynamic>{'has_main_model': true};
      applyHostSheModelMetadata(meta, {
        'has_main_model': false,
        'backend': {'kind': 'unconfigured'},
      });

      final she = _hostShe(meta);
      expect(sheHasMainModel(she), isFalse);
      expect(sheUsesLocalEngine(she), isFalse);
      expect(sheBackendLabel(she, isZh: true), isNull);
    });

    test('legacy hub payload without backend key preserves cached she_backend',
        () {
      final meta = <String, dynamic>{
        'she_backend': {
          'kind': 'engine',
          'engine_id': 'claude-code',
          'auto_selected': false,
        },
      };
      applyHostSheModelMetadata(meta, {
        'has_main_model': true,
        'model': 'gpt-4o',
        'base_url': 'https://api.example.com/v1',
      });

      final she = _hostShe(meta);
      expect(sheUsesLocalEngine(she), isTrue);
      expect(sheBackendLabel(she, isZh: true), '本机 Claude Code');
    });
  });

  group('PeerEngineEntry readiness parsing', () {
    test('parses M1 readiness and she_capable fields', () {
      final entry = PeerEngineEntry.fromJson({
        'id': 'claude-code',
        'name': 'Claude Code',
        'command': 'npx',
        'available': true,
        'readiness': 'needs_login',
        'readiness_reason': '未检测到登录凭证',
        'she_capable': true,
        'she_priority': 1,
      });

      expect(entry.available, isTrue);
      expect(entry.readiness, 'needs_login');
      expect(entry.readinessReason, '未检测到登录凭证');
      expect(entry.sheCapable, isTrue);
      expect(entry.shePriority, 1);
    });

    test('falls back cleanly on legacy host payload without readiness', () {
      final ready = PeerEngineEntry.fromJson({
        'id': 'cursor',
        'name': 'Cursor',
        'available': true,
      });
      final missing = PeerEngineEntry.fromJson({
        'id': 'codex',
        'name': 'Codex',
        'available': false,
      });

      expect(ready.readiness, 'ready');
      expect(missing.readiness, 'not_installed');
      expect(ready.sheCapable, isFalse);
    });
  });

  group('SheBackendState parsing', () {
    test('parses auto-selected local engine and candidates', () {
      final state = SheBackendState.fromJson({
        'ok': true,
        'mode': 'auto',
        'effective': {
          'kind': 'engine',
          'engine_id': 'cursor',
          'auto_selected': true,
        },
        'candidates': [
          {
            'id': 'claude-code',
            'name': 'Claude Code',
            'available': true,
            'readiness': 'needs_login',
            'readiness_reason': '请先登录',
            'she_priority': 1,
          },
          {
            'id': 'cursor',
            'name': 'Cursor',
            'available': true,
            'readiness': 'ready',
            'she_priority': 3,
          },
        ],
      });

      expect(state.mode, 'auto');
      expect(state.isEffectiveReady, isTrue);
      expect(state.isEffectiveEngine, isTrue);
      expect(state.isAutoSelectedEngine, isTrue);
      expect(state.effectiveEngineId, 'cursor');
      expect(state.candidates.length, 2);
      expect(state.firstNeedsLoginCandidate?.id, 'claude-code');
      expect(state.candidates[1].isReady, isTrue);
    });
    test('installed readiness does not trigger firstNeedsLoginCandidate', () {
      final state = SheBackendState.fromJson({
        'ok': true,
        'mode': 'auto',
        'effective': {'kind': 'unconfigured'},
        'candidates': [
          {
            'id': 'codebuddy',
            'name': 'CodeBuddy Code',
            'available': true,
            'readiness': 'installed',
            'she_priority': 50,
          },
        ],
      });

      expect(state.candidates.single.readiness, 'installed');
      expect(state.candidates.single.available, isTrue);
      expect(state.candidates.single.isReady, isFalse);
      expect(state.candidates.single.needsLogin, isFalse);
      expect(state.firstNeedsLoginCandidate, isNull);
    });
  });

  group('PeerModelsList backendKind and extended engine names', () {
    test('parses and serializes engine backend metadata', () {
      final list = PeerModelsList.fromJson({
        'models': [
          {'value': 'grok-4.7', 'display_name': 'Grok 4.7'},
        ],
        'current': 'grok-4.7',
        'switchable': true,
        'backend_kind': 'engine',
        'engine_id': 'cursor',
      });

      expect(list.isEngineBackend, isTrue);
      expect(list.backendKind, 'engine');
      expect(list.engineId, 'cursor');
      expect(list.current, 'grok-4.7');

      final serialized = list.toJson();
      expect(serialized['backend_kind'], 'engine');
      expect(serialized['engine_id'], 'cursor');

      final apiList = PeerModelsList.fromJson({
        'models': const [],
        'backend_kind': 'api',
      });
      expect(apiList.isEngineBackend, isFalse);
      expect(apiList.backendKind, 'api');
      expect(apiList.engineId, isNull);
    });

    test('renders friendly names for non-core host engines', () {
      expect(sheEngineDisplayName('tclaude'), 'TClaude');
      expect(sheEngineDisplayName('codebuddy'), 'CodeBuddy Code');
      expect(sheEngineDisplayName('kimi'), 'Kimi CLI');
      expect(sheEngineDisplayName('qoder'), 'Qoder');

      final meta = <String, dynamic>{};
      applyHostSheModelMetadata(meta, {
        'has_main_model': true,
        'model': 'claude-sonnet-4',
        'backend': {
          'kind': 'engine',
          'engine_id': 'tclaude',
          'auto_selected': false,
        },
      });
      final she = _hostShe(meta);
      expect(sheUsesLocalEngine(she), isTrue);
      expect(sheBackendLabel(she, isZh: true), '本机 TClaude');
    });
  });
}
