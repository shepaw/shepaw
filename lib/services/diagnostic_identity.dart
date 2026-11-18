import 'dart:io';

import 'package:package_info_plus/package_info_plus.dart';

import '../models/client_device_info.dart';

/// 出包 / 每条事件都要带的身份信息，进程内只解析一次并缓存。
///
/// `build_id` 是关键：排查时先对齐当时实际运行的构建，否则会出现
/// 「代码已合 main、但设备上跑的还是旧二进制」这种假修复。
class DiagnosticIdentity {
  final String appVersion;
  final String buildNumber;
  final String platform;
  final String deviceId;
  final String deviceName;
  final String deviceForm;
  final String utcOffset;
  final String timeZoneName;

  const DiagnosticIdentity({
    required this.appVersion,
    required this.buildNumber,
    required this.platform,
    required this.deviceId,
    required this.deviceName,
    required this.deviceForm,
    required this.utcOffset,
    required this.timeZoneName,
  });

  String get buildId => 'app/$appVersion+$buildNumber';

  static const fallback = DiagnosticIdentity(
    appVersion: 'unknown',
    buildNumber: '0',
    platform: 'unknown',
    deviceId: '',
    deviceName: '',
    deviceForm: '',
    utcOffset: '+00:00',
    timeZoneName: 'UTC',
  );

  Map<String, dynamic> toJson() => {
        'app_version': appVersion,
        'build_number': buildNumber,
        'build_id': buildId,
        'platform': platform,
        'device_id': deviceId,
        'device_name': deviceName,
        'device_form': deviceForm,
        'utc_offset': utcOffset,
        'time_zone_name': timeZoneName,
      };

  static Future<DiagnosticIdentity> resolve() async {
    var version = 'unknown';
    var build = '0';
    try {
      final info = await PackageInfo.fromPlatform();
      version = info.version;
      build = info.buildNumber;
    } catch (_) {
      // 测试环境 / 插件不可用时用 unknown，不能让日志链路起不来。
    }

    var deviceId = '';
    var deviceName = '';
    var deviceForm = '';
    try {
      // 冷启动时 PeerPairingService.cachedDeviceId 还没被 ensureDeviceInfo()
      // 填充，currentSync() 会拿到空 device_id 并被永久缓存；必须走异步
      // current()，它会自己把 SharedPreferences 里的设备身份读出来。
      final d = await ClientDeviceInfo.current();
      deviceId = d.deviceId;
      deviceName = d.deviceName;
      deviceForm = d.deviceForm;
    } catch (_) {}

    final now = DateTime.now();
    final offset = now.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final hours = offset.inHours.abs().toString().padLeft(2, '0');
    final minutes = (offset.inMinutes.abs() % 60).toString().padLeft(2, '0');

    return DiagnosticIdentity(
      appVersion: version,
      buildNumber: build,
      platform: _platformName(),
      deviceId: deviceId,
      deviceName: deviceName,
      deviceForm: deviceForm,
      utcOffset: '$sign$hours:$minutes',
      timeZoneName: now.timeZoneName,
    );
  }

  static String _platformName() {
    try {
      return Platform.operatingSystem;
    } catch (_) {
      return 'unknown';
    }
  }
}
