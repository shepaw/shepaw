/// P2-E1-2 分享帧服务的测试替身：同步回 app_result / app_error。
library;

import 'dart:async';
import 'dart:convert';

import 'package:shepaw/peer/models/app_frames.dart';
import 'package:shepaw/peer/services/peer_connection_manager.dart';
import 'package:shepaw/services/miniapp/miniapp_share_service.dart';

typedef FakeShareReply = Map<String, dynamic> Function(
  String phase,
  Map<String, dynamic> frame,
);

const String sampleShareLink =
    'shepaw://app/com.example.todo/share?source=link&p=abc-_1234';
const String sampleGroupShareLink =
    'shepaw://app/com.example.todo/share?source=group&p=abc-_1234';
const String sampleKeyId = '0123456789abcdef';
final String samplePackageHash = 'a' * 64;
final String sampleRootHash = 'b' * 64;
final String sampleBundleHash = 'c' * 64;

/// E1-4 内联包：`[[rel, base64url(bytes)], ...]`，路径已按字典序排列。
final List<List<String>> samplePackageFiles = <List<String>>[
  <String>['app.json', 'eyJuYW1lIjoiQUkg5b6F5YqeIn0'],
  <String>['signature.json', 'eyJrZXlJZCI6IjAxMjM0NTY3ODlhYmNkZWYifQ'],
];

String samplePackageB64() =>
    base64Url.encode(utf8.encode(jsonEncode(samplePackageFiles)));

String shareLinkFor(String source) =>
    'shepaw://app/com.example.todo/share?source=$source&p=abc-_1234';

/// 主机规定 `pkg` 追加在 `p` 之后；E1-2 的 `split("&p=")` 用例依赖这个顺序。
String shareLinkWithPackageFor(String source) =>
    '${shareLinkFor(source)}&pkg=${samplePackageB64()}';

class FakeShareHost {
  final StreamController<PeerControlEvent> _controller =
      StreamController<PeerControlEvent>.broadcast(sync: true);
  final List<Map<String, dynamic>> frames = <Map<String, dynamic>>[];
  FakeShareReply? onRequest;

  Stream<PeerControlEvent> get events => _controller.stream;

  Map<String, dynamic> result(
    Map<String, dynamic> frame,
    Map<String, Object?> body,
  ) =>
      <String, dynamic>{
        'type': AppFrameType.appResult.wireName,
        'request_id': frame['request_id'],
        'op': frame['op'],
        'result': body,
      };

  Map<String, dynamic> error(
    Map<String, dynamic> frame,
    String code,
    String message,
  ) =>
      <String, dynamic>{
        'type': AppFrameType.appError.wireName,
        'request_id': frame['request_id'],
        'op': frame['op'],
        'error': <String, dynamic>{'code': code, 'message': message},
      };

  Future<bool> send(String peerId, Map<String, dynamic> frame) async {
    frames.add(frame);
    final phase = frame['phase'] as String? ?? '';
    Map<String, dynamic> reply;
    final handler = onRequest;
    if (handler != null) {
      reply = handler(phase, frame);
    } else if (phase == 'versions') {
      reply = result(frame, versionsBody());
    } else if (phase == 'create') {
      reply = result(
        frame,
        createBody(
          source: frame['source'] as String? ?? 'link',
          includePackage: frame['include_package'] == true,
        ),
      );
    } else if (phase == 'resolve') {
      reply = result(frame, resolveBody(source: frame['source'] as String? ?? 'link'));
    } else {
      reply = result(frame, <String, Object?>{'ok': true});
    }
    if (!_controller.isClosed) {
      _controller.add(PeerControlEvent(peerId: peerId, data: reply));
    }
    return true;
  }

  MiniAppShareService service() => MiniAppShareService(
        send: send,
        peerId: 'host-p2-e1-2',
        events: events,
      );

  Map<String, dynamic> lastFrame() => frames.last;

  Map<String, dynamic> frameFor(String phase) =>
      frames.lastWhere((frame) => frame['phase'] == phase);

  void dispose() {
    unawaited(_controller.close());
  }
}

Map<String, Object?> versionBody() => <String, Object?>{
      'app_id': 'com.example.todo',
      'version': '1.0.0',
      'package_hash': samplePackageHash,
      'root_hash': sampleRootHash,
      'key_id': sampleKeyId,
      'trust_tier': 'self',
      'lifecycle': 'local',
      'visibility': 'local',
      'review_status': null,
      'published_at': 1730000000000,
      'review_bundle_path': 'meta/review_bundle/1.0.0.json',
      'review_bundle_hash': sampleBundleHash,
      'permissions': <Object?>['storage.read'],
      'tests': <String, Object?>{'passed': 3},
      'signature_path': 'signature.json',
      'shareable': true,
    };

Map<String, Object?> versionsBody() => <String, Object?>{
      'ok': true,
      'phase': 'versions',
      'app_id': 'com.example.todo',
      'latest_version': '1.0.0',
      'versions': <Object?>[versionBody()],
      'source_allowed': <Object?>['group', 'link'],
      'source_self_shareable': false,
      'channel_submission': false,
    };

