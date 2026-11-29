import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/peer/models/app_frames.dart';

void main() {
  _bothTokenManagementFramesAreRejected();
  test('preview_open 带会话令牌要被拒绝', () {
    final frame = buildAppManagementRequest(
      requestId: 'r1',
      op: kAppPreviewOpenOp,
      fields: const <String, Object?>{'draft_id': 'd1'},
    )..['preview_session_token'] = 'p';
    expect(validateAppRequest(frame), kAppErrorSessionTokenKind);
  });
  group('P1-2 管理 op 的令牌矩阵', () {
    test('install / list / publish 不带会话令牌也能通过本地校验', () {
      for (final op in ['install', 'list', 'get', 'open', 'permission', 'uninstall']) {
        final frame = buildAppManagementRequest(
          requestId: 'r1',
          op: op,
          appId: 'com.example.todo',
          fields: const <String, Object?>{'source': 'self'},
        );
        expect(validateAppRequest(frame), isNull, reason: 'op=$op');
        expect(appManagementOp(op), isTrue);
      }
    });

    test('管理 op 带任何一种会话令牌都要被拒绝', () {
      for (final kind in AppSessionTokenKind.values) {
        final frame = buildAppManagementRequest(
          requestId: 'r1',
          op: 'install',
          fields: const <String, Object?>{'phase': 'prepare'},
        );
        frame[kind.fieldName] = 'token';
        expect(validateAppRequest(frame), kAppErrorSessionTokenKind);
      }
    });

    test('运行 op 仍必须带且只带一种会话令牌', () {
      final frame = buildAppInstalledRuntimeRequest(
        requestId: 'r1',
        op: 'invoke',
        appId: 'com.example.todo',
        installSessionToken: 'ist_1',
      );
      expect(validateAppRequest(frame), isNull);
      expect(
        appSessionTokenKind(frame),
        AppSessionTokenKind.install,
      );
      final noToken = Map<String, dynamic>.from(frame)
        ..remove(AppSessionTokenKind.install.fieldName);
      expect(validateAppRequest(noToken), kAppErrorSessionTokenKind);
      final both = Map<String, dynamic>.from(frame)
        ..[AppSessionTokenKind.preview.fieldName] = 'pst_1';
      expect(validateAppRequest(both), kAppErrorSessionTokenKind);
    });

    test('approval_token 放在管理帧里，不参与会话令牌矩阵', () {
      final frame = buildAppManagementRequest(
        requestId: 'r1',
        op: 'install',
        appId: 'com.example.todo',
        approvalToken: 'apt_1',
        fields: const <String, Object?>{'phase': 'commit'},
      );
      expect(frame['approval_token'], 'apt_1');
      expect(validateAppRequest(frame), isNull);
      expect(appSessionTokenKind(frame), isNull);
    });

    test('P1-2 用到的 Spec 错误码常量齐全', () {
      expect(kAppErrorPermissionDenied, 'E_PERMISSION_DENIED');
      expect(kAppErrorPermissionMissing, 'E_PERMISSION_MISSING');
      expect(kAppErrorApprovalRequired, 'E_APPROVAL_REQUIRED');
      expect(kAppErrorCacheTampered, 'E_CACHE_TAMPERED');
      expect(kAppErrorSignatureInvalid, 'E_SIGNATURE_INVALID');
      expect(kAppErrorDataMigrationMissing, 'E_DATA_MIGRATION_MISSING');
    });
  });
}

void _bothTokenManagementFramesAreRejected() {
  test('管理 op 带两种令牌或非法形状令牌都要被拒绝', () {
    for (final fields in <Map<String, Object?>>[
      <String, Object?>{
        'preview_session_token': 'p',
        'install_session_token': 'i',
      },
      <String, Object?>{'preview_session_token': 42},
      <String, Object?>{'install_session_token': null},
    ]) {
      final frame = buildAppManagementRequest(
        requestId: 'r1',
        op: 'install',
        fields: const <String, Object?>{'phase': 'prepare'},
      )..addAll(fields);
      expect(validateAppRequest(frame), kAppErrorSessionTokenKind,
          reason: '$fields');
    }
  });
}
