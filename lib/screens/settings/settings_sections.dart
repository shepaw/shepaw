import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../service_locator.dart';
import '../../peer/host_model_catalog.dart';
import '../../peer/screens/app_frame_echo_screen.dart';
import '../location_settings_screen.dart';
import 'settings_model.dart';
import '../../providers/locale_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/miniapp/miniapp_install_service.dart';
import '../../services/model_registry.dart';
import '../../services/diagnostic_bundle_service.dart';
import '../../services/diagnostic_scan_service.dart';
import '../../services/skill_registry.dart';
import '../../utils/layout_utils.dart';
import '../../widgets/model_icon.dart';
import '../../widgets/update_dialog.dart';
import '../change_password_screen.dart';
import '../instruction_set_screen.dart';
import '../miniapps/miniapp_installed_apps_screen.dart';
import '../cli_config_management_screen.dart';
import '../event_management/event_management_screen.dart';
import '../host_config_screen.dart';
import '../inference_log_screen.dart';
import '../language_settings_screen.dart';
import '../appearance_settings_screen.dart';
import '../log_viewer_screen.dart';
import '../model_management_screen.dart';
import '../notification_settings_screen.dart';
import '../privacy_policy_screen.dart';
import '../skill_management_screen.dart';
import '../storage_space_manage_screen.dart';
import '../user_profile_settings_screen.dart';
import '../../task/screens/scheduled_tasks_management_screen.dart';

/// 设置页的分类。移动端按顺序铺成一页，桌面端用它在中栏做分类列表。
enum SettingsCategory {
  general,
  security,
  hostPouch,
  developer,
  about,
}

extension SettingsCategoryUi on SettingsCategory {
  String title(AppLocalizations l10n) => switch (this) {
        SettingsCategory.general => l10n.settings_general,
        SettingsCategory.security => l10n.settings_security,
        SettingsCategory.hostPouch => l10n.settings_hostPouchSection,
        SettingsCategory.developer => l10n.settings_developerTools,
        SettingsCategory.about => l10n.settings_about,
      };

  IconData get icon => switch (this) {
        SettingsCategory.general => Icons.tune_outlined,
        SettingsCategory.security => Icons.shield_outlined,
        SettingsCategory.hostPouch => Icons.inventory_2_outlined,
        SettingsCategory.developer => Icons.code_outlined,
        SettingsCategory.about => Icons.info_outlined,
      };
}

/// 分区组件要用的状态和动作，由 SettingsScreen 组装。
///
/// 状态留在 SettingsScreen 里（生物识别、电池优化、位置、袋子名都要异步
/// 加载或回调刷新），分区只负责摆 tile。
class SettingsEntries {
  const SettingsEntries({
    required this.l10n,
    required this.openPage,
    required this.biometricLoading,
    required this.biometricSupported,
    required this.biometricEnabled,
    required this.onBiometricChanged,
    required this.batteryOptIgnored,
    required this.onBatteryOptimization,
    required this.locationSubtitle,
    required this.onLocation,
    required this.pouchName,
    required this.pouchHost,
    required this.onRenamePouch,
    required this.onSwitchPouch,
    required this.onHostSetup,
    required this.onAbout,
    this.appLockEnabled = false,
    this.appLockSupported = false,
    this.onAppLockChanged,
    this.biometricMethod = '',
    this.biometricUnlockEnabled = false,
    this.onBiometricUnlockChanged,
  });

  final AppLocalizations l10n;

  /// push 一页，关闭后刷新（SettingsScreen 的 _openAndRefresh）。
  final Future<void> Function(Widget page) openPage;

  final bool biometricLoading;
  final bool biometricSupported;
  final bool biometricEnabled;
  final ValueChanged<bool>? onBiometricChanged;

  /// 打开 App 时验证身份（应用锁）。
  final bool appLockEnabled;
  final bool appLockSupported;
  final ValueChanged<bool>? onAppLockChanged;

  /// 「解锁主机」那一栏显示的验证方式名（Touch ID / Face ID …）。
  final String biometricMethod;
  final bool biometricUnlockEnabled;
  final ValueChanged<bool>? onBiometricUnlockChanged;

  final bool batteryOptIgnored;
  final VoidCallback? onBatteryOptimization;

  final String locationSubtitle;
  final Future<void> Function()? onLocation;

  final String pouchName;
  final String pouchHost;
  final void Function(BuildContext)? onRenamePouch;
  final void Function(BuildContext)? onSwitchPouch;

  final VoidCallback? onHostSetup;
  final VoidCallback? onAbout;
}