Map<String, Object?> createBody({
  String source = 'link',
  bool includePackage = true,
  Object? packageFiles,
}) {
  final link = includePackage
      ? shareLinkWithPackageFor(source)
      : shareLinkFor(source);
  return <String, Object?>{
    'ok': true,
    'phase': 'create',
    'app_id': 'com.example.todo',
    'version': '1.0.0',
    'source': source,
    'package_hash': samplePackageHash,
    'root_hash': sampleRootHash,
    'publisher': <String, Object?>{
      'id': 'local',
      'keyId': sampleKeyId,
      'publicKey': 'public-key',
    },
    'publisher_id': 'local',
    'key_id': sampleKeyId,
    'public_key': 'public-key',
    'issued_at': 1730000000000,
    'expires_at': 1760000000000,
    'manifest': <String, Object?>{'name': 'AI 待办'},
    'version_info': <String, Object?>{
      'version': '1.0.0',
      'permissions': <Object?>['storage.read'],
    },
    'signature_bundle': <String, Object?>{
      'scope': 'app:com.example.todo',
      'package_path': 'package/1.0.0/',
      'signature_path': 'signature.json',
      'review_bundle_path': 'meta/review_bundle/1.0.0.json',
      'review_bundle_hash': sampleBundleHash,
    },
    'source_policy': sourcePolicyBody(source),
    'tofu': <String, Object?>{
      'required': true,
      'pin_collection': 'app_share_pins',
      'pinned_tuple': <String, Object?>{
        'app_id': 'com.example.todo',
        'publisher_id': 'local',
        'key_id': sampleKeyId,
      },
    },
    'payload': <String, Object?>{
      'schemaVersion': 1,
      'type': 'app_share',
      'app_id': 'com.example.todo',
      'version': '1.0.0',
      'source': source,
    },
    'payload_b64': 'abc-_1234',
    'link': link,
    'qr_text': link,
    'package_files': packageFiles ??
        (includePackage ? samplePackageFiles : <List<String>>[]),
    'pkg_in_link': includePackage,
    'hint': includePackage ? '' : '安装包未内联，需带外传递',
    'shareable': true,
    'channel_submission': false,
    'install': <String, Object?>{'performed': false, 'deferred_to': 'P2-E1-4'},
  };
}

Map<String, Object?> resolveBody({
  String source = 'group',
  bool firstTrust = true,
  bool includePackage = false,
  Object? permissionDiff,
  Object? packageFiles,
}) {
  final link = includePackage
      ? shareLinkWithPackageFor(source)
      : shareLinkFor(source);
  return <String, Object?>{
    'ok': true,
    'phase': 'resolve',
    'app_id': 'com.example.todo',
    'version': '1.0.0',
    'source': source,
    'package_hash': samplePackageHash,
    'root_hash': sampleRootHash,
    'publisher': <String, Object?>{
      'id': 'local',
      'keyId': sampleKeyId,
      'publicKey': 'public-key',
    },
    'publisher_id': 'local',
    'key_id': sampleKeyId,
    'public_key': 'public-key',
    'issued_at': 1730000000000,
    'expires_at': 1760000000000,
    'manifest': <String, Object?>{
      'name': 'AI 待办',
      'description': '分享版本介绍',
      'icon': 'assets/icon.png',
      'homepage': 'https://example.com/todo',
    },
    'version_info': <String, Object?>{
      'version': '1.0.0',
      'permissions': <Object?>['storage.read'],
    },
    'signature_bundle': <String, Object?>{
      'scope': 'app:com.example.todo',
      'package_path': 'package/1.0.0/',
      'signature_path': 'signature.json',
      'review_bundle_path': 'meta/review_bundle/1.0.0.json',
      'review_bundle_hash': sampleBundleHash,
    },
    'permissions': <Object?>['storage.read'],
    // 主机 publish.rs 的真实形状；旧 List<String> 桩由 permissionDiff 参数覆盖。
    'permission_diff': permissionDiff ??
        <String, Object?>{
          'previous_version': '0.9.0',
          'added': <Object?>['storage.read'],
          'removed': <Object?>['notification.push'],
        },
    'source_policy': sourcePolicyBody(source),
    'tofu': <String, Object?>{
      'required': true,
      'first_trust': firstTrust,
      'status': firstTrust ? 'pending' : 'matched',
      'pin_collection': 'app_share_pins',
      'pin_id': 'com.example.todo__local',
      'pinned_tuple': <String, Object?>{
        'app_id': 'com.example.todo',
        'publisher_id': 'local',
        'key_id': sampleKeyId,
      },
    },
    'link': link,
    'package_files': packageFiles ??
        (includePackage ? samplePackageFiles : <List<String>>[]),
    'pkg_in_link': includePackage,
    'hint': includePackage ? '' : '安装包未内联，需带外传递',
    'channel_submission': false,
    'install': <String, Object?>{'performed': false, 'deferred_to': 'P2-E1-4'},
  };
}

Map<String, Object?> sourcePolicyBody(String source) => <String, Object?>{
      'source': source,
      'visibility': 'private',
      'public_directory': false,
      'channel_submission': false,
      'attestation_required': false,
      'tofu_pin_required': true,
      'audience': source == 'group' ? '仅群内成员可见' : '持链接者可见',
      'permission_difference': '不进公开目录，不产生 channel 审核结论',
      'notes': <Object?>['self 不可分享', 'group/link 使用 TOFU pin'],
    };
