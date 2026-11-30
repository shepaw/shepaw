import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/jade_slip_quick_create_seed.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/slip_draft.dart';
import 'package:shepaw/widgets/jade_slip_quick_create/slip_draft_client.dart';

/// App → Hub 控制帧往返：正常回包 / data 为空 / 超时，都用注入的 send + bus，
/// 不开真连接。后两种失败必须在 UI 侧降级成可用的本地草稿。
void main() {
  const seed = JadeSlipQuickCreateSeed(
    rawText: '做一个登录页\n- [ ] 改按钮',
    contextMessages: <String>['甲：先做 A'],
    attachmentUris: <String>['pouch://p/a.png'],
    sourceChannelId: 'ch-1',
  );

  test('请求帧平铺字段，按 request_id 收正常回包', () async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final frames = <Map<String, dynamic>>[];
    final client = SlipDraftClient(
      peerId: 'host-1',
      events: bus.stream,
      send: (peerId, frame) async {
        frames.add(Map<String, dynamic>.from(frame));
        bus.add(PeerControlEvent(
          peerId: peerId,
          data: <String, dynamic>{
            'type': 'slip_draft_resp',
            'request_id': frame['request_id'],
            'data': <String, dynamic>{
              'success': true,
              'degraded': false,
              'draft': <String, dynamic>{
                'title': '主机标题',
                'items': <String>['改按钮', '补单测'],
              },
            },
          },
        ));
        return true;
      },
    );

    final reply = await client.draft(seed: seed);

    expect(frames, hasLength(1));
    final frame = frames.single;
    expect(frame['type'], 'slip_draft_req');
    expect(frame['request_id'], isA<String>());
    expect(frame['raw_text'], seed.rawText);
    expect(frame['context_messages'], seed.contextMessages);
    expect(frame['attachment_uris'], seed.attachmentUris);
    expect(frame['source_channel_id'], 'ch-1');
    expect(reply['data']['draft']['title'], '主机标题');
    final draft = slipDraftFromReply(reply, seed);
    expect(draft.title, '主机标题');
    expect(draft.degraded, isFalse);
    expect(draft.items, ['改按钮', '补单测']);
    expect(draft.body, contains('甲：先做 A'));
  });

  test('回包 data 为空时 UI 侧降级到本地规则草稿', () async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final client = SlipDraftClient(
      peerId: 'host-1',
      events: bus.stream,
      send: (peerId, frame) async {
        bus.add(PeerControlEvent(
          peerId: peerId,
          data: <String, dynamic>{
            'type': 'slip_draft_resp',
            'request_id': frame['request_id'],
            'data': null,
          },
        ));
        return true;
      },
    );

    final reply = await client.draft(seed: seed);
    final draft = slipDraftFromReply(reply, seed);

    expect(draft.degraded, isTrue);
    expect(draft.title, '做一个登录页');
    expect(draft.items, ['改按钮']);
    expect(draft.body, contains('pouch://p/a.png'));
  });

  test('主机不回包超时，客户端返回 error，不挂住创建流程', () async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final client = SlipDraftClient(
      peerId: 'host-1',
      events: bus.stream,
      timeout: const Duration(milliseconds: 20),
      send: (peerId, frame) async => true, // 故意不回包
    );

    final reply = await client.draft(seed: seed);
    final draft = slipDraftFromReply(reply, seed);

    expect(reply['error'], contains('超时'));
    expect(draft.degraded, isTrue);
    expect(draft.title, '做一个登录页');
  });

  test('发送失败 / 未登录都返回 error，不抛到 UI', () async {
    final bus = StreamController<PeerControlEvent>.broadcast();
    addTearDown(bus.close);
    final offline = SlipDraftClient(
      peerId: '',
      events: bus.stream,
      send: (peerId, frame) async => true,
    );
    expect((await offline.draft(seed: seed))['error'], isNotNull);

    final sendFailed = SlipDraftClient(
      peerId: 'host-1',
      events: bus.stream,
      send: (peerId, frame) async => false,
    );
    expect((await sendFailed.draft(seed: seed))['error'], contains('发送失败'));
  });

  test('degraded:true 仍是可用草稿，不是失败', () {
    final reply = <String, dynamic>{
      'type': 'slip_draft_resp',
      'data': <String, dynamic>{
        'success': true,
        'degraded': true,
        'reason': '模型不可用',
        'draft': <String, dynamic>{
          'title': '本地规则标题',
          'body': '原文',
          'items': <String>['补单测'],
        },
      },
    };
    final draft = slipDraftFromReply(reply, seed);
    expect(draft.degraded, isTrue);
    expect(draft.title, '本地规则标题');
    expect(draft.reason, '模型不可用');
  });
}
