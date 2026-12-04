import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/generated/cli_spec/catalog.dart';
import 'package:shepaw/generated/cli_spec/validator.dart';

void main() {
  test('spec hash is present and fixtures match the validator', () {
    expect(specHash, hasLength(64));
    final catalog = jsonDecode(catalogJson) as Map<String, dynamic>;
    expect(catalog['spec_hash'], specHash);
    final cases = catalog['fixtures'] as List<dynamic>;
    expect(cases, isNotEmpty);
    for (final raw in cases) {
      final item = raw as Map<String, dynamic>;
      final name = item['name'] as String;
      final result = validateCommand(item['command'] as String, item['args']);
      if (item['ok'] == true) {
        expect(result.ok, isTrue, reason: name);
        expect(result.args, item['normalized'], reason: name);
      } else {
        expect(result.ok, isFalse, reason: name);
        expect(result.code, item['code'], reason: name);
      }
    }
  });

  test('nullable / 联合 type 与 object 参数和主机 validate_params 同口径', () {
    // operator §4.1：首轮 observe 显式传 null，nullable 可选参数应被省略，
    // 而不是当成缺参或抛类型转换异常。
    final firstObserve = validateCommand('app.agent.observe', <String, Object?>{
      'app_id': 'com.example.todo',
      'operator_session_id': null,
      'cursor': null,
    });
    expect(firstObserve.ok, isTrue, reason: firstObserve.message);
    expect(firstObserve.args, <String, Object?>{
      'app_id': 'com.example.todo',
    });

    final resumed = validateCommand('app.agent.observe', <String, Object?>{
      'app_id': 'com.example.todo',
      'operator_session_id': 'ops_1',
      'cursor': 'c1',
    });
    expect(resumed.ok, isTrue, reason: resumed.message);
    expect(resumed.args?['operator_session_id'], 'ops_1');

    // app.agent.act 的 action 是嵌套对象，总线只透传，不做深校验。
    final act = validateCommand('app.agent.act', <String, Object?>{
      'operator_session_id': 'ops_1',
      'observation_id': 'obs_1',
      'revision': 3,
      'action': <String, Object?>{'type': 'invoke', 'node_id': 'add'},
      'request_id': 'req_abcdefgh',
    });
    expect(act.ok, isTrue, reason: act.message);
    expect(act.args?['action'], isA<Map>());

    // 运行时把 request_id 当 10 分钟幂等键，缺了直接 E_INPUT_INVALID；
    // 目录必须把它列为必填，不能让模型按旧的可选口径发起调用。
    expect(
      validateCommand('app.agent.act', <String, Object?>{
        'operator_session_id': 'ops_1',
        'observation_id': 'obs_1',
        'revision': 3,
        'action': <String, Object?>{'type': 'invoke'},
      }).ok,
      isFalse,
    );
    expect(
      validateCommand('app.publish', <String, Object?>{
        'app_id': 'com.example.todo',
        'draft_id': 'dft_1',
        'version': '1.0.0',
      }).ok,
      isFalse,
      reason: 'app.publish 的 approval_token 是主机确认门，必须必填',
    );

    // 非 nullable 参数传 null 仍然拒绝；联合类型的值类型不符也不放行。
    expect(
      validateCommand('app.agent.act', <String, Object?>{
        'operator_session_id': null,
        'observation_id': 'obs_1',
        'revision': 3,
        'action': <String, Object?>{},
      }).ok,
      isFalse,
    );
    expect(
      validateCommand('app.agent.observe', <String, Object?>{
        'app_id': 'com.example.todo',
        'cursor': 42,
      }).ok,
      isFalse,
    );
    // 单类型校验错误要沿用 Rust 的具体文案，不能统一成 unsupported type。
    final badType = validateCommand('os.file.read', <String, Object?>{
      'path': 7,
    });
    expect(badType.ok, isFalse);
    expect(badType.message, contains('must be a string'));
  });
}
