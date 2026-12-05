import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/screens/agent_detail/agent_runtime_controller.dart';

void main() {
  group('sheUsingEngineFrom', () {
    test('model list source wins over a stale effective backend', () {
      // 电脑端把惜宝大脑从 api 切到 engine：models 推送已带 backend_kind=engine，
      // 但详情页内存里的 _sheBackend 还停在 api。选模型必须走
      // agent_models_set_req，不能落到直连 API 的 setSheModel。
      expect(
        sheUsingEngineFrom(
          isShe: true,
          effectiveKind: 'api',
          modelsBackendKind: 'engine',
          rowUsesEngine: false,
        ),
        isTrue,
      );

      // 反向：列表已经是直连 API 目录，后端状态还停在旧引擎。
      expect(
        sheUsingEngineFrom(
          isShe: true,
          effectiveKind: 'engine',
          modelsBackendKind: 'api',
          rowUsesEngine: true,
        ),
        isFalse,
      );
    });

    test('falls back to effective backend then the agent row', () {
      // 旧主机不带 backend_kind 时按后端状态判。
      expect(
        sheUsingEngineFrom(isShe: true, effectiveKind: 'engine'),
        isTrue,
      );
      expect(
        sheUsingEngineFrom(isShe: true, effectiveKind: 'api'),
        isFalse,
      );
      // 后端状态还没拉到时按 agent 行里主机公布的 she_backend 兜底。
      expect(
        sheUsingEngineFrom(isShe: true, rowUsesEngine: true),
        isTrue,
      );
      expect(sheUsingEngineFrom(isShe: true), isFalse);
    });

    test('non-She agents never take the engine RPC path', () {
      expect(
        sheUsingEngineFrom(
          isShe: false,
          effectiveKind: 'engine',
          modelsBackendKind: 'engine',
          rowUsesEngine: true,
        ),
        isFalse,
      );
    });
  });

  group('sheBackendSignatureOf', () {
    test('only changes when kind, engine, auto flag or model changes', () {
      final api = sheBackendSignatureOf({'kind': 'api', 'model': 'gpt-4o'});
      final engine = sheBackendSignatureOf({
        'kind': 'engine',
        'engine_id': 'cursor',
        'auto_selected': false,
        'engine_model': 'auto-smart',
      });
      expect(api, isNot(engine));
      expect(
        sheBackendSignatureOf({
          'kind': 'engine',
          'engine_id': 'cursor',
          'auto_selected': false,
          'engine_model': 'auto-smart',
          // 主机额外带的展示字段不参与签名。
          'name': 'Cursor',
        }),
        engine,
      );
      expect(
        sheBackendSignatureOf({
          'kind': 'engine',
          'engine_id': 'tclaude',
          'auto_selected': false,
          'engine_model': 'auto-smart',
        }),
        isNot(engine),
      );
      expect(
        sheBackendSignatureOf({
          'kind': 'engine',
          'engine_id': 'cursor',
          'auto_selected': false,
          'engine_model': 'claude-opus-4',
        }),
        isNot(engine),
      );
      expect(sheBackendSignatureOf(null), '');
    });
  });
}