/// 移动端设置页 / 桌面某个分类共用的分区内容。
class SettingsSections {
  SettingsSections._();

  static List<Widget> general(BuildContext context, SettingsEntries e) {
    final l10n = e.l10n;
    return [
      ListTile(
        leading: const Icon(Icons.notifications),
        title: Text(l10n.settings_notifications),
        subtitle: Text(l10n.settings_notificationsSub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => e.openPage(const NotificationSettingsScreen()),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.language),
        title: Text(l10n.settings_language),
        subtitle: Text(context.watch<LocaleProvider>().currentLabel(context)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => e.openPage(const LanguageSettingsScreen()),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.dark_mode_outlined),
        title: Text(l10n.settings_appearance),
        subtitle: Text(context.watch<ThemeProvider>().currentLabel(context)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => e.openPage(const AppearanceSettingsScreen()),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.location_on_outlined),
        title: Text(l10n.settings_location),
        subtitle: Text(e.locationSubtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: e.onLocation,
      ),
      if (Platform.isAndroid) ...[
        const Divider(),
        ListTile(
          leading: const Icon(Icons.battery_saver),
          title: Text(l10n.settings_batteryOptimization),
          subtitle: Text(
            e.batteryOptIgnored
                ? l10n.settings_batteryOptimizationIgnored
                : l10n.settings_batteryOptimizationSub,
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: e.onBatteryOptimization,
        ),
      ],
    ];
  }

  static List<Widget> security(BuildContext context, SettingsEntries e) {
    final l10n = e.l10n;
    return [
      ListTile(
        leading: const Icon(Icons.lock_reset),
        title: Text(l10n.settings_changePassword),
        subtitle: Text(l10n.settings_changePasswordSub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => e.openPage(const ChangePasswordScreen()),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.fingerprint),
        title: Text(l10n.settings_biometric),
        subtitle: Text(
          !e.biometricLoading && !e.biometricSupported
              ? l10n.settings_biometricNotSupported
              : l10n.settings_biometricSub,
        ),
        trailing: e.biometricLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Switch(
                value: e.biometricEnabled,
                onChanged: e.biometricSupported ? e.onBiometricChanged : null,
              ),
      ),
      // 应用锁：打开 App 时先验证身份。手机默认开，电脑默认关。
      if (e.appLockSupported) ...[
        const Divider(),
        ListTile(
          leading: const Icon(Icons.screen_lock_portrait_outlined),
          title: Text(l10n.settings_appLock),
          subtitle: Text(l10n.settings_appLockSub),
          trailing: Switch(
            value: e.appLockEnabled,
            onChanged: e.onAppLockChanged,
          ),
        ),
      ],
      // 用生物识别解锁主机：本质是「用 Touch ID 保护设备凭据的使用」。
      if (e.biometricMethod.isNotEmpty) ...[
        const Divider(),
        ListTile(
          leading: const Icon(Icons.key_outlined),
          title: Text(l10n.settings_biometricUnlock(e.biometricMethod)),
          subtitle: Text(l10n.settings_biometricUnlockSub),
          trailing: Switch(
            value: e.biometricUnlockEnabled,
            onChanged: e.onBiometricUnlockChanged,
          ),
        ),
      ],
    ];
  }

  static List<Widget> hostPouch(BuildContext context, SettingsEntries e) {
    final l10n = e.l10n;
    return [
      ListTile(
        leading: const Icon(Icons.inventory_2_outlined),
        title: Text(l10n.storage_manageTitle),
        subtitle: Text(l10n.storage_settingsEntrySub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => e.openPage(const StorageSpaceManageScreen()),
      ),
      if (e.pouchName.isNotEmpty) ...[
        const Divider(),
        ListTile(
          leading: const Icon(Icons.drive_file_rename_outline),
          title: Text(l10n.settings_renamePouch),
          subtitle: Text(e.pouchName),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => e.onRenamePouch?.call(context),
        ),
      ],
      const Divider(),
      ListTile(
        leading: const Icon(Icons.inventory_2_outlined),
        title: Text(l10n.settings_switchPouch),
        subtitle: e.pouchName.isEmpty
            ? null
            : Text(l10n.settings_switchPouchCurrent(e.pouchName, e.pouchHost)),
        onTap: () => e.onSwitchPouch?.call(context),
      ),
      // 主机相关的两项只在桌面平台出现。
      if (!(Platform.isAndroid || Platform.isIOS)) ...[
        const Divider(),
        ListTile(
          leading: const Icon(Icons.dns_outlined),
          title: Text(l10n.contacts_host),
          subtitle: Text(l10n.hostSetup_title),
          trailing: const Icon(Icons.chevron_right),
          onTap: e.onHostSetup,
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.cloud_outlined),
          title: Text(l10n.hostConfig_title),
          subtitle: Text(l10n.hostConfig_subtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => e.openPage(const HostConfigScreen()),
        ),
      ],
    ];
  }

  static List<Widget> developer(BuildContext context, SettingsEntries e) {
    final l10n = e.l10n;
    return [
      ListTile(
        leading: const Icon(Icons.psychology),
        title: Text(l10n.settings_inferenceLog),
        subtitle: Text(l10n.settings_inferenceLogSub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          LayoutUtils.openFloatingPanel(
            context: context,
            key: 'inference_log',
            title: l10n.settings_inferenceLog,
            builder: (context) => const InferenceLogScreen(embedded: true),
          );
        },
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.article_outlined),
        title: Text(l10n.settings_systemLog),
        subtitle: Text(l10n.settings_systemLogSub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          LayoutUtils.openFloatingPanel(
            context: context,
            key: 'system_log',
            title: l10n.settings_systemLog,
            builder: (context) => const LogViewerScreen(embedded: true),
          );
        },
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.medical_information_outlined),
        title: Text(l10n.settings_diagBundle),
        subtitle: Text(l10n.settings_diagBundleSub),
        trailing: const Icon(Icons.ios_share),
        onTap: () async {
          // 一键打包：用户主动触发，不常驻、不自动上传，由系统分享面板决定发给谁。
          final messenger = ScaffoldMessenger.of(context);
          messenger.showSnackBar(
            SnackBar(content: Text(l10n.diag_bundleWorking)),
          );
          try {
            final result =
                await DiagnosticBundleService.instance.createAndShare();
            if (!context.mounted) return;
            messenger.showSnackBar(
              SnackBar(content: Text('${l10n.diag_bundleDone} (${result.partCount})')),
            );
          } catch (err) {
            if (!context.mounted) return;
            messenger.showSnackBar(
              SnackBar(content: Text('${l10n.diag_bundleFailed}: $err')),
            );
          }
        },
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.radar_outlined),
        title: Text(l10n.settings_diagScan),
        subtitle: Text(l10n.settings_diagScanSub),
        trailing: const Icon(Icons.play_arrow),
        onTap: () async {
          // 一次性巡检：不常驻、不轮询，只在用户点这里时扫一遍。
          final messenger = ScaffoldMessenger.of(context);
          messenger.showSnackBar(
            SnackBar(content: Text(l10n.diag_scanWorking)),
          );
          try {
            final report = await DiagnosticScanService.instance.scan();
            if (!context.mounted) return;
            final mutable = List<DiagnosticFinding>.from(report.findings);
            await showDialog<void>(
              context: context,
              builder: (dialogContext) => StatefulBuilder(
                builder: (dialogContext, setDialogState) => AlertDialog(
                  title: Text(report.findings.isEmpty
                      ? l10n.diag_scanEmpty
                      : '${l10n.diag_scanDone} (${mutable.length})'),
                  content: SingleChildScrollView(
                    child: mutable.isEmpty
                        ? Text(l10n.diag_scanEmpty)
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: mutable
                                .map((f) => ListTile(
                                      dense: true,
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(
                                        '[${f.severity}] ${f.signature} ×${f.count}',
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                      subtitle: Text(
                                        f.suggestedNextStep,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      trailing: TextButton(
                                        onPressed: () async {
                                          await DiagnosticScanService.instance
                                              .ack(f.signature,
                                                  reason:
                                                      'dismissed from settings');
                                          setDialogState(() =>
                                              mutable.removeWhere((x) =>
                                                  x.signature == f.signature));
                                        },
                                        child: Text(l10n.diag_ack),
                                      ),
                                    ))
                                .toList(),
                          ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: Text(l10n.common_ok),
                    ),
                  ],
                ),
              ),
            );
          } catch (err) {
            if (!context.mounted) return;
            messenger.showSnackBar(
              SnackBar(content: Text('${l10n.diag_scanFailed}: $err')),
            );
          }
        },
      ),
      const Divider(),
      // AI 应用平台 Phase 0 延迟 spike 的调试入口：局域网 / 经中继各跑
      // 200 次 app/echo，量 p50 / p95 / p99。只在用户点开时连接，不常驻。
      ListTile(
        leading: const Icon(Icons.speed_outlined),
        title: const Text('App 帧 echo 延迟（调试）'),
        subtitle: const Text(
          '局域网 / 经中继各 200 次往返，记录 p50/p95/p99；'
          '测量期间主连接会暂时中断，结束后自动恢复',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => e.openPage(const AppFrameEchoScreen()),
      ),
    ];
  }

  static List<Widget> about(BuildContext context, SettingsEntries e) {
    final l10n = e.l10n;
    return [
      ListTile(
        leading: const Icon(Icons.info),
        title: Text(l10n.settings_about),
        subtitle: FutureBuilder<PackageInfo>(
          future: PackageInfo.fromPlatform(),
          builder: (context, snapshot) {
            final version = snapshot.data?.version ?? '';
            return Text('v$version');
          },
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: e.onAbout,
      ),
      const CheckForUpdatesListTile(),
      ListTile(
        leading: const Icon(Icons.privacy_tip_outlined),
        title: Text(l10n.settings_privacyPolicy),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => e.openPage(const PrivacyPolicyScreen()),
      ),
      ListTile(
        leading: const Icon(Icons.description_outlined),
        title: Text(l10n.settings_termsOfService),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => e.openPage(const PrivacyPolicyScreen(showTerms: true)),
      ),
    ];
  }

  /// 「我的」里用到的能力项（模型、指令集、技能、CLI、事件、定时任务）。
  ///
  /// 这些不是偏好设置，放在「我的」里；桌面才多一项定时任务。
  static List<Widget> capabilities(
    BuildContext context, {
    required AppLocalizations l10n,
    required Future<void> Function(Widget page) openPage,
  }) {
    return [
      if (HostModelCatalog.appliesToThisDevice)
        // 手机端模型名单在主机上，数量和模型管理页保持同一来源；
        // 主机还没登录时退回本机注册表（与模型管理页的行为一致）。
        ListenableBuilder(
          listenable: HostModelCatalog.instance,
          builder: (context, _) {
            final catalog = HostModelCatalog.instance;
            // 进「我的」就预热，不用等打开模型管理页才有数量。ensureLoaded
            // 自己会在登录态变化时重读，所以这里不设「有主机才调用」的前提。
            unawaited(catalog.ensureLoaded());
            final count = catalog.hasHost
                ? catalog.models?.length
                : (catalog.sessionUnavailable
                    ? null
                    : ModelRegistry.instance.definitions.length);
            return ListTile(
              leading: const ModelIcon(),
              title: Text(l10n.toolModel_managementTitle),
              subtitle: Text(
                count != null
                    ? l10n.toolModel_count(count)
                    : (catalog.sessionUnavailable || catalog.offline)
                        ? l10n.toolModel_hostOffline
                        : l10n.common_loading,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openPage(const ModelManagementScreen()),
            );
          },
        )
      else
        ListTile(
          leading: const ModelIcon(),
          title: Text(l10n.toolModel_managementTitle),
          subtitle: Text(
            l10n.toolModel_count(ModelRegistry.instance.definitions.length),
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPage(const ModelManagementScreen()),
        ),
      const Divider(),
      ListTile(
        key: const Key('settings-miniapp-apps'),
        leading: const Icon(Icons.apps_outlined),
        title: Text(l10n.miniapp_myApps),
        subtitle: Text(l10n.miniapp_myAppsSub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(
          MiniAppInstalledAppsScreen(
            service: getIt.isRegistered<MiniAppInstallService>()
                ? getIt<MiniAppInstallService>()
                : MiniAppInstallService(),
          ),
        ),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.playlist_add_check_outlined),
        title: Text(l10n.instructionSet_title),
        subtitle: Text(l10n.instructionSet_subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(const InstructionSetScreen()),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.auto_awesome_outlined),
        title: Text(l10n.skillMgmt_title),
        subtitle: Text(
          SkillRegistry.instance.skills.isEmpty
              ? l10n.settings_skillsSub
              : l10n.skillMgmt_skillCount(SkillRegistry.instance.skills.length),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(const SkillManagementScreen()),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.terminal),
        title: Text(l10n.osTool_configTitle),
        subtitle: Text(l10n.settings_cliSub),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(const CliConfigManagementScreen()),
      ),
      const Divider(),
      ListTile(
        leading: const Icon(Icons.sensors),
        title: Text(l10n.eventMgmt_title),
        subtitle: Text(l10n.eventMgmt_subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openPage(const EventManagementScreen()),
      ),
      if (!(Platform.isAndroid || Platform.isIOS)) ...[
        const Divider(),
        ListTile(
          leading: const Icon(Icons.schedule),
          title: Text(l10n.scheduledTasks_title),
          subtitle: Text(l10n.scheduledTasks_description),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPage(const ScheduledTasksManagementScreen()),
        ),
      ],
    ];
  }

  /// 「我的」里的个人档案入口（名片点开的那页）。
  static Widget profileTile(
    BuildContext context, {
    required AppLocalizations l10n,
    required Future<void> Function(Widget page) openPage,
  }) {
    return ListTile(
      leading: const Icon(Icons.person),
      title: Text(l10n.settings_userProfile),
      subtitle: Text(l10n.settings_userProfileSub),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => openPage(const UserProfileSettingsScreen()),
    );
  }

  /// 关于对话框。原来在 SettingsScreen 里，抽出来给「关于」分区用。
  static Future<void> showAbout(
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    final packageInfo = await PackageInfo.fromPlatform();
    if (!context.mounted) return;
    showAboutDialog(
      context: context,
      applicationName: l10n.appTitle,
      applicationVersion: packageInfo.version,
      applicationLegalese: l10n.about_legalese,
      applicationIcon: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.asset(
          'assets/images/shepaw_icon.png',
          width: 48,
          height: 48,
        ),
      ),
      children: [
        const SizedBox(height: 12),
        Text(l10n.about_content),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () async {
              final uri = Uri.parse('https://github.com/shepaw/shepaw');
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            },
            child: Text(l10n.about_sourceRepo),
          ),
        ),
      ],
    );
  }
}

/// 桌面设置右栏：自己持一份 [SettingsModel] 加载分类需要的状态，
/// 按 [category] 渲染对应的几项。
class SettingsCategoryPane extends StatefulWidget {
  const SettingsCategoryPane({super.key, required this.category});

  final SettingsCategory category;

  @override
  State<SettingsCategoryPane> createState() => _SettingsCategoryPaneState();
}

class _SettingsCategoryPaneState extends State<SettingsCategoryPane> {
  late final SettingsModel _model = SettingsModel();

  @override
  void initState() {
    super.initState();
    unawaited(_model.init());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: _model,
      builder: (context, _) => SettingsCategoryPage(
        category: widget.category,
        entries: _entries(l10n),
      ),
    );
  }

  SettingsEntries _entries(AppLocalizations l10n) => SettingsEntries(
        l10n: l10n,
        openPage: (page) => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => page),
        ),
        biometricLoading: _model.biometricLoading,
        biometricSupported: _model.biometricSupported,
        biometricEnabled: _model.biometricEnabled,
        onBiometricChanged: (v) => _model.setBiometric(context, v),
        batteryOptIgnored: _model.batteryOptIgnored,
        onBatteryOptimization: () => _model.openBatteryOptimization(context),
        locationSubtitle: _model.locationSubtitle(l10n),
        onLocation: () async {
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => const LocationSettingsScreen(),
            ),
          );
          await _model.loadLocationState();
        },
        pouchName: _model.pouchName,
        pouchHost: _model.pouchHost,
        onRenamePouch: (ctx) => _model.renamePouch(ctx),
        onSwitchPouch: (ctx) => _model.confirmSwitchPouch(ctx),
        // 必须走根 Navigator：右栏是子 Navigator，它的 onGenerateRoute 不看
        // 路由名；而主机流程内部靠 pushReplacementNamed 在命名路由之间跳转。
        onHostSetup: () =>
            Navigator.of(context, rootNavigator: true).pushNamed('/host-setup'),
        onAbout: () => SettingsSections.showAbout(context, l10n),
      );
}

/// 桌面设置的中栏分类页：只显示 [category] 对应的那几项。
class SettingsCategoryPage extends StatelessWidget {
  const SettingsCategoryPage({
    super.key,
    required this.category,
    required this.entries,
  });

  final SettingsCategory category;
  final SettingsEntries entries;

  @override
  Widget build(BuildContext context) {
    final l10n = entries.l10n;
    final children = switch (category) {
      SettingsCategory.general => SettingsSections.general(context, entries),
      SettingsCategory.security => SettingsSections.security(context, entries),
      SettingsCategory.hostPouch =>
        SettingsSections.hostPouch(context, entries),
      SettingsCategory.developer =>
        SettingsSections.developer(context, entries),
      SettingsCategory.about => SettingsSections.about(context, entries),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(category.title(l10n)),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        children: children,
      ),
    );
  }
}
