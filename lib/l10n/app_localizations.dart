import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In zh, this message translates to:
  /// **'惜宝'**
  String get appTitle;

  /// No description provided for @appVersion.
  ///
  /// In zh, this message translates to:
  /// **'ShePaw v1.0.0'**
  String get appVersion;

  /// No description provided for @appDescription.
  ///
  /// In zh, this message translates to:
  /// **'专为 AI Agent 设计的即时通讯软件'**
  String get appDescription;

  /// No description provided for @about_content.
  ///
  /// In zh, this message translates to:
  /// **'惜宝（ShePaw）是一款专为 AI Agent 设计的即时通讯软件。她可以是你的 AI 灵宠。相处越久，会越懂你。\n\n每个人都可以有多个 AI 助手，和一个「她」。数据默认留在本机，由你掌控。'**
  String get about_content;

  /// No description provided for @about_legalese.
  ///
  /// In zh, this message translates to:
  /// **'© 2026 ShePaw Contributors。以 MIT 许可证发布。'**
  String get about_legalese;

  /// No description provided for @about_sourceRepo.
  ///
  /// In zh, this message translates to:
  /// **'查看开源仓库'**
  String get about_sourceRepo;

  /// No description provided for @common_cancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get common_cancel;

  /// No description provided for @common_confirm.
  ///
  /// In zh, this message translates to:
  /// **'确认'**
  String get common_confirm;

  /// No description provided for @common_save.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get common_save;

  /// No description provided for @common_delete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get common_delete;

  /// No description provided for @common_edit.
  ///
  /// In zh, this message translates to:
  /// **'编辑'**
  String get common_edit;

  /// No description provided for @common_modify.
  ///
  /// In zh, this message translates to:
  /// **'修改'**
  String get common_modify;

  /// No description provided for @common_close.
  ///
  /// In zh, this message translates to:
  /// **'关闭'**
  String get common_close;

  /// No description provided for @common_loading.
  ///
  /// In zh, this message translates to:
  /// **'正在加载...'**
  String get common_loading;

  /// No description provided for @common_retry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get common_retry;

  /// No description provided for @common_ok.
  ///
  /// In zh, this message translates to:
  /// **'知道了'**
  String get common_ok;

  /// No description provided for @common_copy.
  ///
  /// In zh, this message translates to:
  /// **'复制'**
  String get common_copy;

  /// No description provided for @common_reply.
  ///
  /// In zh, this message translates to:
  /// **'回复'**
  String get common_reply;

  /// No description provided for @common_search.
  ///
  /// In zh, this message translates to:
  /// **'搜索'**
  String get common_search;

  /// No description provided for @common_savedStatus.
  ///
  /// In zh, this message translates to:
  /// **'已保存'**
  String get common_savedStatus;

  /// No description provided for @common_refresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新'**
  String get common_refresh;

  /// No description provided for @common_clear.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get common_clear;

  /// No description provided for @common_optional.
  ///
  /// In zh, this message translates to:
  /// **'可选'**
  String get common_optional;

  /// No description provided for @common_listSeparator.
  ///
  /// In zh, this message translates to:
  /// **'、'**
  String get common_listSeparator;

  /// No description provided for @common_featureComingSoon.
  ///
  /// In zh, this message translates to:
  /// **'功能即将推出'**
  String get common_featureComingSoon;

  /// No description provided for @common_operationFailed.
  ///
  /// In zh, this message translates to:
  /// **'操作失败: {error}'**
  String common_operationFailed(String error);

  /// No description provided for @common_error.
  ///
  /// In zh, this message translates to:
  /// **'错误: {error}'**
  String common_error(String error);

  /// No description provided for @splash_loading.
  ///
  /// In zh, this message translates to:
  /// **'正在加载...'**
  String get splash_loading;

  /// No description provided for @login_title.
  ///
  /// In zh, this message translates to:
  /// **'惜宝'**
  String get login_title;

  /// No description provided for @login_subtitle.
  ///
  /// In zh, this message translates to:
  /// **'请输入密码解锁'**
  String get login_subtitle;

  /// No description provided for @login_password.
  ///
  /// In zh, this message translates to:
  /// **'密码'**
  String get login_password;

  /// No description provided for @login_passwordHint.
  ///
  /// In zh, this message translates to:
  /// **'请输入您的密码'**
  String get login_passwordHint;

  /// No description provided for @login_button.
  ///
  /// In zh, this message translates to:
  /// **'登录'**
  String get login_button;

  /// No description provided for @login_forgotPassword.
  ///
  /// In zh, this message translates to:
  /// **'忘记密码？'**
  String get login_forgotPassword;

  /// No description provided for @login_emptyPassword.
  ///
  /// In zh, this message translates to:
  /// **'请输入密码'**
  String get login_emptyPassword;

  /// No description provided for @login_tooManyAttempts.
  ///
  /// In zh, this message translates to:
  /// **'密码错误次数过多，请稍后再试'**
  String get login_tooManyAttempts;

  /// No description provided for @login_wrongPassword.
  ///
  /// In zh, this message translates to:
  /// **'密码错误，请重试 ({attempts}/3)'**
  String login_wrongPassword(int attempts);

  /// No description provided for @login_failed.
  ///
  /// In zh, this message translates to:
  /// **'登录失败: {error}'**
  String login_failed(String error);

  /// No description provided for @login_resetPasswordTitle.
  ///
  /// In zh, this message translates to:
  /// **'重置密码'**
  String get login_resetPasswordTitle;

  /// No description provided for @login_resetPasswordContent.
  ///
  /// In zh, this message translates to:
  /// **'重置密码后将进入全新的数据空间。'**
  String get login_resetPasswordContent;

  /// No description provided for @login_resetPasswordVaultHint.
  ///
  /// In zh, this message translates to:
  /// **'旧数据会被安全加密保存，您可以随时通过 设置 → 历史数据保险库 用旧密码恢复。'**
  String get login_resetPasswordVaultHint;

  /// No description provided for @login_confirmReset.
  ///
  /// In zh, this message translates to:
  /// **'确认重置'**
  String get login_confirmReset;

  /// No description provided for @passwordSetup_title.
  ///
  /// In zh, this message translates to:
  /// **'设置登录密码'**
  String get passwordSetup_title;

  /// No description provided for @passwordSetup_subtitle.
  ///
  /// In zh, this message translates to:
  /// **'请设置一个安全的密码来保护您的账户'**
  String get passwordSetup_subtitle;

  /// No description provided for @passwordSetup_password.
  ///
  /// In zh, this message translates to:
  /// **'设置密码'**
  String get passwordSetup_password;

  /// No description provided for @passwordSetup_passwordHint.
  ///
  /// In zh, this message translates to:
  /// **'至少6位，包含字母和数字'**
  String get passwordSetup_passwordHint;

  /// No description provided for @passwordSetup_confirmPassword.
  ///
  /// In zh, this message translates to:
  /// **'确认密码'**
  String get passwordSetup_confirmPassword;

  /// No description provided for @passwordSetup_confirmPasswordHint.
  ///
  /// In zh, this message translates to:
  /// **'请再次输入密码'**
  String get passwordSetup_confirmPasswordHint;

  /// No description provided for @passwordSetup_submit.
  ///
  /// In zh, this message translates to:
  /// **'完成设置'**
  String get passwordSetup_submit;

  /// No description provided for @passwordSetup_requirementsTitle.
  ///
  /// In zh, this message translates to:
  /// **'密码要求：'**
  String get passwordSetup_requirementsTitle;

  /// No description provided for @passwordSetup_reqLength.
  ///
  /// In zh, this message translates to:
  /// **'长度6-20位'**
  String get passwordSetup_reqLength;

  /// No description provided for @passwordSetup_reqAlphaNum.
  ///
  /// In zh, this message translates to:
  /// **'包含字母和数字'**
  String get passwordSetup_reqAlphaNum;

  /// No description provided for @passwordSetup_reqSpecialChars.
  ///
  /// In zh, this message translates to:
  /// **'建议使用特殊字符增强安全性'**
  String get passwordSetup_reqSpecialChars;

  /// No description provided for @passwordSetup_emptyPassword.
  ///
  /// In zh, this message translates to:
  /// **'请输入密码'**
  String get passwordSetup_emptyPassword;

  /// No description provided for @passwordSetup_tooShort.
  ///
  /// In zh, this message translates to:
  /// **'密码长度至少6位'**
  String get passwordSetup_tooShort;

  /// No description provided for @passwordSetup_tooLong.
  ///
  /// In zh, this message translates to:
  /// **'密码长度不超过20位'**
  String get passwordSetup_tooLong;

  /// No description provided for @passwordSetup_needAlphaNum.
  ///
  /// In zh, this message translates to:
  /// **'密码必须包含字母和数字'**
  String get passwordSetup_needAlphaNum;

  /// No description provided for @passwordSetup_mismatch.
  ///
  /// In zh, this message translates to:
  /// **'两次输入的密码不一致'**
  String get passwordSetup_mismatch;

  /// No description provided for @passwordSetup_setFailed.
  ///
  /// In zh, this message translates to:
  /// **'密码设置失败，请重试'**
  String get passwordSetup_setFailed;

  /// No description provided for @passwordSetup_errorOccurred.
  ///
  /// In zh, this message translates to:
  /// **'发生错误: {error}'**
  String passwordSetup_errorOccurred(String error);

  /// No description provided for @passwordSetup_agreePrefix.
  ///
  /// In zh, this message translates to:
  /// **'我已阅读并同意'**
  String get passwordSetup_agreePrefix;

  /// No description provided for @passwordSetup_and.
  ///
  /// In zh, this message translates to:
  /// **'和'**
  String get passwordSetup_and;

  /// No description provided for @passwordSetup_termsNotAccepted.
  ///
  /// In zh, this message translates to:
  /// **'请先阅读并同意服务条款和隐私政策'**
  String get passwordSetup_termsNotAccepted;

  /// No description provided for @changePassword_title.
  ///
  /// In zh, this message translates to:
  /// **'修改密码'**
  String get changePassword_title;

  /// No description provided for @changePassword_currentPassword.
  ///
  /// In zh, this message translates to:
  /// **'当前密码'**
  String get changePassword_currentPassword;

  /// No description provided for @changePassword_currentPasswordHint.
  ///
  /// In zh, this message translates to:
  /// **'请输入当前密码'**
  String get changePassword_currentPasswordHint;

  /// No description provided for @changePassword_newPassword.
  ///
  /// In zh, this message translates to:
  /// **'新密码'**
  String get changePassword_newPassword;

  /// No description provided for @changePassword_newPasswordHint.
  ///
  /// In zh, this message translates to:
  /// **'至少6位，包含字母和数字'**
  String get changePassword_newPasswordHint;

  /// No description provided for @changePassword_confirmNewPassword.
  ///
  /// In zh, this message translates to:
  /// **'确认新密码'**
  String get changePassword_confirmNewPassword;

  /// No description provided for @changePassword_confirmNewPasswordHint.
  ///
  /// In zh, this message translates to:
  /// **'请再次输入新密码'**
  String get changePassword_confirmNewPasswordHint;

  /// No description provided for @changePassword_submit.
  ///
  /// In zh, this message translates to:
  /// **'确认修改'**
  String get changePassword_submit;

  /// No description provided for @changePassword_requirementsTitle.
  ///
  /// In zh, this message translates to:
  /// **'新密码要求：'**
  String get changePassword_requirementsTitle;

  /// No description provided for @changePassword_reqLength.
  ///
  /// In zh, this message translates to:
  /// **'长度6-20位'**
  String get changePassword_reqLength;

  /// No description provided for @changePassword_reqAlphaNum.
  ///
  /// In zh, this message translates to:
  /// **'包含字母和数字'**
  String get changePassword_reqAlphaNum;

  /// No description provided for @changePassword_reqDifferent.
  ///
  /// In zh, this message translates to:
  /// **'不能与当前密码相同'**
  String get changePassword_reqDifferent;

  /// No description provided for @changePassword_emptyCurrentPassword.
  ///
  /// In zh, this message translates to:
  /// **'请输入当前密码'**
  String get changePassword_emptyCurrentPassword;

  /// No description provided for @changePassword_sameAsOld.
  ///
  /// In zh, this message translates to:
  /// **'新密码不能与当前密码相同'**
  String get changePassword_sameAsOld;

  /// No description provided for @changePassword_newMismatch.
  ///
  /// In zh, this message translates to:
  /// **'两次输入的新密码不一致'**
  String get changePassword_newMismatch;

  /// No description provided for @changePassword_success.
  ///
  /// In zh, this message translates to:
  /// **'密码修改成功'**
  String get changePassword_success;

  /// No description provided for @changePassword_wrongCurrent.
  ///
  /// In zh, this message translates to:
  /// **'当前密码错误，请重试'**
  String get changePassword_wrongCurrent;

  /// No description provided for @changePassword_failed.
  ///
  /// In zh, this message translates to:
  /// **'修改失败: {error}'**
  String changePassword_failed(String error);

  /// No description provided for @home_noAgents.
  ///
  /// In zh, this message translates to:
  /// **'暂无 Agent'**
  String get home_noAgents;

  /// No description provided for @home_noAgentsHint.
  ///
  /// In zh, this message translates to:
  /// **'连上 Hub 后，它的 Agent 会出现在这里'**
  String get home_noAgentsHint;

  /// No description provided for @home_noMessages.
  ///
  /// In zh, this message translates to:
  /// **'暂无消息'**
  String get home_noMessages;

  /// No description provided for @home_draftPrefix.
  ///
  /// In zh, this message translates to:
  /// **'[草稿]'**
  String get home_draftPrefix;

  /// No description provided for @home_typing.
  ///
  /// In zh, this message translates to:
  /// **'对方正在输入...'**
  String get home_typing;

  /// No description provided for @home_statusOnline.
  ///
  /// In zh, this message translates to:
  /// **'在线'**
  String get home_statusOnline;

  /// No description provided for @home_statusOffline.
  ///
  /// In zh, this message translates to:
  /// **'离线'**
  String get home_statusOffline;

  /// No description provided for @home_statusThinking.
  ///
  /// In zh, this message translates to:
  /// **'思考中'**
  String get home_statusThinking;

  /// No description provided for @home_yesterday.
  ///
  /// In zh, this message translates to:
  /// **'昨天'**
  String get home_yesterday;

  /// No description provided for @home_weekMon.
  ///
  /// In zh, this message translates to:
  /// **'周一'**
  String get home_weekMon;

  /// No description provided for @home_weekTue.
  ///
  /// In zh, this message translates to:
  /// **'周二'**
  String get home_weekTue;

  /// No description provided for @home_weekWed.
  ///
  /// In zh, this message translates to:
  /// **'周三'**
  String get home_weekWed;

  /// No description provided for @home_weekThu.
  ///
  /// In zh, this message translates to:
  /// **'周四'**
  String get home_weekThu;

  /// No description provided for @home_weekFri.
  ///
  /// In zh, this message translates to:
  /// **'周五'**
  String get home_weekFri;

  /// No description provided for @home_weekSat.
  ///
  /// In zh, this message translates to:
  /// **'周六'**
  String get home_weekSat;

  /// No description provided for @home_weekSun.
  ///
  /// In zh, this message translates to:
  /// **'周日'**
  String get home_weekSun;

  /// No description provided for @home_addAgent.
  ///
  /// In zh, this message translates to:
  /// **'添加智能体'**
  String get home_addAgent;

  /// No description provided for @home_createGroup.
  ///
  /// In zh, this message translates to:
  /// **'创建群组'**
  String get home_createGroup;

  /// No description provided for @home_addDevice.
  ///
  /// In zh, this message translates to:
  /// **'设备配对'**
  String get home_addDevice;

  /// No description provided for @home_markRead.
  ///
  /// In zh, this message translates to:
  /// **'标为已读'**
  String get home_markRead;

  /// No description provided for @home_deleteConversation.
  ///
  /// In zh, this message translates to:
  /// **'删除会话'**
  String get home_deleteConversation;

  /// No description provided for @home_deleteConversationConfirm.
  ///
  /// In zh, this message translates to:
  /// **'删除后该会话的历史消息不可恢复。'**
  String get home_deleteConversationConfirm;

  /// No description provided for @home_scanConnect.
  ///
  /// In zh, this message translates to:
  /// **'扫码连接'**
  String get home_scanConnect;

  /// No description provided for @home_addAgentInstance.
  ///
  /// In zh, this message translates to:
  /// **'添加 Agent 实例'**
  String get home_addAgentInstance;

  /// No description provided for @home_searchEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索 Agent、群组、消息和设备聊天'**
  String get home_searchEmptyHint;

  /// No description provided for @home_searchNoResults.
  ///
  /// In zh, this message translates to:
  /// **'未找到相关结果'**
  String get home_searchNoResults;

  /// No description provided for @home_searchSectionAgents.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get home_searchSectionAgents;

  /// No description provided for @home_searchSectionGroups.
  ///
  /// In zh, this message translates to:
  /// **'群组'**
  String get home_searchSectionGroups;

  /// No description provided for @home_searchSectionMessages.
  ///
  /// In zh, this message translates to:
  /// **'消息'**
  String get home_searchSectionMessages;

  /// No description provided for @home_searchSectionPeerMessages.
  ///
  /// In zh, this message translates to:
  /// **'设备聊天'**
  String get home_searchSectionPeerMessages;

  /// No description provided for @home_agentsCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} agents'**
  String home_agentsCount(int count);

  /// No description provided for @home_collapsePeerAgents.
  ///
  /// In zh, this message translates to:
  /// **'折叠 Agent'**
  String get home_collapsePeerAgents;

  /// No description provided for @home_expandPeerAgents.
  ///
  /// In zh, this message translates to:
  /// **'展开 Agent'**
  String get home_expandPeerAgents;

  /// No description provided for @drawer_myProfile.
  ///
  /// In zh, this message translates to:
  /// **'我的资料'**
  String get drawer_myProfile;

  /// No description provided for @drawer_newAgent.
  ///
  /// In zh, this message translates to:
  /// **'新建 Agent'**
  String get drawer_newAgent;

  /// No description provided for @drawer_newGroup.
  ///
  /// In zh, this message translates to:
  /// **'新建群组'**
  String get drawer_newGroup;

  /// No description provided for @drawer_newDevice.
  ///
  /// In zh, this message translates to:
  /// **'新建设备'**
  String get drawer_newDevice;

  /// No description provided for @drawer_settings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get drawer_settings;

  /// No description provided for @nav_chats.
  ///
  /// In zh, this message translates to:
  /// **'对话'**
  String get nav_chats;

  /// No description provided for @nav_agents.
  ///
  /// In zh, this message translates to:
  /// **'智能体'**
  String get nav_agents;

  /// No description provided for @nav_settings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get nav_settings;

  /// No description provided for @nav_mine.
  ///
  /// In zh, this message translates to:
  /// **'我的'**
  String get nav_mine;

  /// No description provided for @nav_flows.
  ///
  /// In zh, this message translates to:
  /// **'工作流'**
  String get nav_flows;

  /// No description provided for @mine_sectionContent.
  ///
  /// In zh, this message translates to:
  /// **'我的内容'**
  String get mine_sectionContent;

  /// No description provided for @mine_sectionCapabilities.
  ///
  /// In zh, this message translates to:
  /// **'能力'**
  String get mine_sectionCapabilities;

  /// No description provided for @mine_profileUnnamed.
  ///
  /// In zh, this message translates to:
  /// **'未填写昵称'**
  String get mine_profileUnnamed;

  /// No description provided for @drawer_logout.
  ///
  /// In zh, this message translates to:
  /// **'退出登录'**
  String get drawer_logout;

  /// No description provided for @logout_confirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认退出'**
  String get logout_confirmTitle;

  /// No description provided for @logout_confirmContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要退出登录吗？'**
  String get logout_confirmContent;

  /// No description provided for @settings_title.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get settings_title;

  /// No description provided for @settings_security.
  ///
  /// In zh, this message translates to:
  /// **'安全'**
  String get settings_security;

  /// No description provided for @settings_changePassword.
  ///
  /// In zh, this message translates to:
  /// **'修改密码'**
  String get settings_changePassword;

  /// No description provided for @settings_changePasswordSub.
  ///
  /// In zh, this message translates to:
  /// **'修改您的登录密码'**
  String get settings_changePasswordSub;

  /// No description provided for @settings_dataVault.
  ///
  /// In zh, this message translates to:
  /// **'历史数据保险库'**
  String get settings_dataVault;

  /// No description provided for @settings_dataVaultSub.
  ///
  /// In zh, this message translates to:
  /// **'查看并恢复重置密码前的数据备份'**
  String get settings_dataVaultSub;

  /// No description provided for @vault_emptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'暂无历史备份'**
  String get vault_emptyTitle;

  /// No description provided for @vault_emptyDesc.
  ///
  /// In zh, this message translates to:
  /// **'每次重置密码时，旧数据会自动\n加密保存到此处'**
  String get vault_emptyDesc;

  /// No description provided for @vault_infoBanner.
  ///
  /// In zh, this message translates to:
  /// **'每次重置密码时，旧数据会自动加密保存。\n点击「恢复」并输入对应的旧密码即可还原数据。'**
  String get vault_infoBanner;

  /// No description provided for @vault_restoreTitle.
  ///
  /// In zh, this message translates to:
  /// **'恢复旧数据'**
  String get vault_restoreTitle;

  /// No description provided for @vault_backupTime.
  ///
  /// In zh, this message translates to:
  /// **'备份时间: {date}'**
  String vault_backupTime(String date);

  /// No description provided for @vault_fileSize.
  ///
  /// In zh, this message translates to:
  /// **'文件大小: {size}'**
  String vault_fileSize(String size);

  /// No description provided for @vault_size.
  ///
  /// In zh, this message translates to:
  /// **'大小: {size}'**
  String vault_size(String size);

  /// No description provided for @vault_restorePasswordPrompt.
  ///
  /// In zh, this message translates to:
  /// **'请输入该备份对应的旧密码以解锁：'**
  String get vault_restorePasswordPrompt;

  /// No description provided for @vault_oldPassword.
  ///
  /// In zh, this message translates to:
  /// **'旧密码'**
  String get vault_oldPassword;

  /// No description provided for @vault_restoreWarning.
  ///
  /// In zh, this message translates to:
  /// **'恢复将覆盖当前所有数据，此操作不可撤销。'**
  String get vault_restoreWarning;

  /// No description provided for @vault_confirmRestore.
  ///
  /// In zh, this message translates to:
  /// **'确认恢复'**
  String get vault_confirmRestore;

  /// No description provided for @vault_emptyPassword.
  ///
  /// In zh, this message translates to:
  /// **'请输入旧密码'**
  String get vault_emptyPassword;

  /// No description provided for @vault_restoreFailed.
  ///
  /// In zh, this message translates to:
  /// **'密码错误或备份文件损坏，请重试'**
  String get vault_restoreFailed;

  /// No description provided for @vault_restoreSuccess.
  ///
  /// In zh, this message translates to:
  /// **'数据恢复成功！请重启应用以加载恢复的数据。'**
  String get vault_restoreSuccess;

  /// No description provided for @vault_deleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除备份'**
  String get vault_deleteTitle;

  /// No description provided for @vault_deleteConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定要永久删除此备份？\n\n备份时间: {date}\n删除后数据将无法恢复。'**
  String vault_deleteConfirm(String date);

  /// No description provided for @vault_deleted.
  ///
  /// In zh, this message translates to:
  /// **'备份已删除'**
  String get vault_deleted;

  /// No description provided for @vault_restore.
  ///
  /// In zh, this message translates to:
  /// **'恢复'**
  String get vault_restore;

  /// No description provided for @vault_deleteTooltip.
  ///
  /// In zh, this message translates to:
  /// **'删除备份'**
  String get vault_deleteTooltip;

  /// No description provided for @vault_count.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个备份'**
  String vault_count(int count);

  /// No description provided for @settings_biometric.
  ///
  /// In zh, this message translates to:
  /// **'生物识别认证'**
  String get settings_biometric;

  /// No description provided for @settings_biometricSub.
  ///
  /// In zh, this message translates to:
  /// **'使用指纹或面容 ID'**
  String get settings_biometricSub;

  /// No description provided for @settings_biometricComingSoon.
  ///
  /// In zh, this message translates to:
  /// **'生物识别认证即将推出'**
  String get settings_biometricComingSoon;

  /// No description provided for @settings_biometricNotSupported.
  ///
  /// In zh, this message translates to:
  /// **'此设备不支持生物识别认证'**
  String get settings_biometricNotSupported;

  /// No description provided for @settings_biometricEnablePrompt.
  ///
  /// In zh, this message translates to:
  /// **'请先验证身份以启用生物识别'**
  String get settings_biometricEnablePrompt;

  /// No description provided for @settings_biometricEnabled.
  ///
  /// In zh, this message translates to:
  /// **'生物识别已启用'**
  String get settings_biometricEnabled;

  /// No description provided for @settings_biometricDisabled.
  ///
  /// In zh, this message translates to:
  /// **'生物识别已关闭'**
  String get settings_biometricDisabled;

  /// No description provided for @login_biometricPrompt.
  ///
  /// In zh, this message translates to:
  /// **'验证身份以登录惜宝'**
  String get login_biometricPrompt;

  /// No description provided for @login_useBiometric.
  ///
  /// In zh, this message translates to:
  /// **'使用生物识别登录'**
  String get login_useBiometric;

  /// No description provided for @settings_account.
  ///
  /// In zh, this message translates to:
  /// **'账户'**
  String get settings_account;

  /// No description provided for @settings_general.
  ///
  /// In zh, this message translates to:
  /// **'通用'**
  String get settings_general;

  /// No description provided for @settings_hostPouchSection.
  ///
  /// In zh, this message translates to:
  /// **'主机与储物袋'**
  String get settings_hostPouchSection;

  /// No description provided for @settings_sheMemory.
  ///
  /// In zh, this message translates to:
  /// **'惜宝的长期记忆'**
  String get settings_sheMemory;

  /// No description provided for @settings_sheMemorySub.
  ///
  /// In zh, this message translates to:
  /// **'存在主机上，换一台设备也能看到'**
  String get settings_sheMemorySub;

  /// No description provided for @settings_profile.
  ///
  /// In zh, this message translates to:
  /// **'个人资料'**
  String get settings_profile;

  /// No description provided for @settings_profileSub.
  ///
  /// In zh, this message translates to:
  /// **'管理您的个人信息'**
  String get settings_profileSub;

  /// No description provided for @settings_notifications.
  ///
  /// In zh, this message translates to:
  /// **'通知'**
  String get settings_notifications;

  /// No description provided for @settings_notificationsSub.
  ///
  /// In zh, this message translates to:
  /// **'管理推送通知'**
  String get settings_notificationsSub;

  /// No description provided for @settings_dataManagement.
  ///
  /// In zh, this message translates to:
  /// **'数据管理'**
  String get settings_dataManagement;

  /// No description provided for @settings_toolsSection.
  ///
  /// In zh, this message translates to:
  /// **'工具与能力'**
  String get settings_toolsSection;

  /// No description provided for @settings_batteryOptimization.
  ///
  /// In zh, this message translates to:
  /// **'电池优化'**
  String get settings_batteryOptimization;

  /// No description provided for @settings_batteryOptimizationSub.
  ///
  /// In zh, this message translates to:
  /// **'关闭后可减少后台任务被系统中断'**
  String get settings_batteryOptimizationSub;

  /// No description provided for @settings_batteryOptimizationIgnored.
  ///
  /// In zh, this message translates to:
  /// **'已关闭，后台任务不易被系统中断'**
  String get settings_batteryOptimizationIgnored;

  /// No description provided for @settings_batteryOptimizationError.
  ///
  /// In zh, this message translates to:
  /// **'无法打开系统电池优化设置'**
  String get settings_batteryOptimizationError;

  /// No description provided for @settings_skillsSub.
  ///
  /// In zh, this message translates to:
  /// **'导入与管理 Agent 技能包'**
  String get settings_skillsSub;

  /// No description provided for @settings_cliSub.
  ///
  /// In zh, this message translates to:
  /// **'配置系统 CLI 与 OS 工具'**
  String get settings_cliSub;

  /// No description provided for @settings_exportData.
  ///
  /// In zh, this message translates to:
  /// **'导出数据'**
  String get settings_exportData;

  /// No description provided for @settings_exportDataSub.
  ///
  /// In zh, this message translates to:
  /// **'备份所有应用数据到文件'**
  String get settings_exportDataSub;

  /// No description provided for @settings_clearAllData.
  ///
  /// In zh, this message translates to:
  /// **'清除所有数据'**
  String get settings_clearAllData;

  /// No description provided for @settings_clearAllDataSub.
  ///
  /// In zh, this message translates to:
  /// **'删除所有 Agent、消息和文件'**
  String get settings_clearAllDataSub;

  /// No description provided for @settings_about.
  ///
  /// In zh, this message translates to:
  /// **'关于'**
  String get settings_about;

  /// No description provided for @settings_aboutVersion.
  ///
  /// In zh, this message translates to:
  /// **'版本 1.0.0'**
  String get settings_aboutVersion;

  /// No description provided for @settings_checkForUpdates.
  ///
  /// In zh, this message translates to:
  /// **'检查更新'**
  String get settings_checkForUpdates;

  /// No description provided for @settings_checkForUpdatesSub.
  ///
  /// In zh, this message translates to:
  /// **'检查是否有最新版本'**
  String get settings_checkForUpdatesSub;

  /// No description provided for @settings_checkForUpdatesNew.
  ///
  /// In zh, this message translates to:
  /// **'新'**
  String get settings_checkForUpdatesNew;

  /// No description provided for @update_checkUrlSub.
  ///
  /// In zh, this message translates to:
  /// **'检查地址：{url}'**
  String update_checkUrlSub(String url);

  /// No description provided for @update_checkingFromUrl.
  ///
  /// In zh, this message translates to:
  /// **'正在从 {url} 检查更新...'**
  String update_checkingFromUrl(String url);

  /// No description provided for @update_editCheckDomain.
  ///
  /// In zh, this message translates to:
  /// **'修改更新服务器'**
  String get update_editCheckDomain;

  /// No description provided for @update_checkDomainTitle.
  ///
  /// In zh, this message translates to:
  /// **'更新服务器域名'**
  String get update_checkDomainTitle;

  /// No description provided for @update_checkDomainHint.
  ///
  /// In zh, this message translates to:
  /// **'release.shepaw.com'**
  String get update_checkDomainHint;

  /// No description provided for @update_checkDomainInvalid.
  ///
  /// In zh, this message translates to:
  /// **'请输入有效的域名或 http/https 地址'**
  String get update_checkDomainInvalid;

  /// No description provided for @update_checkUrlFixedPath.
  ///
  /// In zh, this message translates to:
  /// **'检查路径：{path}（固定）'**
  String update_checkUrlFixedPath(String path);

  /// No description provided for @update_checkUrlReset.
  ///
  /// In zh, this message translates to:
  /// **'恢复默认'**
  String get update_checkUrlReset;

  /// No description provided for @update_checking.
  ///
  /// In zh, this message translates to:
  /// **'正在检查更新...'**
  String get update_checking;

  /// No description provided for @update_upToDate.
  ///
  /// In zh, this message translates to:
  /// **'已是最新版本'**
  String get update_upToDate;

  /// No description provided for @update_upToDateSub.
  ///
  /// In zh, this message translates to:
  /// **'Paw {version} 已是最新版本。'**
  String update_upToDateSub(String version);

  /// No description provided for @update_available.
  ///
  /// In zh, this message translates to:
  /// **'发现新版本'**
  String get update_available;

  /// No description provided for @update_availableVersion.
  ///
  /// In zh, this message translates to:
  /// **'Paw {version} 现在可用'**
  String update_availableVersion(String version);

  /// No description provided for @update_mandatoryTitle.
  ///
  /// In zh, this message translates to:
  /// **'强制更新'**
  String get update_mandatoryTitle;

  /// No description provided for @update_mandatoryMessage.
  ///
  /// In zh, this message translates to:
  /// **'此更新为必须更新，请升级到 {version} 版本才能继续使用 Paw。'**
  String update_mandatoryMessage(String version);

  /// No description provided for @update_releaseNotes.
  ///
  /// In zh, this message translates to:
  /// **'更新内容'**
  String get update_releaseNotes;

  /// No description provided for @update_downloadNow.
  ///
  /// In zh, this message translates to:
  /// **'立即下载'**
  String get update_downloadNow;

  /// No description provided for @update_remindLater.
  ///
  /// In zh, this message translates to:
  /// **'稍后提醒'**
  String get update_remindLater;

  /// No description provided for @update_skipVersion.
  ///
  /// In zh, this message translates to:
  /// **'跳过此版本'**
  String get update_skipVersion;

  /// No description provided for @update_checkFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法检查更新，请检查网络连接。'**
  String get update_checkFailed;

  /// No description provided for @update_currentVersion.
  ///
  /// In zh, this message translates to:
  /// **'当前版本：{version}'**
  String update_currentVersion(String version);

  /// No description provided for @update_downloading.
  ///
  /// In zh, this message translates to:
  /// **'正在下载...'**
  String get update_downloading;

  /// No description provided for @update_downloadingFile.
  ///
  /// In zh, this message translates to:
  /// **'正在下载 {fileName}'**
  String update_downloadingFile(String fileName);

  /// No description provided for @update_downloadProgress.
  ///
  /// In zh, this message translates to:
  /// **'{downloaded} / {total}'**
  String update_downloadProgress(String downloaded, String total);

  /// No description provided for @update_downloadSpeed.
  ///
  /// In zh, this message translates to:
  /// **'{speed}/秒'**
  String update_downloadSpeed(String speed);

  /// No description provided for @update_downloadTimeRemaining.
  ///
  /// In zh, this message translates to:
  /// **'剩余 {time}'**
  String update_downloadTimeRemaining(String time);

  /// No description provided for @update_downloadCompleted.
  ///
  /// In zh, this message translates to:
  /// **'下载完成'**
  String get update_downloadCompleted;

  /// No description provided for @update_downloadFailed.
  ///
  /// In zh, this message translates to:
  /// **'下载失败'**
  String get update_downloadFailed;

  /// No description provided for @update_retryDownload.
  ///
  /// In zh, this message translates to:
  /// **'重试下载'**
  String get update_retryDownload;

  /// No description provided for @update_notification_availableTitle.
  ///
  /// In zh, this message translates to:
  /// **'发现新版本 {version}'**
  String update_notification_availableTitle(String version);

  /// No description provided for @update_notification_availableBody.
  ///
  /// In zh, this message translates to:
  /// **'点击查看更新详情'**
  String get update_notification_availableBody;

  /// No description provided for @update_notification_readyTitle.
  ///
  /// In zh, this message translates to:
  /// **'更新已就绪'**
  String get update_notification_readyTitle;

  /// No description provided for @update_notification_readyBody.
  ///
  /// In zh, this message translates to:
  /// **'点击安装 {version}'**
  String update_notification_readyBody(String version);

  /// No description provided for @update_action_accept.
  ///
  /// In zh, this message translates to:
  /// **'立即下载'**
  String get update_action_accept;

  /// No description provided for @update_action_decline.
  ///
  /// In zh, this message translates to:
  /// **'拒绝'**
  String get update_action_decline;

  /// No description provided for @update_action_installNow.
  ///
  /// In zh, this message translates to:
  /// **'立即安装'**
  String get update_action_installNow;

  /// No description provided for @update_action_installLater.
  ///
  /// In zh, this message translates to:
  /// **'稍后'**
  String get update_action_installLater;

  /// No description provided for @update_pendingInstallTitle.
  ///
  /// In zh, this message translates to:
  /// **'更新已就绪'**
  String get update_pendingInstallTitle;

  /// No description provided for @update_pendingInstallBody.
  ///
  /// In zh, this message translates to:
  /// **'{version} 已下载完成，是否立即安装？'**
  String update_pendingInstallBody(String version);

  /// No description provided for @settings_privacyPolicy.
  ///
  /// In zh, this message translates to:
  /// **'隐私政策'**
  String get settings_privacyPolicy;

  /// No description provided for @settings_termsOfService.
  ///
  /// In zh, this message translates to:
  /// **'服务条款'**
  String get settings_termsOfService;

  /// No description provided for @settings_language.
  ///
  /// In zh, this message translates to:
  /// **'语言'**
  String get settings_language;

  /// No description provided for @settings_languageSub.
  ///
  /// In zh, this message translates to:
  /// **'更改应用显示语言'**
  String get settings_languageSub;

  /// No description provided for @settings_languageFollowSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get settings_languageFollowSystem;

  /// No description provided for @settings_languageEnglish.
  ///
  /// In zh, this message translates to:
  /// **'English'**
  String get settings_languageEnglish;

  /// No description provided for @settings_languageChinese.
  ///
  /// In zh, this message translates to:
  /// **'中文'**
  String get settings_languageChinese;

  /// No description provided for @settings_languageDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择语言'**
  String get settings_languageDialogTitle;

  /// No description provided for @settings_appearance.
  ///
  /// In zh, this message translates to:
  /// **'外观'**
  String get settings_appearance;

  /// No description provided for @settings_appearanceSub.
  ///
  /// In zh, this message translates to:
  /// **'浅色、深色或跟随系统'**
  String get settings_appearanceSub;

  /// No description provided for @settings_appearanceLight.
  ///
  /// In zh, this message translates to:
  /// **'浅色'**
  String get settings_appearanceLight;

  /// No description provided for @settings_appearanceDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get settings_appearanceDark;

  /// No description provided for @settings_appearanceDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择外观'**
  String get settings_appearanceDialogTitle;

  /// No description provided for @settings_location.
  ///
  /// In zh, this message translates to:
  /// **'地理位置'**
  String get settings_location;

  /// No description provided for @settings_locationSub.
  ///
  /// In zh, this message translates to:
  /// **'Agent 需要时查询当前位置，不后台追踪'**
  String get settings_locationSub;

  /// No description provided for @settings_locationHint.
  ///
  /// In zh, this message translates to:
  /// **'Agent 仅在你提问「我在哪」或需要本地信息时读取一次位置，不会后台持续追踪。'**
  String get settings_locationHint;

  /// No description provided for @settings_locationStatus.
  ///
  /// In zh, this message translates to:
  /// **'权限状态'**
  String get settings_locationStatus;

  /// No description provided for @settings_locationGranted.
  ///
  /// In zh, this message translates to:
  /// **'已允许，Agent 可按需查询当前位置'**
  String get settings_locationGranted;

  /// No description provided for @settings_locationDenied.
  ///
  /// In zh, this message translates to:
  /// **'未授权，点此申请'**
  String get settings_locationDenied;

  /// No description provided for @settings_locationDeniedForever.
  ///
  /// In zh, this message translates to:
  /// **'已拒绝，请到系统设置开启'**
  String get settings_locationDeniedForever;

  /// No description provided for @settings_locationServiceOff.
  ///
  /// In zh, this message translates to:
  /// **'系统定位服务已关闭'**
  String get settings_locationServiceOff;

  /// No description provided for @settings_locationUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'无法读取定位状态'**
  String get settings_locationUnavailable;

  /// No description provided for @settings_locationGrant.
  ///
  /// In zh, this message translates to:
  /// **'允许定位'**
  String get settings_locationGrant;

  /// No description provided for @settings_locationGrantSub.
  ///
  /// In zh, this message translates to:
  /// **'弹出系统定位权限申请'**
  String get settings_locationGrantSub;

  /// No description provided for @settings_locationOpenSettings.
  ///
  /// In zh, this message translates to:
  /// **'打开应用设置'**
  String get settings_locationOpenSettings;

  /// No description provided for @settings_locationOpenSettingsSub.
  ///
  /// In zh, this message translates to:
  /// **'在系统设置中更改定位权限'**
  String get settings_locationOpenSettingsSub;

  /// No description provided for @settings_locationOpenLocationSettings.
  ///
  /// In zh, this message translates to:
  /// **'打开定位服务'**
  String get settings_locationOpenLocationSettings;

  /// No description provided for @settings_locationError.
  ///
  /// In zh, this message translates to:
  /// **'无法请求定位权限'**
  String get settings_locationError;

  /// No description provided for @settings_locationSheAutoApprove.
  ///
  /// In zh, this message translates to:
  /// **'{sheName} 读取位置时免确认'**
  String settings_locationSheAutoApprove(String sheName);

  /// No description provided for @settings_locationSheAutoApproveSub.
  ///
  /// In zh, this message translates to:
  /// **'关闭后每次都会先征求你同意。其他 Agent 始终需要确认。'**
  String get settings_locationSheAutoApproveSub;

  /// No description provided for @settings_exportDataTitle.
  ///
  /// In zh, this message translates to:
  /// **'导出数据'**
  String get settings_exportDataTitle;

  /// No description provided for @settings_exportDataContent.
  ///
  /// In zh, this message translates to:
  /// **'将导出所有应用数据（包括 Agent 配置、聊天记录、文件等）为一个备份文件。\n\n导出完成后可以通过系统分享发送到其他位置。'**
  String get settings_exportDataContent;

  /// No description provided for @settings_exportingData.
  ///
  /// In zh, this message translates to:
  /// **'正在导出数据...'**
  String get settings_exportingData;

  /// No description provided for @settings_exportSuccess.
  ///
  /// In zh, this message translates to:
  /// **'数据导出成功'**
  String get settings_exportSuccess;

  /// No description provided for @settings_exportFailed.
  ///
  /// In zh, this message translates to:
  /// **'导出失败: {error}'**
  String settings_exportFailed(String error);

  /// No description provided for @settings_clearAllDataTitle.
  ///
  /// In zh, this message translates to:
  /// **'清除所有数据'**
  String get settings_clearAllDataTitle;

  /// No description provided for @settings_clearAllDataContent.
  ///
  /// In zh, this message translates to:
  /// **'这将删除所有数据，包括：\n\n• 所有 Agent 配置\n• 所有聊天记录和消息\n• 所有文件和图片\n\n此操作不可恢复！建议先导出备份。\n\n是否继续？'**
  String get settings_clearAllDataContent;

  /// No description provided for @settings_clearAllDataButton.
  ///
  /// In zh, this message translates to:
  /// **'清除所有数据'**
  String get settings_clearAllDataButton;

  /// No description provided for @settings_clearingAllData.
  ///
  /// In zh, this message translates to:
  /// **'正在清除所有数据...'**
  String get settings_clearingAllData;

  /// No description provided for @settings_clearAllDataSuccess.
  ///
  /// In zh, this message translates to:
  /// **'所有数据已清除'**
  String get settings_clearAllDataSuccess;

  /// No description provided for @settings_clearAllDataFailed.
  ///
  /// In zh, this message translates to:
  /// **'清除数据失败: {error}'**
  String settings_clearAllDataFailed(String error);

  /// No description provided for @addAgent_connectTitle.
  ///
  /// In zh, this message translates to:
  /// **'连接远端助手'**
  String get addAgent_connectTitle;

  /// No description provided for @addAgent_createTitle.
  ///
  /// In zh, this message translates to:
  /// **'创建助手配置'**
  String get addAgent_createTitle;

  /// No description provided for @addAgent_modeConnect.
  ///
  /// In zh, this message translates to:
  /// **'连接远端 Agent'**
  String get addAgent_modeConnect;

  /// No description provided for @addAgent_modeCreate.
  ///
  /// In zh, this message translates to:
  /// **'创建本地配置'**
  String get addAgent_modeCreate;

  /// No description provided for @addAgent_basicInfo.
  ///
  /// In zh, this message translates to:
  /// **'基本信息'**
  String get addAgent_basicInfo;

  /// No description provided for @addAgent_agentName.
  ///
  /// In zh, this message translates to:
  /// **'助手名称'**
  String get addAgent_agentName;

  /// No description provided for @addAgent_agentNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：我的 AI 助手'**
  String get addAgent_agentNameHint;

  /// No description provided for @addAgent_agentNameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入助手名称'**
  String get addAgent_agentNameRequired;

  /// No description provided for @addAgent_agentBio.
  ///
  /// In zh, this message translates to:
  /// **'Agent 简历'**
  String get addAgent_agentBio;

  /// No description provided for @addAgent_agentBioHint.
  ///
  /// In zh, this message translates to:
  /// **'介绍这个 Agent 的定位、擅长领域与工作方式；其他成员会看到它，聊天中 Agent 也可自行修改'**
  String get addAgent_agentBioHint;

  /// No description provided for @addAgent_systemPrompt.
  ///
  /// In zh, this message translates to:
  /// **'Soul（可选）'**
  String get addAgent_systemPrompt;

  /// No description provided for @addAgent_systemPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'定义 Agent 的身份、角色与原则（写入 soul.md）'**
  String get addAgent_systemPromptHint;

  /// No description provided for @addAgent_connectConfig.
  ///
  /// In zh, this message translates to:
  /// **'连接配置'**
  String get addAgent_connectConfig;

  /// No description provided for @addAgent_tokenAuth.
  ///
  /// In zh, this message translates to:
  /// **'Token 认证'**
  String get addAgent_tokenAuth;

  /// No description provided for @addAgent_tokenHint.
  ///
  /// In zh, this message translates to:
  /// **'输入 Token 或点击右侧按钮随机生成'**
  String get addAgent_tokenHint;

  /// No description provided for @addAgent_generateToken.
  ///
  /// In zh, this message translates to:
  /// **'随机生成 Token'**
  String get addAgent_generateToken;

  /// No description provided for @addAgent_tokenRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入或生成 Token'**
  String get addAgent_tokenRequired;

  /// No description provided for @addAgent_endpointUrl.
  ///
  /// In zh, this message translates to:
  /// **'端点 URL'**
  String get addAgent_endpointUrl;

  /// No description provided for @addAgent_endpointUrlHint.
  ///
  /// In zh, this message translates to:
  /// **'ws://example.com:8080/acp/ws'**
  String get addAgent_endpointUrlHint;

  /// No description provided for @addAgent_endpointHelper.
  ///
  /// In zh, this message translates to:
  /// **'远端 Agent 的服务地址'**
  String get addAgent_endpointHelper;

  /// No description provided for @addAgent_endpointRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入端点 URL'**
  String get addAgent_endpointRequired;

  /// No description provided for @addAgent_endpointInvalid.
  ///
  /// In zh, this message translates to:
  /// **'请输入有效的 URL（http://, https://, ws://, wss://）'**
  String get addAgent_endpointInvalid;

  /// No description provided for @addAgent_modelConfig.
  ///
  /// In zh, this message translates to:
  /// **'模型配置'**
  String get addAgent_modelConfig;

  /// No description provided for @addAgent_modelConfigHint.
  ///
  /// In zh, this message translates to:
  /// **'选择主对话模型；各场景未单独配置时，输入类场景默认继承主模型。'**
  String get addAgent_modelConfigHint;

  /// No description provided for @agentModelConfig_mainChat.
  ///
  /// In zh, this message translates to:
  /// **'主对话模型'**
  String get agentModelConfig_mainChat;

  /// No description provided for @agentModelConfig_selectMainChat.
  ///
  /// In zh, this message translates to:
  /// **'选择主对话模型'**
  String get agentModelConfig_selectMainChat;

  /// No description provided for @agentModelConfig_attachmentsSection.
  ///
  /// In zh, this message translates to:
  /// **'按场景配置模型'**
  String get agentModelConfig_attachmentsSection;

  /// No description provided for @addAgent_modelName.
  ///
  /// In zh, this message translates to:
  /// **'模型名称'**
  String get addAgent_modelName;

  /// No description provided for @addAgent_modelNameHint.
  ///
  /// In zh, this message translates to:
  /// **'输入模型名称'**
  String get addAgent_modelNameHint;

  /// No description provided for @addAgent_selectModel.
  ///
  /// In zh, this message translates to:
  /// **'选择模型'**
  String get addAgent_selectModel;

  /// No description provided for @addAgent_apiKeyNotRequired.
  ///
  /// In zh, this message translates to:
  /// **'本地服务无需 API Key'**
  String get addAgent_apiKeyNotRequired;

  /// No description provided for @addAgent_apiKeyHint.
  ///
  /// In zh, this message translates to:
  /// **'输入 API Key'**
  String get addAgent_apiKeyHint;

  /// No description provided for @addAgent_connectSteps.
  ///
  /// In zh, this message translates to:
  /// **'连接步骤'**
  String get addAgent_connectSteps;

  /// No description provided for @addAgent_connectStep1.
  ///
  /// In zh, this message translates to:
  /// **'输入远端 Agent 提供的 Token 或随机生成'**
  String get addAgent_connectStep1;

  /// No description provided for @addAgent_connectStep2.
  ///
  /// In zh, this message translates to:
  /// **'填写远端 Agent 的服务地址'**
  String get addAgent_connectStep2;

  /// No description provided for @addAgent_connectStep3.
  ///
  /// In zh, this message translates to:
  /// **'连接成功后可以开始对话'**
  String get addAgent_connectStep3;

  /// No description provided for @addAgent_connectButton.
  ///
  /// In zh, this message translates to:
  /// **'连接远端助手'**
  String get addAgent_connectButton;

  /// No description provided for @addAgent_createButton.
  ///
  /// In zh, this message translates to:
  /// **'创建助手配置'**
  String get addAgent_createButton;

  /// No description provided for @addAgent_createFailed.
  ///
  /// In zh, this message translates to:
  /// **'创建失败: {error}'**
  String addAgent_createFailed(String error);

  /// No description provided for @addAgent_testingConnection.
  ///
  /// In zh, this message translates to:
  /// **'正在测试 Agent 连接...'**
  String get addAgent_testingConnection;

  /// No description provided for @addAgent_connectSuccess.
  ///
  /// In zh, this message translates to:
  /// **'连接成功！Agent 在线可用'**
  String get addAgent_connectSuccess;

  /// No description provided for @addAgent_createSuccess.
  ///
  /// In zh, this message translates to:
  /// **'助手创建成功！'**
  String get addAgent_createSuccess;

  /// No description provided for @addAgent_connectFailTitle.
  ///
  /// In zh, this message translates to:
  /// **'连接测试失败'**
  String get addAgent_connectFailTitle;

  /// No description provided for @addAgent_connectFailContent.
  ///
  /// In zh, this message translates to:
  /// **'Agent 健康检查失败，无法建立连接。\n\n可能的原因：\n• Endpoint URL 不正确\n• Token 无效\n• Agent 服务未运行\n• 网络连接问题\n\n是否仍要保留此 Agent 配置？'**
  String get addAgent_connectFailContent;

  /// No description provided for @addAgent_deleteConfig.
  ///
  /// In zh, this message translates to:
  /// **'删除配置'**
  String get addAgent_deleteConfig;

  /// No description provided for @addAgent_keepConfig.
  ///
  /// In zh, this message translates to:
  /// **'保留配置'**
  String get addAgent_keepConfig;

  /// No description provided for @addAgent_configDeleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除 Agent 配置'**
  String get addAgent_configDeleted;

  /// No description provided for @addAgent_configKeptOffline.
  ///
  /// In zh, this message translates to:
  /// **'已保留 Agent 配置（离线状态）'**
  String get addAgent_configKeptOffline;

  /// No description provided for @addAgent_operationFailed.
  ///
  /// In zh, this message translates to:
  /// **'操作失败: {error}'**
  String addAgent_operationFailed(String error);

  /// No description provided for @addAgent_duplicateTitle.
  ///
  /// In zh, this message translates to:
  /// **'Agent 已存在'**
  String get addAgent_duplicateTitle;

  /// No description provided for @addAgent_existingInfo.
  ///
  /// In zh, this message translates to:
  /// **'已有 Agent 信息：'**
  String get addAgent_existingInfo;

  /// No description provided for @addAgent_existingName.
  ///
  /// In zh, this message translates to:
  /// **'名称: {name}'**
  String addAgent_existingName(String name);

  /// No description provided for @addAgent_existingProtocol.
  ///
  /// In zh, this message translates to:
  /// **'协议: {protocol}'**
  String addAgent_existingProtocol(String protocol);

  /// No description provided for @addAgent_selectAvatar.
  ///
  /// In zh, this message translates to:
  /// **'选择头像'**
  String get addAgent_selectAvatar;

  /// No description provided for @addAgent_endpointConfigTitle.
  ///
  /// In zh, this message translates to:
  /// **'端点配置'**
  String get addAgent_endpointConfigTitle;

  /// No description provided for @addAgent_endpointOptional.
  ///
  /// In zh, this message translates to:
  /// **'端点 URL（可选）'**
  String get addAgent_endpointOptional;

  /// No description provided for @addAgent_endpointOptionalHelper.
  ///
  /// In zh, this message translates to:
  /// **'可以稍后配置'**
  String get addAgent_endpointOptionalHelper;

  /// No description provided for @addAgent_remoteAgentId.
  ///
  /// In zh, this message translates to:
  /// **'远端 Agent ID'**
  String get addAgent_remoteAgentId;

  /// No description provided for @addAgent_remoteAgentIdHint.
  ///
  /// In zh, this message translates to:
  /// **'可选，对方 Agent 的 ID'**
  String get addAgent_remoteAgentIdHint;

  /// No description provided for @addAgent_remoteAgentIdHelper.
  ///
  /// In zh, this message translates to:
  /// **'填写后可精确连接指定 Agent（可选）'**
  String get addAgent_remoteAgentIdHelper;

  /// No description provided for @createGroup_title.
  ///
  /// In zh, this message translates to:
  /// **'创建群聊'**
  String get createGroup_title;

  /// No description provided for @createGroup_create.
  ///
  /// In zh, this message translates to:
  /// **'创建'**
  String get createGroup_create;

  /// No description provided for @createGroup_groupName.
  ///
  /// In zh, this message translates to:
  /// **'群聊名称'**
  String get createGroup_groupName;

  /// No description provided for @createGroup_purpose.
  ///
  /// In zh, this message translates to:
  /// **'群聊目的（可选）'**
  String get createGroup_purpose;

  /// No description provided for @createGroup_purposeHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：协作完成前端开发任务'**
  String get createGroup_purposeHint;

  /// No description provided for @createGroup_selectAgent.
  ///
  /// In zh, this message translates to:
  /// **'选择 Agent'**
  String get createGroup_selectAgent;

  /// No description provided for @createGroup_agentCount.
  ///
  /// In zh, this message translates to:
  /// **'({selected}/{total} 个)'**
  String createGroup_agentCount(int selected, int total);

  /// No description provided for @createGroup_noAgents.
  ///
  /// In zh, this message translates to:
  /// **'暂无 Agent，请先添加 Agent'**
  String get createGroup_noAgents;

  /// No description provided for @createGroup_nodeOfflineHint.
  ///
  /// In zh, this message translates to:
  /// **'所在工作节点离线，节点重新连上之前它在群里不能发言'**
  String get createGroup_nodeOfflineHint;

  /// No description provided for @createGroup_setAsAdmin.
  ///
  /// In zh, this message translates to:
  /// **'设为管理员'**
  String get createGroup_setAsAdmin;

  /// No description provided for @createGroup_nameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入群聊名称'**
  String get createGroup_nameRequired;

  /// No description provided for @createGroup_agentRequired.
  ///
  /// In zh, this message translates to:
  /// **'请至少选择一个 Agent'**
  String get createGroup_agentRequired;

  /// No description provided for @createGroup_adminRequired.
  ///
  /// In zh, this message translates to:
  /// **'请选择一个 Admin（管理员）'**
  String get createGroup_adminRequired;

  /// No description provided for @createGroup_button.
  ///
  /// In zh, this message translates to:
  /// **'创建群聊'**
  String get createGroup_button;

  /// No description provided for @createGroup_systemPrompt.
  ///
  /// In zh, this message translates to:
  /// **'系统提示词（可选）'**
  String get createGroup_systemPrompt;

  /// No description provided for @createGroup_systemPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'为群内 Agent 定义约束或指令'**
  String get createGroup_systemPromptHint;

  /// No description provided for @createGroup_groupRole.
  ///
  /// In zh, this message translates to:
  /// **'群内职责（可选）'**
  String get createGroup_groupRole;

  /// No description provided for @createGroup_groupRoleHint.
  ///
  /// In zh, this message translates to:
  /// **'描述该 Agent 在本群中的职责'**
  String get createGroup_groupRoleHint;

  /// No description provided for @createGroup_fillRoleFromResume.
  ///
  /// In zh, this message translates to:
  /// **'从简历填充'**
  String get createGroup_fillRoleFromResume;

  /// No description provided for @createGroup_resumeReference.
  ///
  /// In zh, this message translates to:
  /// **'成员简历'**
  String get createGroup_resumeReference;

  /// No description provided for @createGroup_maxLoopRounds.
  ///
  /// In zh, this message translates to:
  /// **'最大编排轮次'**
  String get createGroup_maxLoopRounds;

  /// No description provided for @createGroup_maxLoopRoundsHint.
  ///
  /// In zh, this message translates to:
  /// **'管理员循环编排的最大轮次（默认 50）'**
  String get createGroup_maxLoopRoundsHint;

  /// No description provided for @permission_title.
  ///
  /// In zh, this message translates to:
  /// **'权限请求管理'**
  String get permission_title;

  /// No description provided for @permission_filterLabel.
  ///
  /// In zh, this message translates to:
  /// **'状态筛选：'**
  String get permission_filterLabel;

  /// No description provided for @permission_noRequests.
  ///
  /// In zh, this message translates to:
  /// **'暂无权限请求'**
  String get permission_noRequests;

  /// No description provided for @permission_noRequestsOfType.
  ///
  /// In zh, this message translates to:
  /// **'暂无{status}的权限请求'**
  String permission_noRequestsOfType(String status);

  /// No description provided for @permission_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载失败: {error}'**
  String permission_loadFailed(String error);

  /// No description provided for @permission_approved.
  ///
  /// In zh, this message translates to:
  /// **'权限已批准'**
  String get permission_approved;

  /// No description provided for @permission_rejected.
  ///
  /// In zh, this message translates to:
  /// **'权限已拒绝'**
  String get permission_rejected;

  /// No description provided for @permission_typeLabel.
  ///
  /// In zh, this message translates to:
  /// **'权限类型'**
  String get permission_typeLabel;

  /// No description provided for @permission_reasonLabel.
  ///
  /// In zh, this message translates to:
  /// **'请求原因'**
  String get permission_reasonLabel;

  /// No description provided for @permission_timeLabel.
  ///
  /// In zh, this message translates to:
  /// **'请求时间'**
  String get permission_timeLabel;

  /// No description provided for @permission_expiryLabel.
  ///
  /// In zh, this message translates to:
  /// **'有效期至'**
  String get permission_expiryLabel;

  /// No description provided for @permission_reject.
  ///
  /// In zh, this message translates to:
  /// **'拒绝'**
  String get permission_reject;

  /// No description provided for @permission_approve.
  ///
  /// In zh, this message translates to:
  /// **'批准'**
  String get permission_approve;

  /// No description provided for @permission_revoke.
  ///
  /// In zh, this message translates to:
  /// **'撤销'**
  String get permission_revoke;

  /// No description provided for @permission_approveTitle.
  ///
  /// In zh, this message translates to:
  /// **'批准权限'**
  String get permission_approveTitle;

  /// No description provided for @permission_approveContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要批准 {agentName} 的 {permissionType} 权限吗？'**
  String permission_approveContent(String agentName, String permissionType);

  /// No description provided for @permission_rejectTitle.
  ///
  /// In zh, this message translates to:
  /// **'拒绝权限'**
  String get permission_rejectTitle;

  /// No description provided for @permission_rejectContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要拒绝 {agentName} 的权限请求吗？'**
  String permission_rejectContent(String agentName);

  /// No description provided for @permission_revokeTitle.
  ///
  /// In zh, this message translates to:
  /// **'撤销权限'**
  String get permission_revokeTitle;

  /// No description provided for @permission_revokeContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要撤销 {agentName} 的权限吗？撤销后该 Agent 将无法继续访问相关功能。'**
  String permission_revokeContent(String agentName);

  /// No description provided for @permission_statusPending.
  ///
  /// In zh, this message translates to:
  /// **'待审批'**
  String get permission_statusPending;

  /// No description provided for @permission_statusApproved.
  ///
  /// In zh, this message translates to:
  /// **'已批准'**
  String get permission_statusApproved;

  /// No description provided for @permission_statusRejected.
  ///
  /// In zh, this message translates to:
  /// **'已拒绝'**
  String get permission_statusRejected;

  /// No description provided for @permission_statusExpired.
  ///
  /// In zh, this message translates to:
  /// **'已过期'**
  String get permission_statusExpired;

  /// No description provided for @permission_typeInitiateChat.
  ///
  /// In zh, this message translates to:
  /// **'发起聊天'**
  String get permission_typeInitiateChat;

  /// No description provided for @permission_typeGetAgentList.
  ///
  /// In zh, this message translates to:
  /// **'获取 Agent 列表'**
  String get permission_typeGetAgentList;

  /// No description provided for @permission_typeGetCapabilities.
  ///
  /// In zh, this message translates to:
  /// **'获取 Agent 能力'**
  String get permission_typeGetCapabilities;

  /// No description provided for @permission_typeSubscribeChannel.
  ///
  /// In zh, this message translates to:
  /// **'订阅 Channel'**
  String get permission_typeSubscribeChannel;

  /// No description provided for @permission_typeSendFile.
  ///
  /// In zh, this message translates to:
  /// **'发送文件'**
  String get permission_typeSendFile;

  /// No description provided for @permission_typeGetSessions.
  ///
  /// In zh, this message translates to:
  /// **'获取会话列表'**
  String get permission_typeGetSessions;

  /// No description provided for @permission_typeGetSessionMessages.
  ///
  /// In zh, this message translates to:
  /// **'获取会话消息'**
  String get permission_typeGetSessionMessages;

  /// No description provided for @permission_typeGetAttachmentContent.
  ///
  /// In zh, this message translates to:
  /// **'获取附件内容'**
  String get permission_typeGetAttachmentContent;

  /// No description provided for @permissionDialog_title.
  ///
  /// In zh, this message translates to:
  /// **'权限请求'**
  String get permissionDialog_title;

  /// No description provided for @permissionDialog_agent.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get permissionDialog_agent;

  /// No description provided for @permissionDialog_action.
  ///
  /// In zh, this message translates to:
  /// **'操作'**
  String get permissionDialog_action;

  /// No description provided for @permissionDialog_reason.
  ///
  /// In zh, this message translates to:
  /// **'原因'**
  String get permissionDialog_reason;

  /// No description provided for @permissionDialog_time.
  ///
  /// In zh, this message translates to:
  /// **'时间'**
  String get permissionDialog_time;

  /// No description provided for @permissionDialog_reject.
  ///
  /// In zh, this message translates to:
  /// **'拒绝'**
  String get permissionDialog_reject;

  /// No description provided for @permissionDialog_approve.
  ///
  /// In zh, this message translates to:
  /// **'批准'**
  String get permissionDialog_approve;

  /// No description provided for @log_title.
  ///
  /// In zh, this message translates to:
  /// **'系统日志'**
  String get log_title;

  /// No description provided for @log_filterTooltip.
  ///
  /// In zh, this message translates to:
  /// **'筛选日志级别'**
  String get log_filterTooltip;

  /// No description provided for @log_all.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get log_all;

  /// No description provided for @log_enableAutoScroll.
  ///
  /// In zh, this message translates to:
  /// **'启用自动滚动'**
  String get log_enableAutoScroll;

  /// No description provided for @log_disableAutoScroll.
  ///
  /// In zh, this message translates to:
  /// **'禁用自动滚动'**
  String get log_disableAutoScroll;

  /// No description provided for @log_export.
  ///
  /// In zh, this message translates to:
  /// **'导出日志'**
  String get log_export;

  /// No description provided for @log_exported.
  ///
  /// In zh, this message translates to:
  /// **'日志已导出'**
  String get log_exported;

  /// No description provided for @log_clearTitle.
  ///
  /// In zh, this message translates to:
  /// **'清除日志'**
  String get log_clearTitle;

  /// No description provided for @log_clearContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要清除所有日志吗？此操作不可恢复。'**
  String get log_clearContent;

  /// No description provided for @log_clearButton.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get log_clearButton;

  /// No description provided for @log_noLogs.
  ///
  /// In zh, this message translates to:
  /// **'暂无日志'**
  String get log_noLogs;

  /// No description provided for @log_total.
  ///
  /// In zh, this message translates to:
  /// **'总计'**
  String get log_total;

  /// No description provided for @log_searchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索消息、标签或错误'**
  String get log_searchHint;

  /// No description provided for @log_problemsOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅问题'**
  String get log_problemsOnly;

  /// No description provided for @log_copied.
  ///
  /// In zh, this message translates to:
  /// **'已复制日志'**
  String get log_copied;

  /// No description provided for @chat_copyDiagnostics.
  ///
  /// In zh, this message translates to:
  /// **'复制诊断信息'**
  String get chat_copyDiagnostics;

  /// No description provided for @diag_copied.
  ///
  /// In zh, this message translates to:
  /// **'诊断信息已复制'**
  String get diag_copied;

  /// No description provided for @settings_diagBundle.
  ///
  /// In zh, this message translates to:
  /// **'打包日志并分享'**
  String get settings_diagBundle;

  /// No description provided for @settings_diagBundleSub.
  ///
  /// In zh, this message translates to:
  /// **'把近 14 天日志与问题上下文打成压缩包，由你决定发给谁'**
  String get settings_diagBundleSub;

  /// No description provided for @diag_bundleWorking.
  ///
  /// In zh, this message translates to:
  /// **'正在打包日志…'**
  String get diag_bundleWorking;

  /// No description provided for @diag_bundleDone.
  ///
  /// In zh, this message translates to:
  /// **'日志包已生成'**
  String get diag_bundleDone;

  /// No description provided for @diag_bundleFailed.
  ///
  /// In zh, this message translates to:
  /// **'打包失败'**
  String get diag_bundleFailed;

  /// No description provided for @settings_diagScan.
  ///
  /// In zh, this message translates to:
  /// **'运行诊断巡检'**
  String get settings_diagScan;

  /// No description provided for @settings_diagScanSub.
  ///
  /// In zh, this message translates to:
  /// **'扫描近期错误签名与卡住的回合，列出隐藏问题候选'**
  String get settings_diagScanSub;

  /// No description provided for @diag_scanWorking.
  ///
  /// In zh, this message translates to:
  /// **'正在扫描日志…'**
  String get diag_scanWorking;

  /// No description provided for @diag_scanDone.
  ///
  /// In zh, this message translates to:
  /// **'巡检完成'**
  String get diag_scanDone;

  /// No description provided for @diag_scanEmpty.
  ///
  /// In zh, this message translates to:
  /// **'没有发现新的可疑问题'**
  String get diag_scanEmpty;

  /// No description provided for @diag_scanFailed.
  ///
  /// In zh, this message translates to:
  /// **'巡检失败'**
  String get diag_scanFailed;

  /// No description provided for @diag_ack.
  ///
  /// In zh, this message translates to:
  /// **'静默该签名'**
  String get diag_ack;

  /// No description provided for @log_cleared.
  ///
  /// In zh, this message translates to:
  /// **'日志已清除'**
  String get log_cleared;

  /// No description provided for @log_noMatch.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的日志'**
  String get log_noMatch;

  /// No description provided for @log_noMatchHint.
  ///
  /// In zh, this message translates to:
  /// **'试试清空搜索，或切换「仅问题」筛选'**
  String get log_noMatchHint;

  /// No description provided for @log_emptyHint.
  ///
  /// In zh, this message translates to:
  /// **'应用运行后，错误、警告和系统事件会显示在这里'**
  String get log_emptyHint;

  /// No description provided for @log_filterByTag.
  ///
  /// In zh, this message translates to:
  /// **'按标签筛选'**
  String get log_filterByTag;

  /// No description provided for @log_allTags.
  ///
  /// In zh, this message translates to:
  /// **'全部标签'**
  String get log_allTags;

  /// No description provided for @log_levelDebug.
  ///
  /// In zh, this message translates to:
  /// **'Debug'**
  String get log_levelDebug;

  /// No description provided for @log_levelInfo.
  ///
  /// In zh, this message translates to:
  /// **'Info'**
  String get log_levelInfo;

  /// No description provided for @log_levelWarning.
  ///
  /// In zh, this message translates to:
  /// **'Warning'**
  String get log_levelWarning;

  /// No description provided for @log_levelError.
  ///
  /// In zh, this message translates to:
  /// **'Error'**
  String get log_levelError;

  /// No description provided for @log_visible.
  ///
  /// In zh, this message translates to:
  /// **'当前'**
  String get log_visible;

  /// No description provided for @agentDetail_title.
  ///
  /// In zh, this message translates to:
  /// **'Agent 详情'**
  String get agentDetail_title;

  /// No description provided for @agentDetail_editTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑 Agent'**
  String get agentDetail_editTitle;

  /// No description provided for @agentDetail_editTooltip.
  ///
  /// In zh, this message translates to:
  /// **'编辑'**
  String get agentDetail_editTooltip;

  /// No description provided for @agentDetail_storageBagSub.
  ///
  /// In zh, this message translates to:
  /// **'产物、附件、记忆与已挂载的工作区'**
  String get agentDetail_storageBagSub;

  /// No description provided for @agentDetail_startConversation.
  ///
  /// In zh, this message translates to:
  /// **'发起对话'**
  String get agentDetail_startConversation;

  /// No description provided for @agentDetail_deleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败: {error}'**
  String agentDetail_deleteFailed(String error);

  /// No description provided for @agentDetail_capabilities.
  ///
  /// In zh, this message translates to:
  /// **'能力'**
  String get agentDetail_capabilities;

  /// No description provided for @agentDetail_systemPrompt.
  ///
  /// In zh, this message translates to:
  /// **'Soul'**
  String get agentDetail_systemPrompt;

  /// No description provided for @agentDetail_model.
  ///
  /// In zh, this message translates to:
  /// **'模型'**
  String get agentDetail_model;

  /// No description provided for @agentDetail_mode.
  ///
  /// In zh, this message translates to:
  /// **'模式'**
  String get agentDetail_mode;

  /// No description provided for @agentDetail_createdAt.
  ///
  /// In zh, this message translates to:
  /// **'创建时间'**
  String get agentDetail_createdAt;

  /// No description provided for @agentDetail_updatedAt.
  ///
  /// In zh, this message translates to:
  /// **'更新时间'**
  String get agentDetail_updatedAt;

  /// No description provided for @agentDetail_sourceDevice.
  ///
  /// In zh, this message translates to:
  /// **'来源设备'**
  String get agentDetail_sourceDevice;

  /// No description provided for @agentDetail_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败: {error}'**
  String agentDetail_saveFailed(String error);

  /// No description provided for @agentDetail_regenerateResume.
  ///
  /// In zh, this message translates to:
  /// **'重新生成简历'**
  String get agentDetail_regenerateResume;

  /// No description provided for @agentDetail_regeneratingResume.
  ///
  /// In zh, this message translates to:
  /// **'正在重新生成…'**
  String get agentDetail_regeneratingResume;

  /// No description provided for @agentDetail_regenerateResumeConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将调用远端 agent 重新扫描工作区并生成简历，然后覆盖本地的描述。继续？'**
  String get agentDetail_regenerateResumeConfirm;

  /// No description provided for @agentDetail_editResume.
  ///
  /// In zh, this message translates to:
  /// **'编辑简历'**
  String get agentDetail_editResume;

  /// No description provided for @agentDetail_regenerateResumeFailed.
  ///
  /// In zh, this message translates to:
  /// **'重新生成简历失败: {error}'**
  String agentDetail_regenerateResumeFailed(String error);

  /// No description provided for @agentDetail_changeAvatar.
  ///
  /// In zh, this message translates to:
  /// **'更换头像'**
  String get agentDetail_changeAvatar;

  /// No description provided for @resumeEdit_emptyHint.
  ///
  /// In zh, this message translates to:
  /// **'点击编辑简历'**
  String get resumeEdit_emptyHint;

  /// No description provided for @resumeEdit_unsavedConfirm.
  ///
  /// In zh, this message translates to:
  /// **'简历有未保存的修改，放弃更改？'**
  String get resumeEdit_unsavedConfirm;

  /// No description provided for @resumeEdit_promptLabel.
  ///
  /// In zh, this message translates to:
  /// **'重新生成提示词'**
  String get resumeEdit_promptLabel;

  /// No description provided for @resumeEdit_promptHint.
  ///
  /// In zh, this message translates to:
  /// **'描述希望如何改写简历，例如「更突出项目经验」'**
  String get resumeEdit_promptHint;

  /// No description provided for @resumeEdit_regenerateDone.
  ///
  /// In zh, this message translates to:
  /// **'已生成新简历，请检查后保存'**
  String get resumeEdit_regenerateDone;

  /// No description provided for @resumeEdit_saved.
  ///
  /// In zh, this message translates to:
  /// **'简历已保存'**
  String get resumeEdit_saved;

  /// No description provided for @resumeEdit_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'简历保存失败: {error}'**
  String resumeEdit_saveFailed(String error);

  /// No description provided for @resumeEdit_peerDenied.
  ///
  /// In zh, this message translates to:
  /// **'配对设备未授权修改该 Agent 的简历'**
  String get resumeEdit_peerDenied;

  /// No description provided for @resumeEdit_peerOffline.
  ///
  /// In zh, this message translates to:
  /// **'配对设备未连接，无法读取简历'**
  String get resumeEdit_peerOffline;

  /// No description provided for @agent_allowPeerResumeEdit.
  ///
  /// In zh, this message translates to:
  /// **'允许配对设备修改简历'**
  String get agent_allowPeerResumeEdit;

  /// No description provided for @agent_allowPeerResumeEditDesc.
  ///
  /// In zh, this message translates to:
  /// **'开启后，已分享该 agent 的配对设备可远程读取、修改并重新生成其简历'**
  String get agent_allowPeerResumeEditDesc;

  /// No description provided for @agentDetail_selectBuiltinAvatar.
  ///
  /// In zh, this message translates to:
  /// **'选择内置图标'**
  String get agentDetail_selectBuiltinAvatar;

  /// No description provided for @agentDetail_selectFromGallery.
  ///
  /// In zh, this message translates to:
  /// **'从相册选择'**
  String get agentDetail_selectFromGallery;

  /// No description provided for @agentDetail_takePhoto.
  ///
  /// In zh, this message translates to:
  /// **'拍照'**
  String get agentDetail_takePhoto;

  /// No description provided for @agentDetail_galleryFailed.
  ///
  /// In zh, this message translates to:
  /// **'选择图片失败: {error}'**
  String agentDetail_galleryFailed(String error);

  /// No description provided for @agentDetail_cameraFailed.
  ///
  /// In zh, this message translates to:
  /// **'拍照失败: {error}'**
  String agentDetail_cameraFailed(String error);

  /// No description provided for @agentDetail_justNow.
  ///
  /// In zh, this message translates to:
  /// **'刚刚'**
  String get agentDetail_justNow;

  /// No description provided for @agentDetail_minutesAgo.
  ///
  /// In zh, this message translates to:
  /// **'{minutes} 分钟前'**
  String agentDetail_minutesAgo(int minutes);

  /// No description provided for @agentDetail_hoursAgo.
  ///
  /// In zh, this message translates to:
  /// **'{hours} 小时前'**
  String agentDetail_hoursAgo(int hours);

  /// No description provided for @profile_title.
  ///
  /// In zh, this message translates to:
  /// **'我的资料'**
  String get profile_title;

  /// No description provided for @profile_email.
  ///
  /// In zh, this message translates to:
  /// **'邮箱'**
  String get profile_email;

  /// No description provided for @profile_phone.
  ///
  /// In zh, this message translates to:
  /// **'电话'**
  String get profile_phone;

  /// No description provided for @profile_birthday.
  ///
  /// In zh, this message translates to:
  /// **'生日'**
  String get profile_birthday;

  /// No description provided for @profile_location.
  ///
  /// In zh, this message translates to:
  /// **'位置'**
  String get profile_location;

  /// No description provided for @profile_notSet.
  ///
  /// In zh, this message translates to:
  /// **'未设置'**
  String get profile_notSet;

  /// No description provided for @profile_agents.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get profile_agents;

  /// No description provided for @profile_groups.
  ///
  /// In zh, this message translates to:
  /// **'群组'**
  String get profile_groups;

  /// No description provided for @profile_messages.
  ///
  /// In zh, this message translates to:
  /// **'消息'**
  String get profile_messages;

  /// No description provided for @profile_editProfile.
  ///
  /// In zh, this message translates to:
  /// **'编辑资料'**
  String get profile_editProfile;

  /// No description provided for @collaboration_title.
  ///
  /// In zh, this message translates to:
  /// **'Agent 协作'**
  String get collaboration_title;

  /// No description provided for @collaboration_description.
  ///
  /// In zh, this message translates to:
  /// **'让多个 Agent 协作完成复杂任务，支持多种协作策略。'**
  String get collaboration_description;

  /// No description provided for @collaboration_taskName.
  ///
  /// In zh, this message translates to:
  /// **'任务名称'**
  String get collaboration_taskName;

  /// No description provided for @collaboration_taskNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例: 市场调研报告'**
  String get collaboration_taskNameHint;

  /// No description provided for @collaboration_taskNameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入任务名称'**
  String get collaboration_taskNameRequired;

  /// No description provided for @collaboration_taskDescription.
  ///
  /// In zh, this message translates to:
  /// **'任务描述'**
  String get collaboration_taskDescription;

  /// No description provided for @collaboration_taskDescriptionHint.
  ///
  /// In zh, this message translates to:
  /// **'详细描述要完成的任务'**
  String get collaboration_taskDescriptionHint;

  /// No description provided for @collaboration_taskDescriptionRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入任务描述'**
  String get collaboration_taskDescriptionRequired;

  /// No description provided for @collaboration_initialMessage.
  ///
  /// In zh, this message translates to:
  /// **'初始消息'**
  String get collaboration_initialMessage;

  /// No description provided for @collaboration_initialMessageHint.
  ///
  /// In zh, this message translates to:
  /// **'开始协作的消息'**
  String get collaboration_initialMessageHint;

  /// No description provided for @collaboration_initialMessageRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入初始消息'**
  String get collaboration_initialMessageRequired;

  /// No description provided for @collaboration_strategy.
  ///
  /// In zh, this message translates to:
  /// **'协作策略'**
  String get collaboration_strategy;

  /// No description provided for @collaboration_selectAgent.
  ///
  /// In zh, this message translates to:
  /// **'选择 Agent'**
  String get collaboration_selectAgent;

  /// No description provided for @collaboration_selectedCount.
  ///
  /// In zh, this message translates to:
  /// **'已选择 {selected}/{total}'**
  String collaboration_selectedCount(int selected, int total);

  /// No description provided for @collaboration_noAgents.
  ///
  /// In zh, this message translates to:
  /// **'暂无可用的 Agent'**
  String get collaboration_noAgents;

  /// No description provided for @collaboration_noDescription.
  ///
  /// In zh, this message translates to:
  /// **'无描述'**
  String get collaboration_noDescription;

  /// No description provided for @collaboration_start.
  ///
  /// In zh, this message translates to:
  /// **'开始协作'**
  String get collaboration_start;

  /// No description provided for @collaboration_result.
  ///
  /// In zh, this message translates to:
  /// **'协作结果'**
  String get collaboration_result;

  /// No description provided for @collaboration_finalOutput.
  ///
  /// In zh, this message translates to:
  /// **'最终输出'**
  String get collaboration_finalOutput;

  /// No description provided for @collaboration_agentResults.
  ///
  /// In zh, this message translates to:
  /// **'各 Agent 结果'**
  String get collaboration_agentResults;

  /// No description provided for @collaboration_success.
  ///
  /// In zh, this message translates to:
  /// **'协作任务执行成功'**
  String get collaboration_success;

  /// No description provided for @collaboration_taskFailed.
  ///
  /// In zh, this message translates to:
  /// **'协作任务执行失败: {error}'**
  String collaboration_taskFailed(String error);

  /// No description provided for @collaboration_loadAgentFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载 Agent 失败'**
  String get collaboration_loadAgentFailed;

  /// No description provided for @collaboration_executeFailed.
  ///
  /// In zh, this message translates to:
  /// **'执行协作任务失败'**
  String get collaboration_executeFailed;

  /// No description provided for @collaboration_selectAgentWarning.
  ///
  /// In zh, this message translates to:
  /// **'请至少选择一个 Agent'**
  String get collaboration_selectAgentWarning;

  /// No description provided for @collaboration_strategySequential.
  ///
  /// In zh, this message translates to:
  /// **'顺序执行'**
  String get collaboration_strategySequential;

  /// No description provided for @collaboration_strategyParallel.
  ///
  /// In zh, this message translates to:
  /// **'并行执行'**
  String get collaboration_strategyParallel;

  /// No description provided for @collaboration_strategyVoting.
  ///
  /// In zh, this message translates to:
  /// **'投票机制'**
  String get collaboration_strategyVoting;

  /// No description provided for @collaboration_strategyPipeline.
  ///
  /// In zh, this message translates to:
  /// **'流水线'**
  String get collaboration_strategyPipeline;

  /// No description provided for @collaboration_strategySequentialDesc.
  ///
  /// In zh, this message translates to:
  /// **'Agent 按顺序依次处理，上一个的输出作为下一个的输入'**
  String get collaboration_strategySequentialDesc;

  /// No description provided for @collaboration_strategyParallelDesc.
  ///
  /// In zh, this message translates to:
  /// **'所有 Agent 同时处理相同的输入'**
  String get collaboration_strategyParallelDesc;

  /// No description provided for @collaboration_strategyVotingDesc.
  ///
  /// In zh, this message translates to:
  /// **'多个 Agent 投票选择最佳结果'**
  String get collaboration_strategyVotingDesc;

  /// No description provided for @collaboration_strategyPipelineDesc.
  ///
  /// In zh, this message translates to:
  /// **'每个 Agent 处理特定阶段'**
  String get collaboration_strategyPipelineDesc;

  /// No description provided for @collaboration_helpTitle.
  ///
  /// In zh, this message translates to:
  /// **'协作策略说明'**
  String get collaboration_helpTitle;

  /// No description provided for @collaboration_helpSequential.
  ///
  /// In zh, this message translates to:
  /// **'Agent 按顺序依次处理，适合需要逐步优化的任务。'**
  String get collaboration_helpSequential;

  /// No description provided for @collaboration_helpParallel.
  ///
  /// In zh, this message translates to:
  /// **'所有 Agent 同时处理，适合需要多角度分析的任务。'**
  String get collaboration_helpParallel;

  /// No description provided for @collaboration_helpVoting.
  ///
  /// In zh, this message translates to:
  /// **'多个 Agent 投票选择最佳方案，适合决策类任务。'**
  String get collaboration_helpVoting;

  /// No description provided for @collaboration_helpPipeline.
  ///
  /// In zh, this message translates to:
  /// **'每个 Agent 处理特定阶段，适合复杂的分步任务。'**
  String get collaboration_helpPipeline;

  /// No description provided for @incoming_title.
  ///
  /// In zh, this message translates to:
  /// **'主动消息'**
  String get incoming_title;

  /// No description provided for @incoming_unreadCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条未读'**
  String incoming_unreadCount(int count);

  /// No description provided for @incoming_clearAll.
  ///
  /// In zh, this message translates to:
  /// **'清空所有消息'**
  String get incoming_clearAll;

  /// No description provided for @incoming_noMessages.
  ///
  /// In zh, this message translates to:
  /// **'暂无主动消息'**
  String get incoming_noMessages;

  /// No description provided for @incoming_noMessagesHint.
  ///
  /// In zh, this message translates to:
  /// **'当 Agent 主动联系您时，消息会显示在这里'**
  String get incoming_noMessagesHint;

  /// No description provided for @incoming_markAsRead.
  ///
  /// In zh, this message translates to:
  /// **'标记已读'**
  String get incoming_markAsRead;

  /// No description provided for @incoming_view.
  ///
  /// In zh, this message translates to:
  /// **'查看'**
  String get incoming_view;

  /// No description provided for @incoming_time.
  ///
  /// In zh, this message translates to:
  /// **'时间: {time}'**
  String incoming_time(String time);

  /// No description provided for @incoming_clearAllTitle.
  ///
  /// In zh, this message translates to:
  /// **'清空所有消息'**
  String get incoming_clearAllTitle;

  /// No description provided for @incoming_clearAllContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要清空所有消息吗？此操作不可撤销。'**
  String get incoming_clearAllContent;

  /// No description provided for @incoming_clearButton.
  ///
  /// In zh, this message translates to:
  /// **'清空'**
  String get incoming_clearButton;

  /// No description provided for @incoming_justNow.
  ///
  /// In zh, this message translates to:
  /// **'刚刚'**
  String get incoming_justNow;

  /// No description provided for @incoming_minutesAgo.
  ///
  /// In zh, this message translates to:
  /// **'{minutes} 分钟前'**
  String incoming_minutesAgo(int minutes);

  /// No description provided for @incoming_hoursAgo.
  ///
  /// In zh, this message translates to:
  /// **'{hours} 小时前'**
  String incoming_hoursAgo(int hours);

  /// No description provided for @incoming_daysAgo.
  ///
  /// In zh, this message translates to:
  /// **'{days} 天前'**
  String incoming_daysAgo(int days);

  /// No description provided for @chat_noAgentSelected.
  ///
  /// In zh, this message translates to:
  /// **'未选择 Agent'**
  String get chat_noAgentSelected;

  /// No description provided for @chat_modalityNotSupported_image.
  ///
  /// In zh, this message translates to:
  /// **'此 Agent 未配置图片理解。请在 Agent 设置 → 模型配置中指定，或为主模型勾选「图片理解」。'**
  String get chat_modalityNotSupported_image;

  /// No description provided for @chat_modalityNotSupported_audio.
  ///
  /// In zh, this message translates to:
  /// **'此 Agent 未配置音频理解。请在 Agent 设置 → 模型配置中配置。'**
  String get chat_modalityNotSupported_audio;

  /// No description provided for @chat_modalityNotSupported_video.
  ///
  /// In zh, this message translates to:
  /// **'此 Agent 未配置视频理解。请在 Agent 设置 → 模型配置中配置。'**
  String get chat_modalityNotSupported_video;

  /// No description provided for @chat_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载消息失败: {error}'**
  String chat_loadFailed(String error);

  /// No description provided for @chat_checkingHealth.
  ///
  /// In zh, this message translates to:
  /// **'正在检查 Agent 状态...'**
  String get chat_checkingHealth;

  /// No description provided for @chat_reconnectingAttempt.
  ///
  /// In zh, this message translates to:
  /// **'正在重连… ({attempt}/{total})'**
  String chat_reconnectingAttempt(int attempt, int total);

  /// No description provided for @chat_reconnectFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法连接到 Agent，请检查 Agent 是否在线。'**
  String get chat_reconnectFailed;

  /// No description provided for @chat_responseError.
  ///
  /// In zh, this message translates to:
  /// **'获取 {agentName} 的回复失败'**
  String chat_responseError(String agentName);

  /// No description provided for @chat_voiceTooShort.
  ///
  /// In zh, this message translates to:
  /// **'语音消息太短'**
  String get chat_voiceTooShort;

  /// No description provided for @chat_historyRequestTitle.
  ///
  /// In zh, this message translates to:
  /// **'Agent 请求查看更多聊天记录'**
  String get chat_historyRequestTitle;

  /// No description provided for @chat_historyIgnore.
  ///
  /// In zh, this message translates to:
  /// **'忽略'**
  String get chat_historyIgnore;

  /// No description provided for @chat_historyApprove.
  ///
  /// In zh, this message translates to:
  /// **'同意'**
  String get chat_historyApprove;

  /// No description provided for @chat_loadingHistory.
  ///
  /// In zh, this message translates to:
  /// **'正在加载更多聊天记录...'**
  String get chat_loadingHistory;

  /// No description provided for @chat_noMoreHistory.
  ///
  /// In zh, this message translates to:
  /// **'没有更多历史记录可加载'**
  String get chat_noMoreHistory;

  /// No description provided for @chat_historyLoaded.
  ///
  /// In zh, this message translates to:
  /// **'历史记录已加载，Agent 正在重新回答...'**
  String get chat_historyLoaded;

  /// No description provided for @chat_historyLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载历史记录失败: {error}'**
  String chat_historyLoadFailed(String error);

  /// No description provided for @chat_historyIgnored.
  ///
  /// In zh, this message translates to:
  /// **'已忽略历史记录请求'**
  String get chat_historyIgnored;

  /// No description provided for @chat_messageHint.
  ///
  /// In zh, this message translates to:
  /// **'输入消息...'**
  String get chat_messageHint;

  /// No description provided for @chat_send.
  ///
  /// In zh, this message translates to:
  /// **'发送'**
  String get chat_send;

  /// No description provided for @chat_holdToRecord.
  ///
  /// In zh, this message translates to:
  /// **'按住录制语音消息'**
  String get chat_holdToRecord;

  /// No description provided for @chat_holdToTalk.
  ///
  /// In zh, this message translates to:
  /// **'按住 说话'**
  String get chat_holdToTalk;

  /// No description provided for @chat_releaseToSend.
  ///
  /// In zh, this message translates to:
  /// **'松开 发送'**
  String get chat_releaseToSend;

  /// No description provided for @chat_releaseToCancel.
  ///
  /// In zh, this message translates to:
  /// **'松开 取消'**
  String get chat_releaseToCancel;

  /// No description provided for @chat_micNotAvailable.
  ///
  /// In zh, this message translates to:
  /// **'无法开始录音，麦克风可能不可用。'**
  String get chat_micNotAvailable;

  /// No description provided for @chat_photoLibrary.
  ///
  /// In zh, this message translates to:
  /// **'相册'**
  String get chat_photoLibrary;

  /// No description provided for @chat_camera.
  ///
  /// In zh, this message translates to:
  /// **'相机'**
  String get chat_camera;

  /// No description provided for @chat_emoji.
  ///
  /// In zh, this message translates to:
  /// **'表情'**
  String get chat_emoji;

  /// No description provided for @chat_file.
  ///
  /// In zh, this message translates to:
  /// **'文件'**
  String get chat_file;

  /// No description provided for @chat_storageBag.
  ///
  /// In zh, this message translates to:
  /// **'储物袋'**
  String get chat_storageBag;

  /// No description provided for @chat_storageFilePickerTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择储物袋文件'**
  String get chat_storageFilePickerTitle;

  /// No description provided for @chat_storageFilePickerHint.
  ///
  /// In zh, this message translates to:
  /// **'从本机储物袋空间选择文件作为聊天附件。'**
  String get chat_storageFilePickerHint;

  /// No description provided for @chat_storageFilePickerConfirm.
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get chat_storageFilePickerConfirm;

  /// No description provided for @chat_storageFilePickerEmpty.
  ///
  /// In zh, this message translates to:
  /// **'当前空间暂无文件'**
  String get chat_storageFilePickerEmpty;

  /// No description provided for @chat_storageFilePickerSelected.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count}'**
  String chat_storageFilePickerSelected(int count);

  /// No description provided for @chat_sendImageError.
  ///
  /// In zh, this message translates to:
  /// **'发送图片失败: {error}'**
  String chat_sendImageError(String error);

  /// No description provided for @chat_sendFileError.
  ///
  /// In zh, this message translates to:
  /// **'发送文件失败: {error}'**
  String chat_sendFileError(String error);

  /// No description provided for @chat_searchError.
  ///
  /// In zh, this message translates to:
  /// **'搜索出错: {error}'**
  String chat_searchError(String error);

  /// No description provided for @chat_copiedToClipboard.
  ///
  /// In zh, this message translates to:
  /// **'已复制到剪贴板'**
  String get chat_copiedToClipboard;

  /// No description provided for @chat_download.
  ///
  /// In zh, this message translates to:
  /// **'下载'**
  String get chat_download;

  /// No description provided for @chat_sendQueueCount.
  ///
  /// In zh, this message translates to:
  /// **'待发送 {count} 条'**
  String chat_sendQueueCount(int count);

  /// No description provided for @chat_hostQueueNotice.
  ///
  /// In zh, this message translates to:
  /// **'已交给主机排队 {count} 条 · 上一轮结束后自动开始'**
  String chat_hostQueueNotice(int count);

  /// No description provided for @chat_queueClearAll.
  ///
  /// In zh, this message translates to:
  /// **'清空队列'**
  String get chat_queueClearAll;

  /// No description provided for @chat_queueEditHint.
  ///
  /// In zh, this message translates to:
  /// **'消息内容'**
  String get chat_queueEditHint;

  /// No description provided for @chat_queueEditTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑待发送消息'**
  String get chat_queueEditTitle;

  /// No description provided for @chat_queueCollapse.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get chat_queueCollapse;

  /// No description provided for @chat_queueExpand.
  ///
  /// In zh, this message translates to:
  /// **'展开'**
  String get chat_queueExpand;

  /// No description provided for @chat_queueBadge.
  ///
  /// In zh, this message translates to:
  /// **'排队 {count}'**
  String chat_queueBadge(int count);

  /// No description provided for @chat_queueExpandedTitle.
  ///
  /// In zh, this message translates to:
  /// **'待发送队列 ({count})'**
  String chat_queueExpandedTitle(int count);

  /// No description provided for @chat_queueAutoSendHint.
  ///
  /// In zh, this message translates to:
  /// **'回复完成后自动发送'**
  String get chat_queueAutoSendHint;

  /// No description provided for @chat_queueRetract.
  ///
  /// In zh, this message translates to:
  /// **'撤回编辑'**
  String get chat_queueRetract;

  /// No description provided for @chat_queuePinTop.
  ///
  /// In zh, this message translates to:
  /// **'置顶'**
  String get chat_queuePinTop;

  /// No description provided for @chat_queueSave.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get chat_queueSave;

  /// No description provided for @chat_queueAlreadyStarted.
  ///
  /// In zh, this message translates to:
  /// **'该消息已开始回复'**
  String get chat_queueAlreadyStarted;

  /// No description provided for @chat_queuePersistWarning.
  ///
  /// In zh, this message translates to:
  /// **'队列已更新，但未能写入磁盘，重启后可能恢复'**
  String get chat_queuePersistWarning;

  /// No description provided for @chat_queueDeleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败，请重试'**
  String get chat_queueDeleteFailed;

  /// No description provided for @chat_queueEditFailed.
  ///
  /// In zh, this message translates to:
  /// **'编辑失败，请重试'**
  String get chat_queueEditFailed;

  /// No description provided for @chat_queueReorderFailed.
  ///
  /// In zh, this message translates to:
  /// **'调整顺序失败，请重试'**
  String get chat_queueReorderFailed;

  /// No description provided for @chat_queueFull.
  ///
  /// In zh, this message translates to:
  /// **'当前会话排队已达上限（50 条）'**
  String get chat_queueFull;

  /// No description provided for @chat_queueAttachmentTooLarge.
  ///
  /// In zh, this message translates to:
  /// **'附件超过 20MB，无法发送给 Agent'**
  String get chat_queueAttachmentTooLarge;

  /// No description provided for @chat_queueAttachmentBuildFailed.
  ///
  /// In zh, this message translates to:
  /// **'附件处理失败，未能发送给 Agent'**
  String get chat_queueAttachmentBuildFailed;

  /// No description provided for @chat_queueClearAllShort.
  ///
  /// In zh, this message translates to:
  /// **'清空全部'**
  String get chat_queueClearAllShort;

  /// No description provided for @chat_queueQuote.
  ///
  /// In zh, this message translates to:
  /// **'引用'**
  String get chat_queueQuote;

  /// No description provided for @chat_queueInstruction.
  ///
  /// In zh, this message translates to:
  /// **'指令'**
  String get chat_queueInstruction;

  /// No description provided for @chat_queueAttachmentCount.
  ///
  /// In zh, this message translates to:
  /// **'📎{count}'**
  String chat_queueAttachmentCount(int count);

  /// No description provided for @chat_pendingFormDockTitle.
  ///
  /// In zh, this message translates to:
  /// **'等待你的回答'**
  String get chat_pendingFormDockTitle;

  /// No description provided for @chat_pendingFormInDock.
  ///
  /// In zh, this message translates to:
  /// **'在输入框上方作答'**
  String get chat_pendingFormInDock;

  /// No description provided for @chat_pendingApprovalDockTitle.
  ///
  /// In zh, this message translates to:
  /// **'等待你的确认'**
  String get chat_pendingApprovalDockTitle;

  /// No description provided for @chat_pendingApprovalInDock.
  ///
  /// In zh, this message translates to:
  /// **'在输入框上方处理'**
  String get chat_pendingApprovalInDock;

  /// No description provided for @widget_formPrevQuestion.
  ///
  /// In zh, this message translates to:
  /// **'上一题'**
  String get widget_formPrevQuestion;

  /// No description provided for @widget_formNextQuestion.
  ///
  /// In zh, this message translates to:
  /// **'下一题'**
  String get widget_formNextQuestion;

  /// No description provided for @chat_editGroupInfo.
  ///
  /// In zh, this message translates to:
  /// **'编辑群组信息'**
  String get chat_editGroupInfo;

  /// No description provided for @chat_groupName.
  ///
  /// In zh, this message translates to:
  /// **'群组名称'**
  String get chat_groupName;

  /// No description provided for @chat_groupDescription.
  ///
  /// In zh, this message translates to:
  /// **'描述（可选）'**
  String get chat_groupDescription;

  /// No description provided for @chat_groupNameEmpty.
  ///
  /// In zh, this message translates to:
  /// **'群组名称不能为空'**
  String get chat_groupNameEmpty;

  /// No description provided for @chat_groupMembers.
  ///
  /// In zh, this message translates to:
  /// **'群组成员'**
  String get chat_groupMembers;

  /// No description provided for @chat_groupMembersCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个 Agent'**
  String chat_groupMembersCount(int count);

  /// No description provided for @chat_addMember.
  ///
  /// In zh, this message translates to:
  /// **'添加成员'**
  String get chat_addMember;

  /// No description provided for @chat_noMoreAgents.
  ///
  /// In zh, this message translates to:
  /// **'没有更多可添加的 Agent'**
  String get chat_noMoreAgents;

  /// No description provided for @chat_changeAdmin.
  ///
  /// In zh, this message translates to:
  /// **'更换管理员'**
  String get chat_changeAdmin;

  /// No description provided for @chat_currentAdmin.
  ///
  /// In zh, this message translates to:
  /// **'当前: {name}'**
  String chat_currentAdmin(String name);

  /// No description provided for @chat_adminChanged.
  ///
  /// In zh, this message translates to:
  /// **'{name} 已成为管理员'**
  String chat_adminChanged(String name);

  /// No description provided for @chat_removeMember.
  ///
  /// In zh, this message translates to:
  /// **'移除成员'**
  String get chat_removeMember;

  /// No description provided for @chat_removeMemberContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要将 {name} 移出群组吗？'**
  String chat_removeMemberContent(String name);

  /// No description provided for @chat_removeButton.
  ///
  /// In zh, this message translates to:
  /// **'移除'**
  String get chat_removeButton;

  /// No description provided for @chat_cannotRemoveLast.
  ///
  /// In zh, this message translates to:
  /// **'无法移除最后一个成员'**
  String get chat_cannotRemoveLast;

  /// No description provided for @chat_waitingForAction.
  ///
  /// In zh, this message translates to:
  /// **'等待你的操作'**
  String get chat_waitingForAction;

  /// No description provided for @chat_searchMessages.
  ///
  /// In zh, this message translates to:
  /// **'搜索消息'**
  String get chat_searchMessages;

  /// No description provided for @chat_searchSessions.
  ///
  /// In zh, this message translates to:
  /// **'搜索会话'**
  String get chat_searchSessions;

  /// No description provided for @chat_messageResults.
  ///
  /// In zh, this message translates to:
  /// **'消息'**
  String get chat_messageResults;

  /// No description provided for @chat_messageMatchesCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条匹配'**
  String chat_messageMatchesCount(int count);

  /// No description provided for @chat_workflow.
  ///
  /// In zh, this message translates to:
  /// **'工作流'**
  String get chat_workflow;

  /// No description provided for @chat_tasks.
  ///
  /// In zh, this message translates to:
  /// **'任务'**
  String get chat_tasks;

  /// No description provided for @chat_newSession.
  ///
  /// In zh, this message translates to:
  /// **'新建会话'**
  String get chat_newSession;

  /// No description provided for @menu_file.
  ///
  /// In zh, this message translates to:
  /// **'文件'**
  String get menu_file;

  /// No description provided for @menu_window.
  ///
  /// In zh, this message translates to:
  /// **'窗口'**
  String get menu_window;

  /// No description provided for @chat_sessionList.
  ///
  /// In zh, this message translates to:
  /// **'会话列表'**
  String get chat_sessionList;

  /// No description provided for @chat_sessionHistory.
  ///
  /// In zh, this message translates to:
  /// **'会话历史'**
  String get chat_sessionHistory;

  /// No description provided for @chat_clearSessionHistory.
  ///
  /// In zh, this message translates to:
  /// **'清除会话历史'**
  String get chat_clearSessionHistory;

  /// No description provided for @chat_clearSessionSub.
  ///
  /// In zh, this message translates to:
  /// **'清除当前会话并重置 Agent'**
  String get chat_clearSessionSub;

  /// No description provided for @chat_clearSessionSubSingle.
  ///
  /// In zh, this message translates to:
  /// **'清除当前会话并重置远端 Agent'**
  String get chat_clearSessionSubSingle;

  /// No description provided for @chat_clearAllSessions.
  ///
  /// In zh, this message translates to:
  /// **'清除所有会话'**
  String get chat_clearAllSessions;

  /// No description provided for @chat_clearAllSessionsSub.
  ///
  /// In zh, this message translates to:
  /// **'清除所有会话并重置 Agent'**
  String get chat_clearAllSessionsSub;

  /// No description provided for @chat_clearAllSessionsSubSingle.
  ///
  /// In zh, this message translates to:
  /// **'清除所有会话并重置远端 Agent'**
  String get chat_clearAllSessionsSubSingle;

  /// No description provided for @chat_resetSession.
  ///
  /// In zh, this message translates to:
  /// **'重置会话'**
  String get chat_resetSession;

  /// No description provided for @chat_editAgent.
  ///
  /// In zh, this message translates to:
  /// **'编辑 Agent'**
  String get chat_editAgent;

  /// No description provided for @chat_regenerateResume.
  ///
  /// In zh, this message translates to:
  /// **'重新生成简历'**
  String get chat_regenerateResume;

  /// No description provided for @chat_viewDetails.
  ///
  /// In zh, this message translates to:
  /// **'查看详情'**
  String get chat_viewDetails;

  /// No description provided for @chat_storageSpace.
  ///
  /// In zh, this message translates to:
  /// **'储物袋'**
  String get chat_storageSpace;

  /// No description provided for @chat_customSystemPrompt.
  ///
  /// In zh, this message translates to:
  /// **'编辑 Soul'**
  String get chat_customSystemPrompt;

  /// No description provided for @chat_systemPromptTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑 Soul'**
  String get chat_systemPromptTitle;

  /// No description provided for @chat_systemPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'Agent 的身份与角色定义（soul.md）'**
  String get chat_systemPromptHint;

  /// No description provided for @chat_systemPromptSaved.
  ///
  /// In zh, this message translates to:
  /// **'Soul 已保存'**
  String get chat_systemPromptSaved;

  /// No description provided for @chat_soulTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑 Soul'**
  String get chat_soulTitle;

  /// No description provided for @chat_soulHint.
  ///
  /// In zh, this message translates to:
  /// **'Agent 的身份与角色定义（soul.md）'**
  String get chat_soulHint;

  /// No description provided for @chat_soulSaved.
  ///
  /// In zh, this message translates to:
  /// **'Soul 已保存'**
  String get chat_soulSaved;

  /// No description provided for @chat_soulDenied.
  ///
  /// In zh, this message translates to:
  /// **'对端未允许修改 Soul'**
  String get chat_soulDenied;

  /// No description provided for @chat_soulReadOnlyPeer.
  ///
  /// In zh, this message translates to:
  /// **'只读：宿主未开启配对设备修改 Soul'**
  String get chat_soulReadOnlyPeer;

  /// No description provided for @chat_soulEmpty.
  ///
  /// In zh, this message translates to:
  /// **'尚未设置 Soul'**
  String get chat_soulEmpty;

  /// No description provided for @chat_soulEmptyDesc.
  ///
  /// In zh, this message translates to:
  /// **'宿主端还没有为该 Agent 写入 Soul（cognition/soul.md）。可在宿主详情页编辑后同步查看。'**
  String get chat_soulEmptyDesc;

  /// No description provided for @chat_soulFetchFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法从配对设备获取 Soul，请确认已连接后重试'**
  String get chat_soulFetchFailed;

  /// No description provided for @chat_moreActions.
  ///
  /// In zh, this message translates to:
  /// **'更多操作'**
  String get chat_moreActions;

  /// No description provided for @chat_pinPanel.
  ///
  /// In zh, this message translates to:
  /// **'固定面板'**
  String get chat_pinPanel;

  /// No description provided for @chat_unpinPanel.
  ///
  /// In zh, this message translates to:
  /// **'取消固定'**
  String get chat_unpinPanel;

  /// No description provided for @chat_discussionTools.
  ///
  /// In zh, this message translates to:
  /// **'当前讨论转化'**
  String get chat_discussionTools;

  /// No description provided for @chat_distillDiscussion.
  ///
  /// In zh, this message translates to:
  /// **'将当前讨论沉淀为指令'**
  String get chat_distillDiscussion;

  /// No description provided for @chat_clearSessionTitle.
  ///
  /// In zh, this message translates to:
  /// **'清除会话历史'**
  String get chat_clearSessionTitle;

  /// No description provided for @chat_clearSessionContent.
  ///
  /// In zh, this message translates to:
  /// **'这将删除当前会话的所有消息并重置远端 Agent 连接，此操作不可撤销。'**
  String get chat_clearSessionContent;

  /// No description provided for @chat_clearSessionGroupContent.
  ///
  /// In zh, this message translates to:
  /// **'这将删除当前会话的所有消息并重置所有 Agent 连接，此操作不可撤销。'**
  String get chat_clearSessionGroupContent;

  /// No description provided for @chat_sessionCleared.
  ///
  /// In zh, this message translates to:
  /// **'会话历史已清除'**
  String get chat_sessionCleared;

  /// No description provided for @chat_clearSessionFailed.
  ///
  /// In zh, this message translates to:
  /// **'清除会话失败: {error}'**
  String chat_clearSessionFailed(String error);

  /// No description provided for @chat_clearAllSessionsTitle.
  ///
  /// In zh, this message translates to:
  /// **'清除所有会话'**
  String get chat_clearAllSessionsTitle;

  /// No description provided for @chat_clearAllSessionsContent.
  ///
  /// In zh, this message translates to:
  /// **'这将删除所有会话及其消息，仅保留默认会话，此操作不可撤销。'**
  String get chat_clearAllSessionsContent;

  /// No description provided for @chat_clearAllGroupSessionsContent.
  ///
  /// In zh, this message translates to:
  /// **'这将删除此群组的所有会话及其消息，仅保留默认会话，此操作不可撤销。'**
  String get chat_clearAllGroupSessionsContent;

  /// No description provided for @chat_allSessionsCleared.
  ///
  /// In zh, this message translates to:
  /// **'所有会话历史已清除'**
  String get chat_allSessionsCleared;

  /// No description provided for @chat_allGroupSessionsCleared.
  ///
  /// In zh, this message translates to:
  /// **'所有群组会话已清除'**
  String get chat_allGroupSessionsCleared;

  /// No description provided for @chat_groupSessionCleared.
  ///
  /// In zh, this message translates to:
  /// **'群组会话历史已清除'**
  String get chat_groupSessionCleared;

  /// No description provided for @chat_clearGroupSessionFailed.
  ///
  /// In zh, this message translates to:
  /// **'清除群组会话失败: {error}'**
  String chat_clearGroupSessionFailed(String error);

  /// No description provided for @chat_clearAllGroupSessionsFailed.
  ///
  /// In zh, this message translates to:
  /// **'清除所有群组会话失败: {error}'**
  String chat_clearAllGroupSessionsFailed(String error);

  /// No description provided for @chat_clearingSession.
  ///
  /// In zh, this message translates to:
  /// **'正在清除会话...'**
  String get chat_clearingSession;

  /// No description provided for @chat_clearingAllSessions.
  ///
  /// In zh, this message translates to:
  /// **'正在清除所有会话...'**
  String get chat_clearingAllSessions;

  /// No description provided for @chat_clearingGroupSession.
  ///
  /// In zh, this message translates to:
  /// **'正在清除群组会话...'**
  String get chat_clearingGroupSession;

  /// No description provided for @chat_clearingAllGroupSessions.
  ///
  /// In zh, this message translates to:
  /// **'正在清除所有群组会话...'**
  String get chat_clearingAllGroupSessions;

  /// No description provided for @chat_noAdminSet.
  ///
  /// In zh, this message translates to:
  /// **'未设置管理员'**
  String get chat_noAdminSet;

  /// No description provided for @chat_groupBoundInputDisabled.
  ///
  /// In zh, this message translates to:
  /// **'此会话由群聊产生，不能在此直接对话'**
  String get chat_groupBoundInputDisabled;

  /// No description provided for @chat_openLinkedGroup.
  ///
  /// In zh, this message translates to:
  /// **'打开群聊'**
  String get chat_openLinkedGroup;

  /// No description provided for @chat_openLinkedGroupNamed.
  ///
  /// In zh, this message translates to:
  /// **'打开群聊「{name}」'**
  String chat_openLinkedGroupNamed(String name);

  /// No description provided for @chat_sheBoundInputDisabled.
  ///
  /// In zh, this message translates to:
  /// **'此会话来自 She 与助手的对话，不能在此直接发消息'**
  String get chat_sheBoundInputDisabled;

  /// No description provided for @chat_openLinkedShe.
  ///
  /// In zh, this message translates to:
  /// **'打开 She 会话'**
  String get chat_openLinkedShe;

  /// No description provided for @chat_sessions.
  ///
  /// In zh, this message translates to:
  /// **'会话'**
  String get chat_sessions;

  /// No description provided for @chat_markAllSessionsRead.
  ///
  /// In zh, this message translates to:
  /// **'全部已读'**
  String get chat_markAllSessionsRead;

  /// No description provided for @chat_mentionAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get chat_mentionAll;

  /// No description provided for @chat_mentionAllSub.
  ///
  /// In zh, this message translates to:
  /// **'提及全部 {count} 个 Agent'**
  String chat_mentionAllSub(int count);

  /// No description provided for @chat_mentionNotify.
  ///
  /// In zh, this message translates to:
  /// **'通知 TA（触发回复）'**
  String get chat_mentionNotify;

  /// No description provided for @chat_mentionCcOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅提及（不触发回复）'**
  String get chat_mentionCcOnly;

  /// No description provided for @chat_add.
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get chat_add;

  /// No description provided for @chat_groupDescriptionOptional.
  ///
  /// In zh, this message translates to:
  /// **'描述（可选）'**
  String get chat_groupDescriptionOptional;

  /// No description provided for @chat_groupSystemPrompt.
  ///
  /// In zh, this message translates to:
  /// **'系统提示词（可选）'**
  String get chat_groupSystemPrompt;

  /// No description provided for @chat_groupSystemPromptHint.
  ///
  /// In zh, this message translates to:
  /// **'为群内 Agent 定义约束或指令'**
  String get chat_groupSystemPromptHint;

  /// No description provided for @chat_switchSession.
  ///
  /// In zh, this message translates to:
  /// **'会话已清除，切换至 {sessionId}'**
  String chat_switchSession(String sessionId);

  /// No description provided for @chat_allSessionsSwitched.
  ///
  /// In zh, this message translates to:
  /// **'所有会话已清除，切换至 {sessionId}'**
  String chat_allSessionsSwitched(String sessionId);

  /// No description provided for @chat_clearAllSessionsFailed.
  ///
  /// In zh, this message translates to:
  /// **'清除所有会话失败: {error}'**
  String chat_clearAllSessionsFailed(String error);

  /// No description provided for @chat_deleteSession.
  ///
  /// In zh, this message translates to:
  /// **'删除会话'**
  String get chat_deleteSession;

  /// No description provided for @chat_deleteSessionContent.
  ///
  /// In zh, this message translates to:
  /// **'会话会从所有设备移除。若之后在同一会话里继续对话，它会重新出现。'**
  String get chat_deleteSessionContent;

  /// No description provided for @chat_deleteGroupSessionContent.
  ///
  /// In zh, this message translates to:
  /// **'这将删除此群子会话及其所有消息，此操作不可撤销。'**
  String get chat_deleteGroupSessionContent;

  /// No description provided for @chat_sessionDeleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败：主机没有确认，会话未删除。'**
  String get chat_sessionDeleteFailed;

  /// No description provided for @chat_deleteAllSessions.
  ///
  /// In zh, this message translates to:
  /// **'删除所有会话'**
  String get chat_deleteAllSessions;

  /// No description provided for @chat_deleteAllSessionsContent.
  ///
  /// In zh, this message translates to:
  /// **'这将删除所有会话及其消息，仅保留默认会话，此操作不可撤销。'**
  String get chat_deleteAllSessionsContent;

  /// No description provided for @chat_deleteAllGroupSessionsContent.
  ///
  /// In zh, this message translates to:
  /// **'这将删除此群组的所有会话及其消息，仅保留默认会话，此操作不可撤销。'**
  String get chat_deleteAllGroupSessionsContent;

  /// No description provided for @chat_newSessionFailed.
  ///
  /// In zh, this message translates to:
  /// **'创建新会话失败: {error}'**
  String chat_newSessionFailed(String error);

  /// No description provided for @chat_newGroupSessionFailed.
  ///
  /// In zh, this message translates to:
  /// **'创建新群组会话失败: {error}'**
  String chat_newGroupSessionFailed(String error);

  /// No description provided for @chat_loadSessionsFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载会话失败: {error}'**
  String chat_loadSessionsFailed(String error);

  /// No description provided for @chat_loadGroupSessionsFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载群组会话失败: {error}'**
  String chat_loadGroupSessionsFailed(String error);

  /// No description provided for @chat_groupRoleTitle.
  ///
  /// In zh, this message translates to:
  /// **'{name} - 群组角色'**
  String chat_groupRoleTitle(String name);

  /// No description provided for @chat_groupCapabilityLabel.
  ///
  /// In zh, this message translates to:
  /// **'群组能力描述'**
  String get chat_groupCapabilityLabel;

  /// No description provided for @chat_groupCapabilityHint.
  ///
  /// In zh, this message translates to:
  /// **'留空则使用 Agent 的默认描述'**
  String get chat_groupCapabilityHint;

  /// No description provided for @chat_resetButton.
  ///
  /// In zh, this message translates to:
  /// **'重置'**
  String get chat_resetButton;

  /// No description provided for @chat_stopped.
  ///
  /// In zh, this message translates to:
  /// **'已停止'**
  String get chat_stopped;

  /// No description provided for @chat_groupChatError.
  ///
  /// In zh, this message translates to:
  /// **'群聊出错: {error}'**
  String chat_groupChatError(String error);

  /// No description provided for @chat_fileMessageFailed.
  ///
  /// In zh, this message translates to:
  /// **'文件消息失败: {error}'**
  String chat_fileMessageFailed(String error);

  /// No description provided for @status_online.
  ///
  /// In zh, this message translates to:
  /// **'在线'**
  String get status_online;

  /// No description provided for @status_offline.
  ///
  /// In zh, this message translates to:
  /// **'离线'**
  String get status_offline;

  /// No description provided for @status_connecting.
  ///
  /// In zh, this message translates to:
  /// **'连接中...'**
  String get status_connecting;

  /// No description provided for @status_error.
  ///
  /// In zh, this message translates to:
  /// **'错误'**
  String get status_error;

  /// No description provided for @status_protocolAcp.
  ///
  /// In zh, this message translates to:
  /// **'ACP'**
  String get status_protocolAcp;

  /// No description provided for @status_protocolCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get status_protocolCustom;

  /// No description provided for @widget_typing.
  ///
  /// In zh, this message translates to:
  /// **'正在输入...'**
  String get widget_typing;

  /// No description provided for @widget_collapseMessage.
  ///
  /// In zh, this message translates to:
  /// **'折叠消息'**
  String get widget_collapseMessage;

  /// No description provided for @widget_expandMessage.
  ///
  /// In zh, this message translates to:
  /// **'展开消息'**
  String get widget_expandMessage;

  /// No description provided for @widget_expandFullMessage.
  ///
  /// In zh, this message translates to:
  /// **'展开全文（{count} 字）'**
  String widget_expandFullMessage(int count);

  /// No description provided for @widget_stop.
  ///
  /// In zh, this message translates to:
  /// **'停止'**
  String get widget_stop;

  /// No description provided for @widget_cannotOpenLink.
  ///
  /// In zh, this message translates to:
  /// **'无法打开链接: {url}'**
  String widget_cannotOpenLink(String url);

  /// No description provided for @widget_originalMessageUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'原消息不可用'**
  String get widget_originalMessageUnavailable;

  /// No description provided for @widget_retry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get widget_retry;

  /// No description provided for @widget_formSubmitted.
  ///
  /// In zh, this message translates to:
  /// **'表单已提交'**
  String get widget_formSubmitted;

  /// No description provided for @widget_formDecline.
  ///
  /// In zh, this message translates to:
  /// **'不回答'**
  String get widget_formDecline;

  /// No description provided for @widget_formDeferredHint.
  ///
  /// In zh, this message translates to:
  /// **'本轮对话已结束，提交后将开启新一轮'**
  String get widget_formDeferredHint;

  /// No description provided for @widget_interactionExpired.
  ///
  /// In zh, this message translates to:
  /// **'已作废：没等到回答，主机已按默认继续'**
  String get widget_interactionExpired;

  /// No description provided for @widget_interactionCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已作废：回合已停止'**
  String get widget_interactionCancelled;

  /// No description provided for @widget_interactionClosed.
  ///
  /// In zh, this message translates to:
  /// **'已作废：回合已结束，这张卡片不再有效'**
  String get widget_interactionClosed;

  /// No description provided for @widget_interactionAnsweredElsewhere.
  ///
  /// In zh, this message translates to:
  /// **'已作废：这个问题已在别处作答'**
  String get widget_interactionAnsweredElsewhere;

  /// No description provided for @widget_submit.
  ///
  /// In zh, this message translates to:
  /// **'提交'**
  String get widget_submit;

  /// No description provided for @widget_confirm.
  ///
  /// In zh, this message translates to:
  /// **'确认'**
  String get widget_confirm;

  /// No description provided for @widget_changeFiles.
  ///
  /// In zh, this message translates to:
  /// **'更换文件'**
  String get widget_changeFiles;

  /// No description provided for @widget_details.
  ///
  /// In zh, this message translates to:
  /// **'详情'**
  String get widget_details;

  /// No description provided for @progress_steps_thinking.
  ///
  /// In zh, this message translates to:
  /// **'思考中…'**
  String get progress_steps_thinking;

  /// No description provided for @progress_steps_working.
  ///
  /// In zh, this message translates to:
  /// **'处理中…'**
  String get progress_steps_working;

  /// No description provided for @progress_steps_thought.
  ///
  /// In zh, this message translates to:
  /// **'已思考'**
  String get progress_steps_thought;

  /// No description provided for @progress_steps_thought_for.
  ///
  /// In zh, this message translates to:
  /// **'思考 {duration}'**
  String progress_steps_thought_for(String duration);

  /// No description provided for @progress_steps_tool_calls.
  ///
  /// In zh, this message translates to:
  /// **'{count} 次工具调用'**
  String progress_steps_tool_calls(int count);

  /// No description provided for @progress_steps_failed.
  ///
  /// In zh, this message translates to:
  /// **'{count} 次失败'**
  String progress_steps_failed(int count);

  /// No description provided for @progress_steps_earlier.
  ///
  /// In zh, this message translates to:
  /// **'更早的 {count} 个步骤'**
  String progress_steps_earlier(int count);

  /// No description provided for @privacy_title.
  ///
  /// In zh, this message translates to:
  /// **'隐私政策'**
  String get privacy_title;

  /// No description provided for @privacy_content.
  ///
  /// In zh, this message translates to:
  /// **'隐私政策\n\n最后更新：2026-08-28\n\nShePaw / 惜宝（以下简称“我们”）致力于保护您的隐私。本应用采用本地优先设计：我们不运营收集用户数据的云后端，不内置广告或追踪分析，也不会在未经您配置的情况下上传您的个人数据。您的应用数据默认保留在本机，由您掌控。\n\n1. 本机存储的数据\n\n本应用不设强制云账号，也不运营自有的用户数据服务器。使用过程中产生的数据默认仅保存在您的设备上，可能包括：\n- 本地身份、设备配对与信任关系\n- Agent / 模型配置、技能包\n- 聊天消息、附件与对话历史\n- 用户资料、She 记忆与 Agent 记忆\n- 储物袋（Store）中的文件、工作区与产物\n- 推理日志、系统日志等诊断信息\n- 应用锁相关的密码哈希与生物识别偏好\n\n我们无法也不会访问这些本地数据，也不会出售您的个人数据。\n\n2. 何时数据会离开本机\n\n仅在您主动使用相关功能时，数据才会离开本机：\n- 您配置的 LLM、Agent 或 Hub 端点：消息、附件以及您授权的上下文会直接发往该端点\n- 设备配对与群组：按您的配对与授权，在设备间同步消息；储物袋中按信任关系或您显式分享的内容，可被已配对设备读取\n- 检查更新：应用可能向更新服务器（默认 release.shepaw.com，可自定义）发送平台类型、当前版本号与构建号，不含聊天内容或身份数据\n- 从 URL 导入技能包：会向您指定的地址发起下载请求\n\n我们不对第三方服务的数据处理行为负责。请只连接您信任的端点。\n\n3. 设备权限与本地能力\n\n按功能需要，应用可能请求：\n- 相机 / 相册：拍摄、选择或保存聊天图片\n- 麦克风：录制语音消息\n- 通知：Agent 消息与待审核提醒\n- 生物识别：解锁应用\n- 本地网络与后台：局域网 ACP、设备配对与本地服务（需您在设置中开启）\n- 位置：仅在 Agent 查询当前位置时请求，不持续后台追踪\n\n系统工具（OS Tools）仅在您授权时访问本机文件、进程或系统信息。\n\n4. 数据安全（与实现对齐）\n\n- API Key、Noise 身份私钥等敏感凭证：优先使用平台安全存储（如 Keychain / Keystore）保管主密钥\n- 聊天记录、储物袋与一般业务数据：默认以本机 SQLite / 文件形式存储，当前不提供全库静态加密；设备备份、越狱/Root 或他人获得本机文件系统访问权时，可能读到这些内容\n- 可选应用锁（密码 / 生物识别）用于限制打开应用\n- 与远端 Agent / LLM 通信时，请使用您信任的端点；生产路径要求有效 TLS 证书\n\n5. 您的权利\n\n由于核心数据默认在本机，您可以随时：\n- 在应用内查看与管理资料、记忆、储物袋与聊天数据\n- 使用应用内导出功能备份数据\n- 通过清除应用数据或卸载应用删除本地数据\n- 解除设备配对，以停止与对端的同步及储物袋共享\n\n6. 儿童隐私\n\n本应用不面向未满 14 周岁的儿童，也不会故意收集儿童的个人信息。\n\n7. 政策变更\n\n我们可能会不时更新本隐私政策，并通过更新“最后更新”日期进行提示。如有疑问，请通过开源仓库 https://github.com/shepaw/shepaw 联系我们。'**
  String get privacy_content;

  /// No description provided for @terms_title.
  ///
  /// In zh, this message translates to:
  /// **'服务条款'**
  String get terms_title;

  /// No description provided for @terms_content.
  ///
  /// In zh, this message translates to:
  /// **'服务条款\n\n最后更新：2026-08-15\n\n请在使用 ShePaw / 惜宝（以下简称“本应用”或“我们”）之前仔细阅读这些服务条款。访问或使用本应用，即表示您同意受这些条款以及配套《隐私政策》的约束。如果您不同意，请勿使用本应用。\n\n1. 服务描述\n\n惜宝是一款专为 AI Agent 设计的即时通讯软件，允许您：\n- 与本机或您配置的远端 AI Agent / 模型对话\n- 管理多个 Agent、技能包与系统工具\n- 在群组中编排多 Agent 协作\n- 在已配对设备之间同步消息，并按信任关系或显式分享读取储物袋内容\n- 在本机保存聊天、记忆、资料与文件\n\n本应用不提供强制云账号，也不运营代您托管聊天内容的云服务。功能可用性因平台、配置与您连接的第三方端点而异。\n\n2. 开源许可与知识产权\n\n本应用以 MIT 许可证发布，版权归 ShePaw Contributors 所有。您可以按照 LICENSE 的条款使用、复制、修改和分发本软件。第三方库、模型与服务仍受其各自许可与条款约束。\n\n您在本应用中创建或导入的内容（包括聊天、附件、记忆、资料与储物袋文件）归您所有。您授予本应用仅在设备本地（以及您主动启用的配对、导出或第三方端点范围内）处理这些内容所必需的有限权限。\n\nShePaw、惜宝及相关标识用于识别本应用；未经允许，请勿以引人误解的方式使用这些标识。\n\n3. 用户责任\n\n您同意：\n- 遵守所有适用法律使用本应用\n- 不将本应用用于任何非法、侵权或未经授权的目的\n- 不试图破坏、干扰或未经授权访问本应用及其他用户的设备\n- 自行保管本机应用锁、API Key、配对信息与设备安全\n- 对您发送、存储、分享或授权 Agent 处理的内容负责\n- 对您配置的第三方端点、技能包来源以及授权系统工具执行的操作负责\n- 仅与您信任的设备配对；分享储物袋或开启本地服务前，请确认对端与网络环境可信\n\n系统工具可能在您授权后读写本机文件、执行命令或获取系统信息，相关风险由您承担。\n\n4. 第三方服务与端点\n\n本应用允许您连接第三方 LLM、Agent、Hub、技能包地址或更新服务器。这些服务由相应提供方运营，我们不控制其内容、可用性、收费或数据处理，也不对其条款或损害负责。使用这些服务时，您还需遵守对方的条款与政策。\n\n5. 免责声明\n\n本应用按“原样”和“可用”提供，不提供任何明示或默示保证，包括适销性、特定用途适用性与不侵权。我们不保证本应用将不间断、及时、安全或无错误地运行，也不保证 AI 生成内容准确、完整或适合您的用途。\n\n6. 责任限制\n\n在适用法律允许的最大范围内，我们不对因使用或无法使用本应用而产生的任何间接、偶发、特殊、后果性或惩罚性损害承担责任，包括数据丢失、业务中断，或因第三方服务、已配对设备、系统工具或您自行配置的端点造成的损失。\n\n7. 儿童使用\n\n本应用不面向未满 14 周岁的儿童。如果您未满该年龄，请不要使用本应用。\n\n8. 条款变更\n\n我们可能会不时更新这些条款，并通过更新“最后更新”日期进行提示。您在变更后继续使用本应用，即表示接受更新后的条款。\n\n9. 联系我们\n\n如有疑问，请通过开源仓库 https://github.com/shepaw/shepaw 联系我们。'**
  String get terms_content;

  /// No description provided for @notif_enableAll.
  ///
  /// In zh, this message translates to:
  /// **'启用通知'**
  String get notif_enableAll;

  /// No description provided for @notif_enableAllSub.
  ///
  /// In zh, this message translates to:
  /// **'接收 Agent 消息通知'**
  String get notif_enableAllSub;

  /// No description provided for @notif_sound.
  ///
  /// In zh, this message translates to:
  /// **'声音'**
  String get notif_sound;

  /// No description provided for @notif_soundSub.
  ///
  /// In zh, this message translates to:
  /// **'通知时播放提示音'**
  String get notif_soundSub;

  /// No description provided for @notif_showPreview.
  ///
  /// In zh, this message translates to:
  /// **'显示预览'**
  String get notif_showPreview;

  /// No description provided for @notif_showPreviewSub.
  ///
  /// In zh, this message translates to:
  /// **'在通知中显示消息内容'**
  String get notif_showPreviewSub;

  /// No description provided for @notif_permissionDenied.
  ///
  /// In zh, this message translates to:
  /// **'通知权限被拒绝，请在系统设置中开启。'**
  String get notif_permissionDenied;

  /// No description provided for @notif_osPermissionOffTitle.
  ///
  /// In zh, this message translates to:
  /// **'系统通知未开启'**
  String get notif_osPermissionOffTitle;

  /// No description provided for @notif_osPermissionOffBody.
  ///
  /// In zh, this message translates to:
  /// **'请在系统设置中允许本应用发送通知，否则无法在离开 App 时提醒你审核。'**
  String get notif_osPermissionOffBody;

  /// No description provided for @notif_openSystemSettings.
  ///
  /// In zh, this message translates to:
  /// **'去系统设置'**
  String get notif_openSystemSettings;

  /// No description provided for @notif_newMessage.
  ///
  /// In zh, this message translates to:
  /// **'新消息'**
  String get notif_newMessage;

  /// No description provided for @notif_newMessageFrom.
  ///
  /// In zh, this message translates to:
  /// **'来自 {name} 的新消息'**
  String notif_newMessageFrom(String name);

  /// No description provided for @osTool_configTitle.
  ///
  /// In zh, this message translates to:
  /// **'CLI 管理'**
  String get osTool_configTitle;

  /// No description provided for @osTool_configHint.
  ///
  /// In zh, this message translates to:
  /// **'启用 OS 级别工具，让 Agent 可以操作您的本地设备（文件、命令、剪贴板等）。'**
  String get osTool_configHint;

  /// No description provided for @osTool_selectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get osTool_selectAll;

  /// No description provided for @osTool_deselectAll.
  ///
  /// In zh, this message translates to:
  /// **'全不选'**
  String get osTool_deselectAll;

  /// No description provided for @osTool_catCommand.
  ///
  /// In zh, this message translates to:
  /// **'命令与系统'**
  String get osTool_catCommand;

  /// No description provided for @osTool_catFile.
  ///
  /// In zh, this message translates to:
  /// **'文件操作'**
  String get osTool_catFile;

  /// No description provided for @osTool_catApp.
  ///
  /// In zh, this message translates to:
  /// **'应用与浏览器'**
  String get osTool_catApp;

  /// No description provided for @osTool_catClipboard.
  ///
  /// In zh, this message translates to:
  /// **'剪贴板'**
  String get osTool_catClipboard;

  /// No description provided for @osTool_catLocation.
  ///
  /// In zh, this message translates to:
  /// **'地理位置'**
  String get osTool_catLocation;

  /// No description provided for @osTool_catMacos.
  ///
  /// In zh, this message translates to:
  /// **'macOS 专属'**
  String get osTool_catMacos;

  /// No description provided for @osTool_catProcess.
  ///
  /// In zh, this message translates to:
  /// **'进程管理'**
  String get osTool_catProcess;

  /// No description provided for @osTool_notSupported.
  ///
  /// In zh, this message translates to:
  /// **'当前平台 ({platform}) 不支持'**
  String osTool_notSupported(String platform);

  /// No description provided for @osTool_confirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认操作'**
  String get osTool_confirmTitle;

  /// No description provided for @osTool_confirmDescription.
  ///
  /// In zh, this message translates to:
  /// **'此操作将在您的设备上执行。是否继续？'**
  String get osTool_confirmDescription;

  /// No description provided for @osTool_highRisk.
  ///
  /// In zh, this message translates to:
  /// **'高风险'**
  String get osTool_highRisk;

  /// No description provided for @osTool_tool.
  ///
  /// In zh, this message translates to:
  /// **'工具'**
  String get osTool_tool;

  /// No description provided for @osTool_approve.
  ///
  /// In zh, this message translates to:
  /// **'批准'**
  String get osTool_approve;

  /// No description provided for @osTool_deny.
  ///
  /// In zh, this message translates to:
  /// **'拒绝'**
  String get osTool_deny;

  /// No description provided for @osTool_rememberSession.
  ///
  /// In zh, this message translates to:
  /// **'本次会话允许此命令'**
  String get osTool_rememberSession;

  /// No description provided for @osTool_expired.
  ///
  /// In zh, this message translates to:
  /// **'已过期'**
  String get osTool_expired;

  /// No description provided for @osTool_approvalExpired.
  ///
  /// In zh, this message translates to:
  /// **'该审核已过期，命令未执行'**
  String get osTool_approvalExpired;

  /// No description provided for @osTool_auditFolded.
  ///
  /// In zh, this message translates to:
  /// **'已审核 {count} 个工具'**
  String osTool_auditFolded(int count);

  /// No description provided for @skill_configTitle.
  ///
  /// In zh, this message translates to:
  /// **'技能'**
  String get skill_configTitle;

  /// No description provided for @skill_configHint.
  ///
  /// In zh, this message translates to:
  /// **'启用基于 Markdown 的技能，引导 Agent 完成复杂的多步骤任务。'**
  String get skill_configHint;

  /// No description provided for @skill_selectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get skill_selectAll;

  /// No description provided for @skill_deselectAll.
  ///
  /// In zh, this message translates to:
  /// **'全不选'**
  String get skill_deselectAll;

  /// No description provided for @skill_rescan.
  ///
  /// In zh, this message translates to:
  /// **'重新扫描'**
  String get skill_rescan;

  /// No description provided for @skill_noSkillsFound.
  ///
  /// In zh, this message translates to:
  /// **'未找到技能。可导入技能 ZIP 包或将技能子目录添加到技能文件夹。'**
  String get skill_noSkillsFound;

  /// No description provided for @settings_agentConfig.
  ///
  /// In zh, this message translates to:
  /// **'Agent 配置'**
  String get settings_agentConfig;

  /// No description provided for @settings_skillDirectory.
  ///
  /// In zh, this message translates to:
  /// **'技能管理'**
  String get settings_skillDirectory;

  /// No description provided for @skillMgmt_title.
  ///
  /// In zh, this message translates to:
  /// **'技能管理'**
  String get skillMgmt_title;

  /// No description provided for @skillMgmt_importZip.
  ///
  /// In zh, this message translates to:
  /// **'导入技能 (ZIP)'**
  String get skillMgmt_importZip;

  /// No description provided for @skillMgmt_importing.
  ///
  /// In zh, this message translates to:
  /// **'正在导入技能...'**
  String get skillMgmt_importing;

  /// No description provided for @skillMgmt_importSuccess.
  ///
  /// In zh, this message translates to:
  /// **'技能「{name}」导入成功'**
  String skillMgmt_importSuccess(String name);

  /// No description provided for @skillMgmt_importFailed.
  ///
  /// In zh, this message translates to:
  /// **'导入失败: {error}'**
  String skillMgmt_importFailed(String error);

  /// No description provided for @skillMgmt_deleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除技能'**
  String get skillMgmt_deleteTitle;

  /// No description provided for @skillMgmt_deleteContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除技能「{name}」吗？这将删除技能目录中的所有文件，且不可恢复。'**
  String skillMgmt_deleteContent(String name);

  /// No description provided for @skillMgmt_deleted.
  ///
  /// In zh, this message translates to:
  /// **'技能「{name}」已删除'**
  String skillMgmt_deleted(String name);

  /// No description provided for @skillMgmt_deleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败: {error}'**
  String skillMgmt_deleteFailed(String error);

  /// No description provided for @skillMgmt_noSkills.
  ///
  /// In zh, this message translates to:
  /// **'未找到技能'**
  String get skillMgmt_noSkills;

  /// No description provided for @skillMgmt_noSkillsHint.
  ///
  /// In zh, this message translates to:
  /// **'导入技能 ZIP 包，或将技能子目录添加到配置的目录中。'**
  String get skillMgmt_noSkillsHint;

  /// No description provided for @skillMgmt_fileCount.
  ///
  /// In zh, this message translates to:
  /// **'{count, plural, other{{count} 个文件}}'**
  String skillMgmt_fileCount(int count);

  /// No description provided for @skillMgmt_skillCount.
  ///
  /// In zh, this message translates to:
  /// **'{count, plural, other{{count} 个技能}}'**
  String skillMgmt_skillCount(int count);

  /// No description provided for @skillMgmt_conflictTitle.
  ///
  /// In zh, this message translates to:
  /// **'技能已存在'**
  String get skillMgmt_conflictTitle;

  /// No description provided for @skillMgmt_conflictContent.
  ///
  /// In zh, this message translates to:
  /// **'名为「{name}」的技能已存在。是否替换？'**
  String skillMgmt_conflictContent(String name);

  /// No description provided for @skillMgmt_replace.
  ///
  /// In zh, this message translates to:
  /// **'替换'**
  String get skillMgmt_replace;

  /// No description provided for @skillMgmt_rescan.
  ///
  /// In zh, this message translates to:
  /// **'重新扫描'**
  String get skillMgmt_rescan;

  /// No description provided for @skillMgmt_openDirectory.
  ///
  /// In zh, this message translates to:
  /// **'打开技能目录'**
  String get skillMgmt_openDirectory;

  /// No description provided for @skillMgmt_importUrl.
  ///
  /// In zh, this message translates to:
  /// **'从 URL 导入'**
  String get skillMgmt_importUrl;

  /// No description provided for @skillMgmt_importUrlTitle.
  ///
  /// In zh, this message translates to:
  /// **'从 URL 导入技能'**
  String get skillMgmt_importUrlTitle;

  /// No description provided for @skillMgmt_importUrlHint.
  ///
  /// In zh, this message translates to:
  /// **'输入 .zip 或 .md 文件的直链 URL'**
  String get skillMgmt_importUrlHint;

  /// No description provided for @skillMgmt_downloading.
  ///
  /// In zh, this message translates to:
  /// **'下载中... {percent}%'**
  String skillMgmt_downloading(int percent);

  /// No description provided for @skillMgmt_downloadingIndeterminate.
  ///
  /// In zh, this message translates to:
  /// **'下载中...'**
  String get skillMgmt_downloadingIndeterminate;

  /// No description provided for @skillMgmt_invalidUrl.
  ///
  /// In zh, this message translates to:
  /// **'URL 无效，请输入 .zip 或 .md 文件的 http/https 直链'**
  String get skillMgmt_invalidUrl;

  /// No description provided for @settings_developerTools.
  ///
  /// In zh, this message translates to:
  /// **'开发者工具'**
  String get settings_developerTools;

  /// No description provided for @settings_inferenceLog.
  ///
  /// In zh, this message translates to:
  /// **'推理日志'**
  String get settings_inferenceLog;

  /// No description provided for @settings_inferenceLogSub.
  ///
  /// In zh, this message translates to:
  /// **'查看请求、工具调用与错误，便于定位对话问题'**
  String get settings_inferenceLogSub;

  /// No description provided for @settings_systemLog.
  ///
  /// In zh, this message translates to:
  /// **'系统日志'**
  String get settings_systemLog;

  /// No description provided for @settings_systemLogSub.
  ///
  /// In zh, this message translates to:
  /// **'查看错误、警告与运行日志，便于定位应用问题'**
  String get settings_systemLogSub;

  /// No description provided for @inferenceLog_title.
  ///
  /// In zh, this message translates to:
  /// **'推理日志'**
  String get inferenceLog_title;

  /// No description provided for @inferenceLog_empty.
  ///
  /// In zh, this message translates to:
  /// **'暂无推理日志'**
  String get inferenceLog_empty;

  /// No description provided for @inferenceLog_emptyHint.
  ///
  /// In zh, this message translates to:
  /// **'与 Agent 对话后，推理过程会显示在这里（含本地、远程与群组）'**
  String get inferenceLog_emptyHint;

  /// No description provided for @inferenceLog_searchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索 Agent、模型、用户消息或错误'**
  String get inferenceLog_searchHint;

  /// No description provided for @inferenceLog_problemsOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅问题'**
  String get inferenceLog_problemsOnly;

  /// No description provided for @inferenceLog_noMatch.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的推理日志'**
  String get inferenceLog_noMatch;

  /// No description provided for @inferenceLog_noMatchHint.
  ///
  /// In zh, this message translates to:
  /// **'试试清空搜索，或切换「仅问题」筛选'**
  String get inferenceLog_noMatchHint;

  /// No description provided for @inferenceLog_filterCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已取消'**
  String get inferenceLog_filterCancelled;

  /// No description provided for @inferenceLog_persistedTraces.
  ///
  /// In zh, this message translates to:
  /// **'持久化 Trace'**
  String get inferenceLog_persistedTraces;

  /// No description provided for @inferenceLog_filterAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get inferenceLog_filterAll;

  /// No description provided for @inferenceLog_filterCompleted.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get inferenceLog_filterCompleted;

  /// No description provided for @inferenceLog_filterError.
  ///
  /// In zh, this message translates to:
  /// **'错误'**
  String get inferenceLog_filterError;

  /// No description provided for @inferenceLog_filterInProgress.
  ///
  /// In zh, this message translates to:
  /// **'进行中'**
  String get inferenceLog_filterInProgress;

  /// No description provided for @inferenceLog_total.
  ///
  /// In zh, this message translates to:
  /// **'总计'**
  String get inferenceLog_total;

  /// No description provided for @inferenceLog_completed.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get inferenceLog_completed;

  /// No description provided for @inferenceLog_errors.
  ///
  /// In zh, this message translates to:
  /// **'错误'**
  String get inferenceLog_errors;

  /// No description provided for @inferenceLog_inProgress.
  ///
  /// In zh, this message translates to:
  /// **'进行中'**
  String get inferenceLog_inProgress;

  /// No description provided for @inferenceLog_rounds.
  ///
  /// In zh, this message translates to:
  /// **'{count} 轮'**
  String inferenceLog_rounds(int count);

  /// No description provided for @inferenceLog_toolCalls.
  ///
  /// In zh, this message translates to:
  /// **'{count} 次工具调用'**
  String inferenceLog_toolCalls(int count);

  /// No description provided for @inferenceLog_clearTitle.
  ///
  /// In zh, this message translates to:
  /// **'清除推理日志'**
  String get inferenceLog_clearTitle;

  /// No description provided for @inferenceLog_clearContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要清除所有推理日志吗？此操作不可恢复。'**
  String get inferenceLog_clearContent;

  /// No description provided for @inferenceLog_clearButton.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get inferenceLog_clearButton;

  /// No description provided for @inferenceLog_cleared.
  ///
  /// In zh, this message translates to:
  /// **'推理日志已清除'**
  String get inferenceLog_cleared;

  /// No description provided for @inferenceLog_exported.
  ///
  /// In zh, this message translates to:
  /// **'推理日志已导出'**
  String get inferenceLog_exported;

  /// No description provided for @inferenceLog_exportFailed.
  ///
  /// In zh, this message translates to:
  /// **'导出失败: {error}'**
  String inferenceLog_exportFailed(String error);

  /// No description provided for @inferenceLog_loggingEnabled.
  ///
  /// In zh, this message translates to:
  /// **'推理日志记录已启用'**
  String get inferenceLog_loggingEnabled;

  /// No description provided for @inferenceLog_loggingDisabled.
  ///
  /// In zh, this message translates to:
  /// **'推理日志记录已关闭'**
  String get inferenceLog_loggingDisabled;

  /// No description provided for @inferenceLog_userMessage.
  ///
  /// In zh, this message translates to:
  /// **'用户消息'**
  String get inferenceLog_userMessage;

  /// No description provided for @inferenceLog_systemPrompt.
  ///
  /// In zh, this message translates to:
  /// **'系统提示词'**
  String get inferenceLog_systemPrompt;

  /// No description provided for @inferenceLog_roundLabel.
  ///
  /// In zh, this message translates to:
  /// **'第 {number} 轮'**
  String inferenceLog_roundLabel(int number);

  /// No description provided for @inferenceLog_response.
  ///
  /// In zh, this message translates to:
  /// **'响应'**
  String get inferenceLog_response;

  /// No description provided for @inferenceLog_toolCall.
  ///
  /// In zh, this message translates to:
  /// **'工具调用: {name}'**
  String inferenceLog_toolCall(String name);

  /// No description provided for @inferenceLog_toolResult.
  ///
  /// In zh, this message translates to:
  /// **'工具结果: {name}'**
  String inferenceLog_toolResult(String name);

  /// No description provided for @inferenceLog_stopReason.
  ///
  /// In zh, this message translates to:
  /// **'停止原因'**
  String get inferenceLog_stopReason;

  /// No description provided for @inferenceLog_error.
  ///
  /// In zh, this message translates to:
  /// **'错误'**
  String get inferenceLog_error;

  /// No description provided for @inferenceLog_detailTitle.
  ///
  /// In zh, this message translates to:
  /// **'推理详情'**
  String get inferenceLog_detailTitle;

  /// No description provided for @inferenceLog_timeline.
  ///
  /// In zh, this message translates to:
  /// **'时间线'**
  String get inferenceLog_timeline;

  /// No description provided for @inferenceLog_noText.
  ///
  /// In zh, this message translates to:
  /// **'（无文本）'**
  String get inferenceLog_noText;

  /// No description provided for @chat_selectSessions.
  ///
  /// In zh, this message translates to:
  /// **'选择会话'**
  String get chat_selectSessions;

  /// No description provided for @chat_selectedCount.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 个'**
  String chat_selectedCount(int count);

  /// No description provided for @chat_invertSelection.
  ///
  /// In zh, this message translates to:
  /// **'反选'**
  String get chat_invertSelection;

  /// No description provided for @chat_deleteSelected.
  ///
  /// In zh, this message translates to:
  /// **'删除 ({count})'**
  String chat_deleteSelected(int count);

  /// No description provided for @chat_batchDeleteContent.
  ///
  /// In zh, this message translates to:
  /// **'确定删除 {count} 个会话及其所有消息？此操作不可撤销。'**
  String chat_batchDeleteContent(int count);

  /// No description provided for @chat_batchDeleteSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已删除 {count} 个会话'**
  String chat_batchDeleteSuccess(int count);

  /// No description provided for @chat_maxAttachments.
  ///
  /// In zh, this message translates to:
  /// **'最多只能添加 {count} 个附件'**
  String chat_maxAttachments(int count);

  /// No description provided for @chat_connectionInterrupted.
  ///
  /// In zh, this message translates to:
  /// **'后台运行期间连接中断'**
  String get chat_connectionInterrupted;

  /// No description provided for @chat_connectionInterruptedRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get chat_connectionInterruptedRetry;

  /// No description provided for @chat_answerAfterReply.
  ///
  /// In zh, this message translates to:
  /// **'回复还没结束，等它说完再提交，已填的内容会保留'**
  String get chat_answerAfterReply;

  /// No description provided for @chat_peerTurnStillRunning.
  ///
  /// In zh, this message translates to:
  /// **'上一轮回复仍在继续，完成后即可发送'**
  String get chat_peerTurnStillRunning;

  /// No description provided for @chat_loopRoundLimitReached.
  ///
  /// In zh, this message translates to:
  /// **'编排循环已达到最大轮次 {count} 次，已自动停止。'**
  String chat_loopRoundLimitReached(int count);

  /// No description provided for @scenarioModels_title.
  ///
  /// In zh, this message translates to:
  /// **'按场景配置模型'**
  String get scenarioModels_title;

  /// No description provided for @scenarioModels_hint.
  ///
  /// In zh, this message translates to:
  /// **'为图片/音频/视频理解，以及图片生成、语音合成、视频生成等场景指定模型；输入类场景未配置时继承主模型。'**
  String get scenarioModels_hint;

  /// No description provided for @scenarioModels_inheritMain.
  ///
  /// In zh, this message translates to:
  /// **'继承主模型'**
  String get scenarioModels_inheritMain;

  /// No description provided for @scenarioModels_inheritMainCovered.
  ///
  /// In zh, this message translates to:
  /// **'继承主模型（已支持）'**
  String get scenarioModels_inheritMainCovered;

  /// No description provided for @scenarioModels_notConfigured.
  ///
  /// In zh, this message translates to:
  /// **'未配置'**
  String get scenarioModels_notConfigured;

  /// No description provided for @scenarioModels_coveredByMain.
  ///
  /// In zh, this message translates to:
  /// **'主模型已支持全部输入场景，无需额外配置'**
  String get scenarioModels_coveredByMain;

  /// No description provided for @scenarioModels_expandToOverride.
  ///
  /// In zh, this message translates to:
  /// **'可展开为各附件类型单独指定模型'**
  String get scenarioModels_expandToOverride;

  /// No description provided for @scenarioModels_needsConfig.
  ///
  /// In zh, this message translates to:
  /// **'主模型未支持：{modalities}'**
  String scenarioModels_needsConfig(String modalities);

  /// No description provided for @scenarioModels_selectMainFirst.
  ///
  /// In zh, this message translates to:
  /// **'请先选择主模型'**
  String get scenarioModels_selectMainFirst;

  /// No description provided for @scenarioModels_configuredCount.
  ///
  /// In zh, this message translates to:
  /// **'已配置 {count} 项'**
  String scenarioModels_configuredCount(int count);

  /// No description provided for @modelRouting_title.
  ///
  /// In zh, this message translates to:
  /// **'多模态模型路由'**
  String get modelRouting_title;

  /// No description provided for @modelRouting_hint.
  ///
  /// In zh, this message translates to:
  /// **'为不同内容类型配置不同的模型，未配置的项使用上方的默认模型。'**
  String get modelRouting_hint;

  /// No description provided for @modelRouting_text.
  ///
  /// In zh, this message translates to:
  /// **'文本聊天'**
  String get modelRouting_text;

  /// No description provided for @modelRouting_image.
  ///
  /// In zh, this message translates to:
  /// **'图片理解'**
  String get modelRouting_image;

  /// No description provided for @modelRouting_audio.
  ///
  /// In zh, this message translates to:
  /// **'音频理解'**
  String get modelRouting_audio;

  /// No description provided for @modelRouting_video.
  ///
  /// In zh, this message translates to:
  /// **'视频理解'**
  String get modelRouting_video;

  /// No description provided for @modelRouting_modelHint.
  ///
  /// In zh, this message translates to:
  /// **'模型名称（留空则继承默认）'**
  String get modelRouting_modelHint;

  /// No description provided for @modelRouting_providerHint.
  ///
  /// In zh, this message translates to:
  /// **'服务商（留空则继承默认）'**
  String get modelRouting_providerHint;

  /// No description provided for @modelRouting_apiBaseHint.
  ///
  /// In zh, this message translates to:
  /// **'API Base（留空则继承默认）'**
  String get modelRouting_apiBaseHint;

  /// No description provided for @modelRouting_apiKeyHint.
  ///
  /// In zh, this message translates to:
  /// **'API Key（留空则继承默认）'**
  String get modelRouting_apiKeyHint;

  /// No description provided for @modelRouting_advanced.
  ///
  /// In zh, this message translates to:
  /// **'高级'**
  String get modelRouting_advanced;

  /// No description provided for @modelRouting_selectFromRegistry.
  ///
  /// In zh, this message translates to:
  /// **'从模型列表选择'**
  String get modelRouting_selectFromRegistry;

  /// No description provided for @modelRouting_usingDefault.
  ///
  /// In zh, this message translates to:
  /// **'使用默认模型'**
  String get modelRouting_usingDefault;

  /// No description provided for @modelRouting_configured.
  ///
  /// In zh, this message translates to:
  /// **'已配置'**
  String get modelRouting_configured;

  /// No description provided for @modelRouting_enableStreaming.
  ///
  /// In zh, this message translates to:
  /// **'启用流式传输 (SSE)'**
  String get modelRouting_enableStreaming;

  /// No description provided for @modelRouting_apiPath.
  ///
  /// In zh, this message translates to:
  /// **'API 路径'**
  String get modelRouting_apiPath;

  /// No description provided for @modelRouting_apiPathHint.
  ///
  /// In zh, this message translates to:
  /// **'覆盖端点路径（如 /images/generations）'**
  String get modelRouting_apiPathHint;

  /// No description provided for @modelRouting_requestBodyTemplate.
  ///
  /// In zh, this message translates to:
  /// **'请求体模板'**
  String get modelRouting_requestBodyTemplate;

  /// No description provided for @modelRouting_requestBodyTemplateHint.
  ///
  /// In zh, this message translates to:
  /// **'JSON 模板，支持 \$model、\$prompt 变量替换'**
  String get modelRouting_requestBodyTemplateHint;

  /// No description provided for @modelRouting_responseBodyPath.
  ///
  /// In zh, this message translates to:
  /// **'响应提取路径'**
  String get modelRouting_responseBodyPath;

  /// No description provided for @modelRouting_responseBodyPathHint.
  ///
  /// In zh, this message translates to:
  /// **'JSON 路径提取内容（如 data[0].url）'**
  String get modelRouting_responseBodyPathHint;

  /// No description provided for @modelRouting_customModalities.
  ///
  /// In zh, this message translates to:
  /// **'自定义模态'**
  String get modelRouting_customModalities;

  /// No description provided for @modelRouting_customModalitiesHint.
  ///
  /// In zh, this message translates to:
  /// **'定义自定义任务类型，通过意图识别自动路由'**
  String get modelRouting_customModalitiesHint;

  /// No description provided for @modelRouting_addCustomModality.
  ///
  /// In zh, this message translates to:
  /// **'添加自定义模态'**
  String get modelRouting_addCustomModality;

  /// No description provided for @modelRouting_modalityKey.
  ///
  /// In zh, this message translates to:
  /// **'标识符'**
  String get modelRouting_modalityKey;

  /// No description provided for @modelRouting_modalityKeyHint.
  ///
  /// In zh, this message translates to:
  /// **'如 image_gen、tts'**
  String get modelRouting_modalityKeyHint;

  /// No description provided for @modelRouting_modalityLabel.
  ///
  /// In zh, this message translates to:
  /// **'显示名称'**
  String get modelRouting_modalityLabel;

  /// No description provided for @modelRouting_modalityLabelHint.
  ///
  /// In zh, this message translates to:
  /// **'如 图片生成'**
  String get modelRouting_modalityLabelHint;

  /// No description provided for @modelRouting_modalityDescription.
  ///
  /// In zh, this message translates to:
  /// **'意图描述'**
  String get modelRouting_modalityDescription;

  /// No description provided for @modelRouting_modalityDescriptionHint.
  ///
  /// In zh, this message translates to:
  /// **'描述何时使用此模态（用于意图分类）'**
  String get modelRouting_modalityDescriptionHint;

  /// No description provided for @modelRouting_deleteModality.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get modelRouting_deleteModality;

  /// No description provided for @addAgent_osToolsCount.
  ///
  /// In zh, this message translates to:
  /// **'已启用 {count} 个工具'**
  String addAgent_osToolsCount(int count);

  /// No description provided for @addAgent_noOsTools.
  ///
  /// In zh, this message translates to:
  /// **'未选择工具'**
  String get addAgent_noOsTools;

  /// No description provided for @addAgent_skillsCount.
  ///
  /// In zh, this message translates to:
  /// **'已启用 {count} 个技能'**
  String addAgent_skillsCount(int count);

  /// No description provided for @addAgent_noSkills.
  ///
  /// In zh, this message translates to:
  /// **'未选择技能'**
  String get addAgent_noSkills;

  /// No description provided for @addAgent_modelRoutingCount.
  ///
  /// In zh, this message translates to:
  /// **'已配置 {count} 个模态'**
  String addAgent_modelRoutingCount(int count);

  /// No description provided for @addAgent_noModelRouting.
  ///
  /// In zh, this message translates to:
  /// **'未配置'**
  String get addAgent_noModelRouting;

  /// No description provided for @addAgent_configureTools.
  ///
  /// In zh, this message translates to:
  /// **'配置工具'**
  String get addAgent_configureTools;

  /// No description provided for @addAgent_configureSkills.
  ///
  /// In zh, this message translates to:
  /// **'配置技能'**
  String get addAgent_configureSkills;

  /// No description provided for @addAgent_configureModelRouting.
  ///
  /// In zh, this message translates to:
  /// **'配置模型路由'**
  String get addAgent_configureModelRouting;

  /// No description provided for @contacts_title.
  ///
  /// In zh, this message translates to:
  /// **'通讯录'**
  String get contacts_title;

  /// No description provided for @contacts_agents.
  ///
  /// In zh, this message translates to:
  /// **'App 内置'**
  String get contacts_agents;

  /// No description provided for @contacts_groups.
  ///
  /// In zh, this message translates to:
  /// **'群聊'**
  String get contacts_groups;

  /// No description provided for @contacts_devices.
  ///
  /// In zh, this message translates to:
  /// **'设备'**
  String get contacts_devices;

  /// No description provided for @contacts_host.
  ///
  /// In zh, this message translates to:
  /// **'主机'**
  String get contacts_host;

  /// No description provided for @contacts_workerNodes.
  ///
  /// In zh, this message translates to:
  /// **'工作节点'**
  String get contacts_workerNodes;

  /// No description provided for @contacts_clients.
  ///
  /// In zh, this message translates to:
  /// **'客户端'**
  String get contacts_clients;

  /// No description provided for @contacts_nodeOffline.
  ///
  /// In zh, this message translates to:
  /// **'节点离线'**
  String get contacts_nodeOffline;

  /// No description provided for @contacts_thisDevice.
  ///
  /// In zh, this message translates to:
  /// **'本机'**
  String get contacts_thisDevice;

  /// No description provided for @contacts_thisComputer.
  ///
  /// In zh, this message translates to:
  /// **'这台电脑'**
  String get contacts_thisComputer;

  /// No description provided for @contacts_listFailed.
  ///
  /// In zh, this message translates to:
  /// **'读不到设备名单 · 重试'**
  String get contacts_listFailed;

  /// No description provided for @contacts_noHost.
  ///
  /// In zh, this message translates to:
  /// **'还没有连接主机 · 去设置'**
  String get contacts_noHost;

  /// No description provided for @contacts_offlineReconnect.
  ///
  /// In zh, this message translates to:
  /// **'离线 · 重新连接'**
  String get contacts_offlineReconnect;

  /// No description provided for @contacts_other.
  ///
  /// In zh, this message translates to:
  /// **'其他'**
  String get contacts_other;

  /// No description provided for @hostOffline_banner.
  ///
  /// In zh, this message translates to:
  /// **'主机离线 · 连上后会自动登录'**
  String get hostOffline_banner;

  /// No description provided for @hostAttach_unresponsive.
  ///
  /// In zh, this message translates to:
  /// **'主机没有响应'**
  String get hostAttach_unresponsive;

  /// No description provided for @hostAttach_restart.
  ///
  /// In zh, this message translates to:
  /// **'重启主机'**
  String get hostAttach_restart;

  /// No description provided for @contacts_startPairing.
  ///
  /// In zh, this message translates to:
  /// **'开始配对'**
  String get contacts_startPairing;

  /// No description provided for @contacts_addPairingDevice.
  ///
  /// In zh, this message translates to:
  /// **'添加配对设备'**
  String get contacts_addPairingDevice;

  /// No description provided for @contacts_noAgents.
  ///
  /// In zh, this message translates to:
  /// **'暂无 Agent'**
  String get contacts_noAgents;

  /// No description provided for @contacts_noGroups.
  ///
  /// In zh, this message translates to:
  /// **'暂无群聊'**
  String get contacts_noGroups;

  /// No description provided for @contacts_agentCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个 Agent'**
  String contacts_agentCount(int count);

  /// No description provided for @contacts_groupCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个群聊'**
  String contacts_groupCount(int count);

  /// No description provided for @contacts_memberCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个成员'**
  String contacts_memberCount(int count);

  /// No description provided for @groupDetail_title.
  ///
  /// In zh, this message translates to:
  /// **'群组详情'**
  String get groupDetail_title;

  /// No description provided for @groupDetail_editTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑群组'**
  String get groupDetail_editTitle;

  /// No description provided for @groupDetail_editGroup.
  ///
  /// In zh, this message translates to:
  /// **'编辑'**
  String get groupDetail_editGroup;

  /// No description provided for @groupDetail_members.
  ///
  /// In zh, this message translates to:
  /// **'成员'**
  String get groupDetail_members;

  /// No description provided for @groupDetail_admin.
  ///
  /// In zh, this message translates to:
  /// **'管理员'**
  String get groupDetail_admin;

  /// No description provided for @groupDetail_member.
  ///
  /// In zh, this message translates to:
  /// **'成员'**
  String get groupDetail_member;

  /// No description provided for @groupDetail_systemPrompt.
  ///
  /// In zh, this message translates to:
  /// **'系统提示词'**
  String get groupDetail_systemPrompt;

  /// No description provided for @groupDetail_maxLoopRounds.
  ///
  /// In zh, this message translates to:
  /// **'最大编排轮次'**
  String get groupDetail_maxLoopRounds;

  /// No description provided for @groupDetail_avatar.
  ///
  /// In zh, this message translates to:
  /// **'群头像'**
  String get groupDetail_avatar;

  /// No description provided for @groupDetail_changeAvatar.
  ///
  /// In zh, this message translates to:
  /// **'更换头像'**
  String get groupDetail_changeAvatar;

  /// No description provided for @groupDetail_removeAvatar.
  ///
  /// In zh, this message translates to:
  /// **'移除头像'**
  String get groupDetail_removeAvatar;

  /// No description provided for @groupDetail_bagEmpty.
  ///
  /// In zh, this message translates to:
  /// **'未初始化（群聊发消息后自动创建）'**
  String get groupDetail_bagEmpty;

  /// No description provided for @groupDetail_bagReady.
  ///
  /// In zh, this message translates to:
  /// **'已就绪 · {count} 名成员'**
  String groupDetail_bagReady(int count);

  /// No description provided for @groupDetail_sessions.
  ///
  /// In zh, this message translates to:
  /// **'群会话'**
  String get groupDetail_sessions;

  /// No description provided for @groupDetail_sessionsSub.
  ///
  /// In zh, this message translates to:
  /// **'新建、切换、改名或归档这一轮的会话'**
  String get groupDetail_sessionsSub;

  /// No description provided for @groupDetail_bindWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'绑定工作区'**
  String get groupDetail_bindWorkspace;

  /// No description provided for @groupDetail_bindWorkspaceSub.
  ///
  /// In zh, this message translates to:
  /// **'写入 runtime/workspace.md，供 ContextBundle 引用'**
  String get groupDetail_bindWorkspaceSub;

  /// No description provided for @groupDetail_shareRuntime.
  ///
  /// In zh, this message translates to:
  /// **'分享运行时上下文'**
  String get groupDetail_shareRuntime;

  /// No description provided for @groupDetail_startChat.
  ///
  /// In zh, this message translates to:
  /// **'发起聊天'**
  String get groupDetail_startChat;

  /// No description provided for @groupDetail_deleteGroup.
  ///
  /// In zh, this message translates to:
  /// **'删除群组'**
  String get groupDetail_deleteGroup;

  /// No description provided for @groupDetail_confirmDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除群组？'**
  String get groupDetail_confirmDelete;

  /// No description provided for @groupDetail_deleteContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除群组「{name}」吗？这将删除所有消息。'**
  String groupDetail_deleteContent(String name);

  /// No description provided for @groupDetail_deleted.
  ///
  /// In zh, this message translates to:
  /// **'群组「{name}」已删除'**
  String groupDetail_deleted(String name);

  /// No description provided for @groupDetail_deleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除群组失败: {error}'**
  String groupDetail_deleteFailed(String error);

  /// No description provided for @groupMemberDetail_title.
  ///
  /// In zh, this message translates to:
  /// **'群成员详情'**
  String get groupMemberDetail_title;

  /// No description provided for @groupMemberDetail_groupRole.
  ///
  /// In zh, this message translates to:
  /// **'本群职责'**
  String get groupMemberDetail_groupRole;

  /// No description provided for @groupMemberDetail_groupRoleHint.
  ///
  /// In zh, this message translates to:
  /// **'描述该成员在本群的职责，留空则使用 Agent 默认描述'**
  String get groupMemberDetail_groupRoleHint;

  /// No description provided for @groupMemberDetail_groupRoleEmpty.
  ///
  /// In zh, this message translates to:
  /// **'未设置'**
  String get groupMemberDetail_groupRoleEmpty;

  /// No description provided for @groupMemberDetail_resume.
  ///
  /// In zh, this message translates to:
  /// **'Agent 简历'**
  String get groupMemberDetail_resume;

  /// No description provided for @groupMemberDetail_bioEmpty.
  ///
  /// In zh, this message translates to:
  /// **'未填写描述'**
  String get groupMemberDetail_bioEmpty;

  /// No description provided for @groupMemberDetail_role.
  ///
  /// In zh, this message translates to:
  /// **'群内角色'**
  String get groupMemberDetail_role;

  /// No description provided for @groupMemberDetail_mention.
  ///
  /// In zh, this message translates to:
  /// **'在群聊中提及'**
  String get groupMemberDetail_mention;

  /// No description provided for @groupMemberDetail_viewSoul.
  ///
  /// In zh, this message translates to:
  /// **'查看 Soul'**
  String get groupMemberDetail_viewSoul;

  /// No description provided for @groupMemberDetail_saved.
  ///
  /// In zh, this message translates to:
  /// **'已保存'**
  String get groupMemberDetail_saved;

  /// No description provided for @groupMemberDetail_keepAdmin.
  ///
  /// In zh, this message translates to:
  /// **'至少保留一位管理员'**
  String get groupMemberDetail_keepAdmin;

  /// No description provided for @drawer_contacts.
  ///
  /// In zh, this message translates to:
  /// **'通讯录'**
  String get drawer_contacts;

  /// No description provided for @toolModel_managementTitle.
  ///
  /// In zh, this message translates to:
  /// **'模型管理'**
  String get toolModel_managementTitle;

  /// No description provided for @toolModel_configTitle.
  ///
  /// In zh, this message translates to:
  /// **'生成能力'**
  String get toolModel_configTitle;

  /// No description provided for @toolModel_configHint.
  ///
  /// In zh, this message translates to:
  /// **'AI 在对话中可主动调用的能力，如图片生成、语音合成。处理用户附件请在上方「模型配置」中设置。'**
  String get toolModel_configHint;

  /// No description provided for @toolModel_configureTitle.
  ///
  /// In zh, this message translates to:
  /// **'选择生成能力'**
  String get toolModel_configureTitle;

  /// No description provided for @toolModel_addTitle.
  ///
  /// In zh, this message translates to:
  /// **'添加模型'**
  String get toolModel_addTitle;

  /// No description provided for @toolModel_editTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑模型'**
  String get toolModel_editTitle;

  /// No description provided for @toolModel_displayName.
  ///
  /// In zh, this message translates to:
  /// **'显示名称'**
  String get toolModel_displayName;

  /// No description provided for @toolModel_displayNameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：图片生成、GPT-4o'**
  String get toolModel_displayNameHint;

  /// No description provided for @toolModel_displayNameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入显示名称'**
  String get toolModel_displayNameRequired;

  /// No description provided for @toolModel_description.
  ///
  /// In zh, this message translates to:
  /// **'描述'**
  String get toolModel_description;

  /// No description provided for @toolModel_descriptionHint.
  ///
  /// In zh, this message translates to:
  /// **'作为工具模型时，此描述帮助 LLM 判断何时调用（可选）'**
  String get toolModel_descriptionHint;

  /// No description provided for @toolModel_descriptionRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入描述'**
  String get toolModel_descriptionRequired;

  /// No description provided for @toolModel_model.
  ///
  /// In zh, this message translates to:
  /// **'模型'**
  String get toolModel_model;

  /// No description provided for @toolModel_modelHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：dall-e-3、gpt-4o'**
  String get toolModel_modelHint;

  /// No description provided for @toolModel_modelRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入模型名称'**
  String get toolModel_modelRequired;

  /// No description provided for @toolModel_apiBase.
  ///
  /// In zh, this message translates to:
  /// **'API 地址'**
  String get toolModel_apiBase;

  /// No description provided for @toolModel_apiBaseHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：https://api.openai.com/v1'**
  String get toolModel_apiBaseHint;

  /// No description provided for @toolModel_apiBaseRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入 API 地址'**
  String get toolModel_apiBaseRequired;

  /// No description provided for @toolModel_apiKey.
  ///
  /// In zh, this message translates to:
  /// **'API Key'**
  String get toolModel_apiKey;

  /// No description provided for @toolModel_apiKeyHint.
  ///
  /// In zh, this message translates to:
  /// **'输入 API Key（可选）'**
  String get toolModel_apiKeyHint;

  /// No description provided for @toolModel_apiKeyKeptOnHost.
  ///
  /// In zh, this message translates to:
  /// **'主机已保存密钥，留空则沿用'**
  String get toolModel_apiKeyKeptOnHost;

  /// No description provided for @toolModel_hostCatalogNote.
  ///
  /// In zh, this message translates to:
  /// **'这些是主机上惜宝共用的模型，电脑端和手机端聊天用的是同一份名单。'**
  String get toolModel_hostCatalogNote;

  /// No description provided for @toolModel_hostSaveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败，请检查主机连接后重试'**
  String get toolModel_hostSaveFailed;

  /// No description provided for @toolModel_hostDeleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败，请检查主机连接后重试'**
  String get toolModel_hostDeleteFailed;

  /// No description provided for @toolModel_hostOffline.
  ///
  /// In zh, this message translates to:
  /// **'连不上主机，暂时读不到模型名单。'**
  String get toolModel_hostOffline;

  /// No description provided for @toolModel_provider.
  ///
  /// In zh, this message translates to:
  /// **'服务商'**
  String get toolModel_provider;

  /// No description provided for @toolModel_providerHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：openai'**
  String get toolModel_providerHint;

  /// No description provided for @toolModel_selectProvider.
  ///
  /// In zh, this message translates to:
  /// **'选择服务商（自动填充 API 地址）'**
  String get toolModel_selectProvider;

  /// No description provided for @toolModel_customProvider.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get toolModel_customProvider;

  /// No description provided for @toolModel_noModels.
  ///
  /// In zh, this message translates to:
  /// **'暂无模型'**
  String get toolModel_noModels;

  /// No description provided for @toolModel_noModelsHint.
  ///
  /// In zh, this message translates to:
  /// **'点击 + 添加模型配置，可供各 Agent 复用。'**
  String get toolModel_noModelsHint;

  /// No description provided for @toolModel_noModelsAvailable.
  ///
  /// In zh, this message translates to:
  /// **'尚未配置模型。请在设置 > 模型管理中添加。'**
  String get toolModel_noModelsAvailable;

  /// No description provided for @toolModel_count.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个模型'**
  String toolModel_count(int count);

  /// No description provided for @toolModel_deleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除模型'**
  String get toolModel_deleteTitle;

  /// No description provided for @toolModel_deleteContent.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除模型 {name} 吗？'**
  String toolModel_deleteContent(String name);

  /// No description provided for @toolModel_deleteReferencedTitle.
  ///
  /// In zh, this message translates to:
  /// **'模型仍在使用'**
  String get toolModel_deleteReferencedTitle;

  /// No description provided for @toolModel_deleteReferencedContent.
  ///
  /// In zh, this message translates to:
  /// **'模型 {name} 仍被以下 Agent 引用：\n{agents}\n\n删除后这些 Agent 需要重新选择模型（其余配置不会丢失），期间会提示主模型已失效。确定继续删除吗？'**
  String toolModel_deleteReferencedContent(String name, String agents);

  /// No description provided for @agentModelConfig_danglingModel.
  ///
  /// In zh, this message translates to:
  /// **'原主模型（{name}）已不存在，请重新选择'**
  String agentModelConfig_danglingModel(String name);

  /// No description provided for @toolModel_deleted.
  ///
  /// In zh, this message translates to:
  /// **'模型 {name} 已删除'**
  String toolModel_deleted(String name);

  /// No description provided for @toolModel_selectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get toolModel_selectAll;

  /// No description provided for @toolModel_deselectAll.
  ///
  /// In zh, this message translates to:
  /// **'取消全选'**
  String get toolModel_deselectAll;

  /// No description provided for @toolModel_scenarioLabel.
  ///
  /// In zh, this message translates to:
  /// **'使用场景'**
  String get toolModel_scenarioLabel;

  /// No description provided for @toolModel_scenarioHint.
  ///
  /// In zh, this message translates to:
  /// **'描述何时应调用此模型（覆盖全局描述）'**
  String get toolModel_scenarioHint;

  /// No description provided for @toolModel_scenarioPlaceholder.
  ///
  /// In zh, this message translates to:
  /// **'例如：用于图片生成任务'**
  String get toolModel_scenarioPlaceholder;

  /// No description provided for @toolModel_noGenerationModels.
  ///
  /// In zh, this message translates to:
  /// **'暂无可用的生成模型。请在设置 > 模型管理中添加图片生成、语音合成等模型。'**
  String get toolModel_noGenerationModels;

  /// No description provided for @addAgent_noToolModels.
  ///
  /// In zh, this message translates to:
  /// **'未启用生成能力'**
  String get addAgent_noToolModels;

  /// No description provided for @addAgent_toolModelsCount.
  ///
  /// In zh, this message translates to:
  /// **'已启用 {count} 项生成能力'**
  String addAgent_toolModelsCount(int count);

  /// No description provided for @chat_mentionMode.
  ///
  /// In zh, this message translates to:
  /// **'提及模式'**
  String get chat_mentionMode;

  /// No description provided for @chat_mentionModeAdminOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅管理员'**
  String get chat_mentionModeAdminOnly;

  /// No description provided for @chat_mentionModeAllMembers.
  ///
  /// In zh, this message translates to:
  /// **'所有成员'**
  String get chat_mentionModeAllMembers;

  /// No description provided for @chat_mentionModeAdminOnlyDesc.
  ///
  /// In zh, this message translates to:
  /// **'仅管理员可以 @提及并激活其他成员'**
  String get chat_mentionModeAdminOnlyDesc;

  /// No description provided for @chat_mentionModeAllMembersDesc.
  ///
  /// In zh, this message translates to:
  /// **'任何成员都可以 @提及并激活其他成员'**
  String get chat_mentionModeAllMembersDesc;

  /// No description provided for @createGroup_mentionMode.
  ///
  /// In zh, this message translates to:
  /// **'提及模式'**
  String get createGroup_mentionMode;

  /// No description provided for @chat_flowMode.
  ///
  /// In zh, this message translates to:
  /// **'Flow 模式'**
  String get chat_flowMode;

  /// No description provided for @chat_flowModeDesc.
  ///
  /// In zh, this message translates to:
  /// **'Admin 生成阶段化 FlowPlan，各阶段串行、阶段内步骤并行执行'**
  String get chat_flowModeDesc;

  /// No description provided for @chat_enableStageGate.
  ///
  /// In zh, this message translates to:
  /// **'阶段门闸'**
  String get chat_enableStageGate;

  /// No description provided for @chat_enableStageGateDesc.
  ///
  /// In zh, this message translates to:
  /// **'每个阶段执行完暂停，等待管理员「继续 / 中止 / 换人」决策后再进入下一阶段'**
  String get chat_enableStageGateDesc;

  /// No description provided for @chat_viewTrace.
  ///
  /// In zh, this message translates to:
  /// **'查看 Trace'**
  String get chat_viewTrace;

  /// No description provided for @chat_traces.
  ///
  /// In zh, this message translates to:
  /// **'Trace'**
  String get chat_traces;

  /// No description provided for @chat_emojiPanel.
  ///
  /// In zh, this message translates to:
  /// **'表情'**
  String get chat_emojiPanel;

  /// No description provided for @chat_attachments.
  ///
  /// In zh, this message translates to:
  /// **'附件'**
  String get chat_attachments;

  /// No description provided for @groupMembers_editRole.
  ///
  /// In zh, this message translates to:
  /// **'修改群角色'**
  String get groupMembers_editRole;

  /// No description provided for @scheduledTask_notifyTitle.
  ///
  /// In zh, this message translates to:
  /// **'定时任务'**
  String get scheduledTask_notifyTitle;

  /// No description provided for @scheduledTask_notifyFired.
  ///
  /// In zh, this message translates to:
  /// **'定时任务已触发：{desc}'**
  String scheduledTask_notifyFired(String desc);

  /// No description provided for @scheduledTask_notifyNoDesc.
  ///
  /// In zh, this message translates to:
  /// **'定时任务已在群聊触发'**
  String get scheduledTask_notifyNoDesc;

  /// No description provided for @chat_viewSession.
  ///
  /// In zh, this message translates to:
  /// **'查看会话'**
  String get chat_viewSession;

  /// No description provided for @chat_copySessionInfo.
  ///
  /// In zh, this message translates to:
  /// **'复制会话信息'**
  String get chat_copySessionInfo;

  /// No description provided for @chat_copySessionInfoPayload.
  ///
  /// In zh, this message translates to:
  /// **'标题：{title}\n会话 ID：{sessionId}\nchannel ID：{channelId}'**
  String chat_copySessionInfoPayload(
    String title,
    String sessionId,
    String channelId,
  );

  /// No description provided for @chat_listeningEventsTitle.
  ///
  /// In zh, this message translates to:
  /// **'正在监听的事件'**
  String get chat_listeningEventsTitle;

  /// No description provided for @chat_eventListenKindSubscribe.
  ///
  /// In zh, this message translates to:
  /// **'订阅'**
  String get chat_eventListenKindSubscribe;

  /// No description provided for @chat_eventListenKindWait.
  ///
  /// In zh, this message translates to:
  /// **'等待'**
  String get chat_eventListenKindWait;

  /// No description provided for @event_family_peer.
  ///
  /// In zh, this message translates to:
  /// **'设备配对'**
  String get event_family_peer;

  /// No description provided for @event_family_chatGroup.
  ///
  /// In zh, this message translates to:
  /// **'群聊编排'**
  String get event_family_chatGroup;

  /// No description provided for @event_family_chatMessage.
  ///
  /// In zh, this message translates to:
  /// **'聊天消息'**
  String get event_family_chatMessage;

  /// No description provided for @event_family_workflow.
  ///
  /// In zh, this message translates to:
  /// **'工作流'**
  String get event_family_workflow;

  /// No description provided for @event_family_store.
  ///
  /// In zh, this message translates to:
  /// **'存储'**
  String get event_family_store;

  /// No description provided for @event_family_system.
  ///
  /// In zh, this message translates to:
  /// **'系统'**
  String get event_family_system;

  /// No description provided for @event_family_test.
  ///
  /// In zh, this message translates to:
  /// **'测试'**
  String get event_family_test;

  /// No description provided for @event_family_agent.
  ///
  /// In zh, this message translates to:
  /// **'Agent 自定义'**
  String get event_family_agent;

  /// No description provided for @event_deliveryPollOnly.
  ///
  /// In zh, this message translates to:
  /// **'轮询'**
  String get event_deliveryPollOnly;

  /// No description provided for @event_deliveryPassive.
  ///
  /// In zh, this message translates to:
  /// **'被动'**
  String get event_deliveryPassive;

  /// No description provided for @event_deliveryActive.
  ///
  /// In zh, this message translates to:
  /// **'主动'**
  String get event_deliveryActive;

  /// No description provided for @event_type_peerPairingInbound.
  ///
  /// In zh, this message translates to:
  /// **'设备配对请求'**
  String get event_type_peerPairingInbound;

  /// No description provided for @event_type_peerPairingCompleted.
  ///
  /// In zh, this message translates to:
  /// **'配对成功'**
  String get event_type_peerPairingCompleted;

  /// No description provided for @event_type_peerPairingRejected.
  ///
  /// In zh, this message translates to:
  /// **'配对被拒绝'**
  String get event_type_peerPairingRejected;

  /// No description provided for @event_type_peerConnectionChanged.
  ///
  /// In zh, this message translates to:
  /// **'设备连接变化'**
  String get event_type_peerConnectionChanged;

  /// No description provided for @event_type_chatGroupMemberJoined.
  ///
  /// In zh, this message translates to:
  /// **'成员加入群聊'**
  String get event_type_chatGroupMemberJoined;

  /// No description provided for @event_type_chatGroupMemberLeft.
  ///
  /// In zh, this message translates to:
  /// **'成员退出群聊'**
  String get event_type_chatGroupMemberLeft;

  /// No description provided for @event_type_chatGroupStageStarted.
  ///
  /// In zh, this message translates to:
  /// **'编排阶段开始'**
  String get event_type_chatGroupStageStarted;

  /// No description provided for @event_type_chatGroupStepCompleted.
  ///
  /// In zh, this message translates to:
  /// **'编排步骤完成'**
  String get event_type_chatGroupStepCompleted;

  /// No description provided for @event_type_chatGroupStepFailed.
  ///
  /// In zh, this message translates to:
  /// **'编排步骤失败'**
  String get event_type_chatGroupStepFailed;

  /// No description provided for @event_type_chatGroupStepSkipped.
  ///
  /// In zh, this message translates to:
  /// **'编排步骤跳过'**
  String get event_type_chatGroupStepSkipped;

  /// No description provided for @event_type_chatGroupWorkflowCompleted.
  ///
  /// In zh, this message translates to:
  /// **'编排完成'**
  String get event_type_chatGroupWorkflowCompleted;

  /// No description provided for @event_type_chatGroupWorkflowFailed.
  ///
  /// In zh, this message translates to:
  /// **'编排失败'**
  String get event_type_chatGroupWorkflowFailed;

  /// No description provided for @event_type_chatGroupLoopRoundCompleted.
  ///
  /// In zh, this message translates to:
  /// **'循环轮次完成'**
  String get event_type_chatGroupLoopRoundCompleted;

  /// No description provided for @event_type_chatGroupMemberPending.
  ///
  /// In zh, this message translates to:
  /// **'成员等待中'**
  String get event_type_chatGroupMemberPending;

  /// No description provided for @event_type_chatGroupMemberStalled.
  ///
  /// In zh, this message translates to:
  /// **'成员停滞'**
  String get event_type_chatGroupMemberStalled;

  /// No description provided for @event_type_chatMessageMention.
  ///
  /// In zh, this message translates to:
  /// **'被提及'**
  String get event_type_chatMessageMention;

  /// No description provided for @event_type_workflowApprovalPending.
  ///
  /// In zh, this message translates to:
  /// **'工作流待审批'**
  String get event_type_workflowApprovalPending;

  /// No description provided for @event_type_workflowApprovalResolved.
  ///
  /// In zh, this message translates to:
  /// **'工作流审批已决'**
  String get event_type_workflowApprovalResolved;

  /// No description provided for @event_type_storeFileChanged.
  ///
  /// In zh, this message translates to:
  /// **'存储文件变更'**
  String get event_type_storeFileChanged;

  /// No description provided for @event_type_storeBackupCompleted.
  ///
  /// In zh, this message translates to:
  /// **'备份完成'**
  String get event_type_storeBackupCompleted;

  /// No description provided for @event_type_storeBackupFailed.
  ///
  /// In zh, this message translates to:
  /// **'备份失败'**
  String get event_type_storeBackupFailed;

  /// No description provided for @event_type_systemAppLifecycle.
  ///
  /// In zh, this message translates to:
  /// **'应用前后台切换'**
  String get event_type_systemAppLifecycle;

  /// No description provided for @event_type_testEventPing.
  ///
  /// In zh, this message translates to:
  /// **'测试事件 Ping'**
  String get event_type_testEventPing;

  /// No description provided for @event_type_testEventPong.
  ///
  /// In zh, this message translates to:
  /// **'测试事件 Pong'**
  String get event_type_testEventPong;

  /// No description provided for @eventMgmt_title.
  ///
  /// In zh, this message translates to:
  /// **'事件管理'**
  String get eventMgmt_title;

  /// No description provided for @eventMgmt_subtitle.
  ///
  /// In zh, this message translates to:
  /// **'收件箱、订阅、类型与实时事件流'**
  String get eventMgmt_subtitle;

  /// No description provided for @eventMgmt_tabInbox.
  ///
  /// In zh, this message translates to:
  /// **'收件箱'**
  String get eventMgmt_tabInbox;

  /// No description provided for @eventMgmt_tabListen.
  ///
  /// In zh, this message translates to:
  /// **'监听'**
  String get eventMgmt_tabListen;

  /// No description provided for @eventMgmt_tabTypes.
  ///
  /// In zh, this message translates to:
  /// **'类型'**
  String get eventMgmt_tabTypes;

  /// No description provided for @eventMgmt_tabEmit.
  ///
  /// In zh, this message translates to:
  /// **'发送'**
  String get eventMgmt_tabEmit;

  /// No description provided for @eventMgmt_tabRecent.
  ///
  /// In zh, this message translates to:
  /// **'最近事件'**
  String get eventMgmt_tabRecent;

  /// No description provided for @eventMgmt_agentLabel.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get eventMgmt_agentLabel;

  /// No description provided for @eventMgmt_agentPick.
  ///
  /// In zh, this message translates to:
  /// **'选择 Agent'**
  String get eventMgmt_agentPick;

  /// No description provided for @eventMgmt_unknownAgent.
  ///
  /// In zh, this message translates to:
  /// **'未知 Agent'**
  String get eventMgmt_unknownAgent;

  /// No description provided for @eventMgmt_memoryOnly.
  ///
  /// In zh, this message translates to:
  /// **'事件仅存在内存中，重启后清空'**
  String get eventMgmt_memoryOnly;

  /// No description provided for @eventMgmt_error.
  ///
  /// In zh, this message translates to:
  /// **'出错了：{error}'**
  String eventMgmt_error(String error);

  /// No description provided for @eventMgmt_copied.
  ///
  /// In zh, this message translates to:
  /// **'已复制到剪贴板'**
  String get eventMgmt_copied;

  /// No description provided for @eventMgmt_inboxUnreadOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅未读'**
  String get eventMgmt_inboxUnreadOnly;

  /// No description provided for @eventMgmt_inboxEmpty.
  ///
  /// In zh, this message translates to:
  /// **'收件箱为空'**
  String get eventMgmt_inboxEmpty;

  /// No description provided for @eventMgmt_inboxNoUnread.
  ///
  /// In zh, this message translates to:
  /// **'没有未确认的事件'**
  String get eventMgmt_inboxNoUnread;

  /// No description provided for @eventMgmt_inboxAck.
  ///
  /// In zh, this message translates to:
  /// **'确认收到'**
  String get eventMgmt_inboxAck;

  /// No description provided for @eventMgmt_inboxAcked.
  ///
  /// In zh, this message translates to:
  /// **'已确认'**
  String get eventMgmt_inboxAcked;

  /// No description provided for @eventMgmt_inboxLoadMore.
  ///
  /// In zh, this message translates to:
  /// **'加载更多'**
  String get eventMgmt_inboxLoadMore;

  /// No description provided for @eventMgmt_inboxNoMore.
  ///
  /// In zh, this message translates to:
  /// **'没有更多了'**
  String get eventMgmt_inboxNoMore;

  /// No description provided for @eventMgmt_inboxAckedCount.
  ///
  /// In zh, this message translates to:
  /// **'已确认 {count} 条'**
  String eventMgmt_inboxAckedCount(int count);

  /// No description provided for @eventMgmt_inboxCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条'**
  String eventMgmt_inboxCount(int count);

  /// No description provided for @eventMgmt_inboxAckFailed.
  ///
  /// In zh, this message translates to:
  /// **'确认失败：{error}'**
  String eventMgmt_inboxAckFailed(String error);

  /// No description provided for @eventMgmt_listenSubscriptions.
  ///
  /// In zh, this message translates to:
  /// **'订阅'**
  String get eventMgmt_listenSubscriptions;

  /// No description provided for @eventMgmt_listenLeases.
  ///
  /// In zh, this message translates to:
  /// **'等待租约'**
  String get eventMgmt_listenLeases;

  /// No description provided for @eventMgmt_listenNoSubscriptions.
  ///
  /// In zh, this message translates to:
  /// **'暂无订阅'**
  String get eventMgmt_listenNoSubscriptions;

  /// No description provided for @eventMgmt_listenNoLeases.
  ///
  /// In zh, this message translates to:
  /// **'暂无等待租约'**
  String get eventMgmt_listenNoLeases;

  /// No description provided for @eventMgmt_listenCreate.
  ///
  /// In zh, this message translates to:
  /// **'新建订阅'**
  String get eventMgmt_listenCreate;

  /// No description provided for @eventMgmt_listenUnsubscribe.
  ///
  /// In zh, this message translates to:
  /// **'取消订阅'**
  String get eventMgmt_listenUnsubscribe;

  /// No description provided for @eventMgmt_listenUnsubscribeConfirm.
  ///
  /// In zh, this message translates to:
  /// **'取消这条订阅？'**
  String get eventMgmt_listenUnsubscribeConfirm;

  /// No description provided for @eventMgmt_listenCancelLease.
  ///
  /// In zh, this message translates to:
  /// **'取消等待'**
  String get eventMgmt_listenCancelLease;

  /// No description provided for @eventMgmt_listenCancelLeaseConfirm.
  ///
  /// In zh, this message translates to:
  /// **'取消这条等待租约？正在等待的一方会收到取消异常。'**
  String get eventMgmt_listenCancelLeaseConfirm;

  /// No description provided for @eventMgmt_listenLeaseCancelled.
  ///
  /// In zh, this message translates to:
  /// **'等待租约已取消'**
  String get eventMgmt_listenLeaseCancelled;

  /// No description provided for @eventMgmt_listenExpiresAt.
  ///
  /// In zh, this message translates to:
  /// **'{time} 到期'**
  String eventMgmt_listenExpiresAt(String time);

  /// No description provided for @eventMgmt_listenPersistent.
  ///
  /// In zh, this message translates to:
  /// **'持久化'**
  String get eventMgmt_listenPersistent;

  /// No description provided for @eventMgmt_listenUntilRestart.
  ///
  /// In zh, this message translates to:
  /// **'仅本次运行'**
  String get eventMgmt_listenUntilRestart;

  /// No description provided for @eventMgmt_pattern.
  ///
  /// In zh, this message translates to:
  /// **'事件模式'**
  String get eventMgmt_pattern;

  /// No description provided for @eventMgmt_patternHint.
  ///
  /// In zh, this message translates to:
  /// **'chat.group.* 或 peer.pairing.inbound'**
  String get eventMgmt_patternHint;

  /// No description provided for @eventMgmt_patternRequired.
  ///
  /// In zh, this message translates to:
  /// **'请填写事件模式'**
  String get eventMgmt_patternRequired;

  /// No description provided for @eventMgmt_deliveryLabel.
  ///
  /// In zh, this message translates to:
  /// **'投递档位'**
  String get eventMgmt_deliveryLabel;

  /// No description provided for @eventMgmt_deliveryPollOnlyHint.
  ///
  /// In zh, this message translates to:
  /// **'仅写入收件箱，需要 Agent 主动轮询'**
  String get eventMgmt_deliveryPollOnlyHint;

  /// No description provided for @eventMgmt_deliveryPassiveHint.
  ///
  /// In zh, this message translates to:
  /// **'写入收件箱，并注入下一回合上下文'**
  String get eventMgmt_deliveryPassiveHint;

  /// No description provided for @eventMgmt_deliveryActiveHint.
  ///
  /// In zh, this message translates to:
  /// **'写入收件箱，并主动唤醒一次感知回合'**
  String get eventMgmt_deliveryActiveHint;

  /// No description provided for @eventMgmt_persist.
  ///
  /// In zh, this message translates to:
  /// **'持久化订阅'**
  String get eventMgmt_persist;

  /// No description provided for @eventMgmt_persistHint.
  ///
  /// In zh, this message translates to:
  /// **'重启后自动恢复'**
  String get eventMgmt_persistHint;

  /// No description provided for @eventMgmt_scopeOptional.
  ///
  /// In zh, this message translates to:
  /// **'作用域过滤（可选）'**
  String get eventMgmt_scopeOptional;

  /// No description provided for @eventMgmt_scopeChannel.
  ///
  /// In zh, this message translates to:
  /// **'频道 ID'**
  String get eventMgmt_scopeChannel;

  /// No description provided for @eventMgmt_scopeOwner.
  ///
  /// In zh, this message translates to:
  /// **'属主 ID'**
  String get eventMgmt_scopeOwner;

  /// No description provided for @eventMgmt_scopePeer.
  ///
  /// In zh, this message translates to:
  /// **'设备 ID'**
  String get eventMgmt_scopePeer;

  /// No description provided for @eventMgmt_subscribeFailed.
  ///
  /// In zh, this message translates to:
  /// **'订阅失败：{error}'**
  String eventMgmt_subscribeFailed(String error);

  /// No description provided for @eventMgmt_unsubscribeFailed.
  ///
  /// In zh, this message translates to:
  /// **'取消订阅失败：{error}'**
  String eventMgmt_unsubscribeFailed(String error);

  /// No description provided for @eventMgmt_subscribeCreated.
  ///
  /// In zh, this message translates to:
  /// **'订阅已创建'**
  String get eventMgmt_subscribeCreated;

  /// No description provided for @eventMgmt_typesSearch.
  ///
  /// In zh, this message translates to:
  /// **'搜索事件类型'**
  String get eventMgmt_typesSearch;

  /// No description provided for @eventMgmt_typesEmpty.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的事件类型'**
  String get eventMgmt_typesEmpty;

  /// No description provided for @eventMgmt_typesCount.
  ///
  /// In zh, this message translates to:
  /// **'共 {count} 个类型'**
  String eventMgmt_typesCount(int count);

  /// No description provided for @eventMgmt_typesDefaultDelivery.
  ///
  /// In zh, this message translates to:
  /// **'默认档位'**
  String get eventMgmt_typesDefaultDelivery;

  /// No description provided for @eventMgmt_typesScopeKeys.
  ///
  /// In zh, this message translates to:
  /// **'必需作用域'**
  String get eventMgmt_typesScopeKeys;

  /// No description provided for @eventMgmt_typesEnvelopeKeys.
  ///
  /// In zh, this message translates to:
  /// **'必需信封字段'**
  String get eventMgmt_typesEnvelopeKeys;

  /// No description provided for @eventMgmt_typesRequiredNone.
  ///
  /// In zh, this message translates to:
  /// **'无'**
  String get eventMgmt_typesRequiredNone;

  /// No description provided for @eventMgmt_emitType.
  ///
  /// In zh, this message translates to:
  /// **'事件类型'**
  String get eventMgmt_emitType;

  /// No description provided for @eventMgmt_emitTypeHint.
  ///
  /// In zh, this message translates to:
  /// **'agent.<agentId>.custom.<name>'**
  String get eventMgmt_emitTypeHint;

  /// No description provided for @eventMgmt_emitTypeRequired.
  ///
  /// In zh, this message translates to:
  /// **'请填写事件类型'**
  String get eventMgmt_emitTypeRequired;

  /// No description provided for @eventMgmt_emitRegistered.
  ///
  /// In zh, this message translates to:
  /// **'已注册类型'**
  String get eventMgmt_emitRegistered;

  /// No description provided for @eventMgmt_emitPayload.
  ///
  /// In zh, this message translates to:
  /// **'载荷 JSON'**
  String get eventMgmt_emitPayload;

  /// No description provided for @eventMgmt_emitPayloadMustBeObject.
  ///
  /// In zh, this message translates to:
  /// **'顶层必须是 JSON 对象'**
  String get eventMgmt_emitPayloadMustBeObject;

  /// No description provided for @eventMgmt_emitCorrelation.
  ///
  /// In zh, this message translates to:
  /// **'关联 ID（可选）'**
  String get eventMgmt_emitCorrelation;

  /// No description provided for @eventMgmt_emitChannel.
  ///
  /// In zh, this message translates to:
  /// **'频道 ID（可选）'**
  String get eventMgmt_emitChannel;

  /// No description provided for @eventMgmt_emitSend.
  ///
  /// In zh, this message translates to:
  /// **'发送事件'**
  String get eventMgmt_emitSend;

  /// No description provided for @eventMgmt_emitSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已发送 · seq {seq}'**
  String eventMgmt_emitSuccess(int seq);

  /// No description provided for @eventMgmt_emitDeduplicated.
  ///
  /// In zh, this message translates to:
  /// **'已去重，复用事件 {id}'**
  String eventMgmt_emitDeduplicated(String id);

  /// No description provided for @eventMgmt_emitFailed.
  ///
  /// In zh, this message translates to:
  /// **'发送失败：{error}'**
  String eventMgmt_emitFailed(String error);

  /// No description provided for @eventMgmt_emitInvalidJson.
  ///
  /// In zh, this message translates to:
  /// **'载荷不是合法 JSON 对象：{error}'**
  String eventMgmt_emitInvalidJson(String error);

  /// No description provided for @eventMgmt_emitTypePrefix.
  ///
  /// In zh, this message translates to:
  /// **'类型必须以 agent.{agentId}. 开头'**
  String eventMgmt_emitTypePrefix(String agentId);

  /// No description provided for @eventMgmt_recentEmpty.
  ///
  /// In zh, this message translates to:
  /// **'本次运行还没有事件'**
  String get eventMgmt_recentEmpty;

  /// No description provided for @eventMgmt_recentCount.
  ///
  /// In zh, this message translates to:
  /// **'最近 {count} 条'**
  String eventMgmt_recentCount(int count);

  /// No description provided for @eventMgmt_recentSource.
  ///
  /// In zh, this message translates to:
  /// **'来源'**
  String get eventMgmt_recentSource;

  /// No description provided for @eventMgmt_payloadExpand.
  ///
  /// In zh, this message translates to:
  /// **'展开'**
  String get eventMgmt_payloadExpand;

  /// No description provided for @eventMgmt_payloadCollapse.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get eventMgmt_payloadCollapse;

  /// No description provided for @chat_forkSession.
  ///
  /// In zh, this message translates to:
  /// **'分叉'**
  String get chat_forkSession;

  /// No description provided for @chat_forkingSession.
  ///
  /// In zh, this message translates to:
  /// **'正在分叉会话…'**
  String get chat_forkingSession;

  /// No description provided for @chat_forkSessionFailed.
  ///
  /// In zh, this message translates to:
  /// **'分叉会话失败：{error}'**
  String chat_forkSessionFailed(String error);

  /// No description provided for @chat_copySessionTo.
  ///
  /// In zh, this message translates to:
  /// **'复制到'**
  String get chat_copySessionTo;

  /// No description provided for @chat_copySessionToTitle.
  ///
  /// In zh, this message translates to:
  /// **'复制到 Agent'**
  String get chat_copySessionToTitle;

  /// No description provided for @chat_copyingSession.
  ///
  /// In zh, this message translates to:
  /// **'正在复制会话…'**
  String get chat_copyingSession;

  /// No description provided for @chat_copySessionFailed.
  ///
  /// In zh, this message translates to:
  /// **'复制会话失败：{error}'**
  String chat_copySessionFailed(String error);

  /// No description provided for @modelType_sectionLabel.
  ///
  /// In zh, this message translates to:
  /// **'模型类型'**
  String get modelType_sectionLabel;

  /// No description provided for @modelType_sectionHint.
  ///
  /// In zh, this message translates to:
  /// **'选择此模型支持的能力类型（可多选）'**
  String get modelType_sectionHint;

  /// No description provided for @modelType_text.
  ///
  /// In zh, this message translates to:
  /// **'文本'**
  String get modelType_text;

  /// No description provided for @modelType_imageUnderstanding.
  ///
  /// In zh, this message translates to:
  /// **'图片理解'**
  String get modelType_imageUnderstanding;

  /// No description provided for @modelType_audioUnderstanding.
  ///
  /// In zh, this message translates to:
  /// **'语音理解'**
  String get modelType_audioUnderstanding;

  /// No description provided for @modelType_videoUnderstanding.
  ///
  /// In zh, this message translates to:
  /// **'视频理解'**
  String get modelType_videoUnderstanding;

  /// No description provided for @modelType_imageGeneration.
  ///
  /// In zh, this message translates to:
  /// **'图片生成'**
  String get modelType_imageGeneration;

  /// No description provided for @modelType_tts.
  ///
  /// In zh, this message translates to:
  /// **'语音合成'**
  String get modelType_tts;

  /// No description provided for @modelType_videoGeneration.
  ///
  /// In zh, this message translates to:
  /// **'视频生成'**
  String get modelType_videoGeneration;

  /// No description provided for @common_required.
  ///
  /// In zh, this message translates to:
  /// **'必填'**
  String get common_required;

  /// No description provided for @addAgent_modelRequired.
  ///
  /// In zh, this message translates to:
  /// **'请选择模型'**
  String get addAgent_modelRequired;

  /// No description provided for @addAgent_noModels.
  ///
  /// In zh, this message translates to:
  /// **'未配置模型，请先在设置中添加模型'**
  String get addAgent_noModels;

  /// No description provided for @toolModel_goToManagement.
  ///
  /// In zh, this message translates to:
  /// **'前往模型管理'**
  String get toolModel_goToManagement;

  /// No description provided for @ollama_testConnection.
  ///
  /// In zh, this message translates to:
  /// **'测试连接'**
  String get ollama_testConnection;

  /// No description provided for @ollama_testConnectionSuccess.
  ///
  /// In zh, this message translates to:
  /// **'Ollama 连接成功'**
  String get ollama_testConnectionSuccess;

  /// No description provided for @ollama_testConnectionFailed.
  ///
  /// In zh, this message translates to:
  /// **'Ollama 连接失败: {error}'**
  String ollama_testConnectionFailed(String error);

  /// No description provided for @agent_allowExternalAccess.
  ///
  /// In zh, this message translates to:
  /// **'分享给配对设备'**
  String get agent_allowExternalAccess;

  /// No description provided for @agent_allowExternalAccessDesc.
  ///
  /// In zh, this message translates to:
  /// **'开启后，已配对的设备可在会话列表中看到并与该 agent 对话'**
  String get agent_allowExternalAccessDesc;

  /// No description provided for @agent_allowPeerSoulEdit.
  ///
  /// In zh, this message translates to:
  /// **'允许配对设备修改 Soul'**
  String get agent_allowPeerSoulEdit;

  /// No description provided for @agent_allowPeerSoulEditDesc.
  ///
  /// In zh, this message translates to:
  /// **'开启后，已分享该 agent 的配对设备可远程读取并修改其 Soul'**
  String get agent_allowPeerSoulEditDesc;

  /// No description provided for @agent_allowPeerMemoryEdit.
  ///
  /// In zh, this message translates to:
  /// **'允许配对设备修改记忆'**
  String get agent_allowPeerMemoryEdit;

  /// No description provided for @agent_allowPeerMemoryEditDesc.
  ///
  /// In zh, this message translates to:
  /// **'开启后，已分享该 agent 的配对设备可远程查看并增删其结构化记忆'**
  String get agent_allowPeerMemoryEditDesc;

  /// No description provided for @agent_memoryReadOnlyPeer.
  ///
  /// In zh, this message translates to:
  /// **'配对设备仅可查看记忆（未开放编辑）'**
  String get agent_memoryReadOnlyPeer;

  /// No description provided for @agent_externalAccessPeerEnabled.
  ///
  /// In zh, this message translates to:
  /// **'已开启：已配对的设备可在会话列表中看到并与该 agent 对话'**
  String get agent_externalAccessPeerEnabled;

  /// No description provided for @agent_externalAccessDisabled.
  ///
  /// In zh, this message translates to:
  /// **'未分享给配对设备'**
  String get agent_externalAccessDisabled;

  /// No description provided for @she_pinned_label.
  ///
  /// In zh, this message translates to:
  /// **'置顶'**
  String get she_pinned_label;

  /// No description provided for @she_name.
  ///
  /// In zh, this message translates to:
  /// **'惜宝'**
  String get she_name;

  /// No description provided for @she_bio.
  ///
  /// In zh, this message translates to:
  /// **'主人的专属灵宠'**
  String get she_bio;

  /// No description provided for @settings_userProfile.
  ///
  /// In zh, this message translates to:
  /// **'个人档案'**
  String get settings_userProfile;

  /// No description provided for @settings_userProfileSub.
  ///
  /// In zh, this message translates to:
  /// **'管理你的个人信息'**
  String get settings_userProfileSub;

  /// No description provided for @settings_agentMemories.
  ///
  /// In zh, this message translates to:
  /// **'Agent 记忆'**
  String get settings_agentMemories;

  /// No description provided for @settings_agentMemoriesSub.
  ///
  /// In zh, this message translates to:
  /// **'查看和管理每个 Agent 的记忆'**
  String get settings_agentMemoriesSub;

  /// No description provided for @memory_title.
  ///
  /// In zh, this message translates to:
  /// **'记忆'**
  String get memory_title;

  /// No description provided for @memory_add.
  ///
  /// In zh, this message translates to:
  /// **'添加笔记'**
  String get memory_add;

  /// No description provided for @memory_structured.
  ///
  /// In zh, this message translates to:
  /// **'结构化视图'**
  String get memory_structured;

  /// No description provided for @memory_timeline.
  ///
  /// In zh, this message translates to:
  /// **'时间线'**
  String get memory_timeline;

  /// No description provided for @memory_export.
  ///
  /// In zh, this message translates to:
  /// **'导出'**
  String get memory_export;

  /// No description provided for @memory_json.
  ///
  /// In zh, this message translates to:
  /// **'JSON'**
  String get memory_json;

  /// No description provided for @memory_markdown.
  ///
  /// In zh, this message translates to:
  /// **'Markdown'**
  String get memory_markdown;

  /// No description provided for @memory_clearAll.
  ///
  /// In zh, this message translates to:
  /// **'清除全部'**
  String get memory_clearAll;

  /// No description provided for @memory_delete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get memory_delete;

  /// No description provided for @memory_noMemories.
  ///
  /// In zh, this message translates to:
  /// **'暂无记忆'**
  String get memory_noMemories;

  /// No description provided for @memory_addNoteHint.
  ///
  /// In zh, this message translates to:
  /// **'添加笔记以保存记忆'**
  String get memory_addNoteHint;

  /// No description provided for @memory_view.
  ///
  /// In zh, this message translates to:
  /// **'查看'**
  String get memory_view;

  /// No description provided for @memory_noAgents.
  ///
  /// In zh, this message translates to:
  /// **'没有可用的 Agent'**
  String get memory_noAgents;

  /// No description provided for @memory_addAgents.
  ///
  /// In zh, this message translates to:
  /// **'添加 Agent 以管理其记忆'**
  String get memory_addAgents;

  /// No description provided for @memory_created.
  ///
  /// In zh, this message translates to:
  /// **'创建于'**
  String get memory_created;

  /// No description provided for @memory_updated.
  ///
  /// In zh, this message translates to:
  /// **'更新于'**
  String get memory_updated;

  /// No description provided for @profile_personalTitle.
  ///
  /// In zh, this message translates to:
  /// **'个人档案'**
  String get profile_personalTitle;

  /// No description provided for @profile_coreInfo.
  ///
  /// In zh, this message translates to:
  /// **'核心信息'**
  String get profile_coreInfo;

  /// No description provided for @profile_extendedInfo.
  ///
  /// In zh, this message translates to:
  /// **'附加信息'**
  String get profile_extendedInfo;

  /// No description provided for @profile_customAttrs.
  ///
  /// In zh, this message translates to:
  /// **'自定义属性'**
  String get profile_customAttrs;

  /// No description provided for @profile_add.
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get profile_add;

  /// No description provided for @profile_reset.
  ///
  /// In zh, this message translates to:
  /// **'重置全部'**
  String get profile_reset;

  /// No description provided for @profile_nameField.
  ///
  /// In zh, this message translates to:
  /// **'姓名'**
  String get profile_nameField;

  /// No description provided for @profile_ageField.
  ///
  /// In zh, this message translates to:
  /// **'年龄'**
  String get profile_ageField;

  /// No description provided for @profile_genderField.
  ///
  /// In zh, this message translates to:
  /// **'性别'**
  String get profile_genderField;

  /// No description provided for @profile_occupationField.
  ///
  /// In zh, this message translates to:
  /// **'职业'**
  String get profile_occupationField;

  /// No description provided for @profile_cityField.
  ///
  /// In zh, this message translates to:
  /// **'城市'**
  String get profile_cityField;

  /// No description provided for @profile_interestsField.
  ///
  /// In zh, this message translates to:
  /// **'兴趣爱好'**
  String get profile_interestsField;

  /// No description provided for @profile_interestsHint.
  ///
  /// In zh, this message translates to:
  /// **'用逗号分隔'**
  String get profile_interestsHint;

  /// No description provided for @profile_valuesField.
  ///
  /// In zh, this message translates to:
  /// **'价值观'**
  String get profile_valuesField;

  /// No description provided for @profile_valuesHint.
  ///
  /// In zh, this message translates to:
  /// **'对你最重要的是什么'**
  String get profile_valuesHint;

  /// No description provided for @profile_goalsField.
  ///
  /// In zh, this message translates to:
  /// **'目标和需求'**
  String get profile_goalsField;

  /// No description provided for @profile_goalsHint.
  ///
  /// In zh, this message translates to:
  /// **'你的愿景和抱负'**
  String get profile_goalsHint;

  /// No description provided for @profile_communicationStyleField.
  ///
  /// In zh, this message translates to:
  /// **'沟通风格'**
  String get profile_communicationStyleField;

  /// No description provided for @profile_communicationStyleHint.
  ///
  /// In zh, this message translates to:
  /// **'你偏好的沟通方式'**
  String get profile_communicationStyleHint;

  /// No description provided for @profile_workStyleField.
  ///
  /// In zh, this message translates to:
  /// **'工作风格'**
  String get profile_workStyleField;

  /// No description provided for @profile_workStyleHint.
  ///
  /// In zh, this message translates to:
  /// **'你的工作习惯和偏好'**
  String get profile_workStyleHint;

  /// No description provided for @profile_lifeStageField.
  ///
  /// In zh, this message translates to:
  /// **'人生阶段'**
  String get profile_lifeStageField;

  /// No description provided for @profile_lifeStageHint.
  ///
  /// In zh, this message translates to:
  /// **'如：学生、职场人士、退休人员'**
  String get profile_lifeStageHint;

  /// No description provided for @profile_importantPeopleField.
  ///
  /// In zh, this message translates to:
  /// **'重要的人'**
  String get profile_importantPeopleField;

  /// No description provided for @profile_importantPeopleHint.
  ///
  /// In zh, this message translates to:
  /// **'家人、朋友、导师'**
  String get profile_importantPeopleHint;

  /// No description provided for @profile_healthField.
  ///
  /// In zh, this message translates to:
  /// **'健康状况'**
  String get profile_healthField;

  /// No description provided for @profile_healthHint.
  ///
  /// In zh, this message translates to:
  /// **'健康问题、过敏情况'**
  String get profile_healthHint;

  /// No description provided for @profile_languageField.
  ///
  /// In zh, this message translates to:
  /// **'语言偏好'**
  String get profile_languageField;

  /// No description provided for @profile_languageHint.
  ///
  /// In zh, this message translates to:
  /// **'如：中文、English、日本語'**
  String get profile_languageHint;

  /// No description provided for @profile_timezoneField.
  ///
  /// In zh, this message translates to:
  /// **'时区'**
  String get profile_timezoneField;

  /// No description provided for @profile_timezoneHint.
  ///
  /// In zh, this message translates to:
  /// **'如：CST、PST、UTC+8'**
  String get profile_timezoneHint;

  /// No description provided for @profile_notesField.
  ///
  /// In zh, this message translates to:
  /// **'其他备注'**
  String get profile_notesField;

  /// No description provided for @profile_notesHint.
  ///
  /// In zh, this message translates to:
  /// **'其他任何补充信息'**
  String get profile_notesHint;

  /// No description provided for @profile_addCustomTitle.
  ///
  /// In zh, this message translates to:
  /// **'添加自定义属性'**
  String get profile_addCustomTitle;

  /// No description provided for @profile_attributeName.
  ///
  /// In zh, this message translates to:
  /// **'属性名称'**
  String get profile_attributeName;

  /// No description provided for @profile_attributeNameHint.
  ///
  /// In zh, this message translates to:
  /// **'如：宠物名、最喜欢的食物'**
  String get profile_attributeNameHint;

  /// No description provided for @profile_attributeValue.
  ///
  /// In zh, this message translates to:
  /// **'值'**
  String get profile_attributeValue;

  /// No description provided for @profile_attributeValueHint.
  ///
  /// In zh, this message translates to:
  /// **'输入属性值'**
  String get profile_attributeValueHint;

  /// No description provided for @profile_removeAttrTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除属性'**
  String get profile_removeAttrTitle;

  /// No description provided for @profile_removeAttrContent.
  ///
  /// In zh, this message translates to:
  /// **'删除「{name}」？'**
  String profile_removeAttrContent(String name);

  /// No description provided for @profile_customLabel.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get profile_customLabel;

  /// No description provided for @profile_noCustomAttrs.
  ///
  /// In zh, this message translates to:
  /// **'暂无自定义属性，点击「添加」创建'**
  String get profile_noCustomAttrs;

  /// No description provided for @profile_resetTitle.
  ///
  /// In zh, this message translates to:
  /// **'重置档案'**
  String get profile_resetTitle;

  /// No description provided for @profile_resetContent.
  ///
  /// In zh, this message translates to:
  /// **'这将清除所有个人信息，此操作不可撤销。'**
  String get profile_resetContent;

  /// No description provided for @profile_saved.
  ///
  /// In zh, this message translates to:
  /// **'档案已保存'**
  String get profile_saved;

  /// No description provided for @profile_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存出错: {error}'**
  String profile_saveFailed(String error);

  /// No description provided for @profile_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载档案失败'**
  String get profile_loadFailed;

  /// No description provided for @profile_resetSuccess.
  ///
  /// In zh, this message translates to:
  /// **'档案已重置'**
  String get profile_resetSuccess;

  /// No description provided for @profile_resetFailed.
  ///
  /// In zh, this message translates to:
  /// **'重置档案失败'**
  String get profile_resetFailed;

  /// No description provided for @profile_nameEmpty.
  ///
  /// In zh, this message translates to:
  /// **'属性名称不能为空'**
  String get profile_nameEmpty;

  /// No description provided for @profile_nameReserved.
  ///
  /// In zh, this message translates to:
  /// **'「{name}」是保留字段名'**
  String profile_nameReserved(String name);

  /// No description provided for @profile_nameDuplicate.
  ///
  /// In zh, this message translates to:
  /// **'「{name}」已存在'**
  String profile_nameDuplicate(String name);

  /// No description provided for @profile_nameStartWithUnderscore.
  ///
  /// In zh, this message translates to:
  /// **'名称不能以下划线开头'**
  String get profile_nameStartWithUnderscore;

  /// No description provided for @profile_nameInvalidChars.
  ///
  /// In zh, this message translates to:
  /// **'只允许使用字母、数字和下划线'**
  String get profile_nameInvalidChars;

  /// No description provided for @profile_nameTooLong.
  ///
  /// In zh, this message translates to:
  /// **'名称过长（最多 50 个字符）'**
  String get profile_nameTooLong;

  /// No description provided for @profile_loadingProfile.
  ///
  /// In zh, this message translates to:
  /// **'正在加载档案...'**
  String get profile_loadingProfile;

  /// No description provided for @scheduledTasks_title.
  ///
  /// In zh, this message translates to:
  /// **'定时任务'**
  String get scheduledTasks_title;

  /// No description provided for @scheduledTasks_description.
  ///
  /// In zh, this message translates to:
  /// **'管理自动执行的定时任务'**
  String get scheduledTasks_description;

  /// No description provided for @scheduledTasks_noTasks.
  ///
  /// In zh, this message translates to:
  /// **'还没有定时任务'**
  String get scheduledTasks_noTasks;

  /// No description provided for @scheduledTasks_noTasksHint.
  ///
  /// In zh, this message translates to:
  /// **'创建一个新任务来开始'**
  String get scheduledTasks_noTasksHint;

  /// No description provided for @scheduledTasks_createTask.
  ///
  /// In zh, this message translates to:
  /// **'创建任务'**
  String get scheduledTasks_createTask;

  /// No description provided for @scheduledTasks_editTask.
  ///
  /// In zh, this message translates to:
  /// **'编辑任务'**
  String get scheduledTasks_editTask;

  /// No description provided for @scheduledTasks_deleteTask.
  ///
  /// In zh, this message translates to:
  /// **'删除任务'**
  String get scheduledTasks_deleteTask;

  /// No description provided for @scheduledTasks_activateTask.
  ///
  /// In zh, this message translates to:
  /// **'启用'**
  String get scheduledTasks_activateTask;

  /// No description provided for @scheduledTasks_pauseTask.
  ///
  /// In zh, this message translates to:
  /// **'暂停'**
  String get scheduledTasks_pauseTask;

  /// No description provided for @scheduledTasks_executeNow.
  ///
  /// In zh, this message translates to:
  /// **'立即执行'**
  String get scheduledTasks_executeNow;

  /// No description provided for @scheduledTasks_form_title.
  ///
  /// In zh, this message translates to:
  /// **'任务详情'**
  String get scheduledTasks_form_title;

  /// No description provided for @scheduledTasks_form_description.
  ///
  /// In zh, this message translates to:
  /// **'描述'**
  String get scheduledTasks_form_description;

  /// No description provided for @scheduledTasks_form_descriptionHint.
  ///
  /// In zh, this message translates to:
  /// **'这个任务的用途是什么？'**
  String get scheduledTasks_form_descriptionHint;

  /// No description provided for @scheduledTasks_form_instruction.
  ///
  /// In zh, this message translates to:
  /// **'指令'**
  String get scheduledTasks_form_instruction;

  /// No description provided for @scheduledTasks_form_instructionHint.
  ///
  /// In zh, this message translates to:
  /// **'输入任务指令或提示'**
  String get scheduledTasks_form_instructionHint;

  /// No description provided for @scheduledTasks_form_selectAgent.
  ///
  /// In zh, this message translates to:
  /// **'选择智能体'**
  String get scheduledTasks_form_selectAgent;

  /// No description provided for @scheduledTasks_form_scheduleType.
  ///
  /// In zh, this message translates to:
  /// **'计划类型'**
  String get scheduledTasks_form_scheduleType;

  /// No description provided for @scheduledTasks_form_schedulePattern.
  ///
  /// In zh, this message translates to:
  /// **'时间安排'**
  String get scheduledTasks_form_schedulePattern;

  /// No description provided for @scheduledTasks_form_schedulePatternHint.
  ///
  /// In zh, this message translates to:
  /// **'Cron: 0 9 * * * 或 Duration: PT5M'**
  String get scheduledTasks_form_schedulePatternHint;

  /// No description provided for @scheduledTasks_form_optional.
  ///
  /// In zh, this message translates to:
  /// **'可选'**
  String get scheduledTasks_form_optional;

  /// No description provided for @scheduledTasks_form_selectChannel.
  ///
  /// In zh, this message translates to:
  /// **'选择频道（可选）'**
  String get scheduledTasks_form_selectChannel;

  /// No description provided for @scheduledTasks_scheduleType_cron.
  ///
  /// In zh, this message translates to:
  /// **'Cron 表达式'**
  String get scheduledTasks_scheduleType_cron;

  /// No description provided for @scheduledTasks_scheduleType_interval.
  ///
  /// In zh, this message translates to:
  /// **'间隔时长'**
  String get scheduledTasks_scheduleType_interval;

  /// No description provided for @scheduledTasks_scheduleType_once.
  ///
  /// In zh, this message translates to:
  /// **'一次性'**
  String get scheduledTasks_scheduleType_once;

  /// No description provided for @scheduledTasks_cronExamples.
  ///
  /// In zh, this message translates to:
  /// **'Cron 示例'**
  String get scheduledTasks_cronExamples;

  /// No description provided for @scheduledTasks_cronExample_daily.
  ///
  /// In zh, this message translates to:
  /// **'每天早上 9 点: 0 9 * * *'**
  String get scheduledTasks_cronExample_daily;

  /// No description provided for @scheduledTasks_cronExample_hourly.
  ///
  /// In zh, this message translates to:
  /// **'每小时: 0 * * * *'**
  String get scheduledTasks_cronExample_hourly;

  /// No description provided for @scheduledTasks_cronExample_weekdays.
  ///
  /// In zh, this message translates to:
  /// **'工作日早上 9 点: 0 9 * * 1-5'**
  String get scheduledTasks_cronExample_weekdays;

  /// No description provided for @scheduledTasks_cronExample_everyMinute.
  ///
  /// In zh, this message translates to:
  /// **'每分钟: * * * * *'**
  String get scheduledTasks_cronExample_everyMinute;

  /// No description provided for @scheduledTasks_intervalExamples.
  ///
  /// In zh, this message translates to:
  /// **'时长示例'**
  String get scheduledTasks_intervalExamples;

  /// No description provided for @scheduledTasks_intervalExample_5min.
  ///
  /// In zh, this message translates to:
  /// **'每 5 分钟: PT5M'**
  String get scheduledTasks_intervalExample_5min;

  /// No description provided for @scheduledTasks_intervalExample_1hour.
  ///
  /// In zh, this message translates to:
  /// **'每 1 小时: PT1H'**
  String get scheduledTasks_intervalExample_1hour;

  /// No description provided for @scheduledTasks_intervalExample_30min.
  ///
  /// In zh, this message translates to:
  /// **'每 30 分钟: PT30M'**
  String get scheduledTasks_intervalExample_30min;

  /// No description provided for @scheduledTasks_status_pending.
  ///
  /// In zh, this message translates to:
  /// **'待处理'**
  String get scheduledTasks_status_pending;

  /// No description provided for @scheduledTasks_status_active.
  ///
  /// In zh, this message translates to:
  /// **'活跃'**
  String get scheduledTasks_status_active;

  /// No description provided for @scheduledTasks_status_paused.
  ///
  /// In zh, this message translates to:
  /// **'已暂停'**
  String get scheduledTasks_status_paused;

  /// No description provided for @scheduledTasks_status_completed.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get scheduledTasks_status_completed;

  /// No description provided for @scheduledTasks_status_failed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get scheduledTasks_status_failed;

  /// No description provided for @scheduledTasks_nextRun.
  ///
  /// In zh, this message translates to:
  /// **'下次运行: {time}'**
  String scheduledTasks_nextRun(String time);

  /// No description provided for @scheduledTasks_lastRun.
  ///
  /// In zh, this message translates to:
  /// **'最后运行: {time}'**
  String scheduledTasks_lastRun(String time);

  /// No description provided for @scheduledTasks_executionCount.
  ///
  /// In zh, this message translates to:
  /// **'执行次数: {count}'**
  String scheduledTasks_executionCount(String count);

  /// No description provided for @scheduledTasks_failureCount.
  ///
  /// In zh, this message translates to:
  /// **'失败次数: {count}'**
  String scheduledTasks_failureCount(String count);

  /// No description provided for @scheduledTasks_noLastError.
  ///
  /// In zh, this message translates to:
  /// **'无错误'**
  String get scheduledTasks_noLastError;

  /// No description provided for @scheduledTasks_lastError.
  ///
  /// In zh, this message translates to:
  /// **'最后错误: {error}'**
  String scheduledTasks_lastError(String error);

  /// No description provided for @scheduledTasks_confirmDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除任务？'**
  String get scheduledTasks_confirmDelete;

  /// No description provided for @scheduledTasks_confirmDeleteMsg.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除「{name}」吗？此操作无法撤销。'**
  String scheduledTasks_confirmDeleteMsg(String name);

  /// No description provided for @scheduledTasks_confirmPause.
  ///
  /// In zh, this message translates to:
  /// **'暂停任务？'**
  String get scheduledTasks_confirmPause;

  /// No description provided for @scheduledTasks_confirmPauseMsg.
  ///
  /// In zh, this message translates to:
  /// **'任务将停止执行。您可以稍后恢复。'**
  String get scheduledTasks_confirmPauseMsg;

  /// No description provided for @scheduledTasks_invalidSchedule.
  ///
  /// In zh, this message translates to:
  /// **'无效的时间安排'**
  String get scheduledTasks_invalidSchedule;

  /// No description provided for @scheduledTasks_invalidScheduleMsg.
  ///
  /// In zh, this message translates to:
  /// **'请检查您的 cron 表达式或时长格式'**
  String get scheduledTasks_invalidScheduleMsg;

  /// No description provided for @scheduledTasks_missingInstruction.
  ///
  /// In zh, this message translates to:
  /// **'指令不能为空'**
  String get scheduledTasks_missingInstruction;

  /// No description provided for @scheduledTasks_missingAgent.
  ///
  /// In zh, this message translates to:
  /// **'请选择一个智能体'**
  String get scheduledTasks_missingAgent;

  /// No description provided for @scheduledTasks_createSuccess.
  ///
  /// In zh, this message translates to:
  /// **'任务创建成功'**
  String get scheduledTasks_createSuccess;

  /// No description provided for @scheduledTasks_updateSuccess.
  ///
  /// In zh, this message translates to:
  /// **'任务更新成功'**
  String get scheduledTasks_updateSuccess;

  /// No description provided for @scheduledTasks_deleteSuccess.
  ///
  /// In zh, this message translates to:
  /// **'任务删除成功'**
  String get scheduledTasks_deleteSuccess;

  /// No description provided for @scheduledTasks_activateSuccess.
  ///
  /// In zh, this message translates to:
  /// **'任务已启用'**
  String get scheduledTasks_activateSuccess;

  /// No description provided for @scheduledTasks_pauseSuccess.
  ///
  /// In zh, this message translates to:
  /// **'任务已暂停'**
  String get scheduledTasks_pauseSuccess;

  /// No description provided for @scheduledTasks_executeNowSuccess.
  ///
  /// In zh, this message translates to:
  /// **'任务执行已开始'**
  String get scheduledTasks_executeNowSuccess;

  /// No description provided for @scheduledTasks_filterByAgent.
  ///
  /// In zh, this message translates to:
  /// **'按智能体筛选'**
  String get scheduledTasks_filterByAgent;

  /// No description provided for @scheduledTasks_filterAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get scheduledTasks_filterAll;

  /// No description provided for @scheduledTasks_createError.
  ///
  /// In zh, this message translates to:
  /// **'创建任务失败: {error}'**
  String scheduledTasks_createError(String error);

  /// No description provided for @scheduledTasks_updateError.
  ///
  /// In zh, this message translates to:
  /// **'更新任务失败: {error}'**
  String scheduledTasks_updateError(String error);

  /// No description provided for @scheduledTasks_deleteError.
  ///
  /// In zh, this message translates to:
  /// **'删除任务失败: {error}'**
  String scheduledTasks_deleteError(String error);

  /// No description provided for @scheduledTasks_activateError.
  ///
  /// In zh, this message translates to:
  /// **'启用任务失败: {error}'**
  String scheduledTasks_activateError(String error);

  /// No description provided for @scheduledTasks_targetAgent.
  ///
  /// In zh, this message translates to:
  /// **'Agent 任务'**
  String get scheduledTasks_targetAgent;

  /// No description provided for @scheduledTasks_targetGroup.
  ///
  /// In zh, this message translates to:
  /// **'群任务'**
  String get scheduledTasks_targetGroup;

  /// No description provided for @scheduledTasks_form_optionalChannel.
  ///
  /// In zh, this message translates to:
  /// **'指定频道（可选）'**
  String get scheduledTasks_form_optionalChannel;

  /// No description provided for @scheduledTasks_form_selectGroupChannel.
  ///
  /// In zh, this message translates to:
  /// **'选择群频道'**
  String get scheduledTasks_form_selectGroupChannel;

  /// No description provided for @scheduledTasks_form_selectGroup.
  ///
  /// In zh, this message translates to:
  /// **'选择群'**
  String get scheduledTasks_form_selectGroup;

  /// No description provided for @scheduledTasks_form_selectGroupAgents.
  ///
  /// In zh, this message translates to:
  /// **'群内 Agent'**
  String get scheduledTasks_form_selectGroupAgents;

  /// No description provided for @scheduledTasks_form_selectMentions.
  ///
  /// In zh, this message translates to:
  /// **'@提及的 Agent（可选）'**
  String get scheduledTasks_form_selectMentions;

  /// No description provided for @scheduledTasks_missingChannel.
  ///
  /// In zh, this message translates to:
  /// **'请选择频道'**
  String get scheduledTasks_missingChannel;

  /// No description provided for @scheduledTasks_missingGroupAgents.
  ///
  /// In zh, this message translates to:
  /// **'请至少选择一个 Agent'**
  String get scheduledTasks_missingGroupAgents;

  /// No description provided for @scheduledTasks_form_scheduleTypeLabel.
  ///
  /// In zh, this message translates to:
  /// **'时间规则类型'**
  String get scheduledTasks_form_scheduleTypeLabel;

  /// No description provided for @scheduledTasks_form_scheduleType_interval.
  ///
  /// In zh, this message translates to:
  /// **'间隔重复'**
  String get scheduledTasks_form_scheduleType_interval;

  /// No description provided for @scheduledTasks_form_scheduleType_cron.
  ///
  /// In zh, this message translates to:
  /// **'Cron 计划'**
  String get scheduledTasks_form_scheduleType_cron;

  /// No description provided for @scheduledTasks_form_scheduleType_once.
  ///
  /// In zh, this message translates to:
  /// **'一次性'**
  String get scheduledTasks_form_scheduleType_once;

  /// No description provided for @scheduledTasks_form_interval_value.
  ///
  /// In zh, this message translates to:
  /// **'间隔数值'**
  String get scheduledTasks_form_interval_value;

  /// No description provided for @scheduledTasks_form_interval_unit_minutes.
  ///
  /// In zh, this message translates to:
  /// **'分钟'**
  String get scheduledTasks_form_interval_unit_minutes;

  /// No description provided for @scheduledTasks_form_interval_unit_hours.
  ///
  /// In zh, this message translates to:
  /// **'小时'**
  String get scheduledTasks_form_interval_unit_hours;

  /// No description provided for @scheduledTasks_form_interval_unit_days.
  ///
  /// In zh, this message translates to:
  /// **'天'**
  String get scheduledTasks_form_interval_unit_days;

  /// No description provided for @scheduledTasks_form_interval_preview.
  ///
  /// In zh, this message translates to:
  /// **'每 {value} {unit}执行一次'**
  String scheduledTasks_form_interval_preview(String value, String unit);

  /// No description provided for @scheduledTasks_form_preset_label.
  ///
  /// In zh, this message translates to:
  /// **'快捷预设'**
  String get scheduledTasks_form_preset_label;

  /// No description provided for @scheduledTasks_form_preset_5min.
  ///
  /// In zh, this message translates to:
  /// **'5分钟'**
  String get scheduledTasks_form_preset_5min;

  /// No description provided for @scheduledTasks_form_preset_30min.
  ///
  /// In zh, this message translates to:
  /// **'30分钟'**
  String get scheduledTasks_form_preset_30min;

  /// No description provided for @scheduledTasks_form_preset_1h.
  ///
  /// In zh, this message translates to:
  /// **'1小时'**
  String get scheduledTasks_form_preset_1h;

  /// No description provided for @scheduledTasks_form_preset_6h.
  ///
  /// In zh, this message translates to:
  /// **'6小时'**
  String get scheduledTasks_form_preset_6h;

  /// No description provided for @scheduledTasks_form_preset_1d.
  ///
  /// In zh, this message translates to:
  /// **'每天'**
  String get scheduledTasks_form_preset_1d;

  /// No description provided for @scheduledTasks_form_cron_frequency.
  ///
  /// In zh, this message translates to:
  /// **'执行频率'**
  String get scheduledTasks_form_cron_frequency;

  /// No description provided for @scheduledTasks_form_cron_freq_daily.
  ///
  /// In zh, this message translates to:
  /// **'每天'**
  String get scheduledTasks_form_cron_freq_daily;

  /// No description provided for @scheduledTasks_form_cron_freq_weekly.
  ///
  /// In zh, this message translates to:
  /// **'每周'**
  String get scheduledTasks_form_cron_freq_weekly;

  /// No description provided for @scheduledTasks_form_cron_freq_monthly.
  ///
  /// In zh, this message translates to:
  /// **'每月'**
  String get scheduledTasks_form_cron_freq_monthly;

  /// No description provided for @scheduledTasks_form_cron_freq_custom.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get scheduledTasks_form_cron_freq_custom;

  /// No description provided for @scheduledTasks_form_cron_time.
  ///
  /// In zh, this message translates to:
  /// **'执行时间'**
  String get scheduledTasks_form_cron_time;

  /// No description provided for @scheduledTasks_form_cron_weekdays.
  ///
  /// In zh, this message translates to:
  /// **'执行星期'**
  String get scheduledTasks_form_cron_weekdays;

  /// No description provided for @scheduledTasks_form_cron_monthdays.
  ///
  /// In zh, this message translates to:
  /// **'执行日期'**
  String get scheduledTasks_form_cron_monthdays;

  /// No description provided for @scheduledTasks_form_cron_advanced.
  ///
  /// In zh, this message translates to:
  /// **'查看 Cron 表达式'**
  String get scheduledTasks_form_cron_advanced;

  /// No description provided for @scheduledTasks_form_cron_preview.
  ///
  /// In zh, this message translates to:
  /// **'接下来的执行时间'**
  String get scheduledTasks_form_cron_preview;

  /// No description provided for @scheduledTasks_form_cron_custom_hint.
  ///
  /// In zh, this message translates to:
  /// **'分 时 日 月 周（如：0 9 * * 1-5）'**
  String get scheduledTasks_form_cron_custom_hint;

  /// No description provided for @scheduledTasks_form_cron_weekday_mon.
  ///
  /// In zh, this message translates to:
  /// **'一'**
  String get scheduledTasks_form_cron_weekday_mon;

  /// No description provided for @scheduledTasks_form_cron_weekday_tue.
  ///
  /// In zh, this message translates to:
  /// **'二'**
  String get scheduledTasks_form_cron_weekday_tue;

  /// No description provided for @scheduledTasks_form_cron_weekday_wed.
  ///
  /// In zh, this message translates to:
  /// **'三'**
  String get scheduledTasks_form_cron_weekday_wed;

  /// No description provided for @scheduledTasks_form_cron_weekday_thu.
  ///
  /// In zh, this message translates to:
  /// **'四'**
  String get scheduledTasks_form_cron_weekday_thu;

  /// No description provided for @scheduledTasks_form_cron_weekday_fri.
  ///
  /// In zh, this message translates to:
  /// **'五'**
  String get scheduledTasks_form_cron_weekday_fri;

  /// No description provided for @scheduledTasks_form_cron_weekday_sat.
  ///
  /// In zh, this message translates to:
  /// **'六'**
  String get scheduledTasks_form_cron_weekday_sat;

  /// No description provided for @scheduledTasks_form_cron_weekday_sun.
  ///
  /// In zh, this message translates to:
  /// **'日'**
  String get scheduledTasks_form_cron_weekday_sun;

  /// No description provided for @scheduledTasks_form_once_datetime.
  ///
  /// In zh, this message translates to:
  /// **'执行时间'**
  String get scheduledTasks_form_once_datetime;

  /// No description provided for @scheduledTasks_form_once_pickDate.
  ///
  /// In zh, this message translates to:
  /// **'选择日期'**
  String get scheduledTasks_form_once_pickDate;

  /// No description provided for @scheduledTasks_form_once_pickTime.
  ///
  /// In zh, this message translates to:
  /// **'选择时间'**
  String get scheduledTasks_form_once_pickTime;

  /// No description provided for @scheduledTasks_form_saveAndActivate.
  ///
  /// In zh, this message translates to:
  /// **'保存并启用'**
  String get scheduledTasks_form_saveAndActivate;

  /// No description provided for @scheduledTasks_form_scheduleSection.
  ///
  /// In zh, this message translates to:
  /// **'时间规则'**
  String get scheduledTasks_form_scheduleSection;

  /// No description provided for @scheduledTasks_form_targetSection.
  ///
  /// In zh, this message translates to:
  /// **'执行目标'**
  String get scheduledTasks_form_targetSection;

  /// No description provided for @scheduledTasks_form_contentSection.
  ///
  /// In zh, this message translates to:
  /// **'任务内容'**
  String get scheduledTasks_form_contentSection;

  /// No description provided for @scheduledTasks_form_invalidInterval.
  ///
  /// In zh, this message translates to:
  /// **'请输入有效的间隔数值（最小 1）'**
  String get scheduledTasks_form_invalidInterval;

  /// No description provided for @scheduledTasks_form_invalidCron.
  ///
  /// In zh, this message translates to:
  /// **'请完善 Cron 规则配置'**
  String get scheduledTasks_form_invalidCron;

  /// No description provided for @scheduledTasks_form_invalidOnce.
  ///
  /// In zh, this message translates to:
  /// **'请选择一个未来的执行时间'**
  String get scheduledTasks_form_invalidOnce;

  /// No description provided for @scheduledTasks_form_oncePastError.
  ///
  /// In zh, this message translates to:
  /// **'执行时间必须在当前时间之后'**
  String get scheduledTasks_form_oncePastError;

  /// No description provided for @scheduledTasks_form_agentConversation.
  ///
  /// In zh, this message translates to:
  /// **'指定会话'**
  String get scheduledTasks_form_agentConversation;

  /// No description provided for @scheduledTasks_form_agentConversationHint.
  ///
  /// In zh, this message translates to:
  /// **'选择该智能体的会话（默认当前激活会话）'**
  String get scheduledTasks_form_agentConversationHint;

  /// No description provided for @scheduledTasks_form_agentNoConversation.
  ///
  /// In zh, this message translates to:
  /// **'该智能体暂无会话记录'**
  String get scheduledTasks_form_agentNoConversation;

  /// No description provided for @peerPairing_title.
  ///
  /// In zh, this message translates to:
  /// **'配对设备'**
  String get peerPairing_title;

  /// No description provided for @peerPairing_tabConnect.
  ///
  /// In zh, this message translates to:
  /// **'我连它'**
  String get peerPairing_tabConnect;

  /// No description provided for @peerPairing_tabBeConnected.
  ///
  /// In zh, this message translates to:
  /// **'它连我'**
  String get peerPairing_tabBeConnected;

  /// No description provided for @peerPairing_copyLink.
  ///
  /// In zh, this message translates to:
  /// **'复制配对链接'**
  String get peerPairing_copyLink;

  /// No description provided for @peerPairing_linkCopied.
  ///
  /// In zh, this message translates to:
  /// **'配对链接已复制'**
  String get peerPairing_linkCopied;

  /// No description provided for @peerConnect_scanTitle.
  ///
  /// In zh, this message translates to:
  /// **'扫码连接'**
  String get peerConnect_scanTitle;

  /// No description provided for @peerConnect_scanSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'扫描对方设备上的配对二维码'**
  String get peerConnect_scanSubtitle;

  /// No description provided for @peerConnect_scanDesktopHint.
  ///
  /// In zh, this message translates to:
  /// **'桌面端没有摄像头，请用手机扫码，或改用下面的方式'**
  String get peerConnect_scanDesktopHint;

  /// No description provided for @peerConnect_pasteTitle.
  ///
  /// In zh, this message translates to:
  /// **'粘贴链接或 Hub 地址'**
  String get peerConnect_pasteTitle;

  /// No description provided for @peerConnect_pasteSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'对方 App 或 shepaw pair 打印的配对链接，也可填 Hub 地址'**
  String get peerConnect_pasteSubtitle;

  /// No description provided for @peerConnect_guideTitle.
  ///
  /// In zh, this message translates to:
  /// **'对方电脑还没有 Shepaw Hub？'**
  String get peerConnect_guideTitle;

  /// No description provided for @peerConnect_guideAction.
  ///
  /// In zh, this message translates to:
  /// **'查看启动方法'**
  String get peerConnect_guideAction;

  /// No description provided for @peerManual_title.
  ///
  /// In zh, this message translates to:
  /// **'输入配对信息'**
  String get peerManual_title;

  /// No description provided for @peerManual_desc.
  ///
  /// In zh, this message translates to:
  /// **'粘贴对方「我的二维码」或 shepaw pair 打印的配对链接，也可以填 Hub 地址。'**
  String get peerManual_desc;

  /// No description provided for @peerManual_inputHint.
  ///
  /// In zh, this message translates to:
  /// **'shepaw://peer?... 或 192.168.1.5:4000'**
  String get peerManual_inputHint;

  /// No description provided for @peerManual_paste.
  ///
  /// In zh, this message translates to:
  /// **'粘贴'**
  String get peerManual_paste;

  /// No description provided for @peerManual_submit.
  ///
  /// In zh, this message translates to:
  /// **'发起配对'**
  String get peerManual_submit;

  /// No description provided for @peerManual_guideHint.
  ///
  /// In zh, this message translates to:
  /// **'在对方电脑上执行这些命令，然后扫描终端里的二维码，或把打印出的配对链接贴回来。'**
  String get peerManual_guideHint;

  /// No description provided for @peerManual_recognizedLink.
  ///
  /// In zh, this message translates to:
  /// **'配对链接'**
  String get peerManual_recognizedLink;

  /// No description provided for @peerManual_recognizedHub.
  ///
  /// In zh, this message translates to:
  /// **'Hub 地址'**
  String get peerManual_recognizedHub;

  /// No description provided for @peerManual_emptyError.
  ///
  /// In zh, this message translates to:
  /// **'请粘贴配对链接或填写 Hub 地址'**
  String get peerManual_emptyError;

  /// No description provided for @peerManual_invalidError.
  ///
  /// In zh, this message translates to:
  /// **'无法识别。请粘贴完整配对链接（shepaw://peer?...），或填写 Hub 地址（如 192.168.1.5:4000）'**
  String get peerManual_invalidError;

  /// No description provided for @peerManual_connecting.
  ///
  /// In zh, this message translates to:
  /// **'正在连接...'**
  String get peerManual_connecting;

  /// No description provided for @peerManual_waitingConfirm.
  ///
  /// In zh, this message translates to:
  /// **'等待对方确认...'**
  String get peerManual_waitingConfirm;

  /// No description provided for @peerManual_success.
  ///
  /// In zh, this message translates to:
  /// **'配对成功!'**
  String get peerManual_success;

  /// No description provided for @peerManual_rejected.
  ///
  /// In zh, this message translates to:
  /// **'对方拒绝了配对请求'**
  String get peerManual_rejected;

  /// No description provided for @peerManual_timeout.
  ///
  /// In zh, this message translates to:
  /// **'配对超时，请重试'**
  String get peerManual_timeout;

  /// No description provided for @peerManual_failed.
  ///
  /// In zh, this message translates to:
  /// **'配对失败: {error}'**
  String peerManual_failed(String error);

  /// No description provided for @peerManual_confirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认配对对象'**
  String get peerManual_confirmTitle;

  /// No description provided for @peerManual_targetName.
  ///
  /// In zh, this message translates to:
  /// **'设备名称：{name}'**
  String peerManual_targetName(String name);

  /// No description provided for @peerManual_targetNameUnknown.
  ///
  /// In zh, this message translates to:
  /// **'对方未提供名称'**
  String get peerManual_targetNameUnknown;

  /// No description provided for @peerManual_targetNameUnverified.
  ///
  /// In zh, this message translates to:
  /// **'名称由对方自填，未经校验；请以指纹为准'**
  String get peerManual_targetNameUnverified;

  /// No description provided for @peerManual_fingerprint.
  ///
  /// In zh, this message translates to:
  /// **'指纹：{fingerprint}'**
  String peerManual_fingerprint(String fingerprint);

  /// No description provided for @peerManual_viaLocal.
  ///
  /// In zh, this message translates to:
  /// **'内网直连：{endpoint}'**
  String peerManual_viaLocal(String endpoint);

  /// No description provided for @peerManual_viaChannel.
  ///
  /// In zh, this message translates to:
  /// **'外网中继：{endpoint}'**
  String peerManual_viaChannel(String endpoint);

  /// No description provided for @peerManual_confirmConnect.
  ///
  /// In zh, this message translates to:
  /// **'确认并配对'**
  String get peerManual_confirmConnect;

  /// No description provided for @peerManual_cancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get peerManual_cancel;

  /// No description provided for @peerRole_initiatorShort.
  ///
  /// In zh, this message translates to:
  /// **'我发起'**
  String get peerRole_initiatorShort;

  /// No description provided for @peerRole_responderShort.
  ///
  /// In zh, this message translates to:
  /// **'对方发起'**
  String get peerRole_responderShort;

  /// No description provided for @peerRole_initiatorDesc.
  ///
  /// In zh, this message translates to:
  /// **'本机扫码发起连接'**
  String get peerRole_initiatorDesc;

  /// No description provided for @peerRole_responderDesc.
  ///
  /// In zh, this message translates to:
  /// **'对方扫码发起连接'**
  String get peerRole_responderDesc;

  /// No description provided for @peerChat_emptyMessages.
  ///
  /// In zh, this message translates to:
  /// **'暂无消息\n发送第一条消息开始对话'**
  String get peerChat_emptyMessages;

  /// No description provided for @peerChat_searchInConversation.
  ///
  /// In zh, this message translates to:
  /// **'搜索与 {peerName} 的聊天记录'**
  String peerChat_searchInConversation(String peerName);

  /// No description provided for @peerChat_hintOnline.
  ///
  /// In zh, this message translates to:
  /// **'输入消息...'**
  String get peerChat_hintOnline;

  /// No description provided for @peerChat_hintOffline.
  ///
  /// In zh, this message translates to:
  /// **'离线 · 消息将在连接后发送'**
  String get peerChat_hintOffline;

  /// No description provided for @peerChat_statusOnlinePrefix.
  ///
  /// In zh, this message translates to:
  /// **'在线 · '**
  String get peerChat_statusOnlinePrefix;

  /// No description provided for @peerChat_e2eEncryption.
  ///
  /// In zh, this message translates to:
  /// **'端到端加密'**
  String get peerChat_e2eEncryption;

  /// No description provided for @peerChat_statusOnline.
  ///
  /// In zh, this message translates to:
  /// **'在线 · 端到端加密'**
  String get peerChat_statusOnline;

  /// No description provided for @peerChat_statusConnecting.
  ///
  /// In zh, this message translates to:
  /// **'连接中...'**
  String get peerChat_statusConnecting;

  /// No description provided for @peerChat_statusOffline.
  ///
  /// In zh, this message translates to:
  /// **'离线'**
  String get peerChat_statusOffline;

  /// No description provided for @peerChat_agentList.
  ///
  /// In zh, this message translates to:
  /// **'共享 Agent'**
  String get peerChat_agentList;

  /// No description provided for @peerChat_tabFromPeerCount.
  ///
  /// In zh, this message translates to:
  /// **'对方分享 ({count})'**
  String peerChat_tabFromPeerCount(int count);

  /// No description provided for @peerChat_tabSharedByMeCount.
  ///
  /// In zh, this message translates to:
  /// **'我分享的 ({count})'**
  String peerChat_tabSharedByMeCount(int count);

  /// No description provided for @peerChat_yesterday.
  ///
  /// In zh, this message translates to:
  /// **'昨天 {time}'**
  String peerChat_yesterday(String time);

  /// No description provided for @peerSettings_title.
  ///
  /// In zh, this message translates to:
  /// **'设备设置'**
  String get peerSettings_title;

  /// No description provided for @peerSettings_online.
  ///
  /// In zh, this message translates to:
  /// **'在线'**
  String get peerSettings_online;

  /// No description provided for @peerSettings_offline.
  ///
  /// In zh, this message translates to:
  /// **'离线'**
  String get peerSettings_offline;

  /// No description provided for @peerSettings_sectionBasic.
  ///
  /// In zh, this message translates to:
  /// **'基本信息'**
  String get peerSettings_sectionBasic;

  /// No description provided for @peerSettings_aliasName.
  ///
  /// In zh, this message translates to:
  /// **'备注名称'**
  String get peerSettings_aliasName;

  /// No description provided for @peerSettings_fingerprint.
  ///
  /// In zh, this message translates to:
  /// **'设备指纹'**
  String get peerSettings_fingerprint;

  /// No description provided for @peerSettings_pairedAt.
  ///
  /// In zh, this message translates to:
  /// **'配对时间'**
  String get peerSettings_pairedAt;

  /// No description provided for @peerSettings_connectionInitiator.
  ///
  /// In zh, this message translates to:
  /// **'连接发起方'**
  String get peerSettings_connectionInitiator;

  /// No description provided for @peerSettings_sectionConnection.
  ///
  /// In zh, this message translates to:
  /// **'连接信息'**
  String get peerSettings_sectionConnection;

  /// No description provided for @peerSettings_localAddress.
  ///
  /// In zh, this message translates to:
  /// **'内网地址'**
  String get peerSettings_localAddress;

  /// No description provided for @peerSettings_relayAddress.
  ///
  /// In zh, this message translates to:
  /// **'外网中继'**
  String get peerSettings_relayAddress;

  /// No description provided for @peerSettings_encryption.
  ///
  /// In zh, this message translates to:
  /// **'加密方式'**
  String get peerSettings_encryption;

  /// No description provided for @peerSettings_encryptionValue.
  ///
  /// In zh, this message translates to:
  /// **'Noise IK (X25519 + ChaCha20-Poly1305)'**
  String get peerSettings_encryptionValue;

  /// No description provided for @peerSettings_startChat.
  ///
  /// In zh, this message translates to:
  /// **'发起对话'**
  String get peerSettings_startChat;

  /// No description provided for @peerSettings_deletePairing.
  ///
  /// In zh, this message translates to:
  /// **'删除配对'**
  String get peerSettings_deletePairing;

  /// No description provided for @peerSettings_editAliasTitle.
  ///
  /// In zh, this message translates to:
  /// **'修改备注名称'**
  String get peerSettings_editAliasTitle;

  /// No description provided for @peerSettings_editAliasHint.
  ///
  /// In zh, this message translates to:
  /// **'输入备注名称'**
  String get peerSettings_editAliasHint;

  /// No description provided for @peerSettings_deleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除配对失败: {error}'**
  String peerSettings_deleteFailed(String error);

  /// No description provided for @peerSettings_deleteConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除与 {name} 的配对吗？\n所有消息记录也会被删除。'**
  String peerSettings_deleteConfirm(String name);

  /// No description provided for @peerSettings_deleteHostConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除与主机 {name} 的配对吗？\n删除后这台主机上的 Agent、群聊和文件都将不可用，需要重新配对才能恢复。'**
  String peerSettings_deleteHostConfirm(String name);

  /// No description provided for @peerSettings_deleteSelfConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除本机（{name}）在主机名单里的配对吗？\n删除后本 App 将无法再通过这台主机工作，需要重新配对。'**
  String peerSettings_deleteSelfConfirm(String name);

  /// No description provided for @peerDevice_renameUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'当前主机不支持修改这台设备的备注'**
  String get peerDevice_renameUnsupported;

  /// No description provided for @peerDevice_renameFailed.
  ///
  /// In zh, this message translates to:
  /// **'修改备注失败，本机没有这台设备的配对记录'**
  String get peerDevice_renameFailed;

  /// No description provided for @peerSettings_noShareableAgents.
  ///
  /// In zh, this message translates to:
  /// **'暂无可分享的 Agent'**
  String get peerSettings_noShareableAgents;

  /// No description provided for @peerSettings_enableExternalAccessHint.
  ///
  /// In zh, this message translates to:
  /// **'在 Agent 设置中开启「允许外部访问」后即可在此分享给该设备'**
  String get peerSettings_enableExternalAccessHint;

  /// No description provided for @peerSettings_shareAgentsTitle.
  ///
  /// In zh, this message translates to:
  /// **'分享给此设备的 Agent'**
  String get peerSettings_shareAgentsTitle;

  /// No description provided for @peerSettings_shareAgentsTitleCount.
  ///
  /// In zh, this message translates to:
  /// **'分享给此设备的 Agent ({shared}/{total})'**
  String peerSettings_shareAgentsTitleCount(int shared, int total);

  /// No description provided for @peerSettings_noPeerAgentsConnected.
  ///
  /// In zh, this message translates to:
  /// **'这台 Hub 还没有 Agent'**
  String get peerSettings_noPeerAgentsConnected;

  /// No description provided for @peerSettings_noPeerAgentsOffline.
  ///
  /// In zh, this message translates to:
  /// **'设备离线，暂无可连接的 Agent'**
  String get peerSettings_noPeerAgentsOffline;

  /// No description provided for @peerSettings_peerEnableExternalHint.
  ///
  /// In zh, this message translates to:
  /// **'在 Hub 上添加实例后，会经这条连接出现在这里'**
  String get peerSettings_peerEnableExternalHint;

  /// No description provided for @peerSettings_syncAgentsOnConnect.
  ///
  /// In zh, this message translates to:
  /// **'连上后会同步这台 Hub 的 Agent'**
  String get peerSettings_syncAgentsOnConnect;

  /// No description provided for @peerSettings_connectableAgentsTitle.
  ///
  /// In zh, this message translates to:
  /// **'可连接的 Agent'**
  String get peerSettings_connectableAgentsTitle;

  /// No description provided for @peerSettings_connectableAgentsTitleCount.
  ///
  /// In zh, this message translates to:
  /// **'可连接的 Agent ({count})'**
  String peerSettings_connectableAgentsTitleCount(int count);

  /// No description provided for @peerSettings_sectionAgents.
  ///
  /// In zh, this message translates to:
  /// **'Agent 管理'**
  String get peerSettings_sectionAgents;

  /// No description provided for @peerSettings_sectionAbout.
  ///
  /// In zh, this message translates to:
  /// **'关于此设备'**
  String get peerSettings_sectionAbout;

  /// No description provided for @peerSettings_hiddenAgentCount.
  ///
  /// In zh, this message translates to:
  /// **'已在本 App 隐藏 {count} 个'**
  String peerSettings_hiddenAgentCount(int count);

  /// No description provided for @peerSettings_showHiddenAgents.
  ///
  /// In zh, this message translates to:
  /// **'显示'**
  String get peerSettings_showHiddenAgents;

  /// No description provided for @peerSettings_agentCacheOffline.
  ///
  /// In zh, this message translates to:
  /// **'设备离线，显示的是本机缓存'**
  String get peerSettings_agentCacheOffline;

  /// No description provided for @peerSettings_engineOfflineHint.
  ///
  /// In zh, this message translates to:
  /// **'设备离线，无法管理引擎'**
  String get peerSettings_engineOfflineHint;

  /// No description provided for @peerSettings_copied.
  ///
  /// In zh, this message translates to:
  /// **'已复制'**
  String get peerSettings_copied;

  /// No description provided for @peerSettings_reconnect.
  ///
  /// In zh, this message translates to:
  /// **'重新连接'**
  String get peerSettings_reconnect;

  /// No description provided for @peerSettings_agentVisibilityHint.
  ///
  /// In zh, this message translates to:
  /// **'只控制本 App 是否展示该 Agent，不会在远端 Hub 上停用或下线。'**
  String get peerSettings_agentVisibilityHint;

  /// No description provided for @peerSettings_agentShowOnApp.
  ///
  /// In zh, this message translates to:
  /// **'在本机显示'**
  String get peerSettings_agentShowOnApp;

  /// No description provided for @peerSettings_agentHiddenOnApp.
  ///
  /// In zh, this message translates to:
  /// **'本机已隐藏'**
  String get peerSettings_agentHiddenOnApp;

  /// No description provided for @peerSettings_agentEnabled.
  ///
  /// In zh, this message translates to:
  /// **'启用'**
  String get peerSettings_agentEnabled;

  /// No description provided for @peerSettings_agentDisabled.
  ///
  /// In zh, this message translates to:
  /// **'已禁用'**
  String get peerSettings_agentDisabled;

  /// No description provided for @peerSettings_agentStart.
  ///
  /// In zh, this message translates to:
  /// **'启动'**
  String get peerSettings_agentStart;

  /// No description provided for @peerSettings_agentStop.
  ///
  /// In zh, this message translates to:
  /// **'停止'**
  String get peerSettings_agentStop;

  /// No description provided for @peerSettings_agentRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get peerSettings_agentRunning;

  /// No description provided for @peerSettings_agentStopped.
  ///
  /// In zh, this message translates to:
  /// **'已停止'**
  String get peerSettings_agentStopped;

  /// No description provided for @peerSettings_agentManageOffline.
  ///
  /// In zh, this message translates to:
  /// **'设备离线，暂无已同步的 Agent'**
  String get peerSettings_agentManageOffline;

  /// No description provided for @peerSettings_agentManageUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'这台设备不支持管理 Agent'**
  String get peerSettings_agentManageUnsupported;

  /// No description provided for @peerSettings_agentOpTimeout.
  ///
  /// In zh, this message translates to:
  /// **'操作超时，设备可能已离线'**
  String get peerSettings_agentOpTimeout;

  /// No description provided for @peerSettings_newAgent.
  ///
  /// In zh, this message translates to:
  /// **'新建 Agent'**
  String get peerSettings_newAgent;

  /// No description provided for @peerSettings_newAgentTitle.
  ///
  /// In zh, this message translates to:
  /// **'在这台设备上新建 Agent'**
  String get peerSettings_newAgentTitle;

  /// No description provided for @peerSettings_engineLabel.
  ///
  /// In zh, this message translates to:
  /// **'引擎'**
  String get peerSettings_engineLabel;

  /// No description provided for @peerSettings_engineUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'未安装'**
  String get peerSettings_engineUnavailable;

  /// No description provided for @peerSettings_noEnginesAvailable.
  ///
  /// In zh, this message translates to:
  /// **'这台设备上没有找到可用的引擎，请先安装一个（例如 Cursor 的 agent、Claude Code、Codex）'**
  String get peerSettings_noEnginesAvailable;

  /// No description provided for @peerSettings_agentNameLabel.
  ///
  /// In zh, this message translates to:
  /// **'名称'**
  String get peerSettings_agentNameLabel;

  /// No description provided for @peerSettings_agentNameHint.
  ///
  /// In zh, this message translates to:
  /// **'留空则使用引擎名'**
  String get peerSettings_agentNameHint;

  /// No description provided for @peerSettings_workspaceLabel.
  ///
  /// In zh, this message translates to:
  /// **'工作目录'**
  String get peerSettings_workspaceLabel;

  /// No description provided for @peerSettings_chooseWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'选择设备上的目录'**
  String get peerSettings_chooseWorkspace;

  /// No description provided for @peerSettings_create.
  ///
  /// In zh, this message translates to:
  /// **'创建'**
  String get peerSettings_create;

  /// No description provided for @peerSettings_removeAgent.
  ///
  /// In zh, this message translates to:
  /// **'删除 Agent'**
  String get peerSettings_removeAgent;

  /// No description provided for @peerSettings_removeAgentConfirm.
  ///
  /// In zh, this message translates to:
  /// **'从这台设备上删除「{name}」？引擎自己的会话记录不会被删除。'**
  String peerSettings_removeAgentConfirm(String name);

  /// No description provided for @peerSettings_noManagedAgents.
  ///
  /// In zh, this message translates to:
  /// **'该设备上还没有 Agent'**
  String get peerSettings_noManagedAgents;

  /// No description provided for @peerSettings_agentOpFailed.
  ///
  /// In zh, this message translates to:
  /// **'操作失败：{error}'**
  String peerSettings_agentOpFailed(String error);

  /// No description provided for @engineManagement_title.
  ///
  /// In zh, this message translates to:
  /// **'引擎管理'**
  String get engineManagement_title;

  /// No description provided for @engineManagement_entryHint.
  ///
  /// In zh, this message translates to:
  /// **'查看引擎安装状态与占用'**
  String get engineManagement_entryHint;

  /// No description provided for @engineManagement_offline.
  ///
  /// In zh, this message translates to:
  /// **'设备离线，暂时读不到引擎状态'**
  String get engineManagement_offline;

  /// No description provided for @engineManagement_nodeOffline.
  ///
  /// In zh, this message translates to:
  /// **'工作节点离线'**
  String get engineManagement_nodeOffline;

  /// No description provided for @engineManagement_unsupported.
  ///
  /// In zh, this message translates to:
  /// **'主机版本不支持引擎管理'**
  String get engineManagement_unsupported;

  /// No description provided for @engineManagement_empty.
  ///
  /// In zh, this message translates to:
  /// **'这台设备上还没有引擎'**
  String get engineManagement_empty;

  /// No description provided for @engineManagement_availableEngines.
  ///
  /// In zh, this message translates to:
  /// **'可用引擎'**
  String get engineManagement_availableEngines;

  /// No description provided for @engineManagement_connections.
  ///
  /// In zh, this message translates to:
  /// **'连接'**
  String get engineManagement_connections;

  /// No description provided for @engineManagement_activeConversations.
  ///
  /// In zh, this message translates to:
  /// **'对话中'**
  String get engineManagement_activeConversations;

  /// No description provided for @engineManagement_queued.
  ///
  /// In zh, this message translates to:
  /// **'排队'**
  String get engineManagement_queued;

  /// No description provided for @engineManagement_queuedConversations.
  ///
  /// In zh, this message translates to:
  /// **'排队对话'**
  String get engineManagement_queuedConversations;

  /// No description provided for @engineManagement_perEngine.
  ///
  /// In zh, this message translates to:
  /// **'{instances} 个实例 · {connections} 个连接 · {active} 个对话 · {queued} 排队'**
  String engineManagement_perEngine(
    int instances,
    int connections,
    int active,
    int queued,
  );

  /// No description provided for @engineManagement_instances.
  ///
  /// In zh, this message translates to:
  /// **'实例'**
  String get engineManagement_instances;

  /// No description provided for @engineManagement_instanceUsage.
  ///
  /// In zh, this message translates to:
  /// **'{connections} 个连接 · {active} 个对话中 · {queued} 排队'**
  String engineManagement_instanceUsage(
    int connections,
    int active,
    int queued,
  );

  /// No description provided for @engineManagement_sessions.
  ///
  /// In zh, this message translates to:
  /// **'会话'**
  String get engineManagement_sessions;

  /// No description provided for @engineManagement_noSessions.
  ///
  /// In zh, this message translates to:
  /// **'暂无会话'**
  String get engineManagement_noSessions;

  /// No description provided for @engineManagement_running.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get engineManagement_running;

  /// No description provided for @engineManagement_idle.
  ///
  /// In zh, this message translates to:
  /// **'空闲'**
  String get engineManagement_idle;

  /// No description provided for @engineManagement_killInstance.
  ///
  /// In zh, this message translates to:
  /// **'杀掉进程'**
  String get engineManagement_killInstance;

  /// No description provided for @engineManagement_killInstanceConfirm.
  ///
  /// In zh, this message translates to:
  /// **'杀掉「{name}」的全部引擎进程？正在跑的对话会立刻结束。'**
  String engineManagement_killInstanceConfirm(String name);

  /// No description provided for @engineManagement_killSession.
  ///
  /// In zh, this message translates to:
  /// **'结束对话'**
  String get engineManagement_killSession;

  /// No description provided for @engineManagement_killSessionConfirm.
  ///
  /// In zh, this message translates to:
  /// **'结束这段对话？正在跑的回合会立刻结束，排队中的消息会被清掉。'**
  String get engineManagement_killSessionConfirm;

  /// No description provided for @engineManagement_killFailed.
  ///
  /// In zh, this message translates to:
  /// **'操作失败：{error}'**
  String engineManagement_killFailed(String error);

  /// No description provided for @engineManagement_configure.
  ///
  /// In zh, this message translates to:
  /// **'配置引擎'**
  String get engineManagement_configure;

  /// No description provided for @engineManagement_updatedAt.
  ///
  /// In zh, this message translates to:
  /// **'扫描于 {time}'**
  String engineManagement_updatedAt(String time);

  /// No description provided for @engineManagement_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'引擎状态读取失败'**
  String get engineManagement_loadFailed;

  /// No description provided for @engineManagement_refresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新'**
  String get engineManagement_refresh;

  /// No description provided for @peerList_connected.
  ///
  /// In zh, this message translates to:
  /// **'已连接'**
  String get peerList_connected;

  /// No description provided for @peerList_connectedE2e.
  ///
  /// In zh, this message translates to:
  /// **'已连接 (端到端加密)'**
  String get peerList_connectedE2e;

  /// No description provided for @peerList_disconnected.
  ///
  /// In zh, this message translates to:
  /// **'未连接'**
  String get peerList_disconnected;

  /// No description provided for @common_done.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get common_done;

  /// No description provided for @common_more.
  ///
  /// In zh, this message translates to:
  /// **'更多'**
  String get common_more;

  /// No description provided for @common_back.
  ///
  /// In zh, this message translates to:
  /// **'返回'**
  String get common_back;

  /// No description provided for @common_connect.
  ///
  /// In zh, this message translates to:
  /// **'连接'**
  String get common_connect;

  /// No description provided for @common_submit.
  ///
  /// In zh, this message translates to:
  /// **'提交'**
  String get common_submit;

  /// No description provided for @common_next.
  ///
  /// In zh, this message translates to:
  /// **'下一步'**
  String get common_next;

  /// No description provided for @common_allow.
  ///
  /// In zh, this message translates to:
  /// **'允许'**
  String get common_allow;

  /// No description provided for @common_processing.
  ///
  /// In zh, this message translates to:
  /// **'处理中...'**
  String get common_processing;

  /// No description provided for @common_fetching.
  ///
  /// In zh, this message translates to:
  /// **'获取中...'**
  String get common_fetching;

  /// No description provided for @common_selectAll.
  ///
  /// In zh, this message translates to:
  /// **'全选'**
  String get common_selectAll;

  /// No description provided for @common_openSettings.
  ///
  /// In zh, this message translates to:
  /// **'打开设置'**
  String get common_openSettings;

  /// No description provided for @common_sync.
  ///
  /// In zh, this message translates to:
  /// **'同步'**
  String get common_sync;

  /// No description provided for @common_busy.
  ///
  /// In zh, this message translates to:
  /// **'忙碌'**
  String get common_busy;

  /// No description provided for @common_enter.
  ///
  /// In zh, this message translates to:
  /// **'进入'**
  String get common_enter;

  /// No description provided for @common_daysAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 天前'**
  String common_daysAgo(int count);

  /// No description provided for @common_minutesAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 分钟前'**
  String common_minutesAgo(int count);

  /// No description provided for @common_hoursAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 小时前'**
  String common_hoursAgo(int count);

  /// No description provided for @toolModel_needOpenRouterKey.
  ///
  /// In zh, this message translates to:
  /// **'请先填写 OpenRouter API Key'**
  String get toolModel_needOpenRouterKey;

  /// No description provided for @toolModel_selectOpenRouter.
  ///
  /// In zh, this message translates to:
  /// **'选择 OpenRouter 模型'**
  String get toolModel_selectOpenRouter;

  /// No description provided for @toolModel_fetchOpenRouterFailed.
  ///
  /// In zh, this message translates to:
  /// **'获取 OpenRouter 模型失败'**
  String get toolModel_fetchOpenRouterFailed;

  /// No description provided for @toolModel_needOllamaBase.
  ///
  /// In zh, this message translates to:
  /// **'请先填写 Ollama API Base 地址'**
  String get toolModel_needOllamaBase;

  /// No description provided for @toolModel_ollamaNoModels.
  ///
  /// In zh, this message translates to:
  /// **'Ollama 中暂无已安装的模型，请先运行 ollama pull <model>'**
  String get toolModel_ollamaNoModels;

  /// No description provided for @toolModel_selectOllama.
  ///
  /// In zh, this message translates to:
  /// **'选择 Ollama 本地模型'**
  String get toolModel_selectOllama;

  /// No description provided for @toolModel_fetchOllamaFailed.
  ///
  /// In zh, this message translates to:
  /// **'获取 Ollama 模型失败'**
  String get toolModel_fetchOllamaFailed;

  /// No description provided for @toolModel_fetchOllamaList.
  ///
  /// In zh, this message translates to:
  /// **'获取 Ollama 本地模型列表'**
  String get toolModel_fetchOllamaList;

  /// No description provided for @toolModel_fetchOpenRouterList.
  ///
  /// In zh, this message translates to:
  /// **'获取 OpenRouter 模型列表'**
  String get toolModel_fetchOpenRouterList;

  /// No description provided for @toolModel_needProviderBase.
  ///
  /// In zh, this message translates to:
  /// **'请先填写 API Base 地址'**
  String get toolModel_needProviderBase;

  /// No description provided for @toolModel_needProviderKey.
  ///
  /// In zh, this message translates to:
  /// **'请先填写 {provider} API Key'**
  String toolModel_needProviderKey(String provider);

  /// No description provided for @toolModel_selectProviderModel.
  ///
  /// In zh, this message translates to:
  /// **'选择 {provider} 模型'**
  String toolModel_selectProviderModel(String provider);

  /// No description provided for @toolModel_fetchProviderList.
  ///
  /// In zh, this message translates to:
  /// **'获取 {provider} 模型列表'**
  String toolModel_fetchProviderList(String provider);

  /// No description provided for @toolModel_providerNoModels.
  ///
  /// In zh, this message translates to:
  /// **'{provider} 未返回可用模型'**
  String toolModel_providerNoModels(String provider);

  /// No description provided for @toolModel_catalogAvailable.
  ///
  /// In zh, this message translates to:
  /// **'发现 {count} 个可用模型'**
  String toolModel_catalogAvailable(int count);

  /// No description provided for @toolModel_catalogEmpty.
  ///
  /// In zh, this message translates to:
  /// **'官方模型目录暂无可用模型'**
  String get toolModel_catalogEmpty;

  /// No description provided for @toolModel_catalogImportSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已从官方目录导入'**
  String get toolModel_catalogImportSuccess;

  /// No description provided for @toolModel_catalogTitle.
  ///
  /// In zh, this message translates to:
  /// **'官方模型目录'**
  String get toolModel_catalogTitle;

  /// No description provided for @toolModel_enterApiKey.
  ///
  /// In zh, this message translates to:
  /// **'请填入你的 API Key'**
  String get toolModel_enterApiKey;

  /// No description provided for @toolModel_importFromCatalog.
  ///
  /// In zh, this message translates to:
  /// **'从官方目录导入'**
  String get toolModel_importFromCatalog;

  /// No description provided for @toolModel_noApiKeyTag.
  ///
  /// In zh, this message translates to:
  /// **'无需Key'**
  String get toolModel_noApiKeyTag;

  /// No description provided for @toolModel_selectCatalogModel.
  ///
  /// In zh, this message translates to:
  /// **'选择官方目录模型'**
  String get toolModel_selectCatalogModel;

  /// No description provided for @toolModel_searchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索模型名称或 ID...'**
  String get toolModel_searchHint;

  /// No description provided for @toolModel_noMatch.
  ///
  /// In zh, this message translates to:
  /// **'无匹配模型'**
  String get toolModel_noMatch;

  /// No description provided for @toolModel_fetchFailed.
  ///
  /// In zh, this message translates to:
  /// **'获取模型失败: {error}'**
  String toolModel_fetchFailed(String error);

  /// No description provided for @toolModel_filteredCount.
  ///
  /// In zh, this message translates to:
  /// **'{filtered} / {total} 个模型'**
  String toolModel_filteredCount(int filtered, int total);

  /// No description provided for @remoteAgent_title.
  ///
  /// In zh, this message translates to:
  /// **'远端助手'**
  String get remoteAgent_title;

  /// No description provided for @remoteAgent_checkingHealth.
  ///
  /// In zh, this message translates to:
  /// **'正在检查 Agent 健康状态...'**
  String get remoteAgent_checkingHealth;

  /// No description provided for @remoteAgent_healthDone.
  ///
  /// In zh, this message translates to:
  /// **'健康检查完成，在线: {online}/{total}'**
  String remoteAgent_healthDone(int online, int total);

  /// No description provided for @remoteAgent_healthFailed.
  ///
  /// In zh, this message translates to:
  /// **'健康检查失败: {error}'**
  String remoteAgent_healthFailed(String error);

  /// No description provided for @remoteAgent_deleteConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除助手 {name} 吗？\n\n删除后，远端助手将无法再使用此 Token 连接。'**
  String remoteAgent_deleteConfirm(String name);

  /// No description provided for @remoteAgent_checkHealth.
  ///
  /// In zh, this message translates to:
  /// **'检查健康状态'**
  String get remoteAgent_checkHealth;

  /// No description provided for @remoteAgent_add.
  ///
  /// In zh, this message translates to:
  /// **'添加助手'**
  String get remoteAgent_add;

  /// No description provided for @remoteAgent_empty.
  ///
  /// In zh, this message translates to:
  /// **'还没有远端助手'**
  String get remoteAgent_empty;

  /// No description provided for @remoteAgent_emptyHint.
  ///
  /// In zh, this message translates to:
  /// **'点击下方按钮添加第一个助手'**
  String get remoteAgent_emptyHint;

  /// No description provided for @remoteAgent_viewToken.
  ///
  /// In zh, this message translates to:
  /// **'查看 Token'**
  String get remoteAgent_viewToken;

  /// No description provided for @remoteAgent_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载失败: {error}'**
  String remoteAgent_loadFailed(String error);

  /// No description provided for @remoteAgent_deleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除 {name}'**
  String remoteAgent_deleted(String name);

  /// No description provided for @remoteAgent_deleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败: {error}'**
  String remoteAgent_deleteFailed(String error);

  /// No description provided for @remoteAgent_lastActive.
  ///
  /// In zh, this message translates to:
  /// **'最后活跃: {time}'**
  String remoteAgent_lastActive(String time);

  /// No description provided for @workflow_detailTitle.
  ///
  /// In zh, this message translates to:
  /// **'工作流详情'**
  String get workflow_detailTitle;

  /// No description provided for @workflow_notFound.
  ///
  /// In zh, this message translates to:
  /// **'工作流不存在'**
  String get workflow_notFound;

  /// No description provided for @workflow_approvalSubmitted.
  ///
  /// In zh, this message translates to:
  /// **'审批已提交，请返回群聊继续工作流'**
  String get workflow_approvalSubmitted;

  /// No description provided for @workflow_approvalFailed.
  ///
  /// In zh, this message translates to:
  /// **'审批提交失败: {error}'**
  String workflow_approvalFailed(String error);

  /// No description provided for @workflow_triggerMessage.
  ///
  /// In zh, this message translates to:
  /// **'触发消息'**
  String get workflow_triggerMessage;

  /// No description provided for @workflow_returnToChatForApproval.
  ///
  /// In zh, this message translates to:
  /// **'请返回群聊消息中完成审批'**
  String get workflow_returnToChatForApproval;

  /// No description provided for @workflow_lowRiskOp.
  ///
  /// In zh, this message translates to:
  /// **'低风险操作'**
  String get workflow_lowRiskOp;

  /// No description provided for @workflow_execSummary.
  ///
  /// In zh, this message translates to:
  /// **'执行摘要'**
  String get workflow_execSummary;

  /// No description provided for @workflow_noSteps.
  ///
  /// In zh, this message translates to:
  /// **'暂无步骤信息'**
  String get workflow_noSteps;

  /// No description provided for @workflow_execStages.
  ///
  /// In zh, this message translates to:
  /// **'执行阶段'**
  String get workflow_execStages;

  /// No description provided for @workflow_timeInfo.
  ///
  /// In zh, this message translates to:
  /// **'时间信息'**
  String get workflow_timeInfo;

  /// No description provided for @workflow_startTime.
  ///
  /// In zh, this message translates to:
  /// **'开始时间'**
  String get workflow_startTime;

  /// No description provided for @workflow_endTime.
  ///
  /// In zh, this message translates to:
  /// **'完成时间'**
  String get workflow_endTime;

  /// No description provided for @workflow_totalDuration.
  ///
  /// In zh, this message translates to:
  /// **'总耗时'**
  String get workflow_totalDuration;

  /// No description provided for @workflow_stepsCompleted.
  ///
  /// In zh, this message translates to:
  /// **'{done}/{total} 步骤完成'**
  String workflow_stepsCompleted(int done, int total);

  /// No description provided for @workflow_stepsCompletedSlash.
  ///
  /// In zh, this message translates to:
  /// **'{done} / {total} 步骤完成'**
  String workflow_stepsCompletedSlash(int done, int total);

  /// No description provided for @workflow_runningFor.
  ///
  /// In zh, this message translates to:
  /// **'已运行 {duration}'**
  String workflow_runningFor(String duration);

  /// No description provided for @workflow_totalDurationValue.
  ///
  /// In zh, this message translates to:
  /// **'总耗时 {duration}'**
  String workflow_totalDurationValue(String duration);

  /// No description provided for @workflow_waitingToolApproval.
  ///
  /// In zh, this message translates to:
  /// **'等待 @{agentName} 工具审批'**
  String workflow_waitingToolApproval(String agentName);

  /// No description provided for @workflow_stageN.
  ///
  /// In zh, this message translates to:
  /// **'阶段 {n}'**
  String workflow_stageN(int n);

  /// No description provided for @workflow_inProgressBanner.
  ///
  /// In zh, this message translates to:
  /// **'工作流进行中，点击查看进度与审批'**
  String get workflow_inProgressBanner;

  /// No description provided for @workflow_waitingApprovalSteps.
  ///
  /// In zh, this message translates to:
  /// **'等待审批 · {total} 步骤'**
  String workflow_waitingApprovalSteps(int total);

  /// No description provided for @workflow_allDone.
  ///
  /// In zh, this message translates to:
  /// **'全部完成'**
  String get workflow_allDone;

  /// No description provided for @workflow_execFailed.
  ///
  /// In zh, this message translates to:
  /// **'执行失败'**
  String get workflow_execFailed;

  /// No description provided for @workflow_needToolConfirm.
  ///
  /// In zh, this message translates to:
  /// **'需要确认工具操作'**
  String get workflow_needToolConfirm;

  /// No description provided for @workflow_waitingToolApprovalShort.
  ///
  /// In zh, this message translates to:
  /// **'等待工具审批'**
  String get workflow_waitingToolApprovalShort;

  /// No description provided for @workflow_viewRelatedMessage.
  ///
  /// In zh, this message translates to:
  /// **'查看相关消息'**
  String get workflow_viewRelatedMessage;

  /// No description provided for @workflow_goReview.
  ///
  /// In zh, this message translates to:
  /// **'去审核'**
  String get workflow_goReview;

  /// No description provided for @approval_goReview.
  ///
  /// In zh, this message translates to:
  /// **'去审核'**
  String get approval_goReview;

  /// No description provided for @approval_waitingReview.
  ///
  /// In zh, this message translates to:
  /// **'等待审核'**
  String get approval_waitingReview;

  /// No description provided for @approval_needsReviewTitle.
  ///
  /// In zh, this message translates to:
  /// **'需要你审核'**
  String get approval_needsReviewTitle;

  /// No description provided for @approval_needsPlanReview.
  ///
  /// In zh, this message translates to:
  /// **'工作流计划等待你批准'**
  String get approval_needsPlanReview;

  /// No description provided for @approval_needsActionReview.
  ///
  /// In zh, this message translates to:
  /// **'操作等待你确认'**
  String get approval_needsActionReview;

  /// No description provided for @approval_kindPlan.
  ///
  /// In zh, this message translates to:
  /// **'计划'**
  String get approval_kindPlan;

  /// No description provided for @approval_kindAction.
  ///
  /// In zh, this message translates to:
  /// **'操作'**
  String get approval_kindAction;

  /// No description provided for @approval_bannerTitle.
  ///
  /// In zh, this message translates to:
  /// **'{agentName} 等待审核（{kind}）'**
  String approval_bannerTitle(String agentName, String kind);

  /// No description provided for @approval_morePending.
  ///
  /// In zh, this message translates to:
  /// **'还有 {count} 条待审'**
  String approval_morePending(int count);

  /// No description provided for @approval_dismissReminder.
  ///
  /// In zh, this message translates to:
  /// **'忽略'**
  String get approval_dismissReminder;

  /// No description provided for @workflow_approveExec.
  ///
  /// In zh, this message translates to:
  /// **'批准执行'**
  String get workflow_approveExec;

  /// No description provided for @workflow_revisionComment.
  ///
  /// In zh, this message translates to:
  /// **'修改意见'**
  String get workflow_revisionComment;

  /// No description provided for @workflow_revisionHint.
  ///
  /// In zh, this message translates to:
  /// **'请描述你的修改意见...'**
  String get workflow_revisionHint;

  /// No description provided for @workflow_waitingToolTap.
  ///
  /// In zh, this message translates to:
  /// **'等待工具审批 · 点击查看'**
  String get workflow_waitingToolTap;

  /// No description provided for @workflow_stagesSteps.
  ///
  /// In zh, this message translates to:
  /// **'{stages} 阶段 · {steps} 步骤'**
  String workflow_stagesSteps(int stages, int steps);

  /// No description provided for @workflow_completedOf.
  ///
  /// In zh, this message translates to:
  /// **'{done}/{total} 完成'**
  String workflow_completedOf(int done, int total);

  /// No description provided for @workflow_groupTitle.
  ///
  /// In zh, this message translates to:
  /// **'{name} - 工作流'**
  String workflow_groupTitle(String name);

  /// No description provided for @workflow_empty.
  ///
  /// In zh, this message translates to:
  /// **'暂无工作流记录'**
  String get workflow_empty;

  /// No description provided for @workflow_emptyHint.
  ///
  /// In zh, this message translates to:
  /// **'工作流计划获批并执行后，记录会显示在此处'**
  String get workflow_emptyHint;

  /// No description provided for @group_task_listTitle.
  ///
  /// In zh, this message translates to:
  /// **'{name} - 任务'**
  String group_task_listTitle(String name);

  /// No description provided for @group_task_empty.
  ///
  /// In zh, this message translates to:
  /// **'还没有任务'**
  String get group_task_empty;

  /// No description provided for @group_task_emptyHint.
  ///
  /// In zh, this message translates to:
  /// **'在群里提出一个目标后，任务会显示在这里'**
  String get group_task_emptyHint;

  /// No description provided for @group_task_detailTitle.
  ///
  /// In zh, this message translates to:
  /// **'任务详情'**
  String get group_task_detailTitle;

  /// No description provided for @group_task_notFound.
  ///
  /// In zh, this message translates to:
  /// **'任务不存在'**
  String get group_task_notFound;

  /// No description provided for @group_task_requirement.
  ///
  /// In zh, this message translates to:
  /// **'需求'**
  String get group_task_requirement;

  /// No description provided for @group_task_plan.
  ///
  /// In zh, this message translates to:
  /// **'计划'**
  String get group_task_plan;

  /// No description provided for @group_task_results.
  ///
  /// In zh, this message translates to:
  /// **'成员结果'**
  String get group_task_results;

  /// No description provided for @group_task_archive.
  ///
  /// In zh, this message translates to:
  /// **'卷宗'**
  String get group_task_archive;

  /// No description provided for @group_task_workflows.
  ///
  /// In zh, this message translates to:
  /// **'工作流'**
  String get group_task_workflows;

  /// No description provided for @group_task_noWorkflows.
  ///
  /// In zh, this message translates to:
  /// **'这个任务还没有走工作流'**
  String get group_task_noWorkflows;

  /// No description provided for @group_task_orphanWorkflows.
  ///
  /// In zh, this message translates to:
  /// **'未归入任务的工作流'**
  String get group_task_orphanWorkflows;

  /// No description provided for @group_task_workflowCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个工作流'**
  String group_task_workflowCount(int count);

  /// No description provided for @group_task_artifacts.
  ///
  /// In zh, this message translates to:
  /// **'产物'**
  String get group_task_artifacts;

  /// No description provided for @group_task_acceptance.
  ///
  /// In zh, this message translates to:
  /// **'验收标准'**
  String get group_task_acceptance;

  /// No description provided for @group_task_constraints.
  ///
  /// In zh, this message translates to:
  /// **'约束'**
  String get group_task_constraints;

  /// No description provided for @group_task_archiveHint.
  ///
  /// In zh, this message translates to:
  /// **'卷宗是执行结束后的派生快照，不是任务的主数据'**
  String get group_task_archiveHint;

  /// No description provided for @group_task_planStep.
  ///
  /// In zh, this message translates to:
  /// **'步骤 {step}'**
  String group_task_planStep(int step);

  /// No description provided for @group_task_memberRound.
  ///
  /// In zh, this message translates to:
  /// **'第 {round} 轮'**
  String group_task_memberRound(int round);

  /// No description provided for @group_task_planConcurrent.
  ///
  /// In zh, this message translates to:
  /// **'并行'**
  String get group_task_planConcurrent;

  /// No description provided for @group_task_planSequential.
  ///
  /// In zh, this message translates to:
  /// **'串行'**
  String get group_task_planSequential;

  /// No description provided for @group_task_memberFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get group_task_memberFailed;

  /// No description provided for @group_task_memberStalled.
  ///
  /// In zh, this message translates to:
  /// **'停滞'**
  String get group_task_memberStalled;

  /// No description provided for @group_taskStateClarifying.
  ///
  /// In zh, this message translates to:
  /// **'澄清中'**
  String get group_taskStateClarifying;

  /// No description provided for @group_taskStatePlanned.
  ///
  /// In zh, this message translates to:
  /// **'已规划'**
  String get group_taskStatePlanned;

  /// No description provided for @group_taskStateExecuting.
  ///
  /// In zh, this message translates to:
  /// **'执行中'**
  String get group_taskStateExecuting;

  /// No description provided for @group_taskStateSummarizing.
  ///
  /// In zh, this message translates to:
  /// **'汇总中'**
  String get group_taskStateSummarizing;

  /// No description provided for @group_taskStateDone.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get group_taskStateDone;

  /// No description provided for @group_taskStatePaused.
  ///
  /// In zh, this message translates to:
  /// **'已暂停'**
  String get group_taskStatePaused;

  /// No description provided for @group_taskStateFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get group_taskStateFailed;

  /// No description provided for @workflow_statusPendingApproval.
  ///
  /// In zh, this message translates to:
  /// **'待审批'**
  String get workflow_statusPendingApproval;

  /// No description provided for @workflow_statusRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get workflow_statusRunning;

  /// No description provided for @workflow_statusCompleted.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get workflow_statusCompleted;

  /// No description provided for @workflow_statusFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get workflow_statusFailed;

  /// No description provided for @workflow_statusCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已取消'**
  String get workflow_statusCancelled;

  /// No description provided for @workflow_stepPending.
  ///
  /// In zh, this message translates to:
  /// **'待执行'**
  String get workflow_stepPending;

  /// No description provided for @workflow_stepRunning.
  ///
  /// In zh, this message translates to:
  /// **'执行中'**
  String get workflow_stepRunning;

  /// No description provided for @workflow_stepCompleted.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get workflow_stepCompleted;

  /// No description provided for @workflow_stepFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get workflow_stepFailed;

  /// No description provided for @workflow_stepSkipped.
  ///
  /// In zh, this message translates to:
  /// **'已跳过'**
  String get workflow_stepSkipped;

  /// No description provided for @chat_syncedRemoteSessions.
  ///
  /// In zh, this message translates to:
  /// **'已同步 {count} 个远端会话'**
  String chat_syncedRemoteSessions(int count);

  /// No description provided for @chat_syncRemoteSessionsTitle.
  ///
  /// In zh, this message translates to:
  /// **'同步远端会话'**
  String get chat_syncRemoteSessionsTitle;

  /// No description provided for @chat_syncRemoteSessionsBody.
  ///
  /// In zh, this message translates to:
  /// **'在 {agentName} 上发现 {count} 个尚未同步的远端会话。\n\n是否同步到本地？同步后可在会话列表中查看并继续这些会话，本地会话将与远端保持一致。\n\n此选择会记住，之后可在 Agent 设置中修改。'**
  String chat_syncRemoteSessionsBody(String agentName, int count);

  /// No description provided for @chat_doNotSync.
  ///
  /// In zh, this message translates to:
  /// **'不同步'**
  String get chat_doNotSync;

  /// No description provided for @chat_sheNoModel.
  ///
  /// In zh, this message translates to:
  /// **'She 还没有配置 AI 模型'**
  String get chat_sheNoModel;

  /// No description provided for @chat_sheNoModelTapSettings.
  ///
  /// In zh, this message translates to:
  /// **'点击这里前往设置，为 She 选择一个 LLM 模型'**
  String get chat_sheNoModelTapSettings;

  /// No description provided for @chat_sheTagline.
  ///
  /// In zh, this message translates to:
  /// **'你的专属灵宠，会越来越懂你'**
  String get chat_sheTagline;

  /// No description provided for @chat_sheConfigModelCta.
  ///
  /// In zh, this message translates to:
  /// **'配置 AI 模型，开始对话'**
  String get chat_sheConfigModelCta;

  /// No description provided for @chat_sheNeedModelHint.
  ///
  /// In zh, this message translates to:
  /// **'She 使用本地 LLM 运行，请先在设置中\n为她选择一个 AI 模型'**
  String get chat_sheNeedModelHint;

  /// No description provided for @chat_syncingRemote.
  ///
  /// In zh, this message translates to:
  /// **'同步远端…'**
  String get chat_syncingRemote;

  /// No description provided for @chat_toolPendingInPanel.
  ///
  /// In zh, this message translates to:
  /// **'工具操作待确认：请在下方工作流面板中批准或拒绝'**
  String get chat_toolPendingInPanel;

  /// No description provided for @agentToken_createdSuccess.
  ///
  /// In zh, this message translates to:
  /// **'助手创建成功'**
  String get agentToken_createdSuccess;

  /// No description provided for @agentToken_nextSteps.
  ///
  /// In zh, this message translates to:
  /// **'下一步'**
  String get agentToken_nextSteps;

  /// No description provided for @agentToken_step1.
  ///
  /// In zh, this message translates to:
  /// **'复制上方的 Token'**
  String get agentToken_step1;

  /// No description provided for @agentToken_step2.
  ///
  /// In zh, this message translates to:
  /// **'在远端助手的配置中粘贴 Token'**
  String get agentToken_step2;

  /// No description provided for @agentToken_step3.
  ///
  /// In zh, this message translates to:
  /// **'启动远端助手，等待连接'**
  String get agentToken_step3;

  /// No description provided for @agentToken_step4.
  ///
  /// In zh, this message translates to:
  /// **'连接成功后，助手将显示为在线状态'**
  String get agentToken_step4;

  /// No description provided for @agentToken_keepSafe.
  ///
  /// In zh, this message translates to:
  /// **'请妥善保管 Token，不要泄露给他人'**
  String get agentToken_keepSafe;

  /// No description provided for @channel_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载频道列表失败'**
  String get channel_loadFailed;

  /// No description provided for @channel_management.
  ///
  /// In zh, this message translates to:
  /// **'频道管理'**
  String get channel_management;

  /// No description provided for @channel_create.
  ///
  /// In zh, this message translates to:
  /// **'创建频道'**
  String get channel_create;

  /// No description provided for @channel_empty.
  ///
  /// In zh, this message translates to:
  /// **'暂无频道'**
  String get channel_empty;

  /// No description provided for @channel_emptyHint.
  ///
  /// In zh, this message translates to:
  /// **'点击下方按钮创建您的第一个频道'**
  String get channel_emptyHint;

  /// No description provided for @channel_knotBridge.
  ///
  /// In zh, this message translates to:
  /// **'Knot 桥接'**
  String get channel_knotBridge;

  /// No description provided for @channel_open.
  ///
  /// In zh, this message translates to:
  /// **'打开频道'**
  String get channel_open;

  /// No description provided for @channel_knotRemoved.
  ///
  /// In zh, this message translates to:
  /// **'Knot 桥接功能已移除，请使用远端助手功能'**
  String get channel_knotRemoved;

  /// No description provided for @channel_name.
  ///
  /// In zh, this message translates to:
  /// **'频道名称'**
  String get channel_name;

  /// No description provided for @channel_nameHint.
  ///
  /// In zh, this message translates to:
  /// **'输入频道名称'**
  String get channel_nameHint;

  /// No description provided for @channel_descOptional.
  ///
  /// In zh, this message translates to:
  /// **'频道描述（可选）'**
  String get channel_descOptional;

  /// No description provided for @channel_descHint.
  ///
  /// In zh, this message translates to:
  /// **'输入频道描述'**
  String get channel_descHint;

  /// No description provided for @channel_nameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入频道名称'**
  String get channel_nameRequired;

  /// No description provided for @channel_createdSuccess.
  ///
  /// In zh, this message translates to:
  /// **'频道 {name} 创建成功'**
  String channel_createdSuccess(String name);

  /// No description provided for @channel_createFailed.
  ///
  /// In zh, this message translates to:
  /// **'创建频道失败'**
  String get channel_createFailed;

  /// No description provided for @channel_loaded.
  ///
  /// In zh, this message translates to:
  /// **'加载了 {count} 个频道'**
  String channel_loaded(int count);

  /// No description provided for @channel_opening.
  ///
  /// In zh, this message translates to:
  /// **'打开频道: {name}'**
  String channel_opening(String name);

  /// No description provided for @channel_createdLog.
  ///
  /// In zh, this message translates to:
  /// **'成功创建频道: {name}'**
  String channel_createdLog(String name);

  /// No description provided for @login_backingUp.
  ///
  /// In zh, this message translates to:
  /// **'正在安全备份数据...'**
  String get login_backingUp;

  /// No description provided for @agentList_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载 Agent 列表失败'**
  String get agentList_loadFailed;

  /// No description provided for @agentList_deleteConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定要删除 Agent {name} 吗？'**
  String agentList_deleteConfirm(String name);

  /// No description provided for @agentList_deleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除 Agent 失败'**
  String get agentList_deleteFailed;

  /// No description provided for @agentList_title.
  ///
  /// In zh, this message translates to:
  /// **'Agent 管理'**
  String get agentList_title;

  /// No description provided for @agentList_emptyHint.
  ///
  /// In zh, this message translates to:
  /// **'点击下方按钮添加您的第一个 Agent'**
  String get agentList_emptyHint;

  /// No description provided for @agentList_selectType.
  ///
  /// In zh, this message translates to:
  /// **'选择 Agent 类型'**
  String get agentList_selectType;

  /// No description provided for @agentList_typeOpenClaw.
  ///
  /// In zh, this message translates to:
  /// **'通过 ACP 协议连接 OpenClaw Gateway'**
  String get agentList_typeOpenClaw;

  /// No description provided for @agentList_typeA2a.
  ///
  /// In zh, this message translates to:
  /// **'支持 A2A 协议的通用 Agent'**
  String get agentList_typeA2a;

  /// No description provided for @agentList_typeCustom.
  ///
  /// In zh, this message translates to:
  /// **'自定义 Agent'**
  String get agentList_typeCustom;

  /// No description provided for @agentList_typeCustomDesc.
  ///
  /// In zh, this message translates to:
  /// **'手动配置的其他类型 Agent'**
  String get agentList_typeCustomDesc;

  /// No description provided for @agentList_createConversationFailed.
  ///
  /// In zh, this message translates to:
  /// **'创建对话失败'**
  String get agentList_createConversationFailed;

  /// No description provided for @agentList_createConversationFailedDetail.
  ///
  /// In zh, this message translates to:
  /// **'创建对话失败: {error}'**
  String agentList_createConversationFailedDetail(String error);

  /// No description provided for @agentList_loaded.
  ///
  /// In zh, this message translates to:
  /// **'加载了 {count} 个 Agent'**
  String agentList_loaded(int count);

  /// No description provided for @agentList_typeLabel.
  ///
  /// In zh, this message translates to:
  /// **'类型: {type}'**
  String agentList_typeLabel(String type);

  /// No description provided for @agentList_conversationWith.
  ///
  /// In zh, this message translates to:
  /// **'与 {name} 的对话'**
  String agentList_conversationWith(String name);

  /// No description provided for @agentList_dmCreated.
  ///
  /// In zh, this message translates to:
  /// **'创建了与 {name} 的 DM 频道: {id}'**
  String agentList_dmCreated(String name, String id);

  /// No description provided for @agentList_conversationCreated.
  ///
  /// In zh, this message translates to:
  /// **'已创建与 {name} 的对话'**
  String agentList_conversationCreated(String name);

  /// No description provided for @agentList_deleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除 {name}'**
  String agentList_deleted(String name);

  /// No description provided for @agentDetail_peerOffline.
  ///
  /// In zh, this message translates to:
  /// **'配对设备未连接'**
  String get agentDetail_peerOffline;

  /// No description provided for @agentDetail_soulChangedElsewhere.
  ///
  /// In zh, this message translates to:
  /// **'已在其他设备修改'**
  String get agentDetail_soulChangedElsewhere;

  /// No description provided for @agentDetail_modelSwitchFailed.
  ///
  /// In zh, this message translates to:
  /// **'切换模型失败'**
  String get agentDetail_modelSwitchFailed;

  /// No description provided for @agentDetail_sessionSync.
  ///
  /// In zh, this message translates to:
  /// **'同步客户端会话'**
  String get agentDetail_sessionSync;

  /// No description provided for @agentDetail_sessionSyncHint.
  ///
  /// In zh, this message translates to:
  /// **'开或关都记在主机上，已登录的客户端看到的是同一个状态。开启后，这个 Agent 自己的官方终端和 IDE 会话会出现在会话列表里。ShePaw 自己的会话始终同步'**
  String get agentDetail_sessionSyncHint;

  /// No description provided for @agentDetail_sessionSyncFailed.
  ///
  /// In zh, this message translates to:
  /// **'没能改主机上的同步开关'**
  String get agentDetail_sessionSyncFailed;

  /// No description provided for @session_originIde.
  ///
  /// In zh, this message translates to:
  /// **'IDE'**
  String get session_originIde;

  /// No description provided for @session_originCli.
  ///
  /// In zh, this message translates to:
  /// **'CLI'**
  String get session_originCli;

  /// No description provided for @session_originExternal.
  ///
  /// In zh, this message translates to:
  /// **'外部'**
  String get session_originExternal;

  /// No description provided for @agentDetail_refreshModels.
  ///
  /// In zh, this message translates to:
  /// **'刷新模型列表'**
  String get agentDetail_refreshModels;

  /// No description provided for @agentDetail_switchModelHint.
  ///
  /// In zh, this message translates to:
  /// **'切换远端 agent 使用的 LLM 模型（作用于后续对话）'**
  String get agentDetail_switchModelHint;

  /// No description provided for @agentDetail_noModels.
  ///
  /// In zh, this message translates to:
  /// **'暂无可用模型'**
  String get agentDetail_noModels;

  /// No description provided for @agentDetail_modeSwitchFailed.
  ///
  /// In zh, this message translates to:
  /// **'切换模式失败'**
  String get agentDetail_modeSwitchFailed;

  /// No description provided for @agentDetail_noModes.
  ///
  /// In zh, this message translates to:
  /// **'暂无可用模式'**
  String get agentDetail_noModes;

  /// No description provided for @agentDetail_fromSource.
  ///
  /// In zh, this message translates to:
  /// **'来自 {name}'**
  String agentDetail_fromSource(String name);

  /// No description provided for @agentPair_unsupportedPlatform.
  ///
  /// In zh, this message translates to:
  /// **'当前平台不支持扫码。请返回手动粘贴 URL + 填写配对码，或改用手机扫码。'**
  String get agentPair_unsupportedPlatform;

  /// No description provided for @agentPair_scanTitle.
  ///
  /// In zh, this message translates to:
  /// **'扫描配对二维码'**
  String get agentPair_scanTitle;

  /// No description provided for @agentPair_torch.
  ///
  /// In zh, this message translates to:
  /// **'手电筒'**
  String get agentPair_torch;

  /// No description provided for @agentPair_scanHint.
  ///
  /// In zh, this message translates to:
  /// **'对准主机上 `shepaw pair` 打印的二维码'**
  String get agentPair_scanHint;

  /// No description provided for @agentPair_cameraDeniedTitle.
  ///
  /// In zh, this message translates to:
  /// **'无法访问相机'**
  String get agentPair_cameraDeniedTitle;

  /// No description provided for @agentPair_cameraDeniedBody.
  ///
  /// In zh, this message translates to:
  /// **'扫码配对需要相机权限。请到系统设置中允许 Shepaw 访问相机，或返回手动输入配对码。'**
  String get agentPair_cameraDeniedBody;

  /// No description provided for @agentPair_unsupportedShort.
  ///
  /// In zh, this message translates to:
  /// **'当前平台暂不支持扫码'**
  String get agentPair_unsupportedShort;

  /// No description provided for @agentPair_scanFailed.
  ///
  /// In zh, this message translates to:
  /// **'扫描失败：{error}'**
  String agentPair_scanFailed(String error);

  /// No description provided for @agentPair_cameraInitFailed.
  ///
  /// In zh, this message translates to:
  /// **'相机初始化失败：{error}'**
  String agentPair_cameraInitFailed(String error);

  /// No description provided for @addAgent_scannedHintPrefix.
  ///
  /// In zh, this message translates to:
  /// **'已扫码：URL 与配对码已填入。点击'**
  String get addAgent_scannedHintPrefix;

  /// No description provided for @addAgent_scannedHintSuffix.
  ///
  /// In zh, this message translates to:
  /// **'完成配对。'**
  String get addAgent_scannedHintSuffix;

  /// No description provided for @addAgent_missingFingerprint.
  ///
  /// In zh, this message translates to:
  /// **'URL 缺失指纹（`#fp=…`）。请使用 agent 终端启动时打印的完整 URL。'**
  String get addAgent_missingFingerprint;

  /// No description provided for @addAgent_devicePubkeyTitle.
  ///
  /// In zh, this message translates to:
  /// **'本设备公钥（v2.1 授权凭证）'**
  String get addAgent_devicePubkeyTitle;

  /// No description provided for @addAgent_loadingDeviceIdentity.
  ///
  /// In zh, this message translates to:
  /// **'正在加载设备身份…'**
  String get addAgent_loadingDeviceIdentity;

  /// No description provided for @addAgent_fingerprintLabel.
  ///
  /// In zh, this message translates to:
  /// **'指纹: '**
  String get addAgent_fingerprintLabel;

  /// No description provided for @addAgent_copyPubkey.
  ///
  /// In zh, this message translates to:
  /// **'复制公钥'**
  String get addAgent_copyPubkey;

  /// No description provided for @addAgent_pubkeyCopied.
  ///
  /// In zh, this message translates to:
  /// **'公钥已复制到剪贴板'**
  String get addAgent_pubkeyCopied;

  /// No description provided for @addAgent_runOnHost.
  ///
  /// In zh, this message translates to:
  /// **'在 agent 主机上执行：'**
  String get addAgent_runOnHost;

  /// No description provided for @addAgent_myPhone.
  ///
  /// In zh, this message translates to:
  /// **'我的手机'**
  String get addAgent_myPhone;

  /// No description provided for @addAgent_agentFingerprintLabel.
  ///
  /// In zh, this message translates to:
  /// **'Agent 指纹: '**
  String get addAgent_agentFingerprintLabel;

  /// No description provided for @addAgent_verifyFingerprint.
  ///
  /// In zh, this message translates to:
  /// **'请对照 agent 终端启动时打印的 Fingerprint 是否一致'**
  String get addAgent_verifyFingerprint;

  /// No description provided for @addAgent_missingFpWarning.
  ///
  /// In zh, this message translates to:
  /// **'⚠ URL 缺失 #fp=… 指纹段，配对将失败。请使用 agent 启动时打印的完整 URL。'**
  String get addAgent_missingFpWarning;

  /// No description provided for @addAgent_pairingCodeOptional.
  ///
  /// In zh, this message translates to:
  /// **'配对码（可选，用于一键配对）'**
  String get addAgent_pairingCodeOptional;

  /// No description provided for @dispatch_timeout.
  ///
  /// In zh, this message translates to:
  /// **'执行超时'**
  String get dispatch_timeout;

  /// No description provided for @dispatch_failed.
  ///
  /// In zh, this message translates to:
  /// **'执行失败'**
  String get dispatch_failed;

  /// No description provided for @dispatch_waitingConfirm.
  ///
  /// In zh, this message translates to:
  /// **'等待操作确认'**
  String get dispatch_waitingConfirm;

  /// No description provided for @dispatch_running.
  ///
  /// In zh, this message translates to:
  /// **'执行中'**
  String get dispatch_running;

  /// No description provided for @dispatch_goConfirm.
  ///
  /// In zh, this message translates to:
  /// **'前往处理确认'**
  String get dispatch_goConfirm;

  /// No description provided for @dispatch_viewDetails.
  ///
  /// In zh, this message translates to:
  /// **'查看执行详情'**
  String get dispatch_viewDetails;

  /// No description provided for @dispatch_awaitingConfirm.
  ///
  /// In zh, this message translates to:
  /// **'等待确认'**
  String get dispatch_awaitingConfirm;

  /// No description provided for @dispatch_confirmed.
  ///
  /// In zh, this message translates to:
  /// **'已确认'**
  String get dispatch_confirmed;

  /// No description provided for @dispatch_cancelled.
  ///
  /// In zh, this message translates to:
  /// **'已取消'**
  String get dispatch_cancelled;

  /// No description provided for @dispatch_confirmDispatch.
  ///
  /// In zh, this message translates to:
  /// **'确认派发'**
  String get dispatch_confirmDispatch;

  /// No description provided for @group_approvalBridgeTitle.
  ///
  /// In zh, this message translates to:
  /// **'群审核 · {groupName}'**
  String group_approvalBridgeTitle(String groupName);

  /// No description provided for @group_approvalBridgePending.
  ///
  /// In zh, this message translates to:
  /// **'待审核'**
  String get group_approvalBridgePending;

  /// No description provided for @group_approvalBridgeBody.
  ///
  /// In zh, this message translates to:
  /// **'{agentName} 在绑定群会话中需要你进行{kind}。'**
  String group_approvalBridgeBody(String agentName, String kind);

  /// No description provided for @group_approvalBridgeOpen.
  ///
  /// In zh, this message translates to:
  /// **'打开群会话'**
  String get group_approvalBridgeOpen;

  /// No description provided for @group_sessionSwitchTitle.
  ///
  /// In zh, this message translates to:
  /// **'新会话已就绪'**
  String get group_sessionSwitchTitle;

  /// No description provided for @group_sessionSwitchBody.
  ///
  /// In zh, this message translates to:
  /// **'已用交接摘要创建新会话。打开后继续；在新会话发消息即可接着聊。'**
  String get group_sessionSwitchBody;

  /// No description provided for @group_sessionSwitchOpen.
  ///
  /// In zh, this message translates to:
  /// **'打开新会话'**
  String get group_sessionSwitchOpen;

  /// No description provided for @group_sessionSwitchReason.
  ///
  /// In zh, this message translates to:
  /// **'原因：{reason}'**
  String group_sessionSwitchReason(String reason);

  /// No description provided for @group_approvalKindPlan.
  ///
  /// In zh, this message translates to:
  /// **'工作流计划审批'**
  String get group_approvalKindPlan;

  /// No description provided for @group_approvalKindAction.
  ///
  /// In zh, this message translates to:
  /// **'操作确认'**
  String get group_approvalKindAction;

  /// No description provided for @group_approvalKindForm.
  ///
  /// In zh, this message translates to:
  /// **'表单填写'**
  String get group_approvalKindForm;

  /// No description provided for @group_approvalKindSelect.
  ///
  /// In zh, this message translates to:
  /// **'选项确认'**
  String get group_approvalKindSelect;

  /// No description provided for @group_approvalKindUpload.
  ///
  /// In zh, this message translates to:
  /// **'文件上传'**
  String get group_approvalKindUpload;

  /// No description provided for @group_taskStatusDone.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get group_taskStatusDone;

  /// No description provided for @group_taskStatusPending.
  ///
  /// In zh, this message translates to:
  /// **'未完成'**
  String get group_taskStatusPending;

  /// No description provided for @group_taskStatusUnmarked.
  ///
  /// In zh, this message translates to:
  /// **'未标注'**
  String get group_taskStatusUnmarked;

  /// No description provided for @dispatch_title.
  ///
  /// In zh, this message translates to:
  /// **'任务派发 · {agentName}'**
  String dispatch_title(String agentName);

  /// No description provided for @dispatch_pendingConfirm.
  ///
  /// In zh, this message translates to:
  /// **'待确认：{title}'**
  String dispatch_pendingConfirm(String title);

  /// No description provided for @dispatch_confirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'派发确认 · {agentName}'**
  String dispatch_confirmTitle(String agentName);

  /// No description provided for @dispatch_completed.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get dispatch_completed;

  /// No description provided for @relay_waiting.
  ///
  /// In zh, this message translates to:
  /// **'等待审批'**
  String get relay_waiting;

  /// No description provided for @relay_processed.
  ///
  /// In zh, this message translates to:
  /// **'已处理'**
  String get relay_processed;

  /// No description provided for @relay_expired.
  ///
  /// In zh, this message translates to:
  /// **'已过期'**
  String get relay_expired;

  /// No description provided for @relay_failed.
  ///
  /// In zh, this message translates to:
  /// **'处理失败'**
  String get relay_failed;

  /// No description provided for @relay_goReview.
  ///
  /// In zh, this message translates to:
  /// **'去助手会话审核'**
  String get relay_goReview;

  /// No description provided for @relay_title.
  ///
  /// In zh, this message translates to:
  /// **'操作确认 · {agentName}'**
  String relay_title(String agentName);

  /// No description provided for @relay_yourChoice.
  ///
  /// In zh, this message translates to:
  /// **'你的选择：{label}'**
  String relay_yourChoice(String label);

  /// No description provided for @plan_title.
  ///
  /// In zh, this message translates to:
  /// **'执行计划'**
  String get plan_title;

  /// No description provided for @plan_approved.
  ///
  /// In zh, this message translates to:
  /// **'已批准'**
  String get plan_approved;

  /// No description provided for @plan_feedbackGiven.
  ///
  /// In zh, this message translates to:
  /// **'已反馈'**
  String get plan_feedbackGiven;

  /// No description provided for @plan_revisionHint.
  ///
  /// In zh, this message translates to:
  /// **'请描述你对计划的修改意见...'**
  String get plan_revisionHint;

  /// No description provided for @plan_submitFeedback.
  ///
  /// In zh, this message translates to:
  /// **'提交意见'**
  String get plan_submitFeedback;

  /// No description provided for @plan_requestRevision.
  ///
  /// In zh, this message translates to:
  /// **'提出修改'**
  String get plan_requestRevision;

  /// No description provided for @plan_approveAndRun.
  ///
  /// In zh, this message translates to:
  /// **'批准并执行'**
  String get plan_approveAndRun;

  /// No description provided for @plan_dependencies.
  ///
  /// In zh, this message translates to:
  /// **'依赖: {deps}'**
  String plan_dependencies(String deps);

  /// No description provided for @update_emptyDownloadUrl.
  ///
  /// In zh, this message translates to:
  /// **'下载链接为空，请联系管理员检查接口返回'**
  String get update_emptyDownloadUrl;

  /// No description provided for @update_cannotOpenUrl.
  ///
  /// In zh, this message translates to:
  /// **'无法打开下载链接: {url}'**
  String update_cannotOpenUrl(String url);

  /// No description provided for @update_downloadComplete.
  ///
  /// In zh, this message translates to:
  /// **'{fileName} 下载完成'**
  String update_downloadComplete(String fileName);

  /// No description provided for @peerPairing_requestTitle.
  ///
  /// In zh, this message translates to:
  /// **'配对请求'**
  String get peerPairing_requestTitle;

  /// No description provided for @peerPairing_requestBody.
  ///
  /// In zh, this message translates to:
  /// **'以下设备想要与你配对：'**
  String get peerPairing_requestBody;

  /// No description provided for @peerPairing_selectAgents.
  ///
  /// In zh, this message translates to:
  /// **'选择要分享给该设备的 Agent'**
  String get peerPairing_selectAgents;

  /// No description provided for @peerPairing_selectAgentsHint.
  ///
  /// In zh, this message translates to:
  /// **'对方将能通过配对连接使用你选中的 Agent（需已开启「允许外部访问」）'**
  String get peerPairing_selectAgentsHint;

  /// No description provided for @peerPairing_confirmHint.
  ///
  /// In zh, this message translates to:
  /// **'确认配对后，双方可以直接通讯'**
  String get peerPairing_confirmHint;

  /// No description provided for @peerPairing_confirm.
  ///
  /// In zh, this message translates to:
  /// **'确认配对'**
  String get peerPairing_confirm;

  /// No description provided for @peerPairing_confirmWithCount.
  ///
  /// In zh, this message translates to:
  /// **'确认配对 ({count})'**
  String peerPairing_confirmWithCount(int count);

  /// No description provided for @peerPairing_failed.
  ///
  /// In zh, this message translates to:
  /// **'配对失败: {error}'**
  String peerPairing_failed(String error);

  /// No description provided for @peerPairing_trustLevel.
  ///
  /// In zh, this message translates to:
  /// **'信任级别'**
  String get peerPairing_trustLevel;

  /// No description provided for @peerPairing_trustLevelHint.
  ///
  /// In zh, this message translates to:
  /// **'自己的设备选「本人」可默认开放更大储物袋分区；他人设备选「好友」默认不共享，需手动勾选。'**
  String get peerPairing_trustLevelHint;

  /// No description provided for @peerPairing_trustOwner.
  ///
  /// In zh, this message translates to:
  /// **'本人'**
  String get peerPairing_trustOwner;

  /// No description provided for @peerPairing_trustFriend.
  ///
  /// In zh, this message translates to:
  /// **'好友'**
  String get peerPairing_trustFriend;

  /// No description provided for @peerPairing_selectStoreSpaces.
  ///
  /// In zh, this message translates to:
  /// **'选择要分享的储物袋空间'**
  String get peerPairing_selectStoreSpaces;

  /// No description provided for @peerPairing_selectStoreSpacesHint.
  ///
  /// In zh, this message translates to:
  /// **'仅勾选的分区/目录可被对方只读访问；attachments 与 backups 不可在此分享。'**
  String get peerPairing_selectStoreSpacesHint;

  /// No description provided for @peerStoreShare_wholeSpace.
  ///
  /// In zh, this message translates to:
  /// **'整区共享'**
  String get peerStoreShare_wholeSpace;

  /// No description provided for @peerStoreShare_wholeSpaceToggle.
  ///
  /// In zh, this message translates to:
  /// **'共享整个分区'**
  String get peerStoreShare_wholeSpaceToggle;

  /// No description provided for @peerStoreShare_notShared.
  ///
  /// In zh, this message translates to:
  /// **'未共享'**
  String get peerStoreShare_notShared;

  /// No description provided for @peerStoreShare_noFolders.
  ///
  /// In zh, this message translates to:
  /// **'该分区暂无顶层目录'**
  String get peerStoreShare_noFolders;

  /// No description provided for @peerStoreShare_foldersCount.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 个目录'**
  String peerStoreShare_foldersCount(int count);

  /// No description provided for @peerStoreShare_panelTitle.
  ///
  /// In zh, this message translates to:
  /// **'储物袋分享'**
  String get peerStoreShare_panelTitle;

  /// No description provided for @peerStoreShare_panelHint.
  ///
  /// In zh, this message translates to:
  /// **'管理本机储物袋对该设备的可见范围（分享仅可读，对方不能删除）'**
  String get peerStoreShare_panelHint;

  /// No description provided for @peerSettings_trustLevel.
  ///
  /// In zh, this message translates to:
  /// **'信任级别'**
  String get peerSettings_trustLevel;

  /// No description provided for @peerSettings_trustOwnerHint.
  ///
  /// In zh, this message translates to:
  /// **'切换为本人后，是否套用默认的 files+artifacts 整区分享？'**
  String get peerSettings_trustOwnerHint;

  /// No description provided for @peerSettings_applyOwnerDefaults.
  ///
  /// In zh, this message translates to:
  /// **'套用默认分享'**
  String get peerSettings_applyOwnerDefaults;

  /// No description provided for @peerSettings_keepShares.
  ///
  /// In zh, this message translates to:
  /// **'保留现有分享'**
  String get peerSettings_keepShares;

  /// No description provided for @peerSettings_trustFriendHint.
  ///
  /// In zh, this message translates to:
  /// **'降为好友后，未分享的空间将不可被对方访问；已有分享不会自动清空。'**
  String get peerSettings_trustFriendHint;

  /// No description provided for @peerScan_desktopUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'桌面端暂不支持摄像头扫描'**
  String get peerScan_desktopUnsupported;

  /// No description provided for @peerScan_useMobile.
  ///
  /// In zh, this message translates to:
  /// **'请在移动设备上使用扫码功能'**
  String get peerScan_useMobile;

  /// No description provided for @peerScan_frameHint.
  ///
  /// In zh, this message translates to:
  /// **'将对方的二维码放入框内'**
  String get peerScan_frameHint;

  /// No description provided for @peerScan_notPairingQr.
  ///
  /// In zh, this message translates to:
  /// **'这不是配对二维码'**
  String get peerScan_notPairingQr;

  /// No description provided for @peerHub_tokenLabel.
  ///
  /// In zh, this message translates to:
  /// **'访问令牌'**
  String get peerHub_tokenLabel;

  /// No description provided for @peerHub_tokenHint.
  ///
  /// In zh, this message translates to:
  /// **'SHEPAW_HUB_TOKEN'**
  String get peerHub_tokenHint;

  /// No description provided for @peerHub_tokenHelp.
  ///
  /// In zh, this message translates to:
  /// **'对方 Hub 设了 SHEPAW_HUB_TOKEN 时才需要填。令牌只用于本次请求，不会被保存。'**
  String get peerHub_tokenHelp;

  /// No description provided for @peerHub_probing.
  ///
  /// In zh, this message translates to:
  /// **'正在向 Hub 请求配对码…'**
  String get peerHub_probing;

  /// No description provided for @peerHub_invalidError.
  ///
  /// In zh, this message translates to:
  /// **'地址格式不对，示例：192.168.1.5:4000'**
  String get peerHub_invalidError;

  /// No description provided for @peerHub_unreachableError.
  ///
  /// In zh, this message translates to:
  /// **'连不上这个地址。请确认对方 Hub 正在运行，且两台设备网络互通。'**
  String get peerHub_unreachableError;

  /// No description provided for @peerHub_notHubError.
  ///
  /// In zh, this message translates to:
  /// **'这个地址有响应，但不是 Shepaw Agent Hub 仪表盘。'**
  String get peerHub_notHubError;

  /// No description provided for @peerHub_tokenRequired.
  ///
  /// In zh, this message translates to:
  /// **'对方 Hub 要求访问令牌，请填写后重试。'**
  String get peerHub_tokenRequired;

  /// No description provided for @peerHub_tokenInvalid.
  ///
  /// In zh, this message translates to:
  /// **'访问令牌不正确。'**
  String get peerHub_tokenInvalid;

  /// No description provided for @peerHub_startFailed.
  ///
  /// In zh, this message translates to:
  /// **'对方 Hub 起不来 peer 服务：{error}'**
  String peerHub_startFailed(String error);

  /// No description provided for @peerHub_ticketFailed.
  ///
  /// In zh, this message translates to:
  /// **'对方 Hub 的响应不完整：{error}'**
  String peerHub_ticketFailed(String error);

  /// No description provided for @peerHub_ticketMismatch.
  ///
  /// In zh, this message translates to:
  /// **'配对码校验失败（响应与二维码对不上），已中止。'**
  String get peerHub_ticketMismatch;

  /// No description provided for @peerHub_confirmHub.
  ///
  /// In zh, this message translates to:
  /// **'Hub 地址：{url}'**
  String peerHub_confirmHub(String url);

  /// No description provided for @peerHub_confirmWarning.
  ///
  /// In zh, this message translates to:
  /// **'对方 Hub 会自动接受持有此配对码的设备，不会二次确认。请先核对 Hub 地址与指纹。'**
  String get peerHub_confirmWarning;

  /// No description provided for @peerHub_insecureWarning.
  ///
  /// In zh, this message translates to:
  /// **'这是公网地址且走明文 http，访问令牌会以明文发送。'**
  String get peerHub_insecureWarning;

  /// No description provided for @peerHub_guideTitle.
  ///
  /// In zh, this message translates to:
  /// **'对方电脑还没有 Shepaw Hub？'**
  String get peerHub_guideTitle;

  /// No description provided for @peerHub_guideBody.
  ///
  /// In zh, this message translates to:
  /// **'# 在对方电脑上执行\nshepaw start\nshepaw pair'**
  String get peerHub_guideBody;

  /// No description provided for @peerHub_guideCopy.
  ///
  /// In zh, this message translates to:
  /// **'复制命令'**
  String get peerHub_guideCopy;

  /// No description provided for @peerHub_guideCopied.
  ///
  /// In zh, this message translates to:
  /// **'命令已复制'**
  String get peerHub_guideCopied;

  /// No description provided for @peerList_pairedSuccess.
  ///
  /// In zh, this message translates to:
  /// **'已与 {name} 配对成功'**
  String peerList_pairedSuccess(String name);

  /// No description provided for @peerList_editAlias.
  ///
  /// In zh, this message translates to:
  /// **'修改备注'**
  String get peerList_editAlias;

  /// No description provided for @peerQr_fillAllFields.
  ///
  /// In zh, this message translates to:
  /// **'请填写所有字段'**
  String get peerQr_fillAllFields;

  /// No description provided for @peerQr_cannotStart.
  ///
  /// In zh, this message translates to:
  /// **'无法启动配对'**
  String get peerQr_cannotStart;

  /// No description provided for @peerQr_scanHint.
  ///
  /// In zh, this message translates to:
  /// **'让对方扫描此二维码完成配对'**
  String get peerQr_scanHint;

  /// No description provided for @peerQr_codeLabel.
  ///
  /// In zh, this message translates to:
  /// **'配对码'**
  String get peerQr_codeLabel;

  /// No description provided for @peerQr_codeCopied.
  ///
  /// In zh, this message translates to:
  /// **'配对码已复制'**
  String get peerQr_codeCopied;

  /// No description provided for @peerQr_waitingScan.
  ///
  /// In zh, this message translates to:
  /// **'等待对方扫描...'**
  String get peerQr_waitingScan;

  /// No description provided for @peerQr_validFiveMin.
  ///
  /// In zh, this message translates to:
  /// **'二维码 5 分钟内有效'**
  String get peerQr_validFiveMin;

  /// No description provided for @peerQr_wanConnect.
  ///
  /// In zh, this message translates to:
  /// **'外网连接'**
  String get peerQr_wanConnect;

  /// No description provided for @peerQr_wanConnectHint.
  ///
  /// In zh, this message translates to:
  /// **'开启后可通过外网配对，不限同一局域网'**
  String get peerQr_wanConnectHint;

  /// No description provided for @peerQr_channelConnected.
  ///
  /// In zh, this message translates to:
  /// **'Channel 已连接'**
  String get peerQr_channelConnected;

  /// No description provided for @peerQr_channelConnecting.
  ///
  /// In zh, this message translates to:
  /// **'正在连接 Channel...'**
  String get peerQr_channelConnecting;

  /// No description provided for @peerQr_channelReconnecting.
  ///
  /// In zh, this message translates to:
  /// **'连接断开，正在重连...'**
  String get peerQr_channelReconnecting;

  /// No description provided for @peerQr_editConfig.
  ///
  /// In zh, this message translates to:
  /// **'修改配置'**
  String get peerQr_editConfig;

  /// No description provided for @peerQr_connectFailed.
  ///
  /// In zh, this message translates to:
  /// **'连接失败'**
  String get peerQr_connectFailed;

  /// No description provided for @peerQr_starting.
  ///
  /// In zh, this message translates to:
  /// **'正在启动...'**
  String get peerQr_starting;

  /// No description provided for @peerQr_configureChannel.
  ///
  /// In zh, this message translates to:
  /// **'配置 Channel 服务以启用外网连接'**
  String get peerQr_configureChannel;

  /// No description provided for @peerQr_channelIdHint.
  ///
  /// In zh, this message translates to:
  /// **'输入 Channel ID'**
  String get peerQr_channelIdHint;

  /// No description provided for @peerQr_signingKeyHint.
  ///
  /// In zh, this message translates to:
  /// **'输入签名密钥'**
  String get peerQr_signingKeyHint;

  /// No description provided for @peerChat_cannotConnect.
  ///
  /// In zh, this message translates to:
  /// **'无法连接到 {name}，请确认对方在线后重试'**
  String peerChat_cannotConnect(String name);

  /// No description provided for @memory_typeConversation.
  ///
  /// In zh, this message translates to:
  /// **'对话'**
  String get memory_typeConversation;

  /// No description provided for @memory_typeKnowledge.
  ///
  /// In zh, this message translates to:
  /// **'知识'**
  String get memory_typeKnowledge;

  /// No description provided for @memory_typeBehavior.
  ///
  /// In zh, this message translates to:
  /// **'行为'**
  String get memory_typeBehavior;

  /// No description provided for @memory_typeEvent.
  ///
  /// In zh, this message translates to:
  /// **'事件'**
  String get memory_typeEvent;

  /// No description provided for @memory_typeEmotion.
  ///
  /// In zh, this message translates to:
  /// **'情感'**
  String get memory_typeEmotion;

  /// No description provided for @peerApproval_superseded.
  ///
  /// In zh, this message translates to:
  /// **'被后续审批取代'**
  String get peerApproval_superseded;

  /// No description provided for @peerApproval_allow.
  ///
  /// In zh, this message translates to:
  /// **'允许'**
  String get peerApproval_allow;

  /// No description provided for @peerApproval_deny.
  ///
  /// In zh, this message translates to:
  /// **'拒绝'**
  String get peerApproval_deny;

  /// No description provided for @status_protocolPeer.
  ///
  /// In zh, this message translates to:
  /// **'配对设备'**
  String get status_protocolPeer;

  /// No description provided for @status_custom.
  ///
  /// In zh, this message translates to:
  /// **'自定义'**
  String get status_custom;

  /// No description provided for @home_statusError.
  ///
  /// In zh, this message translates to:
  /// **'错误'**
  String get home_statusError;

  /// No description provided for @addAgent_pairingCodeHelper.
  ///
  /// In zh, this message translates to:
  /// **'Agent 主机运行 `<gateway> enroll` 得到类似 XXX-XXX-XXX 的短码，粘贴到这里即可自动授权本设备。不填写则走上方的「复制公钥 → peers add」手动流程。'**
  String get addAgent_pairingCodeHelper;

  /// No description provided for @storage_title.
  ///
  /// In zh, this message translates to:
  /// **'储物袋'**
  String get storage_title;

  /// No description provided for @storage_subtitle.
  ///
  /// In zh, this message translates to:
  /// **'管理本机快照、附件与产物占用'**
  String get storage_subtitle;

  /// No description provided for @instructionSet_title.
  ///
  /// In zh, this message translates to:
  /// **'指令集'**
  String get instructionSet_title;

  /// No description provided for @instructionSet_subtitle.
  ///
  /// In zh, this message translates to:
  /// **'可复用的任务指令，随时一键执行'**
  String get instructionSet_subtitle;

  /// No description provided for @instructionSet_empty.
  ///
  /// In zh, this message translates to:
  /// **'暂无指令。可以让 Agent 帮忙把任务总结保存成指令。'**
  String get instructionSet_empty;

  /// No description provided for @instructionSet_create.
  ///
  /// In zh, this message translates to:
  /// **'新建指令'**
  String get instructionSet_create;

  /// No description provided for @chat_instructionAdd.
  ///
  /// In zh, this message translates to:
  /// **'新增指令'**
  String get chat_instructionAdd;

  /// No description provided for @chat_instructionCurrentAgent.
  ///
  /// In zh, this message translates to:
  /// **'当前 Agent 的指令'**
  String get chat_instructionCurrentAgent;

  /// No description provided for @chat_instructionOthers.
  ///
  /// In zh, this message translates to:
  /// **'其他指令'**
  String get chat_instructionOthers;

  /// No description provided for @chat_instructionPublic.
  ///
  /// In zh, this message translates to:
  /// **'公共指令'**
  String get chat_instructionPublic;

  /// No description provided for @chat_instructionLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'指令加载失败，请重试'**
  String get chat_instructionLoadFailed;

  /// No description provided for @chat_instructionBodyNotCached.
  ///
  /// In zh, this message translates to:
  /// **'指令正文未缓存，请联网后再试'**
  String get chat_instructionBodyNotCached;

  /// No description provided for @instructionSet_permissionDenied.
  ///
  /// In zh, this message translates to:
  /// **'只读：当前设备无权管理指令集'**
  String get instructionSet_permissionDenied;

  /// No description provided for @instructionSet_syncFailed.
  ///
  /// In zh, this message translates to:
  /// **'离线修改尚未上传：{error}'**
  String instructionSet_syncFailed(String error);

  /// No description provided for @chat_instructionManage.
  ///
  /// In zh, this message translates to:
  /// **'管理全部指令'**
  String get chat_instructionManage;

  /// No description provided for @chat_instructionGroup.
  ///
  /// In zh, this message translates to:
  /// **'指令'**
  String get chat_instructionGroup;

  /// No description provided for @chat_instructionPillHint.
  ///
  /// In zh, this message translates to:
  /// **'补充说明…'**
  String get chat_instructionPillHint;

  /// No description provided for @chat_instructionVariablesRequired.
  ///
  /// In zh, this message translates to:
  /// **'请先填写指令变量'**
  String get chat_instructionVariablesRequired;

  /// No description provided for @instructionSet_builtin.
  ///
  /// In zh, this message translates to:
  /// **'内置'**
  String get instructionSet_builtin;

  /// No description provided for @instructionSet_history.
  ///
  /// In zh, this message translates to:
  /// **'历史版本'**
  String get instructionSet_history;

  /// No description provided for @instructionSet_historyEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无历史版本'**
  String get instructionSet_historyEmpty;

  /// No description provided for @instructionSet_restore.
  ///
  /// In zh, this message translates to:
  /// **'恢复此版本'**
  String get instructionSet_restore;

  /// No description provided for @instructionSet_restored.
  ///
  /// In zh, this message translates to:
  /// **'已恢复版本'**
  String get instructionSet_restored;

  /// No description provided for @instructionSet_saveNewVersion.
  ///
  /// In zh, this message translates to:
  /// **'保存新版本'**
  String get instructionSet_saveNewVersion;

  /// No description provided for @instructionSet_copyContent.
  ///
  /// In zh, this message translates to:
  /// **'复制正文'**
  String get instructionSet_copyContent;

  /// No description provided for @instructionSet_editOriginal.
  ///
  /// In zh, this message translates to:
  /// **'编辑原指令'**
  String get instructionSet_editOriginal;

  /// No description provided for @instructionSet_distill.
  ///
  /// In zh, this message translates to:
  /// **'沉淀为指令'**
  String get instructionSet_distill;

  /// No description provided for @instructionSet_expandInstruction.
  ///
  /// In zh, this message translates to:
  /// **'展开指令正文'**
  String get instructionSet_expandInstruction;

  /// No description provided for @instructionSet_collapseInstruction.
  ///
  /// In zh, this message translates to:
  /// **'收起指令正文'**
  String get instructionSet_collapseInstruction;

  /// No description provided for @storage_settingsEntrySub.
  ///
  /// In zh, this message translates to:
  /// **'用量、回收站、快照与恢复'**
  String get storage_settingsEntrySub;

  /// No description provided for @instructionSet_nameLabel.
  ///
  /// In zh, this message translates to:
  /// **'指令名称'**
  String get instructionSet_nameLabel;

  /// No description provided for @instructionSet_descLabel.
  ///
  /// In zh, this message translates to:
  /// **'指令描述（可选）'**
  String get instructionSet_descLabel;

  /// No description provided for @instructionSet_contentLabel.
  ///
  /// In zh, this message translates to:
  /// **'指令内容'**
  String get instructionSet_contentLabel;

  /// No description provided for @instructionSet_ownerLabel.
  ///
  /// In zh, this message translates to:
  /// **'指定 Agent（可选）'**
  String get instructionSet_ownerLabel;

  /// No description provided for @instructionSet_ownerHint.
  ///
  /// In zh, this message translates to:
  /// **'不指定 Agent 时为公共指令，所有 Agent 都能看到并执行；指定后只有该 Agent 可见。'**
  String get instructionSet_ownerHint;

  /// No description provided for @instructionSet_public.
  ///
  /// In zh, this message translates to:
  /// **'公共（所有 Agent）'**
  String get instructionSet_public;

  /// No description provided for @instructionSet_publicShort.
  ///
  /// In zh, this message translates to:
  /// **'公共'**
  String get instructionSet_publicShort;

  /// No description provided for @instructionSet_updatedLabel.
  ///
  /// In zh, this message translates to:
  /// **'更新于'**
  String get instructionSet_updatedLabel;

  /// No description provided for @instructionSet_run.
  ///
  /// In zh, this message translates to:
  /// **'执行'**
  String get instructionSet_run;

  /// No description provided for @instructionSet_runHint.
  ///
  /// In zh, this message translates to:
  /// **'将打开与指定 Agent 的会话，并预填指令内容；公共指令在当前会话或惜宝处执行。'**
  String get instructionSet_runHint;

  /// No description provided for @instructionSet_createHint.
  ///
  /// In zh, this message translates to:
  /// **'不指定 Agent 时所有 Agent 都能使用；指定后只有该 Agent 可见。'**
  String get instructionSet_createHint;

  /// No description provided for @instructionSet_deleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除指令'**
  String get instructionSet_deleteTitle;

  /// No description provided for @instructionSet_deleteBody.
  ///
  /// In zh, this message translates to:
  /// **'确定删除「{name}」吗？删除后不可恢复。'**
  String instructionSet_deleteBody(String name);

  /// No description provided for @instructionSet_nameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入指令名称'**
  String get instructionSet_nameRequired;

  /// No description provided for @instructionSet_contentRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入指令内容'**
  String get instructionSet_contentRequired;

  /// No description provided for @instructionSet_saved.
  ///
  /// In zh, this message translates to:
  /// **'已保存指令「{name}」'**
  String instructionSet_saved(String name);

  /// No description provided for @instructionSet_deleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除指令「{name}」'**
  String instructionSet_deleted(String name);

  /// No description provided for @instructionSet_pickHint.
  ///
  /// In zh, this message translates to:
  /// **'选择一条指令，或新建'**
  String get instructionSet_pickHint;

  /// No description provided for @instructionSet_noMatch.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的指令'**
  String get instructionSet_noMatch;

  /// No description provided for @instructionSet_fillCurrent.
  ///
  /// In zh, this message translates to:
  /// **'填入当前对话'**
  String get instructionSet_fillCurrent;

  /// No description provided for @instructionSet_fillCurrentHint.
  ///
  /// In zh, this message translates to:
  /// **'这条指令属于 {owner}。在此对话中使用时，会发给当前会话。'**
  String instructionSet_fillCurrentHint(String owner);

  /// No description provided for @instructionSet_fillCurrentPublicHint.
  ///
  /// In zh, this message translates to:
  /// **'公共指令可在任意对话中使用，会发给当前会话。'**
  String get instructionSet_fillCurrentPublicHint;

  /// No description provided for @instructionSet_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败：{error}'**
  String instructionSet_saveFailed(String error);

  /// No description provided for @jadeSlip_title.
  ///
  /// In zh, this message translates to:
  /// **'玉简'**
  String get jadeSlip_title;

  /// No description provided for @jadeSlip_entryHint.
  ///
  /// In zh, this message translates to:
  /// **'记下待办，交给 Agent 去办'**
  String get jadeSlip_entryHint;

  /// No description provided for @jadeSlip_empty.
  ///
  /// In zh, this message translates to:
  /// **'玉简还是空的。写下想做的事，打开后可以交给 Agent 执行。'**
  String get jadeSlip_empty;

  /// No description provided for @jadeSlip_create.
  ///
  /// In zh, this message translates to:
  /// **'新玉简'**
  String get jadeSlip_create;

  /// No description provided for @jadeSlip_untitled.
  ///
  /// In zh, this message translates to:
  /// **'未题玉简'**
  String get jadeSlip_untitled;

  /// No description provided for @jadeSlip_captureHint.
  ///
  /// In zh, this message translates to:
  /// **'记下一条待办…'**
  String get jadeSlip_captureHint;

  /// No description provided for @jadeSlip_pickHint.
  ///
  /// In zh, this message translates to:
  /// **'从左侧选一条玉简，或点 + 新建'**
  String get jadeSlip_pickHint;

  /// No description provided for @jadeSlip_filterOpen.
  ///
  /// In zh, this message translates to:
  /// **'未完成'**
  String get jadeSlip_filterOpen;

  /// No description provided for @jadeSlip_filterDoing.
  ///
  /// In zh, this message translates to:
  /// **'进行中'**
  String get jadeSlip_filterDoing;

  /// No description provided for @jadeSlip_filterDone.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get jadeSlip_filterDone;

  /// No description provided for @jadeSlip_filterAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get jadeSlip_filterAll;

  /// No description provided for @jadeSlip_filter.
  ///
  /// In zh, this message translates to:
  /// **'筛选'**
  String get jadeSlip_filter;

  /// No description provided for @jadeSlip_progress.
  ///
  /// In zh, this message translates to:
  /// **'{done}/{total} 已完成'**
  String jadeSlip_progress(int done, int total);

  /// No description provided for @jadeSlip_run.
  ///
  /// In zh, this message translates to:
  /// **'执行'**
  String get jadeSlip_run;

  /// No description provided for @jadeSlip_copyInfo.
  ///
  /// In zh, this message translates to:
  /// **'复制玉简信息'**
  String get jadeSlip_copyInfo;

  /// No description provided for @jadeSlip_copyFullInfo.
  ///
  /// In zh, this message translates to:
  /// **'复制完整信息（排查 / 执行）'**
  String get jadeSlip_copyFullInfo;

  /// No description provided for @jadeSlip_copyRawJson.
  ///
  /// In zh, this message translates to:
  /// **'复制 JSON（当前屏幕）'**
  String get jadeSlip_copyRawJson;

  /// No description provided for @jadeSlip_copied.
  ///
  /// In zh, this message translates to:
  /// **'玉简信息已复制到剪贴板'**
  String get jadeSlip_copied;

  /// No description provided for @jadeSlip_copyFailed.
  ///
  /// In zh, this message translates to:
  /// **'复制失败：{error}'**
  String jadeSlip_copyFailed(String error);

  /// No description provided for @jadeSlip_runHint.
  ///
  /// In zh, this message translates to:
  /// **'已交给 Agent，正在会话中按清单执行。'**
  String get jadeSlip_runHint;

  /// No description provided for @jadeSlip_sendFailed.
  ///
  /// In zh, this message translates to:
  /// **'找不到该 Agent，内容已预填到输入框，可手动发送。'**
  String get jadeSlip_sendFailed;

  /// No description provided for @jadeSlip_pickAgent.
  ///
  /// In zh, this message translates to:
  /// **'选择执行的 Agent'**
  String get jadeSlip_pickAgent;

  /// No description provided for @jadeSlip_searchAgent.
  ///
  /// In zh, this message translates to:
  /// **'搜索 Agent'**
  String get jadeSlip_searchAgent;

  /// No description provided for @jadeSlip_deviceLocal.
  ///
  /// In zh, this message translates to:
  /// **'本机'**
  String get jadeSlip_deviceLocal;

  /// No description provided for @jadeSlip_noAgentMatch.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配「{query}」的 Agent'**
  String jadeSlip_noAgentMatch(String query);

  /// No description provided for @jadeSlip_comments.
  ///
  /// In zh, this message translates to:
  /// **'评论'**
  String get jadeSlip_comments;

  /// No description provided for @jadeSlip_commentHint.
  ///
  /// In zh, this message translates to:
  /// **'写条评论…'**
  String get jadeSlip_commentHint;

  /// No description provided for @jadeSlip_commentEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有评论'**
  String get jadeSlip_commentEmpty;

  /// No description provided for @jadeSlip_commentMine.
  ///
  /// In zh, this message translates to:
  /// **'我'**
  String get jadeSlip_commentMine;

  /// No description provided for @jadeSlip_titleHint.
  ///
  /// In zh, this message translates to:
  /// **'标题'**
  String get jadeSlip_titleHint;

  /// No description provided for @jadeSlip_createdAt.
  ///
  /// In zh, this message translates to:
  /// **'创建时间 {time}'**
  String jadeSlip_createdAt(String time);

  /// No description provided for @jadeSlip_updatedAt.
  ///
  /// In zh, this message translates to:
  /// **'最近更新 {time}'**
  String jadeSlip_updatedAt(String time);

  /// No description provided for @jadeSlip_titleRequired.
  ///
  /// In zh, this message translates to:
  /// **'请填写玉简标题'**
  String get jadeSlip_titleRequired;

  /// No description provided for @jadeSlip_checklist.
  ///
  /// In zh, this message translates to:
  /// **'清单'**
  String get jadeSlip_checklist;

  /// No description provided for @jadeSlip_itemHint.
  ///
  /// In zh, this message translates to:
  /// **'添加一项…'**
  String get jadeSlip_itemHint;

  /// No description provided for @jadeSlip_itemAdd.
  ///
  /// In zh, this message translates to:
  /// **'添加清单项'**
  String get jadeSlip_itemAdd;

  /// No description provided for @jadeSlip_noOpenItems.
  ///
  /// In zh, this message translates to:
  /// **'清单已全部完成，没有待办项可以交给 Agent'**
  String get jadeSlip_noOpenItems;

  /// No description provided for @jadeSlip_handOffTitle.
  ///
  /// In zh, this message translates to:
  /// **'执行'**
  String get jadeSlip_handOffTitle;

  /// No description provided for @jadeSlip_handOffAgent.
  ///
  /// In zh, this message translates to:
  /// **'执行 Agent'**
  String get jadeSlip_handOffAgent;

  /// No description provided for @jadeSlip_handOffScope.
  ///
  /// In zh, this message translates to:
  /// **'交给它的内容'**
  String get jadeSlip_handOffScope;

  /// No description provided for @jadeSlip_handOffScopeItem.
  ///
  /// In zh, this message translates to:
  /// **'清单项「{text}」'**
  String jadeSlip_handOffScopeItem(String text);

  /// No description provided for @jadeSlip_handOffScopeNoItems.
  ///
  /// In zh, this message translates to:
  /// **'全部内容（无清单）'**
  String get jadeSlip_handOffScopeNoItems;

  /// No description provided for @jadeSlip_handOffScopeAll.
  ///
  /// In zh, this message translates to:
  /// **'全部 {total} 项'**
  String jadeSlip_handOffScopeAll(int total);

  /// No description provided for @jadeSlip_handOffScopeOpen.
  ///
  /// In zh, this message translates to:
  /// **'待办 {open} 项（共 {total} 项）'**
  String jadeSlip_handOffScopeOpen(int open, int total);

  /// No description provided for @jadeSlip_handOffSession.
  ///
  /// In zh, this message translates to:
  /// **'目标会话'**
  String get jadeSlip_handOffSession;

  /// No description provided for @jadeSlip_sessionCurrent.
  ///
  /// In zh, this message translates to:
  /// **'当前会话'**
  String get jadeSlip_sessionCurrent;

  /// No description provided for @jadeSlip_sessionCurrentHint.
  ///
  /// In zh, this message translates to:
  /// **'该 Agent 最近活跃的会话'**
  String get jadeSlip_sessionCurrentHint;

  /// No description provided for @jadeSlip_sessionFresh.
  ///
  /// In zh, this message translates to:
  /// **'新开会话'**
  String get jadeSlip_sessionFresh;

  /// No description provided for @jadeSlip_sessionFreshHint.
  ///
  /// In zh, this message translates to:
  /// **'新开一条空白会话'**
  String get jadeSlip_sessionFreshHint;

  /// No description provided for @jadeSlip_sessionPick.
  ///
  /// In zh, this message translates to:
  /// **'指定会话'**
  String get jadeSlip_sessionPick;

  /// No description provided for @jadeSlip_sessionPickHint.
  ///
  /// In zh, this message translates to:
  /// **'从该 Agent 的历史会话中选择'**
  String get jadeSlip_sessionPickHint;

  /// No description provided for @jadeSlip_sessionEmpty.
  ///
  /// In zh, this message translates to:
  /// **'该 Agent 还没有历史会话'**
  String get jadeSlip_sessionEmpty;

  /// No description provided for @jadeSlip_sessionNoMessage.
  ///
  /// In zh, this message translates to:
  /// **'空会话'**
  String get jadeSlip_sessionNoMessage;

  /// No description provided for @jadeSlip_sessionCurrentTag.
  ///
  /// In zh, this message translates to:
  /// **'当前'**
  String get jadeSlip_sessionCurrentTag;

  /// No description provided for @jadeSlip_notes.
  ///
  /// In zh, this message translates to:
  /// **'备注'**
  String get jadeSlip_notes;

  /// No description provided for @jadeSlip_contract.
  ///
  /// In zh, this message translates to:
  /// **'给 Agent 的说明'**
  String get jadeSlip_contract;

  /// No description provided for @jadeSlip_contractHint.
  ///
  /// In zh, this message translates to:
  /// **'不写也可以。要交代目标、约束或完成标准时再展开'**
  String get jadeSlip_contractHint;

  /// No description provided for @jadeSlip_goal.
  ///
  /// In zh, this message translates to:
  /// **'目标'**
  String get jadeSlip_goal;

  /// No description provided for @jadeSlip_goalHint.
  ///
  /// In zh, this message translates to:
  /// **'要 Agent 达成的结果'**
  String get jadeSlip_goalHint;

  /// No description provided for @jadeSlip_constraints.
  ///
  /// In zh, this message translates to:
  /// **'约束'**
  String get jadeSlip_constraints;

  /// No description provided for @jadeSlip_constraintsHint.
  ///
  /// In zh, this message translates to:
  /// **'不能做什么、必须遵守什么'**
  String get jadeSlip_constraintsHint;

  /// No description provided for @jadeSlip_doneWhen.
  ///
  /// In zh, this message translates to:
  /// **'完成标准'**
  String get jadeSlip_doneWhen;

  /// No description provided for @jadeSlip_doneWhenHint.
  ///
  /// In zh, this message translates to:
  /// **'怎样算做完'**
  String get jadeSlip_doneWhenHint;

  /// No description provided for @jadeSlip_acceptItem.
  ///
  /// In zh, this message translates to:
  /// **'验收'**
  String get jadeSlip_acceptItem;

  /// No description provided for @jadeSlip_addEvidence.
  ///
  /// In zh, this message translates to:
  /// **'添加证据'**
  String get jadeSlip_addEvidence;

  /// No description provided for @jadeSlip_evidenceHint.
  ///
  /// In zh, this message translates to:
  /// **'pouch:// 或产物地址'**
  String get jadeSlip_evidenceHint;

  /// No description provided for @jadeSlip_activity.
  ///
  /// In zh, this message translates to:
  /// **'动态'**
  String get jadeSlip_activity;

  /// No description provided for @jadeSlip_sourceSession.
  ///
  /// In zh, this message translates to:
  /// **'查看来源会话'**
  String get jadeSlip_sourceSession;

  /// No description provided for @jadeSlip_sourceInstruction.
  ///
  /// In zh, this message translates to:
  /// **'来自指令 {id}'**
  String jadeSlip_sourceInstruction(String id);

  /// No description provided for @jadeSlip_returnItem.
  ///
  /// In zh, this message translates to:
  /// **'退回'**
  String get jadeSlip_returnItem;

  /// No description provided for @jadeSlip_blockItem.
  ///
  /// In zh, this message translates to:
  /// **'标记阻塞'**
  String get jadeSlip_blockItem;

  /// No description provided for @jadeSlip_itemSubmitted.
  ///
  /// In zh, this message translates to:
  /// **'待验收'**
  String get jadeSlip_itemSubmitted;

  /// No description provided for @jadeSlip_itemSession.
  ///
  /// In zh, this message translates to:
  /// **'查看干活会话'**
  String get jadeSlip_itemSession;

  /// No description provided for @jadeSlip_itemBlocked.
  ///
  /// In zh, this message translates to:
  /// **'阻塞：{reason}'**
  String jadeSlip_itemBlocked(String reason);

  /// No description provided for @jadeSlip_parent.
  ///
  /// In zh, this message translates to:
  /// **'父简'**
  String get jadeSlip_parent;

  /// No description provided for @jadeSlip_child.
  ///
  /// In zh, this message translates to:
  /// **'子简'**
  String get jadeSlip_child;

  /// No description provided for @jadeSlip_assignItem.
  ///
  /// In zh, this message translates to:
  /// **'指派给其他 Agent'**
  String get jadeSlip_assignItem;

  /// No description provided for @jadeSlip_splitItem.
  ///
  /// In zh, this message translates to:
  /// **'拆成子简'**
  String get jadeSlip_splitItem;

  /// No description provided for @jadeSlip_openChild.
  ///
  /// In zh, this message translates to:
  /// **'打开子简'**
  String get jadeSlip_openChild;

  /// No description provided for @jadeSlip_unassignItem.
  ///
  /// In zh, this message translates to:
  /// **'取消这项指派'**
  String get jadeSlip_unassignItem;

  /// No description provided for @jadeSlip_itemAssignee.
  ///
  /// In zh, this message translates to:
  /// **'协作：{name}'**
  String jadeSlip_itemAssignee(String name);

  /// No description provided for @jadeSlip_notesHint.
  ///
  /// In zh, this message translates to:
  /// **'补充说明、链接、验收标准…'**
  String get jadeSlip_notesHint;

  /// No description provided for @jadeSlip_attachments.
  ///
  /// In zh, this message translates to:
  /// **'附件'**
  String get jadeSlip_attachments;

  /// No description provided for @jadeSlip_addAttachment.
  ///
  /// In zh, this message translates to:
  /// **'添加附件…'**
  String get jadeSlip_addAttachment;

  /// No description provided for @jadeSlip_attachLocal.
  ///
  /// In zh, this message translates to:
  /// **'本地文件'**
  String get jadeSlip_attachLocal;

  /// No description provided for @jadeSlip_attachStore.
  ///
  /// In zh, this message translates to:
  /// **'储物袋文件'**
  String get jadeSlip_attachStore;

  /// No description provided for @jadeSlip_attachmentCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个附件'**
  String jadeSlip_attachmentCount(int count);

  /// No description provided for @jadeSlip_attachmentFailed.
  ///
  /// In zh, this message translates to:
  /// **'添加附件失败：{error}'**
  String jadeSlip_attachmentFailed(String error);

  /// No description provided for @jadeSlip_dueNone.
  ///
  /// In zh, this message translates to:
  /// **'截止日期'**
  String get jadeSlip_dueNone;

  /// No description provided for @jadeSlip_assigneeNone.
  ///
  /// In zh, this message translates to:
  /// **'指定 Agent'**
  String get jadeSlip_assigneeNone;

  /// No description provided for @jadeSlip_priorityNone.
  ///
  /// In zh, this message translates to:
  /// **'无优先级'**
  String get jadeSlip_priorityNone;

  /// No description provided for @jadeSlip_priorityLow.
  ///
  /// In zh, this message translates to:
  /// **'低'**
  String get jadeSlip_priorityLow;

  /// No description provided for @jadeSlip_priorityMedium.
  ///
  /// In zh, this message translates to:
  /// **'中'**
  String get jadeSlip_priorityMedium;

  /// No description provided for @jadeSlip_priorityHigh.
  ///
  /// In zh, this message translates to:
  /// **'高'**
  String get jadeSlip_priorityHigh;

  /// No description provided for @jadeSlip_deleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除玉简'**
  String get jadeSlip_deleteTitle;

  /// No description provided for @jadeSlip_deleteBody.
  ///
  /// In zh, this message translates to:
  /// **'确定删除「{name}」吗？删除后可从储物袋回收站找回。'**
  String jadeSlip_deleteBody(String name);

  /// No description provided for @jadeSlip_deleteManyBody.
  ///
  /// In zh, this message translates to:
  /// **'确定删除选中的 {count} 条玉简吗？删除后可从储物袋回收站找回。'**
  String jadeSlip_deleteManyBody(int count);

  /// No description provided for @jadeSlip_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败：{error}'**
  String jadeSlip_saveFailed(String error);

  /// No description provided for @storage_snapshotSection.
  ///
  /// In zh, this message translates to:
  /// **'本机快照'**
  String get storage_snapshotSection;

  /// No description provided for @storage_snapshotDesc.
  ///
  /// In zh, this message translates to:
  /// **'加密快照（数据库 + 设备身份）。恢复将全量替换当前数据。'**
  String get storage_snapshotDesc;

  /// No description provided for @storage_snapshotNow.
  ///
  /// In zh, this message translates to:
  /// **'立即快照'**
  String get storage_snapshotNow;

  /// No description provided for @storage_noSnapshots.
  ///
  /// In zh, this message translates to:
  /// **'暂无快照'**
  String get storage_noSnapshots;

  /// No description provided for @storage_restore.
  ///
  /// In zh, this message translates to:
  /// **'恢复'**
  String get storage_restore;

  /// No description provided for @storage_export.
  ///
  /// In zh, this message translates to:
  /// **'导出'**
  String get storage_export;

  /// No description provided for @storage_dangerZone.
  ///
  /// In zh, this message translates to:
  /// **'危险区'**
  String get storage_dangerZone;

  /// No description provided for @storage_exportTree.
  ///
  /// In zh, this message translates to:
  /// **'导出本机存储目录'**
  String get storage_exportTree;

  /// No description provided for @storage_exportTreeTitle.
  ///
  /// In zh, this message translates to:
  /// **'导出本机存储目录'**
  String get storage_exportTreeTitle;

  /// No description provided for @storage_exportTreeDesc.
  ///
  /// In zh, this message translates to:
  /// **'将本机四分区正式文件复制到所选目录（不含未提交暂存）。与单份快照导出不同。'**
  String get storage_exportTreeDesc;

  /// No description provided for @storage_exportTreeHint.
  ///
  /// In zh, this message translates to:
  /// **'导出完整本机 store 目录树（artifacts / files / attachments / backups）。请选择目标文件夹。'**
  String get storage_exportTreeHint;

  /// No description provided for @storage_exportTreeDone.
  ///
  /// In zh, this message translates to:
  /// **'已导出到 {path}（{count} 个文件，{size}）'**
  String storage_exportTreeDone(String path, int count, String size);

  /// No description provided for @storage_exportTreeFailed.
  ///
  /// In zh, this message translates to:
  /// **'导出失败：{error}'**
  String storage_exportTreeFailed(String error);

  /// No description provided for @storage_exportWebdav.
  ///
  /// In zh, this message translates to:
  /// **'导出到 WebDAV'**
  String get storage_exportWebdav;

  /// No description provided for @storage_exportWebdavTitle.
  ///
  /// In zh, this message translates to:
  /// **'导出到 WebDAV'**
  String get storage_exportWebdavTitle;

  /// No description provided for @storage_exportWebdavDesc.
  ///
  /// In zh, this message translates to:
  /// **'将本机四分区正式文件上传到 WebDAV（手动兜底，不占自动路径）。'**
  String get storage_exportWebdavDesc;

  /// No description provided for @storage_exportWebdavHint.
  ///
  /// In zh, this message translates to:
  /// **'输入 WebDAV 根地址与凭据。文件将上传到「前缀/device_id/…」。凭据仅用于本次导出，不会保存。'**
  String get storage_exportWebdavHint;

  /// No description provided for @storage_exportWebdavUrl.
  ///
  /// In zh, this message translates to:
  /// **'服务器 URL'**
  String get storage_exportWebdavUrl;

  /// No description provided for @storage_exportWebdavUser.
  ///
  /// In zh, this message translates to:
  /// **'用户名'**
  String get storage_exportWebdavUser;

  /// No description provided for @storage_exportWebdavPassword.
  ///
  /// In zh, this message translates to:
  /// **'密码'**
  String get storage_exportWebdavPassword;

  /// No description provided for @storage_exportWebdavPrefix.
  ///
  /// In zh, this message translates to:
  /// **'远程目录前缀'**
  String get storage_exportWebdavPrefix;

  /// No description provided for @storage_exportWebdavDone.
  ///
  /// In zh, this message translates to:
  /// **'已上传到 {path}（{count} 个文件，{size}）'**
  String storage_exportWebdavDone(String path, int count, String size);

  /// No description provided for @storage_exportWebdavFailed.
  ///
  /// In zh, this message translates to:
  /// **'WebDAV 导出失败：{error}'**
  String storage_exportWebdavFailed(String error);

  /// No description provided for @storage_wipeSelf.
  ///
  /// In zh, this message translates to:
  /// **'删除本机存储数据'**
  String get storage_wipeSelf;

  /// No description provided for @storage_wipeSelfTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除本机存储数据'**
  String get storage_wipeSelfTitle;

  /// No description provided for @storage_wipeSelfDesc.
  ///
  /// In zh, this message translates to:
  /// **'清空本机四分区正式文件与暂存（不删回收站、数据库与设备身份）。建议先导出。'**
  String get storage_wipeSelfDesc;

  /// No description provided for @storage_wipeSelfConfirm.
  ///
  /// In zh, this message translates to:
  /// **'此操作不可从回收站还原。请输入 DELETE 确认。'**
  String get storage_wipeSelfConfirm;

  /// No description provided for @storage_wipeSelfTypeHint.
  ///
  /// In zh, this message translates to:
  /// **'输入 DELETE'**
  String get storage_wipeSelfTypeHint;

  /// No description provided for @storage_wipeSelfDone.
  ///
  /// In zh, this message translates to:
  /// **'已清空本机存储（释放 {size}）'**
  String storage_wipeSelfDone(String size);

  /// No description provided for @storage_wipeSelfFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败：{error}'**
  String storage_wipeSelfFailed(String error);

  /// No description provided for @storage_clearAllData.
  ///
  /// In zh, this message translates to:
  /// **'清除所有应用数据'**
  String get storage_clearAllData;

  /// No description provided for @storage_clearAllDataSub.
  ///
  /// In zh, this message translates to:
  /// **'删除聊天、Agent、记忆与储物袋文件。建议先创建并导出快照。'**
  String get storage_clearAllDataSub;

  /// No description provided for @storage_clearAllDataContent.
  ///
  /// In zh, this message translates to:
  /// **'这将删除：\n\n• 所有 Agent 配置与聊天记录\n• 用户档案与 Agent 记忆\n• 储物袋中的本机文件与快照\n\n不会删除应用锁密码与设备身份。\n\n此操作不可恢复。请输入 DELETE 确认。'**
  String get storage_clearAllDataContent;

  /// No description provided for @storage_clearAllDataSuccess.
  ///
  /// In zh, this message translates to:
  /// **'所有应用数据已清除'**
  String get storage_clearAllDataSuccess;

  /// No description provided for @storage_clearAllDataFailed.
  ///
  /// In zh, this message translates to:
  /// **'清除数据失败：{error}'**
  String storage_clearAllDataFailed(String error);

  /// No description provided for @storage_browseFiles.
  ///
  /// In zh, this message translates to:
  /// **'浏览文件'**
  String get storage_browseFiles;

  /// No description provided for @storage_browserTitle.
  ///
  /// In zh, this message translates to:
  /// **'存储文件'**
  String get storage_browserTitle;

  /// No description provided for @storage_browserHint.
  ///
  /// In zh, this message translates to:
  /// **'浏览本机 store 正式文件（删除后进入回收站）。多设备镜像请在同步节点管理。'**
  String get storage_browserHint;

  /// No description provided for @storage_browserDevice.
  ///
  /// In zh, this message translates to:
  /// **'设备'**
  String get storage_browserDevice;

  /// No description provided for @storage_browserPrefix.
  ///
  /// In zh, this message translates to:
  /// **'路径前缀'**
  String get storage_browserPrefix;

  /// No description provided for @storage_browserPrefixHint.
  ///
  /// In zh, this message translates to:
  /// **'例如 docs/ 或 task/'**
  String get storage_browserPrefixHint;

  /// No description provided for @storage_browserEmpty.
  ///
  /// In zh, this message translates to:
  /// **'该分区暂无文件'**
  String get storage_browserEmpty;

  /// No description provided for @storage_browserHome.
  ///
  /// In zh, this message translates to:
  /// **'首页'**
  String get storage_browserHome;

  /// No description provided for @storage_browserTabFlat.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get storage_browserTabFlat;

  /// No description provided for @storage_browserTabSpace.
  ///
  /// In zh, this message translates to:
  /// **'空间'**
  String get storage_browserTabSpace;

  /// No description provided for @storage_browserTabRecent.
  ///
  /// In zh, this message translates to:
  /// **'最近'**
  String get storage_browserTabRecent;

  /// No description provided for @storage_browserTabMine.
  ///
  /// In zh, this message translates to:
  /// **'我的'**
  String get storage_browserTabMine;

  /// No description provided for @storage_spaceRecent.
  ///
  /// In zh, this message translates to:
  /// **'最近'**
  String get storage_spaceRecent;

  /// No description provided for @storage_recentTitle.
  ///
  /// In zh, this message translates to:
  /// **'最近文件'**
  String get storage_recentTitle;

  /// No description provided for @storage_recentViewAll.
  ///
  /// In zh, this message translates to:
  /// **'查看全部'**
  String get storage_recentViewAll;

  /// No description provided for @storage_recentEmpty.
  ///
  /// In zh, this message translates to:
  /// **'最近还没有文件'**
  String get storage_recentEmpty;

  /// No description provided for @storage_filesAllFiles.
  ///
  /// In zh, this message translates to:
  /// **'全部文件'**
  String get storage_filesAllFiles;

  /// No description provided for @storage_filesFolders.
  ///
  /// In zh, this message translates to:
  /// **'文件夹'**
  String get storage_filesFolders;

  /// No description provided for @storage_filesSummary.
  ///
  /// In zh, this message translates to:
  /// **'{folders} 个文件夹 · {files} 个文件'**
  String storage_filesSummary(int folders, int files);

  /// No description provided for @storage_sortBy.
  ///
  /// In zh, this message translates to:
  /// **'排序'**
  String get storage_sortBy;

  /// No description provided for @storage_sortName.
  ///
  /// In zh, this message translates to:
  /// **'名称'**
  String get storage_sortName;

  /// No description provided for @storage_sortModified.
  ///
  /// In zh, this message translates to:
  /// **'修改时间'**
  String get storage_sortModified;

  /// No description provided for @storage_sortSize.
  ///
  /// In zh, this message translates to:
  /// **'大小'**
  String get storage_sortSize;

  /// No description provided for @storage_folderChat.
  ///
  /// In zh, this message translates to:
  /// **'聊天附件'**
  String get storage_folderChat;

  /// No description provided for @storage_folderGeneral.
  ///
  /// In zh, this message translates to:
  /// **'通用'**
  String get storage_folderGeneral;

  /// No description provided for @storage_folderImported.
  ///
  /// In zh, this message translates to:
  /// **'导入'**
  String get storage_folderImported;

  /// No description provided for @storage_folderImportedArtifacts.
  ///
  /// In zh, this message translates to:
  /// **'导入产物'**
  String get storage_folderImportedArtifacts;

  /// No description provided for @storage_folderImportedAttachments.
  ///
  /// In zh, this message translates to:
  /// **'导入附件'**
  String get storage_folderImportedAttachments;

  /// No description provided for @storage_folderUploads.
  ///
  /// In zh, this message translates to:
  /// **'我上传的'**
  String get storage_folderUploads;

  /// No description provided for @storage_continueTitle.
  ///
  /// In zh, this message translates to:
  /// **'接着打开'**
  String get storage_continueTitle;

  /// No description provided for @storage_spaceWorkspaces.
  ///
  /// In zh, this message translates to:
  /// **'工作区'**
  String get storage_spaceWorkspaces;

  /// No description provided for @storage_categoryMine.
  ///
  /// In zh, this message translates to:
  /// **'我的'**
  String get storage_categoryMine;

  /// No description provided for @storage_categoryAgents.
  ///
  /// In zh, this message translates to:
  /// **'智能体'**
  String get storage_categoryAgents;

  /// No description provided for @storage_categoryManage.
  ///
  /// In zh, this message translates to:
  /// **'管理'**
  String get storage_categoryManage;

  /// No description provided for @storage_spaceRuntime.
  ///
  /// In zh, this message translates to:
  /// **'运行时'**
  String get storage_spaceRuntime;

  /// No description provided for @storage_runtimeAttachments.
  ///
  /// In zh, this message translates to:
  /// **'附件'**
  String get storage_runtimeAttachments;

  /// No description provided for @storage_runtimeSessions.
  ///
  /// In zh, this message translates to:
  /// **'会话'**
  String get storage_runtimeSessions;

  /// No description provided for @storage_runtimeEmptyArtifacts.
  ///
  /// In zh, this message translates to:
  /// **'还没有产物'**
  String get storage_runtimeEmptyArtifacts;

  /// No description provided for @storage_runtimeEmptyAttachments.
  ///
  /// In zh, this message translates to:
  /// **'还没有附件'**
  String get storage_runtimeEmptyAttachments;

  /// No description provided for @storage_spaceFiles.
  ///
  /// In zh, this message translates to:
  /// **'文件'**
  String get storage_spaceFiles;

  /// No description provided for @storage_spacePublic.
  ///
  /// In zh, this message translates to:
  /// **'公开'**
  String get storage_spacePublic;

  /// No description provided for @storage_spaceCognition.
  ///
  /// In zh, this message translates to:
  /// **'认知'**
  String get storage_spaceCognition;

  /// No description provided for @storage_spaceArtifacts.
  ///
  /// In zh, this message translates to:
  /// **'产物'**
  String get storage_spaceArtifacts;

  /// No description provided for @storage_spaceAdvanced.
  ///
  /// In zh, this message translates to:
  /// **'高级'**
  String get storage_spaceAdvanced;

  /// No description provided for @storage_spaceTools.
  ///
  /// In zh, this message translates to:
  /// **'工具'**
  String get storage_spaceTools;

  /// No description provided for @storage_spaceToolsHint.
  ///
  /// In zh, this message translates to:
  /// **'App 与各智能体的 MCP、规则和技能'**
  String get storage_spaceToolsHint;

  /// No description provided for @agentBag_runtimeHint.
  ///
  /// In zh, this message translates to:
  /// **'产物、附件与会话'**
  String get agentBag_runtimeHint;

  /// No description provided for @agentBag_title.
  ///
  /// In zh, this message translates to:
  /// **'{name} · 储物袋'**
  String agentBag_title(String name);

  /// No description provided for @agentBag_cognitionHint.
  ///
  /// In zh, this message translates to:
  /// **'Soul 与结构化记忆'**
  String get agentBag_cognitionHint;

  /// No description provided for @agentBag_toolsHint.
  ///
  /// In zh, this message translates to:
  /// **'这个智能体自己的 MCP、规则和技能'**
  String get agentBag_toolsHint;

  /// No description provided for @agentBag_workspaceEmpty.
  ///
  /// In zh, this message translates to:
  /// **'尚未挂载'**
  String get agentBag_workspaceEmpty;

  /// No description provided for @agentBag_legacyMemory.
  ///
  /// In zh, this message translates to:
  /// **'旧认知'**
  String get agentBag_legacyMemory;

  /// No description provided for @agentBag_legacyMemoryHint.
  ///
  /// In zh, this message translates to:
  /// **'迁移前的记忆，只读'**
  String get agentBag_legacyMemoryHint;

  /// No description provided for @storage_toolsFolderMcp.
  ///
  /// In zh, this message translates to:
  /// **'MCP'**
  String get storage_toolsFolderMcp;

  /// No description provided for @storage_toolsFolderRules.
  ///
  /// In zh, this message translates to:
  /// **'规则'**
  String get storage_toolsFolderRules;

  /// No description provided for @storage_toolsFolderSkills.
  ///
  /// In zh, this message translates to:
  /// **'技能'**
  String get storage_toolsFolderSkills;

  /// No description provided for @storage_toolsFolderAgents.
  ///
  /// In zh, this message translates to:
  /// **'智能体'**
  String get storage_toolsFolderAgents;

  /// No description provided for @storage_browserLastAccessed.
  ///
  /// In zh, this message translates to:
  /// **'最近访问于 {time}'**
  String storage_browserLastAccessed(String time);

  /// No description provided for @storage_browserLastModified.
  ///
  /// In zh, this message translates to:
  /// **'最近修改于 {time}'**
  String storage_browserLastModified(String time);

  /// No description provided for @storage_browserFolderEmpty.
  ///
  /// In zh, this message translates to:
  /// **'这里还没有任何文件'**
  String get storage_browserFolderEmpty;

  /// No description provided for @storage_browserNewFolder.
  ///
  /// In zh, this message translates to:
  /// **'新建文件夹'**
  String get storage_browserNewFolder;

  /// No description provided for @storage_browserCreate.
  ///
  /// In zh, this message translates to:
  /// **'新建'**
  String get storage_browserCreate;

  /// No description provided for @storage_browserUploadLocal.
  ///
  /// In zh, this message translates to:
  /// **'上传本地文件'**
  String get storage_browserUploadLocal;

  /// No description provided for @storage_browserNewDocument.
  ///
  /// In zh, this message translates to:
  /// **'新建文档'**
  String get storage_browserNewDocument;

  /// No description provided for @storage_browserNewSpreadsheet.
  ///
  /// In zh, this message translates to:
  /// **'新建表格'**
  String get storage_browserNewSpreadsheet;

  /// No description provided for @storage_browserNewFolderHint.
  ///
  /// In zh, this message translates to:
  /// **'文件夹名称'**
  String get storage_browserNewFolderHint;

  /// No description provided for @storage_browserNewFolderFailed.
  ///
  /// In zh, this message translates to:
  /// **'创建文件夹失败：{error}'**
  String storage_browserNewFolderFailed(Object error);

  /// No description provided for @storage_browserUploadFailed.
  ///
  /// In zh, this message translates to:
  /// **'上传失败：{error}'**
  String storage_browserUploadFailed(Object error);

  /// No description provided for @storage_browserUploadDone.
  ///
  /// In zh, this message translates to:
  /// **'已上传 {name}'**
  String storage_browserUploadDone(String name);

  /// No description provided for @storage_browserNewFileFailed.
  ///
  /// In zh, this message translates to:
  /// **'创建失败：{error}'**
  String storage_browserNewFileFailed(Object error);

  /// No description provided for @storage_browserCount.
  ///
  /// In zh, this message translates to:
  /// **'显示 {count} 个文件'**
  String storage_browserCount(int count);

  /// No description provided for @storage_browserLoadMore.
  ///
  /// In zh, this message translates to:
  /// **'加载更多'**
  String get storage_browserLoadMore;

  /// No description provided for @storage_browserRefresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新'**
  String get storage_browserRefresh;

  /// No description provided for @storage_browserPreview.
  ///
  /// In zh, this message translates to:
  /// **'预览'**
  String get storage_browserPreview;

  /// No description provided for @storage_browserEdit.
  ///
  /// In zh, this message translates to:
  /// **'编辑内容'**
  String get storage_browserEdit;

  /// No description provided for @storage_browserSaved.
  ///
  /// In zh, this message translates to:
  /// **'已保存'**
  String get storage_browserSaved;

  /// No description provided for @storage_browserSaveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败：{error}'**
  String storage_browserSaveFailed(String error);

  /// No description provided for @storage_browserNotText.
  ///
  /// In zh, this message translates to:
  /// **'这个文件不是可编辑的文本文件'**
  String get storage_browserNotText;

  /// No description provided for @storage_browserTooLarge.
  ///
  /// In zh, this message translates to:
  /// **'文件超过 1 MB，暂不支持在线编辑'**
  String get storage_browserTooLarge;

  /// No description provided for @storage_browserRename.
  ///
  /// In zh, this message translates to:
  /// **'重命名'**
  String get storage_browserRename;

  /// No description provided for @storage_browserRenameTitle.
  ///
  /// In zh, this message translates to:
  /// **'重命名文件'**
  String get storage_browserRenameTitle;

  /// No description provided for @storage_browserFileNameHint.
  ///
  /// In zh, this message translates to:
  /// **'文件名'**
  String get storage_browserFileNameHint;

  /// No description provided for @storage_browserRenamed.
  ///
  /// In zh, this message translates to:
  /// **'已重命名为 {name}'**
  String storage_browserRenamed(String name);

  /// No description provided for @storage_browserRenameFailed.
  ///
  /// In zh, this message translates to:
  /// **'重命名失败：{error}'**
  String storage_browserRenameFailed(String error);

  /// No description provided for @storage_browserCopyPath.
  ///
  /// In zh, this message translates to:
  /// **'复制路径'**
  String get storage_browserCopyPath;

  /// No description provided for @storage_browserShareLink.
  ///
  /// In zh, this message translates to:
  /// **'分享链接'**
  String get storage_browserShareLink;

  /// No description provided for @storage_browserPathCopied.
  ///
  /// In zh, this message translates to:
  /// **'路径已复制'**
  String get storage_browserPathCopied;

  /// No description provided for @storage_browserLinkCopied.
  ///
  /// In zh, this message translates to:
  /// **'分享链接已复制'**
  String get storage_browserLinkCopied;

  /// No description provided for @storage_browserReveal.
  ///
  /// In zh, this message translates to:
  /// **'在储物袋中显示'**
  String get storage_browserReveal;

  /// No description provided for @storage_browserMembersFolder.
  ///
  /// In zh, this message translates to:
  /// **'成员储物袋'**
  String get storage_browserMembersFolder;

  /// No description provided for @storage_browserGroupMemberBag.
  ///
  /// In zh, this message translates to:
  /// **'{name} 的群储物袋'**
  String storage_browserGroupMemberBag(String name);

  /// No description provided for @storage_browserExport.
  ///
  /// In zh, this message translates to:
  /// **'导出到…'**
  String get storage_browserExport;

  /// No description provided for @storage_browserExportDone.
  ///
  /// In zh, this message translates to:
  /// **'已导出到 {path}'**
  String storage_browserExportDone(String path);

  /// No description provided for @storage_browserExportFailed.
  ///
  /// In zh, this message translates to:
  /// **'导出失败：{error}'**
  String storage_browserExportFailed(String error);

  /// No description provided for @storage_browserExportConfirmLarge.
  ///
  /// In zh, this message translates to:
  /// **'「{name}」约 {size}。导出将复制到所选目录，是否继续？'**
  String storage_browserExportConfirmLarge(String name, String size);

  /// No description provided for @storage_browserDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get storage_browserDelete;

  /// No description provided for @storage_browserDeleteTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除文件'**
  String get storage_browserDeleteTitle;

  /// No description provided for @storage_browserDeleteConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将删除 {path} 并移入回收站。确认？'**
  String storage_browserDeleteConfirm(String path);

  /// No description provided for @storage_browserDeleted.
  ///
  /// In zh, this message translates to:
  /// **'已删除 {path}'**
  String storage_browserDeleted(String path);

  /// No description provided for @storage_browserDeleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败：{error}'**
  String storage_browserDeleteFailed(String error);

  /// No description provided for @storage_browserDeleteDenied.
  ///
  /// In zh, this message translates to:
  /// **'无权删除他端文件（仅 master 本机）'**
  String get storage_browserDeleteDenied;

  /// No description provided for @storage_browserVersions.
  ///
  /// In zh, this message translates to:
  /// **'版本'**
  String get storage_browserVersions;

  /// No description provided for @storage_browserManifest.
  ///
  /// In zh, this message translates to:
  /// **'血缘'**
  String get storage_browserManifest;

  /// No description provided for @storage_browserVersionsTitle.
  ///
  /// In zh, this message translates to:
  /// **'版本历史'**
  String get storage_browserVersionsTitle;

  /// No description provided for @storage_browserVersionsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无版本记录（覆盖写入后才会产生）'**
  String get storage_browserVersionsEmpty;

  /// No description provided for @storage_browserVersionsFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载版本失败：{error}'**
  String storage_browserVersionsFailed(String error);

  /// No description provided for @storage_browserManifestTitle.
  ///
  /// In zh, this message translates to:
  /// **'任务血缘'**
  String get storage_browserManifestTitle;

  /// No description provided for @storage_browserManifestEmpty.
  ///
  /// In zh, this message translates to:
  /// **'无血缘信息'**
  String get storage_browserManifestEmpty;

  /// No description provided for @storage_browserManifestFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载血缘失败：{error}'**
  String storage_browserManifestFailed(String error);

  /// No description provided for @storage_browserSearchTitle.
  ///
  /// In zh, this message translates to:
  /// **'搜索产物'**
  String get storage_browserSearchTitle;

  /// No description provided for @storage_browserSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'关键词'**
  String get storage_browserSearchHint;

  /// No description provided for @storage_browserSearchEmpty.
  ///
  /// In zh, this message translates to:
  /// **'无匹配结果'**
  String get storage_browserSearchEmpty;

  /// No description provided for @storage_browserSearchFailed.
  ///
  /// In zh, this message translates to:
  /// **'搜索失败：{error}'**
  String storage_browserSearchFailed(String error);

  /// No description provided for @storage_browserSearchSemantic.
  ///
  /// In zh, this message translates to:
  /// **'语义'**
  String get storage_browserSearchSemantic;

  /// No description provided for @storage_browserSearchKeyword.
  ///
  /// In zh, this message translates to:
  /// **'关键词'**
  String get storage_browserSearchKeyword;

  /// No description provided for @storage_browserSearchDegraded.
  ///
  /// In zh, this message translates to:
  /// **'已降级为关键词检索'**
  String get storage_browserSearchDegraded;

  /// No description provided for @storage_browserNeedMaster.
  ///
  /// In zh, this message translates to:
  /// **'请先连接 NAS/节点作为 master'**
  String get storage_browserNeedMaster;

  /// No description provided for @storage_deviceOffline.
  ///
  /// In zh, this message translates to:
  /// **'设备未连接，无法查看'**
  String get storage_deviceOffline;

  /// No description provided for @storage_fileKindImage.
  ///
  /// In zh, this message translates to:
  /// **'图片'**
  String get storage_fileKindImage;

  /// No description provided for @storage_fileKindAudio.
  ///
  /// In zh, this message translates to:
  /// **'音频'**
  String get storage_fileKindAudio;

  /// No description provided for @storage_fileKindVideo.
  ///
  /// In zh, this message translates to:
  /// **'视频'**
  String get storage_fileKindVideo;

  /// No description provided for @storage_fileKindPdf.
  ///
  /// In zh, this message translates to:
  /// **'PDF'**
  String get storage_fileKindPdf;

  /// No description provided for @storage_fileKindDocument.
  ///
  /// In zh, this message translates to:
  /// **'文档'**
  String get storage_fileKindDocument;

  /// No description provided for @storage_fileKindSpreadsheet.
  ///
  /// In zh, this message translates to:
  /// **'表格'**
  String get storage_fileKindSpreadsheet;

  /// No description provided for @storage_fileKindPresentation.
  ///
  /// In zh, this message translates to:
  /// **'演示文稿'**
  String get storage_fileKindPresentation;

  /// No description provided for @storage_fileKindText.
  ///
  /// In zh, this message translates to:
  /// **'文本'**
  String get storage_fileKindText;

  /// No description provided for @storage_fileKindArchive.
  ///
  /// In zh, this message translates to:
  /// **'压缩包'**
  String get storage_fileKindArchive;

  /// No description provided for @storage_fileKindFile.
  ///
  /// In zh, this message translates to:
  /// **'文件'**
  String get storage_fileKindFile;

  /// No description provided for @storage_chatAttachmentLabel.
  ///
  /// In zh, this message translates to:
  /// **'聊天{kind} · {hash}'**
  String storage_chatAttachmentLabel(String kind, String hash);

  /// No description provided for @storage_fileSoul.
  ///
  /// In zh, this message translates to:
  /// **'灵魂设定'**
  String get storage_fileSoul;

  /// No description provided for @storage_fileMemory.
  ///
  /// In zh, this message translates to:
  /// **'长期记忆'**
  String get storage_fileMemory;

  /// No description provided for @storage_fileWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'工作区说明'**
  String get storage_fileWorkspace;

  /// No description provided for @storage_fileContextManifest.
  ///
  /// In zh, this message translates to:
  /// **'上下文清单'**
  String get storage_fileContextManifest;

  /// No description provided for @storage_fileGroupWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'群工作区元数据'**
  String get storage_fileGroupWorkspace;

  /// No description provided for @storage_fileSessionRecord.
  ///
  /// In zh, this message translates to:
  /// **'会话记录'**
  String get storage_fileSessionRecord;

  /// No description provided for @storage_fileSessionArchive.
  ///
  /// In zh, this message translates to:
  /// **'会话归档'**
  String get storage_fileSessionArchive;

  /// No description provided for @storage_fileDispatch.
  ///
  /// In zh, this message translates to:
  /// **'任务分派'**
  String get storage_fileDispatch;

  /// No description provided for @storage_fileOrchestrationState.
  ///
  /// In zh, this message translates to:
  /// **'编排状态'**
  String get storage_fileOrchestrationState;

  /// No description provided for @storage_recentHideInternal.
  ///
  /// In zh, this message translates to:
  /// **'隐藏内部文件'**
  String get storage_recentHideInternal;

  /// No description provided for @storage_recentAllHidden.
  ///
  /// In zh, this message translates to:
  /// **'最近均为内部文件，已隐藏。关闭上方开关即可查看。'**
  String get storage_recentAllHidden;

  /// No description provided for @storage_alertHandoffs.
  ///
  /// In zh, this message translates to:
  /// **'有 {count} 条交接通知'**
  String storage_alertHandoffs(int count);

  /// No description provided for @storage_handoffTitle.
  ///
  /// In zh, this message translates to:
  /// **'交接通知'**
  String get storage_handoffTitle;

  /// No description provided for @storage_handoffEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无交接通知'**
  String get storage_handoffEmpty;

  /// No description provided for @storage_handoffClear.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get storage_handoffClear;

  /// No description provided for @storage_agentsAdmin.
  ///
  /// In zh, this message translates to:
  /// **'节点 Admin（Agents）'**
  String get storage_agentsAdmin;

  /// No description provided for @storage_agentsAdminHint.
  ///
  /// In zh, this message translates to:
  /// **'在浏览器管理 agent 身份与配额'**
  String get storage_agentsAdminHint;

  /// No description provided for @storage_agentsAdminMissing.
  ///
  /// In zh, this message translates to:
  /// **'未发现可用节点地址'**
  String get storage_agentsAdminMissing;

  /// No description provided for @storage_mirroredDevices.
  ///
  /// In zh, this message translates to:
  /// **'他端镜像目录'**
  String get storage_mirroredDevices;

  /// No description provided for @storage_purgeDevice.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get storage_purgeDevice;

  /// No description provided for @storage_purgeDeviceTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除旧设备镜像'**
  String get storage_purgeDeviceTitle;

  /// No description provided for @storage_purgeDeviceConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将永久删除 master 上设备 {deviceId} 的镜像目录（约 {size}），不可从回收站还原。确认继续？'**
  String storage_purgeDeviceConfirm(String deviceId, String size);

  /// No description provided for @storage_purgeDeviceDone.
  ///
  /// In zh, this message translates to:
  /// **'已删除 {deviceId}（释放 {size}）'**
  String storage_purgeDeviceDone(String deviceId, String size);

  /// No description provided for @storage_purgeDeviceFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败：{error}'**
  String storage_purgeDeviceFailed(String error);

  /// No description provided for @storage_purgeDeviceMasterOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅 master 本机可删除他端镜像'**
  String get storage_purgeDeviceMasterOnly;

  /// No description provided for @storage_passwordTitle.
  ///
  /// In zh, this message translates to:
  /// **'输入主密码'**
  String get storage_passwordTitle;

  /// No description provided for @storage_passwordHint.
  ///
  /// In zh, this message translates to:
  /// **'快照以主密码派生密钥加密。'**
  String get storage_passwordHint;

  /// No description provided for @storage_passwordWrong.
  ///
  /// In zh, this message translates to:
  /// **'密码错误'**
  String get storage_passwordWrong;

  /// No description provided for @storage_snapshotDone.
  ///
  /// In zh, this message translates to:
  /// **'快照已生成'**
  String get storage_snapshotDone;

  /// No description provided for @storage_snapshotFailed.
  ///
  /// In zh, this message translates to:
  /// **'快照失败：{error}'**
  String storage_snapshotFailed(String error);

  /// No description provided for @storage_restoreTitle.
  ///
  /// In zh, this message translates to:
  /// **'恢复快照'**
  String get storage_restoreTitle;

  /// No description provided for @storage_restoreWarning.
  ///
  /// In zh, this message translates to:
  /// **'恢复是全量替换、不合并。当前数据会先自动做一次安全快照，然后被所选快照整体替换。恢复后需要重启 App。'**
  String get storage_restoreWarning;

  /// No description provided for @storage_restoreConfirm.
  ///
  /// In zh, this message translates to:
  /// **'替换并恢复'**
  String get storage_restoreConfirm;

  /// No description provided for @storage_restoreDone.
  ///
  /// In zh, this message translates to:
  /// **'恢复完成，请重启 App。'**
  String get storage_restoreDone;

  /// No description provided for @storage_restoreFailed.
  ///
  /// In zh, this message translates to:
  /// **'恢复失败：{error}'**
  String storage_restoreFailed(String error);

  /// No description provided for @storage_exportDone.
  ///
  /// In zh, this message translates to:
  /// **'已导出到 {path}'**
  String storage_exportDone(String path);

  /// No description provided for @storage_exportDoneWithAttachments.
  ///
  /// In zh, this message translates to:
  /// **'已导出到 {path}（含 {count} 个附件）'**
  String storage_exportDoneWithAttachments(String path, int count);

  /// No description provided for @storage_exportDonePartial.
  ///
  /// In zh, this message translates to:
  /// **'已导出到 {path}（打包附件 {packed}，缺失 {missing}）'**
  String storage_exportDonePartial(String path, int packed, int missing);

  /// No description provided for @storage_verifyOk.
  ///
  /// In zh, this message translates to:
  /// **'校验通过'**
  String get storage_verifyOk;

  /// No description provided for @storage_verifyFileTampered.
  ///
  /// In zh, this message translates to:
  /// **'文件被篡改'**
  String get storage_verifyFileTampered;

  /// No description provided for @storage_verifyManifestTampered.
  ///
  /// In zh, this message translates to:
  /// **'清单被篡改'**
  String get storage_verifyManifestTampered;

  /// No description provided for @storage_verifyUnreadable.
  ///
  /// In zh, this message translates to:
  /// **'无法读取'**
  String get storage_verifyUnreadable;

  /// No description provided for @storage_verifyUnknown.
  ///
  /// In zh, this message translates to:
  /// **'未校验'**
  String get storage_verifyUnknown;

  /// No description provided for @storage_spaceSection.
  ///
  /// In zh, this message translates to:
  /// **'存储空间'**
  String get storage_spaceSection;

  /// No description provided for @storage_masterNode.
  ///
  /// In zh, this message translates to:
  /// **'主存储节点（master）'**
  String get storage_masterNode;

  /// No description provided for @storage_thisDevice.
  ///
  /// In zh, this message translates to:
  /// **'本机'**
  String get storage_thisDevice;

  /// No description provided for @storage_migrateMaster.
  ///
  /// In zh, this message translates to:
  /// **'迁移 Master'**
  String get storage_migrateMaster;

  /// No description provided for @storage_becomeMaster.
  ///
  /// In zh, this message translates to:
  /// **'本机升为 Master'**
  String get storage_becomeMaster;

  /// No description provided for @storage_migratePick.
  ///
  /// In zh, this message translates to:
  /// **'选择新的 Master 设备'**
  String get storage_migratePick;

  /// No description provided for @storage_migrateConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将 Master 迁移到 {device}？各端将按游标差量重放。'**
  String storage_migrateConfirm(String device);

  /// No description provided for @storage_migrateGapWarning.
  ///
  /// In zh, this message translates to:
  /// **'当前 Master 离线：升主只迁移游标，不搬运他端历史文件；镜像可能不完整。建议等旧 Master 在线后再迁移。'**
  String get storage_migrateGapWarning;

  /// No description provided for @storage_migrateDone.
  ///
  /// In zh, this message translates to:
  /// **'Master 已切换（epoch {epoch}）'**
  String storage_migrateDone(int epoch);

  /// No description provided for @storage_migrateDoneGap.
  ///
  /// In zh, this message translates to:
  /// **'Master 已切换（epoch {epoch}）。旧 Master 当时不可达，镜像可能不完整，请确认各端稍后同步。'**
  String storage_migrateDoneGap(int epoch);

  /// No description provided for @storage_migrateDoneHashMismatch.
  ///
  /// In zh, this message translates to:
  /// **'Master 已切换（epoch {epoch}）。内容对账发现 {count} 处差异，镜像可能不完整。'**
  String storage_migrateDoneHashMismatch(int epoch, int count);

  /// No description provided for @storage_migrateFailed.
  ///
  /// In zh, this message translates to:
  /// **'迁移失败：{error}'**
  String storage_migrateFailed(String error);

  /// No description provided for @storage_reprotectNow.
  ///
  /// In zh, this message translates to:
  /// **'立即再保护镜像树'**
  String get storage_reprotectNow;

  /// No description provided for @storage_reprotectDone.
  ///
  /// In zh, this message translates to:
  /// **'镜像再保护已完成：{id}'**
  String storage_reprotectDone(String id);

  /// No description provided for @storage_reprotectSkipped.
  ///
  /// In zh, this message translates to:
  /// **'再保护跳过（需本机为 Master 且已缓存密码）'**
  String get storage_reprotectSkipped;

  /// No description provided for @storage_usageTitle.
  ///
  /// In zh, this message translates to:
  /// **'用量'**
  String get storage_usageTitle;

  /// No description provided for @storage_usageSystemTotal.
  ///
  /// In zh, this message translates to:
  /// **'系统总空间'**
  String get storage_usageSystemTotal;

  /// No description provided for @storage_usageSystemUsed.
  ///
  /// In zh, this message translates to:
  /// **'已使用空间'**
  String get storage_usageSystemUsed;

  /// No description provided for @storage_usageBagUsed.
  ///
  /// In zh, this message translates to:
  /// **'储物袋使用空间'**
  String get storage_usageBagUsed;

  /// No description provided for @storage_usageRuntimeBreakdown.
  ///
  /// In zh, this message translates to:
  /// **'运行时构成'**
  String get storage_usageRuntimeBreakdown;

  /// No description provided for @storage_usageRuntimeMirrors.
  ///
  /// In zh, this message translates to:
  /// **'镜像'**
  String get storage_usageRuntimeMirrors;

  /// No description provided for @storage_usageRuntimeVersions.
  ///
  /// In zh, this message translates to:
  /// **'历史版本'**
  String get storage_usageRuntimeVersions;

  /// No description provided for @storage_agentQuotaWarning.
  ///
  /// In zh, this message translates to:
  /// **'运行时占用已达配额约 {percent}%。产物不会自动删除，请手动清理不需要的文件。'**
  String storage_agentQuotaWarning(int percent);

  /// No description provided for @storage_volumeFree.
  ///
  /// In zh, this message translates to:
  /// **'卷剩余 {free} / {total}'**
  String storage_volumeFree(String free, String total);

  /// No description provided for @storage_volumeWarning.
  ///
  /// In zh, this message translates to:
  /// **'存储卷已用约 {percent}%（≥80%）。请清理文件或回收站，避免同步与快照失败。'**
  String storage_volumeWarning(int percent);

  /// No description provided for @storage_recycleSection.
  ///
  /// In zh, this message translates to:
  /// **'回收站'**
  String get storage_recycleSection;

  /// No description provided for @storage_recycleEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'回收站为空'**
  String get storage_recycleEmptyHint;

  /// No description provided for @storage_recycleRestore.
  ///
  /// In zh, this message translates to:
  /// **'还原'**
  String get storage_recycleRestore;

  /// No description provided for @storage_recycleRestored.
  ///
  /// In zh, this message translates to:
  /// **'已还原到原路径'**
  String get storage_recycleRestored;

  /// No description provided for @storage_recycleRestoreFailed.
  ///
  /// In zh, this message translates to:
  /// **'还原失败：{error}'**
  String storage_recycleRestoreFailed(String error);

  /// No description provided for @storage_recyclePurgeAll.
  ///
  /// In zh, this message translates to:
  /// **'清空回收站'**
  String get storage_recyclePurgeAll;

  /// No description provided for @storage_recyclePurgeConfirm.
  ///
  /// In zh, this message translates to:
  /// **'清空后不可恢复，确定清空回收站？'**
  String get storage_recyclePurgeConfirm;

  /// No description provided for @storage_recyclePurged.
  ///
  /// In zh, this message translates to:
  /// **'已清理 {size}'**
  String storage_recyclePurged(String size);

  /// No description provided for @storage_recyclePurgeMasterOnly.
  ///
  /// In zh, this message translates to:
  /// **'清空回收站仅限当前 Master 本机操作'**
  String get storage_recyclePurgeMasterOnly;

  /// No description provided for @storage_recyclePurgeFailed.
  ///
  /// In zh, this message translates to:
  /// **'清空失败：{error}'**
  String storage_recyclePurgeFailed(String error);

  /// No description provided for @storage_recycleShowMore.
  ///
  /// In zh, this message translates to:
  /// **'显示全部（{count}）'**
  String storage_recycleShowMore(int count);

  /// No description provided for @storage_recycleShowLess.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get storage_recycleShowLess;

  /// No description provided for @storage_deletedAt.
  ///
  /// In zh, this message translates to:
  /// **'删除于 {time}'**
  String storage_deletedAt(String time);

  /// No description provided for @storage_entrySnapshots.
  ///
  /// In zh, this message translates to:
  /// **'备份与恢复'**
  String get storage_entrySnapshots;

  /// No description provided for @storage_entrySnapshotsSub.
  ///
  /// In zh, this message translates to:
  /// **'加密快照、全量恢复与清除数据'**
  String get storage_entrySnapshotsSub;

  /// No description provided for @storage_createBackup.
  ///
  /// In zh, this message translates to:
  /// **'备份当前数据'**
  String get storage_createBackup;

  /// No description provided for @storage_noSnapshotsHint.
  ///
  /// In zh, this message translates to:
  /// **'创建第一份加密快照，即可随时恢复本机数据。'**
  String get storage_noSnapshotsHint;

  /// No description provided for @storage_entrySpace.
  ///
  /// In zh, this message translates to:
  /// **'本机空间'**
  String get storage_entrySpace;

  /// No description provided for @storage_moreSettings.
  ///
  /// In zh, this message translates to:
  /// **'更多设置'**
  String get storage_moreSettings;

  /// No description provided for @storage_browseByScope.
  ///
  /// In zh, this message translates to:
  /// **'按 scope 浏览'**
  String get storage_browseByScope;

  /// No description provided for @storage_scopeTitle.
  ///
  /// In zh, this message translates to:
  /// **'袋子 scope'**
  String get storage_scopeTitle;

  /// No description provided for @storage_pickScopeHint.
  ///
  /// In zh, this message translates to:
  /// **'从左边选一个空间'**
  String get storage_pickScopeHint;

  /// No description provided for @storage_scopeNameUnknown.
  ///
  /// In zh, this message translates to:
  /// **'名称未同步'**
  String get storage_scopeNameUnknown;

  /// No description provided for @storage_searchFiles.
  ///
  /// In zh, this message translates to:
  /// **'搜索文件'**
  String get storage_searchFiles;

  /// No description provided for @storage_deleteFileTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除文件'**
  String get storage_deleteFileTitle;

  /// No description provided for @storage_deleteFileConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定删除「{name}」？'**
  String storage_deleteFileConfirm(String name);

  /// No description provided for @storage_upload.
  ///
  /// In zh, this message translates to:
  /// **'上传文件'**
  String get storage_upload;

  /// No description provided for @storage_batchActions.
  ///
  /// In zh, this message translates to:
  /// **'批量操作'**
  String get storage_batchActions;

  /// No description provided for @storage_entryOpen.
  ///
  /// In zh, this message translates to:
  /// **'打开'**
  String get storage_entryOpen;

  /// No description provided for @storage_deleteManyConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定删除这 {count} 项？'**
  String storage_deleteManyConfirm(int count);

  /// No description provided for @storage_selectedCount.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 项'**
  String storage_selectedCount(int count);

  /// No description provided for @storage_legacyData.
  ///
  /// In zh, this message translates to:
  /// **'旧数据（space 目录）'**
  String get storage_legacyData;

  /// No description provided for @storage_legacyDataSub.
  ///
  /// In zh, this message translates to:
  /// **'v2 的 space/device 视图，只用来翻迁移前的东西'**
  String get storage_legacyDataSub;

  /// No description provided for @storage_notPaired.
  ///
  /// In zh, this message translates to:
  /// **'还没有登录袋子'**
  String get storage_notPaired;

  /// No description provided for @chat_notificationPreviewOff.
  ///
  /// In zh, this message translates to:
  /// **'新消息'**
  String get chat_notificationPreviewOff;

  /// No description provided for @storage_manageTitle.
  ///
  /// In zh, this message translates to:
  /// **'储物袋管理'**
  String get storage_manageTitle;

  /// No description provided for @storage_usedBadge.
  ///
  /// In zh, this message translates to:
  /// **'已使用 {size}'**
  String storage_usedBadge(String size);

  /// No description provided for @storage_bindingsSection.
  ///
  /// In zh, this message translates to:
  /// **'目录绑定'**
  String get storage_bindingsSection;

  /// No description provided for @storage_entryAdvanced.
  ///
  /// In zh, this message translates to:
  /// **'高级与危险区'**
  String get storage_entryAdvanced;

  /// No description provided for @storage_entryNas.
  ///
  /// In zh, this message translates to:
  /// **'共享储物袋'**
  String get storage_entryNas;

  /// No description provided for @storage_nasEntryHint.
  ///
  /// In zh, this message translates to:
  /// **'查看配对设备储物袋，并可指定 master 备份'**
  String get storage_nasEntryHint;

  /// No description provided for @storage_nasHint.
  ///
  /// In zh, this message translates to:
  /// **'配对成功后即可浏览对方 files/artifacts。将 PC 等设备设为 master 后，本机变更会定期镜像备份到该端。下方还可发现局域网 Nexus Pouch 节点。'**
  String get storage_nasHint;

  /// No description provided for @storage_nasScanning.
  ///
  /// In zh, this message translates to:
  /// **'正在扫描局域网…'**
  String get storage_nasScanning;

  /// No description provided for @storage_nasEmpty.
  ///
  /// In zh, this message translates to:
  /// **'未发现 Nexus Pouch 节点。也可直接配对手机/电脑互相浏览储物袋。'**
  String get storage_nasEmpty;

  /// No description provided for @storage_nasConnect.
  ///
  /// In zh, this message translates to:
  /// **'连接并设为 master'**
  String get storage_nasConnect;

  /// No description provided for @storage_nasConnectConfirm.
  ///
  /// In zh, this message translates to:
  /// **'连接 {name}，并把它设为备份目标？本机会开始向它镜像同步。'**
  String storage_nasConnectConfirm(String name);

  /// No description provided for @storage_nasConnected.
  ///
  /// In zh, this message translates to:
  /// **'已连接 {name} 并设为 master'**
  String storage_nasConnected(String name);

  /// No description provided for @storage_nasConnectFailed.
  ///
  /// In zh, this message translates to:
  /// **'连接失败：{error}'**
  String storage_nasConnectFailed(String error);

  /// No description provided for @storage_nasMissingFingerprint.
  ///
  /// In zh, this message translates to:
  /// **'发现结果缺少指纹，请改用扫码配对。'**
  String get storage_nasMissingFingerprint;

  /// No description provided for @storage_nasNotPairedTitle.
  ///
  /// In zh, this message translates to:
  /// **'尚未配对'**
  String get storage_nasNotPairedTitle;

  /// No description provided for @storage_nasNotPairedBody.
  ///
  /// In zh, this message translates to:
  /// **'{name} 在局域网中，但尚未与本 App 配对。请先扫描节点二维码完成配对。'**
  String storage_nasNotPairedBody(String name);

  /// No description provided for @storage_nasOpenPairing.
  ///
  /// In zh, this message translates to:
  /// **'打开配对'**
  String get storage_nasOpenPairing;

  /// No description provided for @storage_nasAddDevice.
  ///
  /// In zh, this message translates to:
  /// **'添加设备'**
  String get storage_nasAddDevice;

  /// No description provided for @storage_nasPaired.
  ///
  /// In zh, this message translates to:
  /// **'已配对'**
  String get storage_nasPaired;

  /// No description provided for @storage_pairedSection.
  ///
  /// In zh, this message translates to:
  /// **'已配对设备'**
  String get storage_pairedSection;

  /// No description provided for @storage_pairedEmpty.
  ///
  /// In zh, this message translates to:
  /// **'暂无配对设备。扫码配对后即可互读储物袋。'**
  String get storage_pairedEmpty;

  /// No description provided for @storage_discoveredSection.
  ///
  /// In zh, this message translates to:
  /// **'局域网发现'**
  String get storage_discoveredSection;

  /// No description provided for @storage_sharedDevicesSection.
  ///
  /// In zh, this message translates to:
  /// **'共享设备'**
  String get storage_sharedDevicesSection;

  /// No description provided for @storage_sharedThisDevice.
  ///
  /// In zh, this message translates to:
  /// **'本机'**
  String get storage_sharedThisDevice;

  /// No description provided for @storage_sharedBrowse.
  ///
  /// In zh, this message translates to:
  /// **'浏览储物袋'**
  String get storage_sharedBrowse;

  /// No description provided for @storage_sharedBrowseHint.
  ///
  /// In zh, this message translates to:
  /// **'只读浏览该设备共享分区（files / artifacts）。属主在线直读；离线时尝试 master 镜像。'**
  String get storage_sharedBrowseHint;

  /// No description provided for @storage_sharedSetMaster.
  ///
  /// In zh, this message translates to:
  /// **'设为 master（备份目标）'**
  String get storage_sharedSetMaster;

  /// No description provided for @storage_sharedSetMasterConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定把 {name} 设为备份目标？本机会开始向它镜像同步。'**
  String storage_sharedSetMasterConfirm(String name);

  /// No description provided for @storage_sharedSetMasterFailed.
  ///
  /// In zh, this message translates to:
  /// **'没能设为备份目标，请重试'**
  String get storage_sharedSetMasterFailed;

  /// No description provided for @storage_nasConnectFailedRetry.
  ///
  /// In zh, this message translates to:
  /// **'连接失败，请重试'**
  String get storage_nasConnectFailedRetry;

  /// No description provided for @storage_setMasterExplainBody.
  ///
  /// In zh, this message translates to:
  /// **'将某台设备设为主存储节点（master）后，本机储物袋的 files/artifacts 变更会定期镜像备份到该端。设备离线时，可尝试从 master 读取镜像副本。'**
  String get storage_setMasterExplainBody;

  /// No description provided for @storage_browseLocalSpace.
  ///
  /// In zh, this message translates to:
  /// **'浏览本机储物袋'**
  String get storage_browseLocalSpace;

  /// No description provided for @storage_peerSpaceEntry.
  ///
  /// In zh, this message translates to:
  /// **'设备储物袋'**
  String get storage_peerSpaceEntry;

  /// No description provided for @storage_sharedMasterSet.
  ///
  /// In zh, this message translates to:
  /// **'已将 {name} 设为 master，本机将开始镜像备份'**
  String storage_sharedMasterSet(String name);

  /// No description provided for @storage_sharedSyncPending.
  ///
  /// In zh, this message translates to:
  /// **'待同步到 master：{count} 项（约 {bytes}）'**
  String storage_sharedSyncPending(int count, String bytes);

  /// No description provided for @storage_sharedSyncPendingHint.
  ///
  /// In zh, this message translates to:
  /// **'手机等移动端可将储物袋备份到 PC master'**
  String get storage_sharedSyncPendingHint;

  /// No description provided for @storage_sharedSyncNow.
  ///
  /// In zh, this message translates to:
  /// **'立即同步'**
  String get storage_sharedSyncNow;

  /// No description provided for @storage_pendingToMaster.
  ///
  /// In zh, this message translates to:
  /// **'待同步到 master'**
  String get storage_pendingToMaster;

  /// No description provided for @storage_pendingWaitingMaster.
  ///
  /// In zh, this message translates to:
  /// **'等待 master 上线'**
  String get storage_pendingWaitingMaster;

  /// No description provided for @storage_pendingUploading.
  ///
  /// In zh, this message translates to:
  /// **'正在上传'**
  String get storage_pendingUploading;

  /// No description provided for @storage_syncFailed.
  ///
  /// In zh, this message translates to:
  /// **'同步失败：{error}'**
  String storage_syncFailed(String error);

  /// No description provided for @storage_syncStillPending.
  ///
  /// In zh, this message translates to:
  /// **'同步结束，仍有 {count} 个文件待发送'**
  String storage_syncStillPending(int count);

  /// No description provided for @storage_pendingKindCommit.
  ///
  /// In zh, this message translates to:
  /// **'上传'**
  String get storage_pendingKindCommit;

  /// No description provided for @storage_pendingKindDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get storage_pendingKindDelete;

  /// No description provided for @storage_pendingMore.
  ///
  /// In zh, this message translates to:
  /// **'还有 {count} 项'**
  String storage_pendingMore(int count);

  /// No description provided for @storage_pendingSeeAll.
  ///
  /// In zh, this message translates to:
  /// **'查看全部'**
  String get storage_pendingSeeAll;

  /// No description provided for @storage_pendingEmpty.
  ///
  /// In zh, this message translates to:
  /// **'已与 master 同步'**
  String get storage_pendingEmpty;

  /// No description provided for @storage_mirroredDevicesHint.
  ///
  /// In zh, this message translates to:
  /// **'配对设备把本机设为 master 后，其储物袋会镜像到这里。'**
  String get storage_mirroredDevicesHint;

  /// No description provided for @storage_mirroredDevicesNote.
  ///
  /// In zh, this message translates to:
  /// **'删除镜像只释放本机空间；源设备仍在时可能再次同步过来。'**
  String get storage_mirroredDevicesNote;

  /// No description provided for @storage_mirroredBrowse.
  ///
  /// In zh, this message translates to:
  /// **'浏览'**
  String get storage_mirroredBrowse;

  /// No description provided for @storage_mirroredEmpty.
  ///
  /// In zh, this message translates to:
  /// **'尚无他端镜像'**
  String get storage_mirroredEmpty;

  /// No description provided for @storage_mirrorCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 台镜像'**
  String storage_mirrorCount(int count);

  /// No description provided for @storage_masterBadge.
  ///
  /// In zh, this message translates to:
  /// **'master'**
  String get storage_masterBadge;

  /// No description provided for @storage_importEntryHint.
  ///
  /// In zh, this message translates to:
  /// **'从旧设备迁入快照与数据'**
  String get storage_importEntryHint;

  /// No description provided for @storage_advancedEntryHint.
  ///
  /// In zh, this message translates to:
  /// **'目录导出 · WebDAV · 抹除'**
  String get storage_advancedEntryHint;

  /// No description provided for @storage_snapshotCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 份快照'**
  String storage_snapshotCount(int count);

  /// No description provided for @storage_alertPendingImports.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条导入请求待审批'**
  String storage_alertPendingImports(int count);

  /// No description provided for @storage_ownerPeerCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 位 owner 设备'**
  String storage_ownerPeerCount(int count);

  /// No description provided for @storage_synced.
  ///
  /// In zh, this message translates to:
  /// **'已同步'**
  String get storage_synced;

  /// No description provided for @storage_masterIsSelf.
  ///
  /// In zh, this message translates to:
  /// **'主节点为本机'**
  String get storage_masterIsSelf;

  /// No description provided for @storage_autoShortOn.
  ///
  /// In zh, this message translates to:
  /// **'自动开'**
  String get storage_autoShortOn;

  /// No description provided for @storage_autoShortOff.
  ///
  /// In zh, this message translates to:
  /// **'自动关'**
  String get storage_autoShortOff;

  /// No description provided for @storage_autoSnapshot.
  ///
  /// In zh, this message translates to:
  /// **'每日自动快照'**
  String get storage_autoSnapshot;

  /// No description provided for @storage_autoSnapshotOff.
  ///
  /// In zh, this message translates to:
  /// **'已关闭'**
  String get storage_autoSnapshotOff;

  /// No description provided for @storage_autoSnapshotRetention.
  ///
  /// In zh, this message translates to:
  /// **'不会无限堆积：按 GFS 保留最近 7 日、4 周、12 个月快照，更早的会自动清理。'**
  String get storage_autoSnapshotRetention;

  /// No description provided for @storage_lastSuccess.
  ///
  /// In zh, this message translates to:
  /// **'最近成功 {time}'**
  String storage_lastSuccess(String time);

  /// No description provided for @storage_noKeyHint.
  ///
  /// In zh, this message translates to:
  /// **'先手动创建一次快照以启用自动快照'**
  String get storage_noKeyHint;

  /// No description provided for @storage_enableSnapshotPasswordTitle.
  ///
  /// In zh, this message translates to:
  /// **'开启自动快照需验证主密码'**
  String get storage_enableSnapshotPasswordTitle;

  /// No description provided for @storage_decryptCheck.
  ///
  /// In zh, this message translates to:
  /// **'解密自检'**
  String get storage_decryptCheck;

  /// No description provided for @storage_decryptCheckTitle.
  ///
  /// In zh, this message translates to:
  /// **'验证主密码能否解密快照'**
  String get storage_decryptCheckTitle;

  /// No description provided for @storage_decryptCheckOk.
  ///
  /// In zh, this message translates to:
  /// **'主密码正确，最新快照可解密；自动快照密钥已缓存'**
  String get storage_decryptCheckOk;

  /// No description provided for @storage_decryptCheckOkNoSnapshot.
  ///
  /// In zh, this message translates to:
  /// **'主密码正确；尚无快照可解密，密钥已缓存'**
  String get storage_decryptCheckOkNoSnapshot;

  /// No description provided for @storage_decryptCheckFailed.
  ///
  /// In zh, this message translates to:
  /// **'解密自检失败：{error}'**
  String storage_decryptCheckFailed(String error);

  /// No description provided for @storage_snapshotWarning.
  ///
  /// In zh, this message translates to:
  /// **'自动快照已连续失败 3 天以上，请检查存储空间或手动快照一次。'**
  String get storage_snapshotWarning;

  /// No description provided for @storage_needsOldPassword.
  ///
  /// In zh, this message translates to:
  /// **'需旧密码'**
  String get storage_needsOldPassword;

  /// No description provided for @storage_importSection.
  ///
  /// In zh, this message translates to:
  /// **'换机导入'**
  String get storage_importSection;

  /// No description provided for @storage_importRequestHint.
  ///
  /// In zh, this message translates to:
  /// **'扫码或输入旧设备 ID 发送导入请求；在旧设备（或 master）上确认。未配对时会先完成配对。'**
  String get storage_importRequestHint;

  /// No description provided for @storage_oldDeviceId.
  ///
  /// In zh, this message translates to:
  /// **'旧设备 ID（16 位十六进制）'**
  String get storage_oldDeviceId;

  /// No description provided for @storage_importSend.
  ///
  /// In zh, this message translates to:
  /// **'发送导入请求'**
  String get storage_importSend;

  /// No description provided for @storage_importScan.
  ///
  /// In zh, this message translates to:
  /// **'扫码'**
  String get storage_importScan;

  /// No description provided for @storage_importPaste.
  ///
  /// In zh, this message translates to:
  /// **'粘贴链接'**
  String get storage_importPaste;

  /// No description provided for @storage_importPasteHint.
  ///
  /// In zh, this message translates to:
  /// **'桌面端请粘贴旧设备「我的二维码」对应的配对链接（shepaw://peer?...）。'**
  String get storage_importPasteHint;

  /// No description provided for @storage_importScanTitle.
  ///
  /// In zh, this message translates to:
  /// **'扫描旧设备二维码'**
  String get storage_importScanTitle;

  /// No description provided for @storage_importScanHint.
  ///
  /// In zh, this message translates to:
  /// **'对准旧设备上的配对二维码'**
  String get storage_importScanHint;

  /// No description provided for @storage_importShowQr.
  ///
  /// In zh, this message translates to:
  /// **'显示本机二维码'**
  String get storage_importShowQr;

  /// No description provided for @storage_importPairing.
  ///
  /// In zh, this message translates to:
  /// **'正在与旧设备配对…'**
  String get storage_importPairing;

  /// No description provided for @storage_importSent.
  ///
  /// In zh, this message translates to:
  /// **'请求已发送，请在旧设备（或 master）上确认。'**
  String get storage_importSent;

  /// No description provided for @storage_importMyGrants.
  ///
  /// In zh, this message translates to:
  /// **'我获得的导入授权'**
  String get storage_importMyGrants;

  /// No description provided for @storage_importBrowse.
  ///
  /// In zh, this message translates to:
  /// **'浏览快照'**
  String get storage_importBrowse;

  /// No description provided for @storage_importPending.
  ///
  /// In zh, this message translates to:
  /// **'待审批的导入请求'**
  String get storage_importPending;

  /// No description provided for @storage_importRequestNotifyTitle.
  ///
  /// In zh, this message translates to:
  /// **'换机导入请求'**
  String get storage_importRequestNotifyTitle;

  /// No description provided for @storage_importRequestNotifyBody.
  ///
  /// In zh, this message translates to:
  /// **'设备 {device} 请求读取本机备份与附件，请在存储空间页审批。'**
  String storage_importRequestNotifyBody(String device);

  /// No description provided for @storage_importGrantNotifyTitle.
  ///
  /// In zh, this message translates to:
  /// **'导入授权已批准'**
  String get storage_importGrantNotifyTitle;

  /// No description provided for @storage_importGrantNotifyBody.
  ///
  /// In zh, this message translates to:
  /// **'设备 {device} 已授权你读取备份与附件，可在存储空间页导入。'**
  String storage_importGrantNotifyBody(String device);

  /// No description provided for @storage_importApprove.
  ///
  /// In zh, this message translates to:
  /// **'批准'**
  String get storage_importApprove;

  /// No description provided for @storage_importReject.
  ///
  /// In zh, this message translates to:
  /// **'拒绝'**
  String get storage_importReject;

  /// No description provided for @storage_importFrom.
  ///
  /// In zh, this message translates to:
  /// **'来自 {device}'**
  String storage_importFrom(String device);

  /// No description provided for @storage_importPickSnapshot.
  ///
  /// In zh, this message translates to:
  /// **'选择要导入的快照'**
  String get storage_importPickSnapshot;

  /// No description provided for @storage_importDownloading.
  ///
  /// In zh, this message translates to:
  /// **'正在下载快照…'**
  String get storage_importDownloading;

  /// No description provided for @storage_importDone.
  ///
  /// In zh, this message translates to:
  /// **'快照已取回。恢复将全量替换当前数据（保留本机设备身份）。'**
  String get storage_importDone;

  /// No description provided for @storage_importRestore.
  ///
  /// In zh, this message translates to:
  /// **'导入并恢复'**
  String get storage_importRestore;

  /// No description provided for @storage_importFailed.
  ///
  /// In zh, this message translates to:
  /// **'导入失败：{error}'**
  String storage_importFailed(String error);

  /// No description provided for @storage_noRemoteSnapshots.
  ///
  /// In zh, this message translates to:
  /// **'旧设备上没有快照'**
  String get storage_noRemoteSnapshots;

  /// No description provided for @storage_importExpires.
  ///
  /// In zh, this message translates to:
  /// **'有效期至 {time}'**
  String storage_importExpires(String time);

  /// No description provided for @storage_unsynced.
  ///
  /// In zh, this message translates to:
  /// **'未同步 {count} 条 · {size}'**
  String storage_unsynced(int count, String size);

  /// No description provided for @storage_syncCursor.
  ///
  /// In zh, this message translates to:
  /// **'同步游标 {ack}/{change}'**
  String storage_syncCursor(int ack, int change);

  /// No description provided for @storage_unsyncedWarning.
  ///
  /// In zh, this message translates to:
  /// **'大量数据仍占用本机待上传队列，可清理本机文件或等待同步节点接收。'**
  String get storage_unsyncedWarning;

  /// No description provided for @storage_sheCircleSection.
  ///
  /// In zh, this message translates to:
  /// **'她的朋友圈'**
  String get storage_sheCircleSection;

  /// No description provided for @storage_sheCircleHint.
  ///
  /// In zh, this message translates to:
  /// **'仅与 owner 级设备交换蒸馏摘要；关闭类别后该类别不出机。'**
  String get storage_sheCircleHint;

  /// No description provided for @storage_exchangeEnabled.
  ///
  /// In zh, this message translates to:
  /// **'启用记忆交换'**
  String get storage_exchangeEnabled;

  /// No description provided for @storage_exchangeKinds.
  ///
  /// In zh, this message translates to:
  /// **'交换类别'**
  String get storage_exchangeKinds;

  /// No description provided for @storage_kindPreference.
  ///
  /// In zh, this message translates to:
  /// **'偏好'**
  String get storage_kindPreference;

  /// No description provided for @storage_kindOngoing.
  ///
  /// In zh, this message translates to:
  /// **'进行中'**
  String get storage_kindOngoing;

  /// No description provided for @storage_kindFact.
  ///
  /// In zh, this message translates to:
  /// **'事实'**
  String get storage_kindFact;

  /// No description provided for @storage_exchangeNow.
  ///
  /// In zh, this message translates to:
  /// **'立即交换'**
  String get storage_exchangeNow;

  /// No description provided for @storage_exchangeDone.
  ///
  /// In zh, this message translates to:
  /// **'摘要已推送'**
  String get storage_exchangeDone;

  /// No description provided for @storage_exchangeSkipped.
  ///
  /// In zh, this message translates to:
  /// **'未推送（未开启、无条目或无 owner 设备）'**
  String get storage_exchangeSkipped;

  /// No description provided for @storage_renameShe.
  ///
  /// In zh, this message translates to:
  /// **'为本机的她命名'**
  String get storage_renameShe;

  /// No description provided for @storage_renameSheHint.
  ///
  /// In zh, this message translates to:
  /// **'多设备时可为每台的她起名（默认按场景）。'**
  String get storage_renameSheHint;

  /// No description provided for @storage_sheNameSaved.
  ///
  /// In zh, this message translates to:
  /// **'已更新本机 she 名称'**
  String get storage_sheNameSaved;

  /// No description provided for @storage_peerTrust.
  ///
  /// In zh, this message translates to:
  /// **'信任：{level}'**
  String storage_peerTrust(String level);

  /// No description provided for @storage_externalMemories.
  ///
  /// In zh, this message translates to:
  /// **'已收摘要 {count} 条'**
  String storage_externalMemories(int count);

  /// No description provided for @storage_presenceOffline.
  ///
  /// In zh, this message translates to:
  /// **'暂无在线画像'**
  String get storage_presenceOffline;

  /// No description provided for @storage_noOwnerPeers.
  ///
  /// In zh, this message translates to:
  /// **'暂无 owner 级配对设备'**
  String get storage_noOwnerPeers;

  /// No description provided for @storage_sharePresenceRoster.
  ///
  /// In zh, this message translates to:
  /// **'向圈子分享 Agent 名单'**
  String get storage_sharePresenceRoster;

  /// No description provided for @storage_sharePresenceRosterHint.
  ///
  /// In zh, this message translates to:
  /// **'关闭时仅广播类别与数量；开启后 owner 可见本机 Agent 名称并可点名委托。'**
  String get storage_sharePresenceRosterHint;

  /// No description provided for @storage_presenceAgents.
  ///
  /// In zh, this message translates to:
  /// **'Agent：{names}'**
  String storage_presenceAgents(String names);

  /// No description provided for @storage_pickDelegateAgent.
  ///
  /// In zh, this message translates to:
  /// **'选择委托 Agent'**
  String get storage_pickDelegateAgent;

  /// No description provided for @chat_sessionMode.
  ///
  /// In zh, this message translates to:
  /// **'会话模式'**
  String get chat_sessionMode;

  /// No description provided for @chat_planModeOn.
  ///
  /// In zh, this message translates to:
  /// **'规划中'**
  String get chat_planModeOn;

  /// No description provided for @chat_planModeHint.
  ///
  /// In zh, this message translates to:
  /// **'描述你想做什么，Agent 会先给计划'**
  String get chat_planModeHint;

  /// No description provided for @chat_planModeUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'该 Agent 没有原生规划模式'**
  String get chat_planModeUnsupported;

  /// No description provided for @chat_sessionModeSwitchFailed.
  ///
  /// In zh, this message translates to:
  /// **'切换会话模式失败'**
  String get chat_sessionModeSwitchFailed;

  /// No description provided for @chat_mainModelUnset.
  ///
  /// In zh, this message translates to:
  /// **'未设置模型'**
  String get chat_mainModelUnset;

  /// No description provided for @chat_mainModelSwitchFailed.
  ///
  /// In zh, this message translates to:
  /// **'切换主模型失败'**
  String get chat_mainModelSwitchFailed;

  /// No description provided for @chat_peerDeviceOffline.
  ///
  /// In zh, this message translates to:
  /// **'设备离线，暂不能切换模型'**
  String get chat_peerDeviceOffline;

  /// No description provided for @chat_modelConfiguredOnComputer.
  ///
  /// In zh, this message translates to:
  /// **'这个 Agent 的模型在电脑上配置'**
  String get chat_modelConfiguredOnComputer;

  /// No description provided for @chat_peerFastMode.
  ///
  /// In zh, this message translates to:
  /// **'Fast 模式'**
  String get chat_peerFastMode;

  /// No description provided for @chat_peerFastModeHint.
  ///
  /// In zh, this message translates to:
  /// **'响应更快，价格更高'**
  String get chat_peerFastModeHint;

  /// No description provided for @chat_peerFastSwitchFailed.
  ///
  /// In zh, this message translates to:
  /// **'切换 Fast 模式失败'**
  String get chat_peerFastSwitchFailed;

  /// No description provided for @chat_peerOptionSwitchFailed.
  ///
  /// In zh, this message translates to:
  /// **'切换失败'**
  String get chat_peerOptionSwitchFailed;

  /// No description provided for @common_discardUnsaved.
  ///
  /// In zh, this message translates to:
  /// **'有未保存的修改，放弃更改？'**
  String get common_discardUnsaved;

  /// No description provided for @chat_resetDmConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将向当前会话发送重置指令，清空远端上下文。'**
  String get chat_resetDmConfirm;

  /// No description provided for @chat_resetGroupConfirm.
  ///
  /// In zh, this message translates to:
  /// **'这将删除当前群会话的所有消息，此操作不可撤销。'**
  String get chat_resetGroupConfirm;

  /// No description provided for @chat_currentSessionCannotDelete.
  ///
  /// In zh, this message translates to:
  /// **'正在查看，无法删除'**
  String get chat_currentSessionCannotDelete;

  /// No description provided for @chat_queueClearConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定清空队列中的全部待发送消息？'**
  String get chat_queueClearConfirm;

  /// No description provided for @chat_voiceSwipeToCancel.
  ///
  /// In zh, this message translates to:
  /// **'上滑取消'**
  String get chat_voiceSwipeToCancel;

  /// No description provided for @chat_voiceReleaseToCancel.
  ///
  /// In zh, this message translates to:
  /// **'松手取消'**
  String get chat_voiceReleaseToCancel;

  /// No description provided for @chat_voiceHoldToTalk.
  ///
  /// In zh, this message translates to:
  /// **'按住说话'**
  String get chat_voiceHoldToTalk;

  /// No description provided for @jadeSlip_deleteItemTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除待办'**
  String get jadeSlip_deleteItemTitle;

  /// No description provided for @jadeSlip_deleteItemBody.
  ///
  /// In zh, this message translates to:
  /// **'确定删除这条待办？'**
  String get jadeSlip_deleteItemBody;

  /// No description provided for @jadeSlip_deleteAttachmentTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除附件'**
  String get jadeSlip_deleteAttachmentTitle;

  /// No description provided for @jadeSlip_deleteAttachmentBody.
  ///
  /// In zh, this message translates to:
  /// **'确定删除这个附件？文件会从储物袋中删除。'**
  String get jadeSlip_deleteAttachmentBody;

  /// No description provided for @storage_browserDeleteFolderTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除文件夹'**
  String get storage_browserDeleteFolderTitle;

  /// No description provided for @storage_browserDeleteFolderConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将删除文件夹 {path} 及其内容，并移入回收站。确认？'**
  String storage_browserDeleteFolderConfirm(String path);

  /// No description provided for @storage_browserDeletePermanentTitle.
  ///
  /// In zh, this message translates to:
  /// **'永久删除'**
  String get storage_browserDeletePermanentTitle;

  /// No description provided for @storage_browserDeletePermanentConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将永久删除 {path}，不会进入回收站。确认？'**
  String storage_browserDeletePermanentConfirm(String path);

  /// No description provided for @createGroup_invalidMaxRounds.
  ///
  /// In zh, this message translates to:
  /// **'最大轮次请输入正整数'**
  String get createGroup_invalidMaxRounds;

  /// No description provided for @createGroup_failed.
  ///
  /// In zh, this message translates to:
  /// **'创建群聊失败，请重试'**
  String get createGroup_failed;

  /// No description provided for @groupDetail_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败，请重试'**
  String get groupDetail_saveFailed;

  /// No description provided for @scheduledTasks_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败，请重试'**
  String get scheduledTasks_saveFailed;

  /// No description provided for @scheduledTasks_executeFailed.
  ///
  /// In zh, this message translates to:
  /// **'执行失败，请重试'**
  String get scheduledTasks_executeFailed;

  /// No description provided for @chat_emptyStart.
  ///
  /// In zh, this message translates to:
  /// **'发一条消息开始聊天'**
  String get chat_emptyStart;

  /// No description provided for @chat_emptyTitle.
  ///
  /// In zh, this message translates to:
  /// **'还没有消息'**
  String get chat_emptyTitle;

  /// No description provided for @chat_emptyGroupTitle.
  ///
  /// In zh, this message translates to:
  /// **'开始群聊'**
  String get chat_emptyGroupTitle;

  /// No description provided for @chat_emptyWithAgent.
  ///
  /// In zh, this message translates to:
  /// **'给 {name} 发一条消息开始聊天'**
  String chat_emptyWithAgent(String name);

  /// No description provided for @chat_agentFallbackName.
  ///
  /// In zh, this message translates to:
  /// **'智能体'**
  String get chat_agentFallbackName;

  /// No description provided for @chat_groupBoundSession.
  ///
  /// In zh, this message translates to:
  /// **'群绑定会话'**
  String get chat_groupBoundSession;

  /// No description provided for @login_retryIn.
  ///
  /// In zh, this message translates to:
  /// **'{seconds} 秒后可再试'**
  String login_retryIn(int seconds);

  /// No description provided for @contacts_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'通讯录加载失败'**
  String get contacts_loadFailed;

  /// No description provided for @contacts_noSearchResults.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的结果'**
  String get contacts_noSearchResults;

  /// No description provided for @contacts_tabPeople.
  ///
  /// In zh, this message translates to:
  /// **'联系人'**
  String get contacts_tabPeople;

  /// No description provided for @contacts_tabDevices.
  ///
  /// In zh, this message translates to:
  /// **'设备'**
  String get contacts_tabDevices;

  /// No description provided for @contacts_unassigned.
  ///
  /// In zh, this message translates to:
  /// **'未归属'**
  String get contacts_unassigned;

  /// No description provided for @contacts_deviceCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 台'**
  String contacts_deviceCount(int count);

  /// No description provided for @contacts_reconnect.
  ///
  /// In zh, this message translates to:
  /// **'重新连接'**
  String get contacts_reconnect;

  /// No description provided for @contacts_reconnectFailed.
  ///
  /// In zh, this message translates to:
  /// **'连不上主机，请检查主机是否在运行'**
  String get contacts_reconnectFailed;

  /// No description provided for @contacts_noSessionTitle.
  ///
  /// In zh, this message translates to:
  /// **'还没有连接主机'**
  String get contacts_noSessionTitle;

  /// No description provided for @contacts_noSessionBody.
  ///
  /// In zh, this message translates to:
  /// **'连接主机后才能看到它的 Agent、群聊和设备'**
  String get contacts_noSessionBody;

  /// No description provided for @contacts_connectHost.
  ///
  /// In zh, this message translates to:
  /// **'连接主机'**
  String get contacts_connectHost;

  /// No description provided for @contacts_rosterRetry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get contacts_rosterRetry;

  /// No description provided for @contacts_actionSendMessage.
  ///
  /// In zh, this message translates to:
  /// **'发消息'**
  String get contacts_actionSendMessage;

  /// No description provided for @contacts_actionViewDetail.
  ///
  /// In zh, this message translates to:
  /// **'查看详情'**
  String get contacts_actionViewDetail;

  /// No description provided for @contacts_actionHideOnApp.
  ///
  /// In zh, this message translates to:
  /// **'在通讯录中隐藏'**
  String get contacts_actionHideOnApp;

  /// No description provided for @contacts_actionShowOnApp.
  ///
  /// In zh, this message translates to:
  /// **'在通讯录中显示'**
  String get contacts_actionShowOnApp;

  /// No description provided for @contacts_actionEnterGroup.
  ///
  /// In zh, this message translates to:
  /// **'进入群聊'**
  String get contacts_actionEnterGroup;

  /// No description provided for @contacts_actionGroupDetail.
  ///
  /// In zh, this message translates to:
  /// **'群详情'**
  String get contacts_actionGroupDetail;

  /// No description provided for @contacts_actionAddAgentHere.
  ///
  /// In zh, this message translates to:
  /// **'在此节点添加 Agent'**
  String get contacts_actionAddAgentHere;

  /// No description provided for @contacts_searchAgents.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get contacts_searchAgents;

  /// No description provided for @contacts_searchDevices.
  ///
  /// In zh, this message translates to:
  /// **'设备'**
  String get contacts_searchDevices;

  /// No description provided for @chat_attachImageFailed.
  ///
  /// In zh, this message translates to:
  /// **'发送图片失败，请重试'**
  String get chat_attachImageFailed;

  /// No description provided for @chat_attachFileFailed.
  ///
  /// In zh, this message translates to:
  /// **'发送文件失败，请重试'**
  String get chat_attachFileFailed;

  /// No description provided for @chat_attachFilesPartialFailed.
  ///
  /// In zh, this message translates to:
  /// **'有文件没能添加，请重试'**
  String get chat_attachFilesPartialFailed;

  /// No description provided for @chat_sessionsLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载会话失败，请重试'**
  String get chat_sessionsLoadFailed;

  /// No description provided for @chat_groupSessionsLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'加载群组会话失败，请重试'**
  String get chat_groupSessionsLoadFailed;

  /// No description provided for @chat_downloadFailed.
  ///
  /// In zh, this message translates to:
  /// **'下载失败，请重试'**
  String get chat_downloadFailed;

  /// No description provided for @chat_openFileFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法打开这个文件'**
  String get chat_openFileFailed;

  /// No description provided for @chat_fileNotFound.
  ///
  /// In zh, this message translates to:
  /// **'找不到这个文件'**
  String get chat_fileNotFound;

  /// No description provided for @chat_fileTooLargeToOpen.
  ///
  /// In zh, this message translates to:
  /// **'文件太大，无法在这里打开'**
  String get chat_fileTooLargeToOpen;

  /// No description provided for @chat_storeFileMissing.
  ///
  /// In zh, this message translates to:
  /// **'找不到储物袋里的这个文件'**
  String get chat_storeFileMissing;

  /// No description provided for @chat_storeLocationFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法在储物袋中定位这个文件'**
  String get chat_storeLocationFailed;

  /// No description provided for @peer_pairingFailedRetry.
  ///
  /// In zh, this message translates to:
  /// **'配对失败，请重试'**
  String get peer_pairingFailedRetry;

  /// No description provided for @peerSettings_trustUpdateFailed.
  ///
  /// In zh, this message translates to:
  /// **'修改信任级别失败，请重试'**
  String get peerSettings_trustUpdateFailed;

  /// No description provided for @groupMemberDetail_adminFailed.
  ///
  /// In zh, this message translates to:
  /// **'修改管理员失败，请重试'**
  String get groupMemberDetail_adminFailed;

  /// No description provided for @scheduledTasks_actionFailed.
  ///
  /// In zh, this message translates to:
  /// **'操作失败，请重试'**
  String get scheduledTasks_actionFailed;

  /// No description provided for @pouch_title.
  ///
  /// In zh, this message translates to:
  /// **'选择储物袋'**
  String get pouch_title;

  /// No description provided for @pouch_intro.
  ///
  /// In zh, this message translates to:
  /// **'选一只储物袋登录。登录态会留下来，业务帧用这次登录的密钥加密。'**
  String get pouch_intro;

  /// No description provided for @pouch_hostSection.
  ///
  /// In zh, this message translates to:
  /// **'主机'**
  String get pouch_hostSection;

  /// No description provided for @pouch_pouchSection.
  ///
  /// In zh, this message translates to:
  /// **'这台主机上的袋子'**
  String get pouch_pouchSection;

  /// No description provided for @pouch_thisComputer.
  ///
  /// In zh, this message translates to:
  /// **'这台电脑'**
  String get pouch_thisComputer;

  /// No description provided for @pouch_startCli.
  ///
  /// In zh, this message translates to:
  /// **'启动 shepaw'**
  String get pouch_startCli;

  /// No description provided for @pouch_redetect.
  ///
  /// In zh, this message translates to:
  /// **'重新检测'**
  String get pouch_redetect;

  /// No description provided for @pouch_noPouches.
  ///
  /// In zh, this message translates to:
  /// **'还没有袋子'**
  String get pouch_noPouches;

  /// No description provided for @pouch_newName.
  ///
  /// In zh, this message translates to:
  /// **'新袋子的名字'**
  String get pouch_newName;

  /// No description provided for @pouch_createAndEnter.
  ///
  /// In zh, this message translates to:
  /// **'新建并进入'**
  String get pouch_createAndEnter;

  /// No description provided for @pouch_current.
  ///
  /// In zh, this message translates to:
  /// **'当前'**
  String get pouch_current;

  /// No description provided for @pouch_busy.
  ///
  /// In zh, this message translates to:
  /// **'请稍候'**
  String get pouch_busy;

  /// No description provided for @pouch_loginFailed.
  ///
  /// In zh, this message translates to:
  /// **'登录失败'**
  String get pouch_loginFailed;

  /// No description provided for @pouch_createFailed.
  ///
  /// In zh, this message translates to:
  /// **'没能建好袋子'**
  String get pouch_createFailed;

  /// No description provided for @pouch_nameRequired.
  ///
  /// In zh, this message translates to:
  /// **'袋子需要一个名字'**
  String get pouch_nameRequired;

  /// No description provided for @pouch_hostOffline.
  ///
  /// In zh, this message translates to:
  /// **'连不上这台主机'**
  String get pouch_hostOffline;

  /// No description provided for @pouch_startFailed.
  ///
  /// In zh, this message translates to:
  /// **'没能启动 shepaw'**
  String get pouch_startFailed;

  /// No description provided for @pouch_pairFirst.
  ///
  /// In zh, this message translates to:
  /// **'先和一台装了 shepaw 的电脑配对'**
  String get pouch_pairFirst;

  /// No description provided for @pouch_pair.
  ///
  /// In zh, this message translates to:
  /// **'去配对'**
  String get pouch_pair;

  /// No description provided for @pouch_addHost.
  ///
  /// In zh, this message translates to:
  /// **'添加主机'**
  String get pouch_addHost;

  /// No description provided for @pouch_reloginTitle.
  ///
  /// In zh, this message translates to:
  /// **'主机要求重新登录'**
  String get pouch_reloginTitle;

  /// No description provided for @pouch_reloginBody.
  ///
  /// In zh, this message translates to:
  /// **'输入主机密码，恢复后会自动继续'**
  String get pouch_reloginBody;

  /// No description provided for @pouch_reloginAction.
  ///
  /// In zh, this message translates to:
  /// **'去登录'**
  String get pouch_reloginAction;

  /// No description provided for @settings_switchPouch.
  ///
  /// In zh, this message translates to:
  /// **'切换储物袋'**
  String get settings_switchPouch;

  /// No description provided for @settings_switchPouchCurrent.
  ///
  /// In zh, this message translates to:
  /// **'当前：{pouch} · {host}'**
  String settings_switchPouchCurrent(String pouch, String host);

  /// No description provided for @settings_renamePouch.
  ///
  /// In zh, this message translates to:
  /// **'储物袋名称'**
  String get settings_renamePouch;

  /// No description provided for @settings_renamePouchFailed.
  ///
  /// In zh, this message translates to:
  /// **'没能改名：{reason}'**
  String settings_renamePouchFailed(String reason);

  /// No description provided for @settings_switchPouchConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'切换储物袋'**
  String get settings_switchPouchConfirmTitle;

  /// No description provided for @settings_switchPouchConfirm.
  ///
  /// In zh, this message translates to:
  /// **'会断开当前主机，并清除这台设备上的登录凭据。当前会话会结束，未发送的草稿和待审批也会离开这一页，之后需要重新登录。'**
  String get settings_switchPouchConfirm;

  /// No description provided for @addAgent_title.
  ///
  /// In zh, this message translates to:
  /// **'添加 Agent 实例'**
  String get addAgent_title;

  /// No description provided for @addAgent_device.
  ///
  /// In zh, this message translates to:
  /// **'设备'**
  String get addAgent_device;

  /// No description provided for @addAgent_engine.
  ///
  /// In zh, this message translates to:
  /// **'引擎'**
  String get addAgent_engine;

  /// No description provided for @addAgent_sessionMode.
  ///
  /// In zh, this message translates to:
  /// **'会话模式'**
  String get addAgent_sessionMode;

  /// No description provided for @addAgent_name.
  ///
  /// In zh, this message translates to:
  /// **'名称'**
  String get addAgent_name;

  /// No description provided for @addAgent_cwd.
  ///
  /// In zh, this message translates to:
  /// **'工作目录'**
  String get addAgent_cwd;

  /// No description provided for @addAgent_browse.
  ///
  /// In zh, this message translates to:
  /// **'浏览'**
  String get addAgent_browse;

  /// No description provided for @addAgent_additional.
  ///
  /// In zh, this message translates to:
  /// **'附加目录'**
  String get addAgent_additional;

  /// No description provided for @addAgent_addDirectory.
  ///
  /// In zh, this message translates to:
  /// **'添加目录'**
  String get addAgent_addDirectory;

  /// No description provided for @addAgent_submit.
  ///
  /// In zh, this message translates to:
  /// **'创建并打开'**
  String get addAgent_submit;

  /// No description provided for @addAgent_noEngines.
  ///
  /// In zh, this message translates to:
  /// **'这台设备上还没有装好的引擎'**
  String get addAgent_noEngines;

  /// No description provided for @addAgent_syncing.
  ///
  /// In zh, this message translates to:
  /// **'已创建，名单同步中'**
  String get addAgent_syncing;

  /// No description provided for @addAgent_searchEngines.
  ///
  /// In zh, this message translates to:
  /// **'搜索引擎'**
  String get addAgent_searchEngines;

  /// No description provided for @addAgent_online.
  ///
  /// In zh, this message translates to:
  /// **'在线'**
  String get addAgent_online;

  /// No description provided for @addAgent_offline.
  ///
  /// In zh, this message translates to:
  /// **'离线'**
  String get addAgent_offline;

  /// No description provided for @addAgent_available.
  ///
  /// In zh, this message translates to:
  /// **'可用'**
  String get addAgent_available;

  /// No description provided for @addAgent_unavailable.
  ///
  /// In zh, this message translates to:
  /// **'不可用'**
  String get addAgent_unavailable;

  /// No description provided for @addAgent_configure.
  ///
  /// In zh, this message translates to:
  /// **'去配置'**
  String get addAgent_configure;

  /// No description provided for @addAgent_setupTitle.
  ///
  /// In zh, this message translates to:
  /// **'配置 {name}'**
  String addAgent_setupTitle(String name);

  /// No description provided for @addAgent_setupIntro.
  ///
  /// In zh, this message translates to:
  /// **'这台主机上还不能启动这个引擎。按文档装好并登录之后，回到添加页面再选一次。'**
  String get addAgent_setupIntro;

  /// No description provided for @addAgent_node.
  ///
  /// In zh, this message translates to:
  /// **'节点'**
  String get addAgent_node;

  /// No description provided for @addAgent_nodeOffline.
  ///
  /// In zh, this message translates to:
  /// **'{name} 离线，重新连上之前不能在上面添加实例'**
  String addAgent_nodeOffline(String name);

  /// No description provided for @addAgent_setupIntroOnNode.
  ///
  /// In zh, this message translates to:
  /// **'{node} 上还不能启动这个引擎。在这个节点上按文档装好并登录之后，回到添加页面再选一次。'**
  String addAgent_setupIntroOnNode(String node);

  /// No description provided for @addAgent_setupCommand.
  ///
  /// In zh, this message translates to:
  /// **'启动命令'**
  String get addAgent_setupCommand;

  /// No description provided for @addAgent_openDocs.
  ///
  /// In zh, this message translates to:
  /// **'查看文档'**
  String get addAgent_openDocs;

  /// No description provided for @addAgent_redetect.
  ///
  /// In zh, this message translates to:
  /// **'重新检测'**
  String get addAgent_redetect;

  /// No description provided for @pouchGate_initTitle.
  ///
  /// In zh, this message translates to:
  /// **'创建储物袋'**
  String get pouchGate_initTitle;

  /// No description provided for @pouchGate_initBody.
  ///
  /// In zh, this message translates to:
  /// **'这台电脑会成为主机。名称只是给人看的，储物袋 ID 才是身份。'**
  String get pouchGate_initBody;

  /// No description provided for @pouchGate_unlockTitle.
  ///
  /// In zh, this message translates to:
  /// **'进入储物袋'**
  String get pouchGate_unlockTitle;

  /// No description provided for @pouchGate_unlockBody.
  ///
  /// In zh, this message translates to:
  /// **'选择要进入的储物袋，再输入密码。'**
  String get pouchGate_unlockBody;

  /// No description provided for @pouchGate_name.
  ///
  /// In zh, this message translates to:
  /// **'储物袋名称'**
  String get pouchGate_name;

  /// No description provided for @pouchGate_nameHint.
  ///
  /// In zh, this message translates to:
  /// **'例如：我的储物袋'**
  String get pouchGate_nameHint;

  /// No description provided for @pouchGate_create.
  ///
  /// In zh, this message translates to:
  /// **'创建并进入'**
  String get pouchGate_create;

  /// No description provided for @pouchGate_enter.
  ///
  /// In zh, this message translates to:
  /// **'进入'**
  String get pouchGate_enter;

  /// No description provided for @pouchGate_missing.
  ///
  /// In zh, this message translates to:
  /// **'没有这只储物袋'**
  String get pouchGate_missing;

  /// No description provided for @pouchGate_ambiguous.
  ///
  /// In zh, this message translates to:
  /// **'有多只同名储物袋。名称不是身份，请改用上次进入的那一只。'**
  String get pouchGate_ambiguous;

  /// No description provided for @pouchGate_remote.
  ///
  /// In zh, this message translates to:
  /// **'主机在另一台电脑上'**
  String get pouchGate_remote;

  /// No description provided for @hostConfig_title.
  ///
  /// In zh, this message translates to:
  /// **'主机配置'**
  String get hostConfig_title;

  /// No description provided for @hostConfig_subtitle.
  ///
  /// In zh, this message translates to:
  /// **'外网 Channel，让别的网络上的手机连上这台主机'**
  String get hostConfig_subtitle;

  /// No description provided for @hostConfig_enabled.
  ///
  /// In zh, this message translates to:
  /// **'启用外网连接'**
  String get hostConfig_enabled;

  /// No description provided for @hostConfig_server.
  ///
  /// In zh, this message translates to:
  /// **'Channel 服务地址'**
  String get hostConfig_server;

  /// No description provided for @hostConfig_serverHint.
  ///
  /// In zh, this message translates to:
  /// **'https://channel.example.com'**
  String get hostConfig_serverHint;

  /// No description provided for @hostConfig_id.
  ///
  /// In zh, this message translates to:
  /// **'Channel ID'**
  String get hostConfig_id;

  /// No description provided for @hostConfig_secret.
  ///
  /// In zh, this message translates to:
  /// **'密钥'**
  String get hostConfig_secret;

  /// No description provided for @hostConfig_alias.
  ///
  /// In zh, this message translates to:
  /// **'别名'**
  String get hostConfig_alias;

  /// No description provided for @hostConfig_aliasHint.
  ///
  /// In zh, this message translates to:
  /// **'可选。有别名时外网地址用 /c/别名'**
  String get hostConfig_aliasHint;

  /// No description provided for @hostConfig_publicUrl.
  ///
  /// In zh, this message translates to:
  /// **'外网地址'**
  String get hostConfig_publicUrl;

  /// No description provided for @hostConfig_hint.
  ///
  /// In zh, this message translates to:
  /// **'保存后主机会连上 Channel。同一局域网仍走本机地址，外网手机用上面的地址配对。'**
  String get hostConfig_hint;

  /// No description provided for @hostConfig_saved.
  ///
  /// In zh, this message translates to:
  /// **'已保存'**
  String get hostConfig_saved;

  /// No description provided for @hostConfig_needCli.
  ///
  /// In zh, this message translates to:
  /// **'这台电脑上没有主机程序'**
  String get hostConfig_needCli;

  /// No description provided for @hostConfig_failed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败: {error}'**
  String hostConfig_failed(String error);

  /// No description provided for @hostSetup_title.
  ///
  /// In zh, this message translates to:
  /// **'把主机放在哪里？'**
  String get hostSetup_title;

  /// No description provided for @hostSetup_intro.
  ///
  /// In zh, this message translates to:
  /// **'主机保存你的储物袋、惜宝和智能体，需要一直开着。'**
  String get hostSetup_intro;

  /// No description provided for @hostSetup_thisComputer.
  ///
  /// In zh, this message translates to:
  /// **'用这台电脑当主机'**
  String get hostSetup_thisComputer;

  /// No description provided for @hostSetup_thisComputerDesc.
  ///
  /// In zh, this message translates to:
  /// **'安装应用自带的 Shepaw 主机并启动'**
  String get hostSetup_thisComputerDesc;

  /// No description provided for @hostSetup_recommended.
  ///
  /// In zh, this message translates to:
  /// **'推荐'**
  String get hostSetup_recommended;

  /// No description provided for @hostSetup_installAndStart.
  ///
  /// In zh, this message translates to:
  /// **'一键安装并开始'**
  String get hostSetup_installAndStart;

  /// No description provided for @hostSetup_remote.
  ///
  /// In zh, this message translates to:
  /// **'连接另一台电脑上的主机'**
  String get hostSetup_remote;

  /// No description provided for @hostSetup_remoteDesc.
  ///
  /// In zh, this message translates to:
  /// **'主机已经装在家里或公司的电脑上'**
  String get hostSetup_remoteDesc;

  /// No description provided for @hostSetup_goConnect.
  ///
  /// In zh, this message translates to:
  /// **'去连接'**
  String get hostSetup_goConnect;

  /// No description provided for @hostSetup_redetect.
  ///
  /// In zh, this message translates to:
  /// **'我已经装过 shepaw · 重新检测'**
  String get hostSetup_redetect;

  /// No description provided for @hostSetup_afterCopy.
  ///
  /// In zh, this message translates to:
  /// **'装好后点重新检测'**
  String get hostSetup_afterCopy;

  /// No description provided for @hostSetup_switchRemote.
  ///
  /// In zh, this message translates to:
  /// **'不想放在这台电脑？连接另一台电脑上的主机'**
  String get hostSetup_switchRemote;

  /// No description provided for @hostInstall_copyCommand.
  ///
  /// In zh, this message translates to:
  /// **'复制安装命令'**
  String get hostInstall_copyCommand;

  /// No description provided for @hostStart_starting.
  ///
  /// In zh, this message translates to:
  /// **'正在启动主机…'**
  String get hostStart_starting;

  /// No description provided for @onboarding_agentCardTitle.
  ///
  /// In zh, this message translates to:
  /// **'让惜宝有帮手'**
  String get onboarding_agentCardTitle;

  /// No description provided for @onboarding_agentCardBody.
  ///
  /// In zh, this message translates to:
  /// **'在主机上添加一个编程智能体，比如 Claude Code、Codex。'**
  String get onboarding_agentCardBody;

  /// No description provided for @onboarding_agentCardLater.
  ///
  /// In zh, this message translates to:
  /// **'稍后'**
  String get onboarding_agentCardLater;

  /// No description provided for @remoteHost_intro.
  ///
  /// In zh, this message translates to:
  /// **'在主机那台电脑上打开终端，执行：'**
  String get remoteHost_intro;

  /// No description provided for @remoteHost_pasteHint.
  ///
  /// In zh, this message translates to:
  /// **'把终端里打印出来的 shepaw://peer?... 链接粘贴到下面：'**
  String get remoteHost_pasteHint;

  /// No description provided for @remoteHost_connect.
  ///
  /// In zh, this message translates to:
  /// **'连接'**
  String get remoteHost_connect;

  /// No description provided for @remoteHost_scan.
  ///
  /// In zh, this message translates to:
  /// **'扫描二维码'**
  String get remoteHost_scan;

  /// No description provided for @remoteHost_offline.
  ///
  /// In zh, this message translates to:
  /// **'主机已记下，但现在连不上。确认那台电脑开着、和这台在同一网络，或者已经开启隧道'**
  String get remoteHost_offline;

  /// No description provided for @remoteHost_enterAnyway.
  ///
  /// In zh, this message translates to:
  /// **'仍然进入'**
  String get remoteHost_enterAnyway;

  /// No description provided for @pouch_notInstalled.
  ///
  /// In zh, this message translates to:
  /// **'未安装 · 去安装'**
  String get pouch_notInstalled;

  /// No description provided for @pouch_defaultName.
  ///
  /// In zh, this message translates to:
  /// **'我的储物袋'**
  String get pouch_defaultName;

  /// No description provided for @phoneAuth_setTitle.
  ///
  /// In zh, this message translates to:
  /// **'先在电脑上创建储物袋'**
  String get phoneAuth_setTitle;

  /// No description provided for @phoneAuth_setBody.
  ///
  /// In zh, this message translates to:
  /// **'这台主机还没有初始化。在电脑上打开惜宝，创建储物袋并设置密码，然后回到这里。'**
  String get phoneAuth_setBody;

  /// No description provided for @phoneAuth_confirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认登录密码'**
  String get phoneAuth_confirmTitle;

  /// No description provided for @phoneAuth_confirmBody.
  ///
  /// In zh, this message translates to:
  /// **'这只储物袋已经设了密码，配对之后再确认一次。'**
  String get phoneAuth_confirmBody;

  /// No description provided for @phoneAuth_loginBody.
  ///
  /// In zh, this message translates to:
  /// **'输入储物袋名称和密码。名称只是给人看的，身份是储物袋 ID。'**
  String get phoneAuth_loginBody;

  /// No description provided for @phoneAuth_forgotBody.
  ///
  /// In zh, this message translates to:
  /// **'手机不能重设密码。在主机那台电脑上执行 shepaw password set，或打开那台电脑上的惜宝，用「忘记密码」重设。'**
  String get phoneAuth_forgotBody;

  /// No description provided for @phoneAuth_repair.
  ///
  /// In zh, this message translates to:
  /// **'重新配对'**
  String get phoneAuth_repair;

  /// No description provided for @phoneAuth_setAndEnter.
  ///
  /// In zh, this message translates to:
  /// **'我已经创建好了'**
  String get phoneAuth_setAndEnter;

  /// No description provided for @phoneAuth_hostResetTitle.
  ///
  /// In zh, this message translates to:
  /// **'重设主机密码'**
  String get phoneAuth_hostResetTitle;

  /// No description provided for @phoneAuth_hostResetBody.
  ///
  /// In zh, this message translates to:
  /// **'这会改掉主机上的登录密码，之后每台手机和电脑都用新密码。也可以在终端执行 shepaw password set。'**
  String get phoneAuth_hostResetBody;

  /// No description provided for @phoneAuth_newPassword.
  ///
  /// In zh, this message translates to:
  /// **'新密码'**
  String get phoneAuth_newPassword;

  /// No description provided for @phoneAuth_confirmPassword.
  ///
  /// In zh, this message translates to:
  /// **'再输入一次'**
  String get phoneAuth_confirmPassword;

  /// No description provided for @pouch_namedBag.
  ///
  /// In zh, this message translates to:
  /// **'{name}的储物袋'**
  String pouch_namedBag(String name);

  /// No description provided for @flow_kindSeq.
  ///
  /// In zh, this message translates to:
  /// **'依次 · {id}'**
  String flow_kindSeq(String id);

  /// No description provided for @flow_kindPar.
  ///
  /// In zh, this message translates to:
  /// **'并行 · {count} 项'**
  String flow_kindPar(int count);

  /// No description provided for @flow_kindLoop.
  ///
  /// In zh, this message translates to:
  /// **'循环 · {id}'**
  String flow_kindLoop(String id);

  /// No description provided for @flow_kindLoopRound.
  ///
  /// In zh, this message translates to:
  /// **'循环 · 第 {round} 轮'**
  String flow_kindLoopRound(int round);

  /// No description provided for @flow_kindIf.
  ///
  /// In zh, this message translates to:
  /// **'条件 · {id}'**
  String flow_kindIf(String id);

  /// No description provided for @flow_kindMap.
  ///
  /// In zh, this message translates to:
  /// **'逐项 · {id}'**
  String flow_kindMap(String id);

  /// No description provided for @flow_kindPlan.
  ///
  /// In zh, this message translates to:
  /// **'运行时生成 · {id}'**
  String flow_kindPlan(String id);

  /// No description provided for @flow_kindCall.
  ///
  /// In zh, this message translates to:
  /// **'子流程 · {id}'**
  String flow_kindCall(String id);

  /// No description provided for @flow_kindGate.
  ///
  /// In zh, this message translates to:
  /// **'等你确认 · {id}'**
  String flow_kindGate(String id);

  /// No description provided for @flow_kindSet.
  ///
  /// In zh, this message translates to:
  /// **'赋值 · {id}'**
  String flow_kindSet(String id);

  /// No description provided for @flow_kindOther.
  ///
  /// In zh, this message translates to:
  /// **'{kind} · {id}'**
  String flow_kindOther(String kind, String id);

  /// No description provided for @flow_nodePending.
  ///
  /// In zh, this message translates to:
  /// **'等待'**
  String get flow_nodePending;

  /// No description provided for @flow_nodeRunning.
  ///
  /// In zh, this message translates to:
  /// **'进行中'**
  String get flow_nodeRunning;

  /// No description provided for @flow_nodeDone.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get flow_nodeDone;

  /// No description provided for @flow_nodeHalted.
  ///
  /// In zh, this message translates to:
  /// **'已停下'**
  String get flow_nodeHalted;

  /// No description provided for @flow_nodeFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get flow_nodeFailed;

  /// No description provided for @flow_nodeSkipped.
  ///
  /// In zh, this message translates to:
  /// **'跳过'**
  String get flow_nodeSkipped;

  /// No description provided for @flow_nodeCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已取消'**
  String get flow_nodeCancelled;

  /// No description provided for @flow_runRunning.
  ///
  /// In zh, this message translates to:
  /// **'进行中'**
  String get flow_runRunning;

  /// No description provided for @flow_runSucceeded.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get flow_runSucceeded;

  /// No description provided for @flow_runFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get flow_runFailed;

  /// No description provided for @flow_runCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已取消'**
  String get flow_runCancelled;

  /// No description provided for @flow_runTitle.
  ///
  /// In zh, this message translates to:
  /// **'工作流运行'**
  String get flow_runTitle;

  /// No description provided for @flow_cancelRun.
  ///
  /// In zh, this message translates to:
  /// **'取消运行'**
  String get flow_cancelRun;

  /// No description provided for @flow_cancelRunTitle.
  ///
  /// In zh, this message translates to:
  /// **'取消这次运行？'**
  String get flow_cancelRunTitle;

  /// No description provided for @flow_cancelRunBody.
  ///
  /// In zh, this message translates to:
  /// **'正在做的步骤会被叫停，已经完成的不受影响。'**
  String get flow_cancelRunBody;

  /// No description provided for @flow_keepWaiting.
  ///
  /// In zh, this message translates to:
  /// **'再等等'**
  String get flow_keepWaiting;

  /// No description provided for @flow_refresh.
  ///
  /// In zh, this message translates to:
  /// **'刷新'**
  String get flow_refresh;

  /// No description provided for @flow_runLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'读不到这次运行（主机不在线或运行不存在）'**
  String get flow_runLoadFailed;

  /// No description provided for @flow_noData.
  ///
  /// In zh, this message translates to:
  /// **'没有数据'**
  String get flow_noData;

  /// No description provided for @flow_answerFailed.
  ///
  /// In zh, this message translates to:
  /// **'作答失败'**
  String get flow_answerFailed;

  /// No description provided for @flow_cancelFailed.
  ///
  /// In zh, this message translates to:
  /// **'取消失败'**
  String get flow_cancelFailed;

  /// No description provided for @flow_hostNoReply.
  ///
  /// In zh, this message translates to:
  /// **'主机没有回应'**
  String get flow_hostNoReply;

  /// No description provided for @flow_statusLine.
  ///
  /// In zh, this message translates to:
  /// **'状态：{status}'**
  String flow_statusLine(String status);

  /// No description provided for @flow_attemptSuffix.
  ///
  /// In zh, this message translates to:
  /// **' · 第 {n} 次尝试'**
  String flow_attemptSuffix(int n);

  /// No description provided for @flow_viewSession.
  ///
  /// In zh, this message translates to:
  /// **'查看会话'**
  String get flow_viewSession;

  /// No description provided for @flow_sessionPreparing.
  ///
  /// In zh, this message translates to:
  /// **'正在准备会话，请稍后再点'**
  String get flow_sessionPreparing;

  /// No description provided for @flow_tasksUsed.
  ///
  /// In zh, this message translates to:
  /// **'已派活 {count} 次'**
  String flow_tasksUsed(int count);

  /// No description provided for @folder_group.
  ///
  /// In zh, this message translates to:
  /// **'群聊'**
  String get folder_group;

  /// No description provided for @folder_delegated.
  ///
  /// In zh, this message translates to:
  /// **'其他 Agent 发起'**
  String get folder_delegated;

  /// No description provided for @folder_flow.
  ///
  /// In zh, this message translates to:
  /// **'工作流'**
  String get folder_flow;

  /// No description provided for @folder_ide.
  ///
  /// In zh, this message translates to:
  /// **'引擎客户端'**
  String get folder_ide;

  /// No description provided for @folder_terminal.
  ///
  /// In zh, this message translates to:
  /// **'引擎终端'**
  String get folder_terminal;

  /// No description provided for @folder_tileTitle.
  ///
  /// In zh, this message translates to:
  /// **'{label} · {count}'**
  String folder_tileTitle(String label, int count);

  /// No description provided for @folder_retry.
  ///
  /// In zh, this message translates to:
  /// **'读取失败，点此重试'**
  String get folder_retry;

  /// No description provided for @folder_empty.
  ///
  /// In zh, this message translates to:
  /// **'这里还没有会话'**
  String get folder_empty;

  /// No description provided for @folder_loadMore.
  ///
  /// In zh, this message translates to:
  /// **'加载更多'**
  String get folder_loadMore;

  /// No description provided for @folder_fork.
  ///
  /// In zh, this message translates to:
  /// **'分叉到私聊'**
  String get folder_fork;

  /// No description provided for @folder_more.
  ///
  /// In zh, this message translates to:
  /// **'更多'**
  String get folder_more;

  /// No description provided for @folder_forked.
  ///
  /// In zh, this message translates to:
  /// **'已分叉到私聊'**
  String get folder_forked;

  /// No description provided for @folder_forkFailed.
  ///
  /// In zh, this message translates to:
  /// **'分叉失败'**
  String get folder_forkFailed;

  /// No description provided for @folder_runHeader.
  ///
  /// In zh, this message translates to:
  /// **'运行 {run}'**
  String folder_runHeader(String run);

  /// No description provided for @folder_node.
  ///
  /// In zh, this message translates to:
  /// **'节点 {node}'**
  String folder_node(String node);

  /// No description provided for @folder_from.
  ///
  /// In zh, this message translates to:
  /// **'来自 {agent}'**
  String folder_from(String agent);

  /// No description provided for @folder_messageCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条'**
  String folder_messageCount(int count);

  /// No description provided for @folder_groupViewTitle.
  ///
  /// In zh, this message translates to:
  /// **'群聊中的发言'**
  String get folder_groupViewTitle;

  /// No description provided for @folder_groupViewEmpty.
  ///
  /// In zh, this message translates to:
  /// **'这个 Agent 在这个群会话里还没有发言'**
  String get folder_groupViewEmpty;

  /// No description provided for @folder_historyEmpty.
  ///
  /// In zh, this message translates to:
  /// **'主机上没有这个会话可显示的记录'**
  String get folder_historyEmpty;

  /// No description provided for @folder_chipPrivate.
  ///
  /// In zh, this message translates to:
  /// **'私聊'**
  String get folder_chipPrivate;

  /// No description provided for @folder_chipGroup.
  ///
  /// In zh, this message translates to:
  /// **'群聊'**
  String get folder_chipGroup;

  /// No description provided for @folder_chipDelegated.
  ///
  /// In zh, this message translates to:
  /// **'Agent 发起'**
  String get folder_chipDelegated;

  /// No description provided for @folder_chipFlow.
  ///
  /// In zh, this message translates to:
  /// **'工作流'**
  String get folder_chipFlow;

  /// No description provided for @folder_chipIde.
  ///
  /// In zh, this message translates to:
  /// **'IDE'**
  String get folder_chipIde;

  /// No description provided for @folder_chipTerminal.
  ///
  /// In zh, this message translates to:
  /// **'终端'**
  String get folder_chipTerminal;

  /// No description provided for @folder_readOnlyHintDesktop.
  ///
  /// In zh, this message translates to:
  /// **'只读记录 · 悬停点击 ⋮ 可分叉到私聊'**
  String get folder_readOnlyHintDesktop;

  /// No description provided for @folder_readOnlyHintMobile.
  ///
  /// In zh, this message translates to:
  /// **'只读记录 · 长按可分叉到私聊'**
  String get folder_readOnlyHintMobile;

  /// No description provided for @folder_unknownAgent.
  ///
  /// In zh, this message translates to:
  /// **'其他 Agent'**
  String get folder_unknownAgent;

  /// No description provided for @folder_unknownSession.
  ///
  /// In zh, this message translates to:
  /// **'会话记录'**
  String get folder_unknownSession;

  /// No description provided for @flow_designTitle.
  ///
  /// In zh, this message translates to:
  /// **'设计：{name}'**
  String flow_designTitle(String name);

  /// No description provided for @flow_revisionLabel.
  ///
  /// In zh, this message translates to:
  /// **'第 {n} 版'**
  String flow_revisionLabel(int n);

  /// No description provided for @flow_rehearse.
  ///
  /// In zh, this message translates to:
  /// **'演练'**
  String get flow_rehearse;

  /// No description provided for @flow_rehearseStop.
  ///
  /// In zh, this message translates to:
  /// **'结束演练'**
  String get flow_rehearseStop;

  /// No description provided for @flow_rehearsing.
  ///
  /// In zh, this message translates to:
  /// **'演练中：不调用任何 Agent'**
  String get flow_rehearsing;

  /// No description provided for @flow_rehearseFailed.
  ///
  /// In zh, this message translates to:
  /// **'演练走不通：{error}'**
  String flow_rehearseFailed(String error);

  /// No description provided for @flow_diffToggle.
  ///
  /// In zh, this message translates to:
  /// **'与上一版对比'**
  String get flow_diffToggle;

  /// No description provided for @flow_diffSummary.
  ///
  /// In zh, this message translates to:
  /// **'{count} 处改动'**
  String flow_diffSummary(int count);

  /// No description provided for @flow_diffNone.
  ///
  /// In zh, this message translates to:
  /// **'没有改动'**
  String get flow_diffNone;

  /// No description provided for @flow_diffAdded.
  ///
  /// In zh, this message translates to:
  /// **'新增'**
  String get flow_diffAdded;

  /// No description provided for @flow_diffRemoved.
  ///
  /// In zh, this message translates to:
  /// **'已删除：{ids}'**
  String flow_diffRemoved(String ids);

  /// No description provided for @flow_diffChanged.
  ///
  /// In zh, this message translates to:
  /// **'有改动'**
  String get flow_diffChanged;

  /// No description provided for @flow_save.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get flow_save;

  /// No description provided for @flow_saved.
  ///
  /// In zh, this message translates to:
  /// **'已保存为第 {n} 版'**
  String flow_saved(int n);

  /// No description provided for @flow_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败'**
  String get flow_saveFailed;

  /// No description provided for @flow_conflictOverwrite.
  ///
  /// In zh, this message translates to:
  /// **'覆盖为第 {revision} 版之后的新一版'**
  String flow_conflictOverwrite(int revision);

  /// No description provided for @flow_conflictSaveAs.
  ///
  /// In zh, this message translates to:
  /// **'另存为'**
  String get flow_conflictSaveAs;

  /// No description provided for @flow_hasProblems.
  ///
  /// In zh, this message translates to:
  /// **'还有 {count} 个问题，先改好再保存'**
  String flow_hasProblems(int count);

  /// No description provided for @flow_inspectorApply.
  ///
  /// In zh, this message translates to:
  /// **'应用'**
  String get flow_inspectorApply;

  /// No description provided for @flow_inspectorDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除这一步'**
  String get flow_inspectorDelete;

  /// No description provided for @flow_wrapPar.
  ///
  /// In zh, this message translates to:
  /// **'包成并行'**
  String get flow_wrapPar;

  /// No description provided for @flow_wrapLoop.
  ///
  /// In zh, this message translates to:
  /// **'包成循环'**
  String get flow_wrapLoop;

  /// No description provided for @flow_unwrap.
  ///
  /// In zh, this message translates to:
  /// **'拆开'**
  String get flow_unwrap;

  /// No description provided for @flow_addAfter.
  ///
  /// In zh, this message translates to:
  /// **'在后面加一步'**
  String get flow_addAfter;

  /// No description provided for @flow_newStepPrompt.
  ///
  /// In zh, this message translates to:
  /// **'新的一步'**
  String get flow_newStepPrompt;

  /// No description provided for @flow_editFailed.
  ///
  /// In zh, this message translates to:
  /// **'这个改动做不了'**
  String get flow_editFailed;

  /// No description provided for @flow_designLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'读不到这个流程'**
  String get flow_designLoadFailed;

  /// No description provided for @flow_libraryTitle.
  ///
  /// In zh, this message translates to:
  /// **'流程库'**
  String get flow_libraryTitle;

  /// No description provided for @flow_outlineMoveUp.
  ///
  /// In zh, this message translates to:
  /// **'上移'**
  String get flow_outlineMoveUp;

  /// No description provided for @flow_outlineMoveDown.
  ///
  /// In zh, this message translates to:
  /// **'下移'**
  String get flow_outlineMoveDown;

  /// No description provided for @flow_outlineCollapse.
  ///
  /// In zh, this message translates to:
  /// **'展开 / 收起'**
  String get flow_outlineCollapse;

  /// No description provided for @flow_outlineThen.
  ///
  /// In zh, this message translates to:
  /// **'则'**
  String get flow_outlineThen;

  /// No description provided for @flow_outlineElse.
  ///
  /// In zh, this message translates to:
  /// **'否则'**
  String get flow_outlineElse;

  /// No description provided for @flow_new.
  ///
  /// In zh, this message translates to:
  /// **'新建'**
  String get flow_new;

  /// No description provided for @flow_newTitle.
  ///
  /// In zh, this message translates to:
  /// **'新建流程'**
  String get flow_newTitle;

  /// No description provided for @flow_newName.
  ///
  /// In zh, this message translates to:
  /// **'流程名'**
  String get flow_newName;

  /// No description provided for @flow_newNameHint.
  ///
  /// In zh, this message translates to:
  /// **'字母、数字、下划线、点、短横线'**
  String get flow_newNameHint;

  /// No description provided for @flow_newNameInvalid.
  ///
  /// In zh, this message translates to:
  /// **'只能用字母、数字、下划线、点、短横线'**
  String get flow_newNameInvalid;

  /// No description provided for @flow_newNameReserved.
  ///
  /// In zh, this message translates to:
  /// **'这个名字是系统占着的，换一个'**
  String get flow_newNameReserved;

  /// No description provided for @flow_newNameTaken.
  ///
  /// In zh, this message translates to:
  /// **'已经有同名的流程了，换一个'**
  String get flow_newNameTaken;

  /// No description provided for @flow_newBlank.
  ///
  /// In zh, this message translates to:
  /// **'空白流程'**
  String get flow_newBlank;

  /// No description provided for @flow_newBlankHint.
  ///
  /// In zh, this message translates to:
  /// **'从一个空流程开始，自己加步骤'**
  String get flow_newBlankHint;

  /// No description provided for @flow_executorLabel.
  ///
  /// In zh, this message translates to:
  /// **'谁来做'**
  String get flow_executorLabel;

  /// No description provided for @flow_executorRole.
  ///
  /// In zh, this message translates to:
  /// **'角色'**
  String get flow_executorRole;

  /// No description provided for @flow_executorAgent.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get flow_executorAgent;

  /// No description provided for @flow_executorPickAgent.
  ///
  /// In zh, this message translates to:
  /// **'选一个 Agent'**
  String get flow_executorPickAgent;

  /// No description provided for @flow_executorShe.
  ///
  /// In zh, this message translates to:
  /// **'惜宝'**
  String get flow_executorShe;

  /// No description provided for @flow_draftRestoreTitle.
  ///
  /// In zh, this message translates to:
  /// **'有没保存的改动'**
  String get flow_draftRestoreTitle;

  /// No description provided for @flow_draftRestoreBody.
  ///
  /// In zh, this message translates to:
  /// **'上次改的还没保存。要接着改吗？'**
  String get flow_draftRestoreBody;

  /// No description provided for @flow_draftRestore.
  ///
  /// In zh, this message translates to:
  /// **'接着改'**
  String get flow_draftRestore;

  /// No description provided for @flow_draftDiscard.
  ///
  /// In zh, this message translates to:
  /// **'不用了'**
  String get flow_draftDiscard;

  /// No description provided for @flow_draftSwitchBody.
  ///
  /// In zh, this message translates to:
  /// **'这个流程还有改了没保存的地方，切走会丢掉它们。'**
  String get flow_draftSwitchBody;

  /// No description provided for @flow_draftSwitchGo.
  ///
  /// In zh, this message translates to:
  /// **'仍然切走'**
  String get flow_draftSwitchGo;

  /// No description provided for @flow_undo.
  ///
  /// In zh, this message translates to:
  /// **'撤销'**
  String get flow_undo;

  /// No description provided for @flow_redo.
  ///
  /// In zh, this message translates to:
  /// **'重做'**
  String get flow_redo;

  /// No description provided for @flow_diagnosticsTitle.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条诊断'**
  String flow_diagnosticsTitle(int count);

  /// No description provided for @flow_diagnosticsNone.
  ///
  /// In zh, this message translates to:
  /// **'没有诊断：这份定义没问题'**
  String get flow_diagnosticsNone;

  /// No description provided for @flow_diagnosticsCopy.
  ///
  /// In zh, this message translates to:
  /// **'复制'**
  String get flow_diagnosticsCopy;

  /// No description provided for @flow_diagnosticsCopied.
  ///
  /// In zh, this message translates to:
  /// **'已复制'**
  String get flow_diagnosticsCopied;

  /// No description provided for @flow_newSource.
  ///
  /// In zh, this message translates to:
  /// **'从哪开始'**
  String get flow_newSource;

  /// No description provided for @flow_newSourceBlank.
  ///
  /// In zh, this message translates to:
  /// **'空白'**
  String get flow_newSourceBlank;

  /// No description provided for @flow_newSourceTemplate.
  ///
  /// In zh, this message translates to:
  /// **'内置模板'**
  String get flow_newSourceTemplate;

  /// No description provided for @flow_templateModified.
  ///
  /// In zh, this message translates to:
  /// **'已修改'**
  String get flow_templateModified;

  /// No description provided for @flow_newSourceCopy.
  ///
  /// In zh, this message translates to:
  /// **'复制现有'**
  String get flow_newSourceCopy;

  /// No description provided for @flow_headerTitle.
  ///
  /// In zh, this message translates to:
  /// **'流程设置'**
  String get flow_headerTitle;

  /// No description provided for @flow_renameTitle.
  ///
  /// In zh, this message translates to:
  /// **'修改流程名'**
  String get flow_renameTitle;

  /// No description provided for @flow_renameAction.
  ///
  /// In zh, this message translates to:
  /// **'改名'**
  String get flow_renameAction;

  /// No description provided for @flow_renameLeftover.
  ///
  /// In zh, this message translates to:
  /// **'新名字已经存上，但原来的那份没能删掉'**
  String get flow_renameLeftover;

  /// No description provided for @flow_headerBasics.
  ///
  /// In zh, this message translates to:
  /// **'基本信息'**
  String get flow_headerBasics;

  /// No description provided for @flow_headerDescription.
  ///
  /// In zh, this message translates to:
  /// **'说明'**
  String get flow_headerDescription;

  /// No description provided for @flow_headerMaxTasks.
  ///
  /// In zh, this message translates to:
  /// **'最多派多少活（0 不限）'**
  String get flow_headerMaxTasks;

  /// No description provided for @flow_headerTimeout.
  ///
  /// In zh, this message translates to:
  /// **'总超时'**
  String get flow_headerTimeout;

  /// No description provided for @flow_headerInputs.
  ///
  /// In zh, this message translates to:
  /// **'输入'**
  String get flow_headerInputs;

  /// No description provided for @flow_headerInputName.
  ///
  /// In zh, this message translates to:
  /// **'输入名'**
  String get flow_headerInputName;

  /// No description provided for @flow_headerInputType.
  ///
  /// In zh, this message translates to:
  /// **'类型'**
  String get flow_headerInputType;

  /// No description provided for @flow_headerInputRequired.
  ///
  /// In zh, this message translates to:
  /// **'必填'**
  String get flow_headerInputRequired;

  /// No description provided for @flow_headerInputDefault.
  ///
  /// In zh, this message translates to:
  /// **'默认值'**
  String get flow_headerInputDefault;

  /// No description provided for @flow_headerAddInput.
  ///
  /// In zh, this message translates to:
  /// **'加一个输入'**
  String get flow_headerAddInput;

  /// No description provided for @flow_headerRoles.
  ///
  /// In zh, this message translates to:
  /// **'角色'**
  String get flow_headerRoles;

  /// No description provided for @flow_headerRoleName.
  ///
  /// In zh, this message translates to:
  /// **'角色名'**
  String get flow_headerRoleName;

  /// No description provided for @flow_headerRoleDesc.
  ///
  /// In zh, this message translates to:
  /// **'说明'**
  String get flow_headerRoleDesc;

  /// No description provided for @flow_headerAddRole.
  ///
  /// In zh, this message translates to:
  /// **'加一个角色'**
  String get flow_headerAddRole;

  /// No description provided for @flow_headerOutputs.
  ///
  /// In zh, this message translates to:
  /// **'输出'**
  String get flow_headerOutputs;

  /// No description provided for @flow_headerOutputName.
  ///
  /// In zh, this message translates to:
  /// **'输出名'**
  String get flow_headerOutputName;

  /// No description provided for @flow_headerOutputTemplate.
  ///
  /// In zh, this message translates to:
  /// **'模板'**
  String get flow_headerOutputTemplate;

  /// No description provided for @flow_headerAddOutput.
  ///
  /// In zh, this message translates to:
  /// **'加一个输出'**
  String get flow_headerAddOutput;

  /// No description provided for @flow_headerOpen.
  ///
  /// In zh, this message translates to:
  /// **'流程设置'**
  String get flow_headerOpen;

  /// No description provided for @flow_refInsert.
  ///
  /// In zh, this message translates to:
  /// **'插入引用'**
  String get flow_refInsert;

  /// No description provided for @flow_historyTitle.
  ///
  /// In zh, this message translates to:
  /// **'历史版本'**
  String get flow_historyTitle;

  /// No description provided for @flow_historyCurrent.
  ///
  /// In zh, this message translates to:
  /// **'当前版本'**
  String get flow_historyCurrent;

  /// No description provided for @flow_historyNoDiff.
  ///
  /// In zh, this message translates to:
  /// **'和当前版本没有差异'**
  String get flow_historyNoDiff;

  /// No description provided for @flow_historyUseAsDraft.
  ///
  /// In zh, this message translates to:
  /// **'以此版为草稿'**
  String get flow_historyUseAsDraft;

  /// No description provided for @flow_historyOpen.
  ///
  /// In zh, this message translates to:
  /// **'历史版本'**
  String get flow_historyOpen;

  /// No description provided for @flow_runsTitle.
  ///
  /// In zh, this message translates to:
  /// **'最近运行'**
  String get flow_runsTitle;

  /// No description provided for @flow_runsTab.
  ///
  /// In zh, this message translates to:
  /// **'运行记录'**
  String get flow_runsTab;

  /// No description provided for @flow_runPickHint.
  ///
  /// In zh, this message translates to:
  /// **'从左侧选一条运行记录'**
  String get flow_runPickHint;

  /// No description provided for @flow_runsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有运行过'**
  String get flow_runsEmpty;

  /// No description provided for @flow_runsUnknownTime.
  ///
  /// In zh, this message translates to:
  /// **'时间未知'**
  String get flow_runsUnknownTime;

  /// No description provided for @flow_runsJustNow.
  ///
  /// In zh, this message translates to:
  /// **'刚刚'**
  String get flow_runsJustNow;

  /// No description provided for @flow_runsMinutesAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 分钟前'**
  String flow_runsMinutesAgo(int count);

  /// No description provided for @flow_runsHoursAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 小时前'**
  String flow_runsHoursAgo(int count);

  /// No description provided for @flow_runsDaysAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 天前'**
  String flow_runsDaysAgo(int count);

  /// No description provided for @flow_fieldRequired.
  ///
  /// In zh, this message translates to:
  /// **'这个是必填的'**
  String get flow_fieldRequired;

  /// No description provided for @flow_fieldPickInput.
  ///
  /// In zh, this message translates to:
  /// **'引用一个整数输入'**
  String get flow_fieldPickInput;

  /// No description provided for @flow_fieldPickFlow.
  ///
  /// In zh, this message translates to:
  /// **'从流程库选一个子流程'**
  String get flow_fieldPickFlow;

  /// No description provided for @flow_fieldCondExpr.
  ///
  /// In zh, this message translates to:
  /// **'表达式'**
  String get flow_fieldCondExpr;

  /// No description provided for @flow_fieldCondJudge.
  ///
  /// In zh, this message translates to:
  /// **'让人判断'**
  String get flow_fieldCondJudge;

  /// No description provided for @flow_fieldCondWho.
  ///
  /// In zh, this message translates to:
  /// **'问谁（如 owner）'**
  String get flow_fieldCondWho;

  /// No description provided for @flow_fieldCondAsk.
  ///
  /// In zh, this message translates to:
  /// **'问题'**
  String get flow_fieldCondAsk;

  /// No description provided for @flow_fieldAddRow.
  ///
  /// In zh, this message translates to:
  /// **'加一行'**
  String get flow_fieldAddRow;

  /// No description provided for @flow_fieldKey.
  ///
  /// In zh, this message translates to:
  /// **'名'**
  String get flow_fieldKey;

  /// No description provided for @flow_fieldValue.
  ///
  /// In zh, this message translates to:
  /// **'值'**
  String get flow_fieldValue;

  /// No description provided for @flow_fieldType.
  ///
  /// In zh, this message translates to:
  /// **'类型'**
  String get flow_fieldType;

  /// No description provided for @flow_fieldEnum.
  ///
  /// In zh, this message translates to:
  /// **'枚举'**
  String get flow_fieldEnum;

  /// No description provided for @flow_fieldEnumValues.
  ///
  /// In zh, this message translates to:
  /// **'可选项（逗号分隔）'**
  String get flow_fieldEnumValues;

  /// No description provided for @flow_outlineMenu.
  ///
  /// In zh, this message translates to:
  /// **'更多操作'**
  String get flow_outlineMenu;

  /// No description provided for @flow_outlineAddChild.
  ///
  /// In zh, this message translates to:
  /// **'加子步骤'**
  String get flow_outlineAddChild;

  /// No description provided for @flow_outlineRetype.
  ///
  /// In zh, this message translates to:
  /// **'改类型'**
  String get flow_outlineRetype;

  /// No description provided for @flow_outlineIndent.
  ///
  /// In zh, this message translates to:
  /// **'缩进'**
  String get flow_outlineIndent;

  /// No description provided for @flow_outlineMoveInto.
  ///
  /// In zh, this message translates to:
  /// **'移进「{id}」'**
  String flow_outlineMoveInto(String id);

  /// No description provided for @flow_outlineWrapWith.
  ///
  /// In zh, this message translates to:
  /// **'和上一步一起包成'**
  String get flow_outlineWrapWith;

  /// No description provided for @flow_outlineMoveToBranch.
  ///
  /// In zh, this message translates to:
  /// **'移到另一支'**
  String get flow_outlineMoveToBranch;

  /// No description provided for @flow_startTitle.
  ///
  /// In zh, this message translates to:
  /// **'运行 {name}'**
  String flow_startTitle(String name);

  /// No description provided for @flow_startRun.
  ///
  /// In zh, this message translates to:
  /// **'运行'**
  String get flow_startRun;

  /// No description provided for @flow_startRunsSaved.
  ///
  /// In zh, this message translates to:
  /// **'开跑用的是库里保存的第 {revision} 版，不是你正在改的草稿'**
  String flow_startRunsSaved(int revision);

  /// No description provided for @flow_startSaveFirst.
  ///
  /// In zh, this message translates to:
  /// **'先保存成新一版再跑'**
  String get flow_startSaveFirst;

  /// No description provided for @flow_startInputRequired.
  ///
  /// In zh, this message translates to:
  /// **'「{name}」是必填的'**
  String flow_startInputRequired(String name);

  /// No description provided for @flow_startRoleUnbound.
  ///
  /// In zh, this message translates to:
  /// **'角色「{role}」还没选 Agent'**
  String flow_startRoleUnbound(String role);

  /// No description provided for @flow_startRolesAutoBound.
  ///
  /// In zh, this message translates to:
  /// **'由群成员角色自动绑定'**
  String get flow_startRolesAutoBound;

  /// No description provided for @flow_outlineDeleteBody.
  ///
  /// In zh, this message translates to:
  /// **'删掉 `{id}` 和它下面的所有步骤。'**
  String flow_outlineDeleteBody(String id);

  /// No description provided for @flow_libraryEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有流程'**
  String get flow_libraryEmpty;

  /// No description provided for @flow_workspaceNoHost.
  ///
  /// In zh, this message translates to:
  /// **'没有连上主机'**
  String get flow_workspaceNoHost;

  /// No description provided for @flow_workspaceSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'编排、演练、运行工作流'**
  String get flow_workspaceSubtitle;

  /// No description provided for @flow_startFailed.
  ///
  /// In zh, this message translates to:
  /// **'开跑失败'**
  String get flow_startFailed;

  /// No description provided for @flow_talkHint.
  ///
  /// In zh, this message translates to:
  /// **'说说要怎么改这几个节点'**
  String get flow_talkHint;

  /// No description provided for @flow_talkHintNoSelection.
  ///
  /// In zh, this message translates to:
  /// **'长按节点选中它，再说要怎么改'**
  String get flow_talkHintNoSelection;

  /// No description provided for @flow_talkSend.
  ///
  /// In zh, this message translates to:
  /// **'发给群主'**
  String get flow_talkSend;

  /// No description provided for @flow_talkSelectHint.
  ///
  /// In zh, this message translates to:
  /// **'长按节点可选中（可多选）'**
  String get flow_talkSelectHint;

  /// No description provided for @flow_rehearseChoose.
  ///
  /// In zh, this message translates to:
  /// **'走到这儿要你选一下'**
  String get flow_rehearseChoose;

  /// No description provided for @flow_deleteRun.
  ///
  /// In zh, this message translates to:
  /// **'删除运行'**
  String get flow_deleteRun;

  /// No description provided for @flow_deleteRunTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除这次运行？'**
  String get flow_deleteRunTitle;

  /// No description provided for @flow_deleteRunBody.
  ///
  /// In zh, this message translates to:
  /// **'运行记录、节点的输出和它的节点会话都会清掉，这一步做不回来。'**
  String get flow_deleteRunBody;

  /// No description provided for @flow_deleteRunFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败'**
  String get flow_deleteRunFailed;

  /// No description provided for @sessionSearchFoldedSection.
  ///
  /// In zh, this message translates to:
  /// **'群聊 / 工作流 / 引擎会话'**
  String get sessionSearchFoldedSection;

  /// No description provided for @flow_validate.
  ///
  /// In zh, this message translates to:
  /// **'校验'**
  String get flow_validate;

  /// No description provided for @flow_source.
  ///
  /// In zh, this message translates to:
  /// **'源码'**
  String get flow_source;

  /// No description provided for @flow_sourceCommentHint.
  ///
  /// In zh, this message translates to:
  /// **'改完应用会重新生成整份定义，注释不会保留'**
  String get flow_sourceCommentHint;

  /// No description provided for @flow_readOnlyHostHint.
  ///
  /// In zh, this message translates to:
  /// **'这台主机不支持部分编辑操作，当前为只读；升级主机后可编辑'**
  String get flow_readOnlyHostHint;

  /// No description provided for @flow_sourceApply.
  ///
  /// In zh, this message translates to:
  /// **'用这份'**
  String get flow_sourceApply;

  /// No description provided for @flow_patchNode.
  ///
  /// In zh, this message translates to:
  /// **'改写还没跑到的部分'**
  String get flow_patchNode;

  /// No description provided for @flow_patchApply.
  ///
  /// In zh, this message translates to:
  /// **'交给主机改写'**
  String get flow_patchApply;

  /// No description provided for @flow_patchNotFound.
  ///
  /// In zh, this message translates to:
  /// **'这段改不了（找不到它所在的容器）'**
  String get flow_patchNotFound;

  /// No description provided for @flow_patchNotAList.
  ///
  /// In zh, this message translates to:
  /// **'要写成一组步骤（JSON 数组）'**
  String get flow_patchNotAList;

  /// No description provided for @flow_patchFailed.
  ///
  /// In zh, this message translates to:
  /// **'改写失败'**
  String get flow_patchFailed;

  /// No description provided for @sessionSearchTitle.
  ///
  /// In zh, this message translates to:
  /// **'搜索会话'**
  String get sessionSearchTitle;

  /// No description provided for @sessionSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'私聊、群聊、工作流、终端都在这儿找'**
  String get sessionSearchHint;

  /// No description provided for @sessionSearchEmpty.
  ///
  /// In zh, this message translates to:
  /// **'没有找到匹配的会话'**
  String get sessionSearchEmpty;

  /// No description provided for @unlock_welcomeBack.
  ///
  /// In zh, this message translates to:
  /// **'欢迎回来，{name}'**
  String unlock_welcomeBack(String name);

  /// No description provided for @unlock_welcomeBackPlain.
  ///
  /// In zh, this message translates to:
  /// **'欢迎回来'**
  String get unlock_welcomeBackPlain;

  /// No description provided for @unlock_hostLine.
  ///
  /// In zh, this message translates to:
  /// **'主机 {host}'**
  String unlock_hostLine(String host);

  /// No description provided for @unlock_hostThisComputer.
  ///
  /// In zh, this message translates to:
  /// **'这台电脑'**
  String get unlock_hostThisComputer;

  /// No description provided for @unlock_hostLocal.
  ///
  /// In zh, this message translates to:
  /// **'本机'**
  String get unlock_hostLocal;

  /// No description provided for @unlock_hostRemote.
  ///
  /// In zh, this message translates to:
  /// **'远端'**
  String get unlock_hostRemote;

  /// No description provided for @unlock_enter.
  ///
  /// In zh, this message translates to:
  /// **'进入'**
  String get unlock_enter;

  /// No description provided for @unlock_entering.
  ///
  /// In zh, this message translates to:
  /// **'正在进入…'**
  String get unlock_entering;

  /// No description provided for @unlock_whyCredential.
  ///
  /// In zh, this message translates to:
  /// **'主机密码改过，或这台设备被移除过，请重新输入'**
  String get unlock_whyCredential;

  /// No description provided for @unlock_whyRestarted.
  ///
  /// In zh, this message translates to:
  /// **'主机重启了，输入密码后会接着刚才的对话'**
  String get unlock_whyRestarted;

  /// No description provided for @unlock_whyInvite.
  ///
  /// In zh, this message translates to:
  /// **'加入码已失效，请输入主机密码，或在已登录的设备上换一个加入码'**
  String get unlock_whyInvite;

  /// No description provided for @unlock_lockedCountdown.
  ///
  /// In zh, this message translates to:
  /// **'{seconds} 秒后再试'**
  String unlock_lockedCountdown(String seconds);

  /// No description provided for @unlock_wrongPassword.
  ///
  /// In zh, this message translates to:
  /// **'密码不对'**
  String get unlock_wrongPassword;

  /// No description provided for @unlock_tooManyAttempts.
  ///
  /// In zh, this message translates to:
  /// **'试错太多次'**
  String get unlock_tooManyAttempts;

  /// No description provided for @unlock_forgot.
  ///
  /// In zh, this message translates to:
  /// **'忘记密码？'**
  String get unlock_forgot;

  /// No description provided for @unlock_switchHost.
  ///
  /// In zh, this message translates to:
  /// **'换一台主机'**
  String get unlock_switchHost;

  /// No description provided for @unlock_chooseHost.
  ///
  /// In zh, this message translates to:
  /// **'选择主机'**
  String get unlock_chooseHost;

  /// No description provided for @unlock_needPassword.
  ///
  /// In zh, this message translates to:
  /// **'需要输入主机密码'**
  String get unlock_needPassword;

  /// No description provided for @password_label.
  ///
  /// In zh, this message translates to:
  /// **'主机密码'**
  String get password_label;

  /// No description provided for @password_minLength.
  ///
  /// In zh, this message translates to:
  /// **'至少 6 位'**
  String get password_minLength;

  /// No description provided for @password_capsLock.
  ///
  /// In zh, this message translates to:
  /// **'大写已开启'**
  String get password_capsLock;

  /// No description provided for @password_show.
  ///
  /// In zh, this message translates to:
  /// **'显示密码'**
  String get password_show;

  /// No description provided for @password_hide.
  ///
  /// In zh, this message translates to:
  /// **'隐藏密码'**
  String get password_hide;

  /// No description provided for @hostStatus_online.
  ///
  /// In zh, this message translates to:
  /// **'在线'**
  String get hostStatus_online;

  /// No description provided for @hostStatus_connecting.
  ///
  /// In zh, this message translates to:
  /// **'连接中…'**
  String get hostStatus_connecting;

  /// No description provided for @hostStatus_offline.
  ///
  /// In zh, this message translates to:
  /// **'连不上'**
  String get hostStatus_offline;

  /// No description provided for @hostOffline_local.
  ///
  /// In zh, this message translates to:
  /// **'这台电脑上的主机没有响应'**
  String get hostOffline_local;

  /// No description provided for @hostOffline_remote.
  ///
  /// In zh, this message translates to:
  /// **'连不上 {host}。确认那台电脑开着、在同一网络，或者已经开启隧道'**
  String hostOffline_remote(String host);

  /// No description provided for @gate_errorGeneric.
  ///
  /// In zh, this message translates to:
  /// **'没能登录，请稍后再试'**
  String get gate_errorGeneric;

  /// No description provided for @gate_errorUnreachable.
  ///
  /// In zh, this message translates to:
  /// **'连不上主机'**
  String get gate_errorUnreachable;

  /// No description provided for @gate_errorInvite.
  ///
  /// In zh, this message translates to:
  /// **'加入码已失效，请输主机密码'**
  String get gate_errorInvite;

  /// No description provided for @gate_errorPouchMissing.
  ///
  /// In zh, this message translates to:
  /// **'主机上找不到你的储物袋，它可能被重建过'**
  String get gate_errorPouchMissing;

  /// No description provided for @gate_errorPasswordFile.
  ///
  /// In zh, this message translates to:
  /// **'主机的密码文件坏了'**
  String get gate_errorPasswordFile;

  /// No description provided for @gate_errorHostOutdated.
  ///
  /// In zh, this message translates to:
  /// **'主机版本太旧，请在主机上执行 shepaw update'**
  String get gate_errorHostOutdated;

  /// No description provided for @gate_details.
  ///
  /// In zh, this message translates to:
  /// **'详情'**
  String get gate_details;

  /// No description provided for @gate_retry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get gate_retry;

  /// No description provided for @gate_camera.
  ///
  /// In zh, this message translates to:
  /// **'需要相机权限才能扫码'**
  String get gate_camera;

  /// No description provided for @forgot_localTitle.
  ///
  /// In zh, this message translates to:
  /// **'重设主机密码'**
  String get forgot_localTitle;

  /// No description provided for @forgot_localBody.
  ///
  /// In zh, this message translates to:
  /// **'在这台电脑上重设主机密码。其他设备当前的登录还能用到过期，之后要输新密码或者扫加入码。'**
  String get forgot_localBody;

  /// No description provided for @forgot_remoteBody.
  ///
  /// In zh, this message translates to:
  /// **'密码只能在主机那台电脑上重设。打开那台电脑上的惜宝，点「忘记密码」；或者在那台电脑的终端执行 shepaw password set'**
  String get forgot_remoteBody;

  /// No description provided for @forgot_remoteTitle.
  ///
  /// In zh, this message translates to:
  /// **'在主机上重设'**
  String get forgot_remoteTitle;

  /// No description provided for @forgot_remoteLead.
  ///
  /// In zh, this message translates to:
  /// **'密码只能在主机那台电脑上重设。'**
  String get forgot_remoteLead;

  /// No description provided for @forgot_remoteApp.
  ///
  /// In zh, this message translates to:
  /// **'打开那台电脑上的惜宝，点「忘记密码」。'**
  String get forgot_remoteApp;

  /// No description provided for @forgot_remoteTerminal.
  ///
  /// In zh, this message translates to:
  /// **'或者在那台电脑的终端执行'**
  String get forgot_remoteTerminal;

  /// No description provided for @gate_cameraSettings.
  ///
  /// In zh, this message translates to:
  /// **'去设置开启'**
  String get gate_cameraSettings;

  /// No description provided for @gate_usePaste.
  ///
  /// In zh, this message translates to:
  /// **'改用粘贴'**
  String get gate_usePaste;

  /// No description provided for @gate_splashStarting.
  ///
  /// In zh, this message translates to:
  /// **'正在启动…'**
  String get gate_splashStarting;

  /// No description provided for @gate_splashStartingHost.
  ///
  /// In zh, this message translates to:
  /// **'正在启动主机…'**
  String get gate_splashStartingHost;

  /// No description provided for @gate_splashConnecting.
  ///
  /// In zh, this message translates to:
  /// **'正在连接 {host}…'**
  String gate_splashConnecting(String host);

  /// No description provided for @gate_splashRestoring.
  ///
  /// In zh, this message translates to:
  /// **'正在恢复登录…'**
  String get gate_splashRestoring;

  /// No description provided for @gate_skipOffline.
  ///
  /// In zh, this message translates to:
  /// **'跳过，先进主页（离线）'**
  String get gate_skipOffline;

  /// No description provided for @welcome_title.
  ///
  /// In zh, this message translates to:
  /// **'欢迎使用惜宝'**
  String get welcome_title;

  /// No description provided for @welcome_desktopIntro.
  ///
  /// In zh, this message translates to:
  /// **'你的数据、惜宝和智能体都放在「主机」上。主机需要一直开着，先选一台。'**
  String get welcome_desktopIntro;

  /// No description provided for @welcome_thisComputer.
  ///
  /// In zh, this message translates to:
  /// **'这台电脑'**
  String get welcome_thisComputer;

  /// No description provided for @welcome_thisComputerDesc.
  ///
  /// In zh, this message translates to:
  /// **'适合常开的台式机，或者不常合盖的笔记本'**
  String get welcome_thisComputerDesc;

  /// No description provided for @welcome_useThisComputer.
  ///
  /// In zh, this message translates to:
  /// **'用这台电脑'**
  String get welcome_useThisComputer;

  /// No description provided for @welcome_recommended.
  ///
  /// In zh, this message translates to:
  /// **'推荐'**
  String get welcome_recommended;

  /// No description provided for @welcome_otherComputer.
  ///
  /// In zh, this message translates to:
  /// **'另一台电脑'**
  String get welcome_otherComputer;

  /// No description provided for @welcome_otherComputerDesc.
  ///
  /// In zh, this message translates to:
  /// **'主机已经装在家里或公司的电脑上'**
  String get welcome_otherComputerDesc;

  /// No description provided for @welcome_goConnect.
  ///
  /// In zh, this message translates to:
  /// **'去连接'**
  String get welcome_goConnect;

  /// No description provided for @welcome_changeLater.
  ///
  /// In zh, this message translates to:
  /// **'以后可以在「设置 → 主机」里更换'**
  String get welcome_changeLater;

  /// No description provided for @connect_title.
  ///
  /// In zh, this message translates to:
  /// **'连接另一台电脑上的主机'**
  String get connect_title;

  /// No description provided for @connect_step1.
  ///
  /// In zh, this message translates to:
  /// **'在主机那台电脑上打开惜宝：设置 → 主机 → 添加设备，会出现加入码'**
  String get connect_step1;

  /// No description provided for @connect_step1Terminal.
  ///
  /// In zh, this message translates to:
  /// **'那台电脑没装惜宝 App？在终端执行：'**
  String get connect_step1Terminal;

  /// No description provided for @connect_step2.
  ///
  /// In zh, this message translates to:
  /// **'把加入链接粘贴到这里'**
  String get connect_step2;

  /// No description provided for @connect_clipboardDetected.
  ///
  /// In zh, this message translates to:
  /// **'已从剪贴板读取'**
  String get connect_clipboardDetected;

  /// No description provided for @connect_invalidLink.
  ///
  /// In zh, this message translates to:
  /// **'这不是有效的加入链接'**
  String get connect_invalidLink;

  /// No description provided for @connect_button.
  ///
  /// In zh, this message translates to:
  /// **'连接'**
  String get connect_button;

  /// No description provided for @connect_connecting.
  ///
  /// In zh, this message translates to:
  /// **'正在加入 {host}…'**
  String connect_connecting(String host);

  /// No description provided for @connect_savedButOffline.
  ///
  /// In zh, this message translates to:
  /// **'已记下 {host}，但现在连不上'**
  String connect_savedButOffline(String host);

  /// No description provided for @connect_offlineHint.
  ///
  /// In zh, this message translates to:
  /// **'确认那台电脑开着、在同一网络，或者已经开启隧道'**
  String get connect_offlineHint;

  /// No description provided for @connect_tryAgain.
  ///
  /// In zh, this message translates to:
  /// **'再试一次'**
  String get connect_tryAgain;

  /// No description provided for @connect_stillOffline.
  ///
  /// In zh, this message translates to:
  /// **'还是连不上'**
  String get connect_stillOffline;

  /// No description provided for @connect_enterOffline.
  ///
  /// In zh, this message translates to:
  /// **'先进入（离线）'**
  String get connect_enterOffline;

  /// No description provided for @connect_joined.
  ///
  /// In zh, this message translates to:
  /// **'已加入 {pouch}'**
  String connect_joined(String pouch);

  /// No description provided for @hostInstall_title.
  ///
  /// In zh, this message translates to:
  /// **'正在准备这台电脑上的主机'**
  String get hostInstall_title;

  /// No description provided for @hostInstall_stepInstall.
  ///
  /// In zh, this message translates to:
  /// **'安装主机程序'**
  String get hostInstall_stepInstall;

  /// No description provided for @hostInstall_stepStart.
  ///
  /// In zh, this message translates to:
  /// **'启动主机'**
  String get hostInstall_stepStart;

  /// No description provided for @hostInstall_stepConnect.
  ///
  /// In zh, this message translates to:
  /// **'连接主机'**
  String get hostInstall_stepConnect;

  /// No description provided for @hostInstall_bundled.
  ///
  /// In zh, this message translates to:
  /// **'应用自带 {version}'**
  String hostInstall_bundled(String version);

  /// No description provided for @hostInstall_installFailed.
  ///
  /// In zh, this message translates to:
  /// **'没能把主机程序放进这台电脑'**
  String get hostInstall_installFailed;

  /// No description provided for @hostInstall_installedIt.
  ///
  /// In zh, this message translates to:
  /// **'我装好了'**
  String get hostInstall_installedIt;

  /// No description provided for @hostInstall_startFailed.
  ///
  /// In zh, this message translates to:
  /// **'主机没有启动起来'**
  String get hostInstall_startFailed;

  /// No description provided for @hostInstall_unresponsive.
  ///
  /// In zh, this message translates to:
  /// **'主机启动了，但没有响应'**
  String get hostInstall_unresponsive;

  /// No description provided for @hostInstall_restart.
  ///
  /// In zh, this message translates to:
  /// **'重启主机'**
  String get hostInstall_restart;

  /// No description provided for @hostInstall_openLog.
  ///
  /// In zh, this message translates to:
  /// **'打开日志'**
  String get hostInstall_openLog;

  /// No description provided for @hostInstall_useOther.
  ///
  /// In zh, this message translates to:
  /// **'不想放在这台电脑？连接另一台电脑上的主机'**
  String get hostInstall_useOther;

  /// No description provided for @createPassword_title.
  ///
  /// In zh, this message translates to:
  /// **'设置主机密码'**
  String get createPassword_title;

  /// No description provided for @createPassword_body.
  ///
  /// In zh, this message translates to:
  /// **'别的设备第一次连这台主机时，可以扫码加入，也可以输这个密码。这台电脑会记住登录。'**
  String get createPassword_body;

  /// No description provided for @createPassword_nickname.
  ///
  /// In zh, this message translates to:
  /// **'称呼'**
  String get createPassword_nickname;

  /// No description provided for @createPassword_nicknameHint.
  ///
  /// In zh, this message translates to:
  /// **'会显示为「{name}」'**
  String createPassword_nicknameHint(String name);

  /// No description provided for @createPassword_submit.
  ///
  /// In zh, this message translates to:
  /// **'完成设置'**
  String get createPassword_submit;

  /// No description provided for @done_title.
  ///
  /// In zh, this message translates to:
  /// **'准备好了'**
  String get done_title;

  /// No description provided for @done_phonePrompt.
  ///
  /// In zh, this message translates to:
  /// **'要在手机上也用惜宝吗？'**
  String get done_phonePrompt;

  /// No description provided for @done_phoneSteps.
  ///
  /// In zh, this message translates to:
  /// **'1. 手机上安装并打开惜宝\n2. 点「扫码加入」\n3. 扫这个码，直接进入'**
  String get done_phoneSteps;

  /// No description provided for @done_enter.
  ///
  /// In zh, this message translates to:
  /// **'进入惜宝'**
  String get done_enter;

  /// No description provided for @done_later.
  ///
  /// In zh, this message translates to:
  /// **'以后再说'**
  String get done_later;

  /// No description provided for @welcome_phoneTitle.
  ///
  /// In zh, this message translates to:
  /// **'加入你的主机'**
  String get welcome_phoneTitle;

  /// No description provided for @welcome_phoneIntro.
  ///
  /// In zh, this message translates to:
  /// **'惜宝的数据放在你的电脑上，扫电脑上的加入码就能用。'**
  String get welcome_phoneIntro;

  /// No description provided for @welcome_scan.
  ///
  /// In zh, this message translates to:
  /// **'扫码加入'**
  String get welcome_scan;

  /// No description provided for @welcome_paste.
  ///
  /// In zh, this message translates to:
  /// **'粘贴加入链接'**
  String get welcome_paste;

  /// No description provided for @welcome_whereCode.
  ///
  /// In zh, this message translates to:
  /// **'加入码在哪？'**
  String get welcome_whereCode;

  /// No description provided for @welcome_whereCodeBody.
  ///
  /// In zh, this message translates to:
  /// **'电脑上打开惜宝：设置 → 主机 → 添加设备'**
  String get welcome_whereCodeBody;

  /// No description provided for @welcome_noDesktop.
  ///
  /// In zh, this message translates to:
  /// **'电脑还没装惜宝？去 shepaw.com 下载'**
  String get welcome_noDesktop;

  /// No description provided for @welcome_joinFailed.
  ///
  /// In zh, this message translates to:
  /// **'没能连上这台主机，可以再试一次'**
  String get welcome_joinFailed;

  /// No description provided for @waitHost_title.
  ///
  /// In zh, this message translates to:
  /// **'这台主机还没设置好'**
  String get waitHost_title;

  /// No description provided for @waitHost_body.
  ///
  /// In zh, this message translates to:
  /// **'在电脑上打开惜宝，按提示设置主机密码，设置好之后这里会自动继续。'**
  String get waitHost_body;

  /// No description provided for @waitHost_checkNow.
  ///
  /// In zh, this message translates to:
  /// **'现在检查'**
  String get waitHost_checkNow;

  /// No description provided for @waitHost_stale.
  ///
  /// In zh, this message translates to:
  /// **'还在等吗？设置好后点下面的按钮'**
  String get waitHost_stale;

  /// No description provided for @joinCode_title.
  ///
  /// In zh, this message translates to:
  /// **'添加设备'**
  String get joinCode_title;

  /// No description provided for @joinCode_body.
  ///
  /// In zh, this message translates to:
  /// **'用另一台设备扫这个码，直接进入，不用输密码'**
  String get joinCode_body;

  /// No description provided for @joinCode_expiresIn.
  ///
  /// In zh, this message translates to:
  /// **'{time} 后失效'**
  String joinCode_expiresIn(String time);

  /// No description provided for @joinCode_refresh.
  ///
  /// In zh, this message translates to:
  /// **'换一个'**
  String get joinCode_refresh;

  /// No description provided for @joinCode_replaced.
  ///
  /// In zh, this message translates to:
  /// **'这个码已被新的码替代'**
  String get joinCode_replaced;

  /// No description provided for @joinCode_expired.
  ///
  /// In zh, this message translates to:
  /// **'加入码已过期'**
  String get joinCode_expired;

  /// No description provided for @joinCode_joined.
  ///
  /// In zh, this message translates to:
  /// **'{device} 已加入'**
  String joinCode_joined(String device);

  /// No description provided for @joinCode_notYou.
  ///
  /// In zh, this message translates to:
  /// **'不是你？移除'**
  String get joinCode_notYou;

  /// No description provided for @joinCode_loopback.
  ///
  /// In zh, this message translates to:
  /// **'主机现在只允许这台电脑连接，其他设备连不上'**
  String get joinCode_loopback;

  /// No description provided for @joinCode_unsupported.
  ///
  /// In zh, this message translates to:
  /// **'主机版本太旧，暂不支持加入码'**
  String get joinCode_unsupported;

  /// No description provided for @joinCode_copyLink.
  ///
  /// In zh, this message translates to:
  /// **'复制链接'**
  String get joinCode_copyLink;

  /// No description provided for @appLock_title.
  ///
  /// In zh, this message translates to:
  /// **'惜宝已锁定'**
  String get appLock_title;

  /// No description provided for @appLock_unlock.
  ///
  /// In zh, this message translates to:
  /// **'使用 {method} 解锁'**
  String appLock_unlock(String method);

  /// No description provided for @appLock_reason.
  ///
  /// In zh, this message translates to:
  /// **'验证身份以打开惜宝'**
  String get appLock_reason;

  /// No description provided for @settings_privacy.
  ///
  /// In zh, this message translates to:
  /// **'隐私与安全'**
  String get settings_privacy;

  /// No description provided for @settings_appLock.
  ///
  /// In zh, this message translates to:
  /// **'打开惜宝时验证身份'**
  String get settings_appLock;

  /// No description provided for @settings_appLockSub.
  ///
  /// In zh, this message translates to:
  /// **'手机默认开，电脑默认关'**
  String get settings_appLockSub;

  /// No description provided for @settings_appLockNotSupported.
  ///
  /// In zh, this message translates to:
  /// **'这台设备没有设置锁屏方式'**
  String get settings_appLockNotSupported;

  /// No description provided for @settings_biometricUnlock.
  ///
  /// In zh, this message translates to:
  /// **'用 {method} 解锁主机'**
  String settings_biometricUnlock(String method);

  /// No description provided for @settings_biometricUnlockSub.
  ///
  /// In zh, this message translates to:
  /// **'凭据失效时仍需输入主机密码'**
  String get settings_biometricUnlockSub;

  /// No description provided for @gate_enterOffline.
  ///
  /// In zh, this message translates to:
  /// **'先进主页（离线）'**
  String get gate_enterOffline;

  /// No description provided for @agentDetail_runtimeSection.
  ///
  /// In zh, this message translates to:
  /// **'运行设置'**
  String get agentDetail_runtimeSection;

  /// No description provided for @agentDetail_workspaceSection.
  ///
  /// In zh, this message translates to:
  /// **'工作区'**
  String get agentDetail_workspaceSection;

  /// No description provided for @agentDetail_primaryWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'主工作区'**
  String get agentDetail_primaryWorkspace;

  /// No description provided for @agentDetail_additionalWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'附加工作区 {index}'**
  String agentDetail_additionalWorkspace(int index);

  /// No description provided for @agentDetail_noWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'尚未挂载工作区'**
  String get agentDetail_noWorkspace;

  /// No description provided for @agentDetail_workspaceEditHint.
  ///
  /// In zh, this message translates to:
  /// **'可在编辑页设置'**
  String get agentDetail_workspaceEditHint;

  /// No description provided for @agentDetail_setPrimaryWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'设置主工作区'**
  String get agentDetail_setPrimaryWorkspace;

  /// No description provided for @agentDetail_addWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'添加附加工作区'**
  String get agentDetail_addWorkspace;

  /// No description provided for @agentDetail_removeWorkspace.
  ///
  /// In zh, this message translates to:
  /// **'移除附加工作区'**
  String get agentDetail_removeWorkspace;

  /// No description provided for @agentDetail_removeWorkspaceConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确定移除：\n{path}'**
  String agentDetail_removeWorkspaceConfirm(String path);

  /// No description provided for @agentDetail_workspaceRestartHint.
  ///
  /// In zh, this message translates to:
  /// **'修改后运行中的实例会自动重启'**
  String get agentDetail_workspaceRestartHint;

  /// No description provided for @agentDetail_workspaceUpdated.
  ///
  /// In zh, this message translates to:
  /// **'工作区已更新'**
  String get agentDetail_workspaceUpdated;

  /// No description provided for @agentDetail_workspaceUpdateFailed.
  ///
  /// In zh, this message translates to:
  /// **'更新失败：{error}'**
  String agentDetail_workspaceUpdateFailed(String error);

  /// No description provided for @agentDetail_workspaceUnresolved.
  ///
  /// In zh, this message translates to:
  /// **'无法解析该工作区路径'**
  String get agentDetail_workspaceUnresolved;

  /// No description provided for @agentDetail_workspaceDuplicate.
  ///
  /// In zh, this message translates to:
  /// **'该目录已在附加工作区中'**
  String get agentDetail_workspaceDuplicate;

  /// No description provided for @agentDetail_noWorkspaceToOpen.
  ///
  /// In zh, this message translates to:
  /// **'该 Agent 还没有挂载工作区'**
  String get agentDetail_noWorkspaceToOpen;

  /// No description provided for @agentDetail_openWorkspaceFailed.
  ///
  /// In zh, this message translates to:
  /// **'无法打开工作区：{error}'**
  String agentDetail_openWorkspaceFailed(String error);

  /// No description provided for @agentDetail_browseUnsupported.
  ///
  /// In zh, this message translates to:
  /// **'Hub 未响应目录浏览，请升级并重启 peer 服务后重试'**
  String get agentDetail_browseUnsupported;

  /// No description provided for @agentDetail_techInfo.
  ///
  /// In zh, this message translates to:
  /// **'技术信息'**
  String get agentDetail_techInfo;

  /// No description provided for @agentDetail_agentId.
  ///
  /// In zh, this message translates to:
  /// **'Agent ID'**
  String get agentDetail_agentId;

  /// No description provided for @agentDetail_hostAgentId.
  ///
  /// In zh, this message translates to:
  /// **'主机上的 ID'**
  String get agentDetail_hostAgentId;

  /// No description provided for @agentDetail_node.
  ///
  /// In zh, this message translates to:
  /// **'节点'**
  String get agentDetail_node;

  /// No description provided for @agentDetail_nodeOffline.
  ///
  /// In zh, this message translates to:
  /// **'节点离线'**
  String get agentDetail_nodeOffline;

  /// No description provided for @agentDetail_hostOffline.
  ///
  /// In zh, this message translates to:
  /// **'主机离线'**
  String get agentDetail_hostOffline;

  /// No description provided for @agentDetail_nameFromHost.
  ///
  /// In zh, this message translates to:
  /// **'名称由主机提供'**
  String get agentDetail_nameFromHost;

  /// No description provided for @agentDetail_dangerSection.
  ///
  /// In zh, this message translates to:
  /// **'危险操作'**
  String get agentDetail_dangerSection;

  /// No description provided for @agentDetail_removeFromHost.
  ///
  /// In zh, this message translates to:
  /// **'从主机移除'**
  String get agentDetail_removeFromHost;

  /// No description provided for @agentDetail_removeFromHostConfirm.
  ///
  /// In zh, this message translates to:
  /// **'将从主机上删除这个实例，无法恢复。本机的聊天记录会保留。'**
  String get agentDetail_removeFromHostConfirm;

  /// No description provided for @agentDetail_hideOnApp.
  ///
  /// In zh, this message translates to:
  /// **'在本机隐藏'**
  String get agentDetail_hideOnApp;

  /// No description provided for @agentDetail_hideOnAppHint.
  ///
  /// In zh, this message translates to:
  /// **'隐藏后不再出现在本机的联系人与会话列表；可在 设置 › 主机 › Agent 管理 中恢复显示。'**
  String get agentDetail_hideOnAppHint;

  /// No description provided for @agentDetail_addSheModel.
  ///
  /// In zh, this message translates to:
  /// **'添加模型'**
  String get agentDetail_addSheModel;

  /// No description provided for @agentDetail_modeHint.
  ///
  /// In zh, this message translates to:
  /// **'与聊天输入框里的模式是同一个设置'**
  String get agentDetail_modeHint;

  /// No description provided for @agentDetail_syncOn.
  ///
  /// In zh, this message translates to:
  /// **'开'**
  String get agentDetail_syncOn;

  /// No description provided for @agentDetail_syncOff.
  ///
  /// In zh, this message translates to:
  /// **'关'**
  String get agentDetail_syncOff;

  /// No description provided for @flow_dragHandle.
  ///
  /// In zh, this message translates to:
  /// **'拖动排序'**
  String get flow_dragHandle;

  /// No description provided for @flow_outlineOutdent.
  ///
  /// In zh, this message translates to:
  /// **'移出一层'**
  String get flow_outlineOutdent;

  /// No description provided for @flow_dropRefWarning.
  ///
  /// In zh, this message translates to:
  /// **'这次移动可能断开引用'**
  String get flow_dropRefWarning;

  /// No description provided for @flow_modelFollowDefault.
  ///
  /// In zh, this message translates to:
  /// **'跟随 agent 默认（当前：{current}）'**
  String flow_modelFollowDefault(String current);

  /// No description provided for @flow_modelCurrentNone.
  ///
  /// In zh, this message translates to:
  /// **'未设置'**
  String get flow_modelCurrentNone;

  /// No description provided for @flow_modelNotSwitchable.
  ///
  /// In zh, this message translates to:
  /// **'这个 agent 不支持切换模型'**
  String get flow_modelNotSwitchable;

  /// No description provided for @flow_modelUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'（不可用）'**
  String get flow_modelUnavailable;

  /// No description provided for @flow_modelManual.
  ///
  /// In zh, this message translates to:
  /// **'手动输入'**
  String get flow_modelManual;

  /// No description provided for @flow_modelPick.
  ///
  /// In zh, this message translates to:
  /// **'从列表选择'**
  String get flow_modelPick;

  /// No description provided for @flow_modelRuntimeBound.
  ///
  /// In zh, this message translates to:
  /// **'运行时按绑定决定，无法预选'**
  String get flow_modelRuntimeBound;

  /// No description provided for @flow_modelCleared.
  ///
  /// In zh, this message translates to:
  /// **'切换 agent 后已清空模型，请重新选择'**
  String get flow_modelCleared;

  /// No description provided for @flow_modelLoading.
  ///
  /// In zh, this message translates to:
  /// **'正在加载模型…'**
  String get flow_modelLoading;

  /// No description provided for @flow_viewRun.
  ///
  /// In zh, this message translates to:
  /// **'查看运行'**
  String get flow_viewRun;

  /// No description provided for @flow_sessionBanner.
  ///
  /// In zh, this message translates to:
  /// **'工作流 · 节点 {node}'**
  String flow_sessionBanner(String node);

  /// No description provided for @flow_runSession.
  ///
  /// In zh, this message translates to:
  /// **'运行会话'**
  String get flow_runSession;

  /// No description provided for @flow_runInputsTitle.
  ///
  /// In zh, this message translates to:
  /// **'初始输入'**
  String get flow_runInputsTitle;

  /// No description provided for @flow_runInputsExpand.
  ///
  /// In zh, this message translates to:
  /// **'展开全文'**
  String get flow_runInputsExpand;

  /// No description provided for @flow_runInputsCollapse.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get flow_runInputsCollapse;

  /// No description provided for @flow_nodeProgressTitle.
  ///
  /// In zh, this message translates to:
  /// **'思考与工具调用'**
  String get flow_nodeProgressTitle;

  /// No description provided for @flow_nodeProgressLoading.
  ///
  /// In zh, this message translates to:
  /// **'正在读取思考与工具调用…'**
  String get flow_nodeProgressLoading;

  /// No description provided for @flow_nodeProgressThought.
  ///
  /// In zh, this message translates to:
  /// **'思考'**
  String get flow_nodeProgressThought;

  /// No description provided for @flow_nodeProgressTool.
  ///
  /// In zh, this message translates to:
  /// **'工具调用'**
  String get flow_nodeProgressTool;

  /// No description provided for @flow_nodeProgressSummary.
  ///
  /// In zh, this message translates to:
  /// **'{thoughts} 段思考 · {tools} 次工具调用'**
  String flow_nodeProgressSummary(int thoughts, int tools);

  /// No description provided for @flow_nodeProgressOmitted.
  ///
  /// In zh, this message translates to:
  /// **'更早的 {count} 段步骤没有保留'**
  String flow_nodeProgressOmitted(int count);

  /// No description provided for @flow_nodeProgressUnavailable.
  ///
  /// In zh, this message translates to:
  /// **'没有取到思考与工具调用'**
  String get flow_nodeProgressUnavailable;

  /// No description provided for @flow_nodeProgressEmpty.
  ///
  /// In zh, this message translates to:
  /// **'没有记录到思考或工具调用'**
  String get flow_nodeProgressEmpty;

  /// No description provided for @flow_runsCancelReason.
  ///
  /// In zh, this message translates to:
  /// **'取消原因：{reason}'**
  String flow_runsCancelReason(String reason);

  /// No description provided for @flow_runsFailureReason.
  ///
  /// In zh, this message translates to:
  /// **'失败原因：{reason}'**
  String flow_runsFailureReason(String reason);

  /// No description provided for @flow_gotoAnswer.
  ///
  /// In zh, this message translates to:
  /// **'去回答'**
  String get flow_gotoAnswer;

  /// No description provided for @flow_nodeWaitingUser.
  ///
  /// In zh, this message translates to:
  /// **'等你回答'**
  String get flow_nodeWaitingUser;

  /// No description provided for @flow_tabOverview.
  ///
  /// In zh, this message translates to:
  /// **'概览'**
  String get flow_tabOverview;

  /// No description provided for @flow_tabEdit.
  ///
  /// In zh, this message translates to:
  /// **'编辑'**
  String get flow_tabEdit;

  /// No description provided for @flow_tabRuns.
  ///
  /// In zh, this message translates to:
  /// **'运行'**
  String get flow_tabRuns;

  /// No description provided for @flow_overviewStart.
  ///
  /// In zh, this message translates to:
  /// **'开始运行'**
  String get flow_overviewStart;

  /// No description provided for @flow_overviewRehearse.
  ///
  /// In zh, this message translates to:
  /// **'演练（不会真调用 agent）'**
  String get flow_overviewRehearse;

  /// No description provided for @flow_overviewRecentRuns.
  ///
  /// In zh, this message translates to:
  /// **'最近运行'**
  String get flow_overviewRecentRuns;

  /// No description provided for @flow_overviewNoDescription.
  ///
  /// In zh, this message translates to:
  /// **'暂无说明'**
  String get flow_overviewNoDescription;

  /// No description provided for @flow_startConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'确认开始运行'**
  String get flow_startConfirmTitle;

  /// No description provided for @flow_startRealCallHint.
  ///
  /// In zh, this message translates to:
  /// **'这会真实调用 Agent 并发送消息；演练不会产生真实调用。'**
  String get flow_startRealCallHint;

  /// No description provided for @flow_startRoleSection.
  ///
  /// In zh, this message translates to:
  /// **'这次要绑定的角色'**
  String get flow_startRoleSection;

  /// No description provided for @flow_startNoRoles.
  ///
  /// In zh, this message translates to:
  /// **'这个流程没有需要手动绑定的角色'**
  String get flow_startNoRoles;

  /// No description provided for @flow_startGo.
  ///
  /// In zh, this message translates to:
  /// **'确认并运行'**
  String get flow_startGo;

  /// No description provided for @flow_listDraft.
  ///
  /// In zh, this message translates to:
  /// **'有未保存草稿'**
  String get flow_listDraft;

  /// No description provided for @flow_listStatusRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get flow_listStatusRunning;

  /// No description provided for @flow_listStatusFailed.
  ///
  /// In zh, this message translates to:
  /// **'最近失败'**
  String get flow_listStatusFailed;

  /// No description provided for @flow_listStatusNeedsApproval.
  ///
  /// In zh, this message translates to:
  /// **'待审批'**
  String get flow_listStatusNeedsApproval;

  /// No description provided for @flow_listStart.
  ///
  /// In zh, this message translates to:
  /// **'开始运行'**
  String get flow_listStart;

  /// No description provided for @flow_listCopy.
  ///
  /// In zh, this message translates to:
  /// **'复制'**
  String get flow_listCopy;

  /// No description provided for @flow_listHistory.
  ///
  /// In zh, this message translates to:
  /// **'历史版本'**
  String get flow_listHistory;

  /// No description provided for @flow_listExecutions.
  ///
  /// In zh, this message translates to:
  /// **'执行历史'**
  String get flow_listExecutions;

  /// No description provided for @flow_executionsUntitled.
  ///
  /// In zh, this message translates to:
  /// **'未填写标题'**
  String get flow_executionsUntitled;

  /// No description provided for @flow_executionsSearchHint.
  ///
  /// In zh, this message translates to:
  /// **'搜索标题或状态'**
  String get flow_executionsSearchHint;

  /// No description provided for @flow_executionsFilterAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get flow_executionsFilterAll;

  /// No description provided for @flow_executionsNoMatch.
  ///
  /// In zh, this message translates to:
  /// **'没有匹配的运行'**
  String get flow_executionsNoMatch;

  /// No description provided for @flow_loopRounds.
  ///
  /// In zh, this message translates to:
  /// **'每一轮'**
  String get flow_loopRounds;

  /// No description provided for @flow_loopRound.
  ///
  /// In zh, this message translates to:
  /// **'第 {n} 轮'**
  String flow_loopRound(int n);

  /// No description provided for @flow_loopRoundCount.
  ///
  /// In zh, this message translates to:
  /// **'共 {count} 轮'**
  String flow_loopRoundCount(int count);

  /// No description provided for @flow_listDelete.
  ///
  /// In zh, this message translates to:
  /// **'删除流程'**
  String get flow_listDelete;

  /// No description provided for @flow_deleteFailed.
  ///
  /// In zh, this message translates to:
  /// **'删除失败'**
  String get flow_deleteFailed;

  /// No description provided for @flow_deleteConfirmTitle.
  ///
  /// In zh, this message translates to:
  /// **'删除这个流程？'**
  String get flow_deleteConfirmTitle;

  /// No description provided for @flow_deleteConfirmBody.
  ///
  /// In zh, this message translates to:
  /// **'「{name}」的定义会从这台主机上删掉，不能撤销。'**
  String flow_deleteConfirmBody(String name);

  /// No description provided for @flow_libraryEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'库里还没有流程'**
  String get flow_libraryEmptyHint;

  /// No description provided for @flow_libraryFromTemplate.
  ///
  /// In zh, this message translates to:
  /// **'从模板新建'**
  String get flow_libraryFromTemplate;

  /// No description provided for @flow_toolbarUnsaved.
  ///
  /// In zh, this message translates to:
  /// **'● 未保存的改动'**
  String get flow_toolbarUnsaved;

  /// No description provided for @flow_toolbarSaving.
  ///
  /// In zh, this message translates to:
  /// **'保存中…'**
  String get flow_toolbarSaving;

  /// No description provided for @flow_toolbarMore.
  ///
  /// In zh, this message translates to:
  /// **'更多操作'**
  String get flow_toolbarMore;

  /// No description provided for @flow_drawerProblems.
  ///
  /// In zh, this message translates to:
  /// **'问题'**
  String get flow_drawerProblems;

  /// No description provided for @flow_drawerDiff.
  ///
  /// In zh, this message translates to:
  /// **'对比'**
  String get flow_drawerDiff;

  /// No description provided for @flow_drawerRehearsal.
  ///
  /// In zh, this message translates to:
  /// **'演练'**
  String get flow_drawerRehearsal;

  /// No description provided for @flow_drawerSource.
  ///
  /// In zh, this message translates to:
  /// **'源码'**
  String get flow_drawerSource;

  /// No description provided for @flow_drawerClose.
  ///
  /// In zh, this message translates to:
  /// **'收起侧栏'**
  String get flow_drawerClose;

  /// No description provided for @flow_drawerOpen.
  ///
  /// In zh, this message translates to:
  /// **'打开侧栏'**
  String get flow_drawerOpen;

  /// No description provided for @flow_rehearsalBanner.
  ///
  /// In zh, this message translates to:
  /// **'演练中 · 不会产生真实调用'**
  String get flow_rehearsalBanner;

  /// No description provided for @flow_rehearseHint.
  ///
  /// In zh, this message translates to:
  /// **'演练只走流程结构，不会真的调用 agent'**
  String get flow_rehearseHint;

  /// No description provided for @flow_rehearseStart.
  ///
  /// In zh, this message translates to:
  /// **'开始演练'**
  String get flow_rehearseStart;

  /// No description provided for @flow_sourceSyncHint.
  ///
  /// In zh, this message translates to:
  /// **'源码与可视视图同步；源码有语法错误时无法应用'**
  String get flow_sourceSyncHint;

  /// No description provided for @flow_draftBannerTitle.
  ///
  /// In zh, this message translates to:
  /// **'有上次未保存的改动'**
  String get flow_draftBannerTitle;

  /// No description provided for @flow_draftBannerRestore.
  ///
  /// In zh, this message translates to:
  /// **'恢复'**
  String get flow_draftBannerRestore;

  /// No description provided for @flow_draftBannerDiscard.
  ///
  /// In zh, this message translates to:
  /// **'丢弃'**
  String get flow_draftBannerDiscard;

  /// No description provided for @flow_draftBannerReadOnly.
  ///
  /// In zh, this message translates to:
  /// **'在桌面端可恢复'**
  String get flow_draftBannerReadOnly;

  /// No description provided for @flow_runsGroupAttention.
  ///
  /// In zh, this message translates to:
  /// **'需要你处理'**
  String get flow_runsGroupAttention;

  /// No description provided for @flow_runsGroupRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get flow_runsGroupRunning;

  /// No description provided for @flow_runsGroupFinished.
  ///
  /// In zh, this message translates to:
  /// **'已结束'**
  String get flow_runsGroupFinished;

  /// No description provided for @flow_runMore.
  ///
  /// In zh, this message translates to:
  /// **'更多'**
  String get flow_runMore;

  /// No description provided for @flow_toolbarSaved.
  ///
  /// In zh, this message translates to:
  /// **'已保存第 {n} 版'**
  String flow_toolbarSaved(int n);

  /// No description provided for @flow_toolbarProblems.
  ///
  /// In zh, this message translates to:
  /// **'有 {count} 个问题'**
  String flow_toolbarProblems(int count);

  /// No description provided for @flow_drawerProblemsCount.
  ///
  /// In zh, this message translates to:
  /// **'问题 {count}'**
  String flow_drawerProblemsCount(int count);

  /// No description provided for @flow_conflictBody.
  ///
  /// In zh, this message translates to:
  /// **'别人已把它改到第 {revision} 版'**
  String flow_conflictBody(int revision);

  /// No description provided for @flow_overviewUpdated.
  ///
  /// In zh, this message translates to:
  /// **'最近修改 {when}'**
  String flow_overviewUpdated(String when);

  /// No description provided for @flow_runElapsed.
  ///
  /// In zh, this message translates to:
  /// **'已用 {duration}'**
  String flow_runElapsed(String duration);

  /// No description provided for @flow_panelProperties.
  ///
  /// In zh, this message translates to:
  /// **'属性'**
  String get flow_panelProperties;

  /// No description provided for @flow_idLocked.
  ///
  /// In zh, this message translates to:
  /// **'创建后不可改'**
  String get flow_idLocked;

  /// No description provided for @flow_copied.
  ///
  /// In zh, this message translates to:
  /// **'已复制'**
  String get flow_copied;

  /// No description provided for @flow_descPlaceholder.
  ///
  /// In zh, this message translates to:
  /// **'添加描述…'**
  String get flow_descPlaceholder;

  /// No description provided for @flow_nodeProblem.
  ///
  /// In zh, this message translates to:
  /// **'{count} 个问题：{message}'**
  String flow_nodeProblem(int count, String message);

  /// No description provided for @flow_locate.
  ///
  /// In zh, this message translates to:
  /// **'定位'**
  String get flow_locate;

  /// No description provided for @flow_rehearsalReadOnly.
  ///
  /// In zh, this message translates to:
  /// **'演练中，结束后可编辑'**
  String get flow_rehearsalReadOnly;

  /// No description provided for @flow_invalidPending.
  ///
  /// In zh, this message translates to:
  /// **'有 {count} 处输入无效，未生效'**
  String flow_invalidPending(int count);

  /// No description provided for @flow_ifBranchHint.
  ///
  /// In zh, this message translates to:
  /// **'满足时走「是」分支，否则走「否」分支'**
  String get flow_ifBranchHint;

  /// No description provided for @flow_seqHint.
  ///
  /// In zh, this message translates to:
  /// **'顺序执行里面的步骤'**
  String get flow_seqHint;

  /// No description provided for @flow_groupWhat.
  ///
  /// In zh, this message translates to:
  /// **'做什么'**
  String get flow_groupWhat;

  /// No description provided for @flow_groupWho.
  ///
  /// In zh, this message translates to:
  /// **'谁来做'**
  String get flow_groupWho;

  /// No description provided for @flow_groupWhen.
  ///
  /// In zh, this message translates to:
  /// **'什么时候执行'**
  String get flow_groupWhen;

  /// No description provided for @flow_groupOutput.
  ///
  /// In zh, this message translates to:
  /// **'输出'**
  String get flow_groupOutput;

  /// No description provided for @flow_groupJoin.
  ///
  /// In zh, this message translates to:
  /// **'怎么汇合'**
  String get flow_groupJoin;

  /// No description provided for @flow_groupUntil.
  ///
  /// In zh, this message translates to:
  /// **'循环到什么时候'**
  String get flow_groupUntil;

  /// No description provided for @flow_groupCond.
  ///
  /// In zh, this message translates to:
  /// **'判断条件'**
  String get flow_groupCond;

  /// No description provided for @flow_groupOver.
  ///
  /// In zh, this message translates to:
  /// **'对哪些数据'**
  String get flow_groupOver;

  /// No description provided for @flow_groupAsk.
  ///
  /// In zh, this message translates to:
  /// **'问谁'**
  String get flow_groupAsk;

  /// No description provided for @flow_groupShow.
  ///
  /// In zh, this message translates to:
  /// **'给他看什么'**
  String get flow_groupShow;

  /// No description provided for @flow_groupOptions.
  ///
  /// In zh, this message translates to:
  /// **'可选的回答'**
  String get flow_groupOptions;

  /// No description provided for @flow_groupVars.
  ///
  /// In zh, this message translates to:
  /// **'设置变量'**
  String get flow_groupVars;

  /// No description provided for @flow_groupFlow.
  ///
  /// In zh, this message translates to:
  /// **'调用哪个流程'**
  String get flow_groupFlow;

  /// No description provided for @flow_groupWhere.
  ///
  /// In zh, this message translates to:
  /// **'在哪执行'**
  String get flow_groupWhere;

  /// No description provided for @flow_groupPlanWho.
  ///
  /// In zh, this message translates to:
  /// **'谁来规划'**
  String get flow_groupPlanWho;

  /// No description provided for @flow_groupBrief.
  ///
  /// In zh, this message translates to:
  /// **'规划要求'**
  String get flow_groupBrief;

  /// No description provided for @flow_groupAdvanced.
  ///
  /// In zh, this message translates to:
  /// **'高级'**
  String get flow_groupAdvanced;

  /// No description provided for @flow_kindNameTask.
  ///
  /// In zh, this message translates to:
  /// **'任务'**
  String get flow_kindNameTask;

  /// No description provided for @flow_kindNameSeq.
  ///
  /// In zh, this message translates to:
  /// **'顺序'**
  String get flow_kindNameSeq;

  /// No description provided for @flow_kindNamePar.
  ///
  /// In zh, this message translates to:
  /// **'并行'**
  String get flow_kindNamePar;

  /// No description provided for @flow_kindNameLoop.
  ///
  /// In zh, this message translates to:
  /// **'循环'**
  String get flow_kindNameLoop;

  /// No description provided for @flow_kindNameIf.
  ///
  /// In zh, this message translates to:
  /// **'条件'**
  String get flow_kindNameIf;

  /// No description provided for @flow_kindNameMap.
  ///
  /// In zh, this message translates to:
  /// **'逐项'**
  String get flow_kindNameMap;

  /// No description provided for @flow_kindNameGate.
  ///
  /// In zh, this message translates to:
  /// **'确认'**
  String get flow_kindNameGate;

  /// No description provided for @flow_kindNameSet.
  ///
  /// In zh, this message translates to:
  /// **'赋值'**
  String get flow_kindNameSet;

  /// No description provided for @flow_kindNameCall.
  ///
  /// In zh, this message translates to:
  /// **'子流程'**
  String get flow_kindNameCall;

  /// No description provided for @flow_kindNamePlan.
  ///
  /// In zh, this message translates to:
  /// **'规划'**
  String get flow_kindNamePlan;

  /// No description provided for @flow_pickExecutorFirst.
  ///
  /// In zh, this message translates to:
  /// **'先选择执行者'**
  String get flow_pickExecutorFirst;

  /// No description provided for @flow_durationSeconds.
  ///
  /// In zh, this message translates to:
  /// **'秒'**
  String get flow_durationSeconds;

  /// No description provided for @flow_durationMinutes.
  ///
  /// In zh, this message translates to:
  /// **'分'**
  String get flow_durationMinutes;

  /// No description provided for @flow_durationHours.
  ///
  /// In zh, this message translates to:
  /// **'时'**
  String get flow_durationHours;

  /// No description provided for @flow_listEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有条目'**
  String get flow_listEmpty;

  /// No description provided for @flow_alwaysRun.
  ///
  /// In zh, this message translates to:
  /// **'总是执行'**
  String get flow_alwaysRun;

  /// No description provided for @flow_menuAddThen.
  ///
  /// In zh, this message translates to:
  /// **'加到「是」分支'**
  String get flow_menuAddThen;

  /// No description provided for @flow_menuAddElse.
  ///
  /// In zh, this message translates to:
  /// **'加到「否」分支'**
  String get flow_menuAddElse;

  /// No description provided for @flow_menuAddInside.
  ///
  /// In zh, this message translates to:
  /// **'加到里面'**
  String get flow_menuAddInside;

  /// No description provided for @flow_menuUnwrap.
  ///
  /// In zh, this message translates to:
  /// **'拆开容器'**
  String get flow_menuUnwrap;

  /// No description provided for @flow_menuRetypeKind.
  ///
  /// In zh, this message translates to:
  /// **'改成 {kind}'**
  String flow_menuRetypeKind(String kind);

  /// No description provided for @flow_multiSelectTitle.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 个步骤'**
  String flow_multiSelectTitle(int count);

  /// No description provided for @flow_multiSelectClear.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get flow_multiSelectClear;

  /// No description provided for @flow_multiSelectHint.
  ///
  /// In zh, this message translates to:
  /// **'在下方说话条里描述想怎么改，群主会针对这几步修改'**
  String get flow_multiSelectHint;

  /// No description provided for @flow_tabSteps.
  ///
  /// In zh, this message translates to:
  /// **'步骤'**
  String get flow_tabSteps;

  /// No description provided for @flow_stepsReadOnly.
  ///
  /// In zh, this message translates to:
  /// **'这台主机不支持编辑，当前只能查看'**
  String get flow_stepsReadOnly;

  /// No description provided for @flow_stepsSelected.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 步 · 完成'**
  String flow_stepsSelected(int count);

  /// No description provided for @flow_stepsSelect.
  ///
  /// In zh, this message translates to:
  /// **'选择'**
  String get flow_stepsSelect;

  /// No description provided for @flow_stepsDone.
  ///
  /// In zh, this message translates to:
  /// **'完成'**
  String get flow_stepsDone;

  /// No description provided for @flow_stepsHint.
  ///
  /// In zh, this message translates to:
  /// **'长按或点「选择」可以挑出步骤，再对群主说要怎么改'**
  String get flow_stepsHint;

  /// No description provided for @flow_phoneEditHint.
  ///
  /// In zh, this message translates to:
  /// **'点步骤可以编辑，也可以挑几步跟群主说'**
  String get flow_phoneEditHint;

  /// No description provided for @flow_phoneSelected.
  ///
  /// In zh, this message translates to:
  /// **'已选 {count} 步'**
  String flow_phoneSelected(int count);

  /// No description provided for @flow_phoneAddFirstStep.
  ///
  /// In zh, this message translates to:
  /// **'添加第一步'**
  String get flow_phoneAddFirstStep;

  /// No description provided for @flow_talkAboutStep.
  ///
  /// In zh, this message translates to:
  /// **'就这一步跟群主说…'**
  String get flow_talkAboutStep;

  /// No description provided for @flow_runtimeInputs.
  ///
  /// In zh, this message translates to:
  /// **'运行时要填的参数'**
  String get flow_runtimeInputs;

  /// No description provided for @flow_noRuntimeInputs.
  ///
  /// In zh, this message translates to:
  /// **'运行时不需要填写参数'**
  String get flow_noRuntimeInputs;

  /// No description provided for @flow_runtimeOutputs.
  ///
  /// In zh, this message translates to:
  /// **'结果输出'**
  String get flow_runtimeOutputs;

  /// No description provided for @flow_inputRequiredShort.
  ///
  /// In zh, this message translates to:
  /// **'必填'**
  String get flow_inputRequiredShort;

  /// No description provided for @flow_headerNamesBlocked.
  ///
  /// In zh, this message translates to:
  /// **'有名称为空或重复，这一组还没保存'**
  String get flow_headerNamesBlocked;

  /// No description provided for @flow_headerLimitsBlocked.
  ///
  /// In zh, this message translates to:
  /// **'最多任务数或超时还不是有效值，运行限制还没保存'**
  String get flow_headerLimitsBlocked;

  /// No description provided for @flow_headerInputsHint.
  ///
  /// In zh, this message translates to:
  /// **'开始运行时会请你填写这些'**
  String get flow_headerInputsHint;

  /// No description provided for @flow_headerTypeString.
  ///
  /// In zh, this message translates to:
  /// **'文本'**
  String get flow_headerTypeString;

  /// No description provided for @flow_headerTypeInt.
  ///
  /// In zh, this message translates to:
  /// **'整数'**
  String get flow_headerTypeInt;

  /// No description provided for @flow_headerTypeBool.
  ///
  /// In zh, this message translates to:
  /// **'是否'**
  String get flow_headerTypeBool;

  /// No description provided for @flow_headerTypeList.
  ///
  /// In zh, this message translates to:
  /// **'列表'**
  String get flow_headerTypeList;

  /// No description provided for @flow_headerUsedBy.
  ///
  /// In zh, this message translates to:
  /// **'被 {count} 个步骤引用：{names}'**
  String flow_headerUsedBy(int count, String names);

  /// No description provided for @flow_headerRoleUsedBy.
  ///
  /// In zh, this message translates to:
  /// **'被 {count} 个步骤使用：{names}'**
  String flow_headerRoleUsedBy(int count, String names);

  /// No description provided for @flow_headerDeleteRefs.
  ///
  /// In zh, this message translates to:
  /// **'删除后这些步骤里的引用会失效：{names}'**
  String flow_headerDeleteRefs(String names);

  /// No description provided for @flow_headerPreviewStart.
  ///
  /// In zh, this message translates to:
  /// **'预览开跑对话框'**
  String get flow_headerPreviewStart;

  /// No description provided for @flow_headerRoleDefault.
  ///
  /// In zh, this message translates to:
  /// **'默认执行者'**
  String get flow_headerRoleDefault;

  /// No description provided for @flow_headerClearDefault.
  ///
  /// In zh, this message translates to:
  /// **'清除'**
  String get flow_headerClearDefault;

  /// No description provided for @flow_headerLimitsTitle.
  ///
  /// In zh, this message translates to:
  /// **'运行限制'**
  String get flow_headerLimitsTitle;

  /// No description provided for @flow_headerNoLimit.
  ///
  /// In zh, this message translates to:
  /// **'不限'**
  String get flow_headerNoLimit;

  /// No description provided for @flow_startPreviewBanner.
  ///
  /// In zh, this message translates to:
  /// **'这是预览，不会真正开始运行'**
  String get flow_startPreviewBanner;

  /// No description provided for @jadeSlip_executorKind.
  ///
  /// In zh, this message translates to:
  /// **'执行者'**
  String get jadeSlip_executorKind;

  /// No description provided for @jadeSlip_executorAgent.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get jadeSlip_executorAgent;

  /// No description provided for @jadeSlip_executorFlow.
  ///
  /// In zh, this message translates to:
  /// **'工作流'**
  String get jadeSlip_executorFlow;

  /// No description provided for @jadeSlip_flowNone.
  ///
  /// In zh, this message translates to:
  /// **'未选工作流'**
  String get jadeSlip_flowNone;

  /// No description provided for @jadeSlip_flowPick.
  ///
  /// In zh, this message translates to:
  /// **'选择工作流模板'**
  String get jadeSlip_flowPick;

  /// No description provided for @jadeSlip_flowVersion.
  ///
  /// In zh, this message translates to:
  /// **'版本 {revision}'**
  String jadeSlip_flowVersion(int revision);

  /// No description provided for @jadeSlip_flowRevisionLatest.
  ///
  /// In zh, this message translates to:
  /// **'最新版'**
  String get jadeSlip_flowRevisionLatest;

  /// No description provided for @jadeSlip_flowPresetInputs.
  ///
  /// In zh, this message translates to:
  /// **'预设输入'**
  String get jadeSlip_flowPresetInputs;

  /// No description provided for @jadeSlip_flowRoleBindings.
  ///
  /// In zh, this message translates to:
  /// **'角色绑定'**
  String get jadeSlip_flowRoleBindings;

  /// No description provided for @jadeSlip_flowMissing.
  ///
  /// In zh, this message translates to:
  /// **'模板不存在或钉的版本已删除，请重新选择'**
  String get jadeSlip_flowMissing;

  /// No description provided for @jadeSlip_flowDispatchTitle.
  ///
  /// In zh, this message translates to:
  /// **'开跑工作流 · {name}'**
  String jadeSlip_flowDispatchTitle(String name);

  /// No description provided for @jadeSlip_flowDispatchHint.
  ///
  /// In zh, this message translates to:
  /// **'输入与角色齐全，确认后直接开跑'**
  String get jadeSlip_flowDispatchHint;

  /// No description provided for @jadeSlip_flowGo.
  ///
  /// In zh, this message translates to:
  /// **'开跑'**
  String get jadeSlip_flowGo;

  /// No description provided for @jadeSlip_flowOldHost.
  ///
  /// In zh, this message translates to:
  /// **'主机版本较旧，运行不会回写玉简'**
  String get jadeSlip_flowOldHost;

  /// No description provided for @jadeSlip_flowRunStatus.
  ///
  /// In zh, this message translates to:
  /// **'运行：{status}'**
  String jadeSlip_flowRunStatus(String status);

  /// No description provided for @jadeSlip_flowViewRun.
  ///
  /// In zh, this message translates to:
  /// **'查看运行'**
  String get jadeSlip_flowViewRun;

  /// No description provided for @jadeSlip_flowFromSlip.
  ///
  /// In zh, this message translates to:
  /// **'来自玉简《{title}》'**
  String jadeSlip_flowFromSlip(String title);

  /// No description provided for @jadeSlip_flowBackToSlip.
  ///
  /// In zh, this message translates to:
  /// **'回到玉简'**
  String get jadeSlip_flowBackToSlip;

  /// No description provided for @jadeSlip_flowLibraryPublic.
  ///
  /// In zh, this message translates to:
  /// **'公共库'**
  String get jadeSlip_flowLibraryPublic;

  /// No description provided for @jadeSlip_flowLibraryGroup.
  ///
  /// In zh, this message translates to:
  /// **'所属群'**
  String get jadeSlip_flowLibraryGroup;

  /// No description provided for @jadeSlip_flowBadge.
  ///
  /// In zh, this message translates to:
  /// **'工作流'**
  String get jadeSlip_flowBadge;

  /// No description provided for @jadeSlip_flowNoTemplates.
  ///
  /// In zh, this message translates to:
  /// **'没有可用的工作流模板'**
  String get jadeSlip_flowNoTemplates;

  /// No description provided for @jadeSlip_flowOffline.
  ///
  /// In zh, this message translates to:
  /// **'主机离线，无法开跑'**
  String get jadeSlip_flowOffline;

  /// No description provided for @jadeSlip_flowStartFailed.
  ///
  /// In zh, this message translates to:
  /// **'开跑失败：{error}'**
  String jadeSlip_flowStartFailed(String error);

  /// No description provided for @jadeSlip_flowRunAgain.
  ///
  /// In zh, this message translates to:
  /// **'已有运行中的工作流，仍要再开一次？'**
  String get jadeSlip_flowRunAgain;

  /// No description provided for @jadeSlip_flowRole.
  ///
  /// In zh, this message translates to:
  /// **'角色'**
  String get jadeSlip_flowRole;

  /// No description provided for @jadeSlip_flowInput.
  ///
  /// In zh, this message translates to:
  /// **'输入'**
  String get jadeSlip_flowInput;

  /// No description provided for @jadeSlip_flowEventDone.
  ///
  /// In zh, this message translates to:
  /// **'工作流运行完成，待验收'**
  String get jadeSlip_flowEventDone;

  /// No description provided for @jadeSlip_flowEventFailed.
  ///
  /// In zh, this message translates to:
  /// **'工作流运行失败'**
  String get jadeSlip_flowEventFailed;

  /// No description provided for @jadeSlip_flowEventCancelled.
  ///
  /// In zh, this message translates to:
  /// **'工作流运行已取消'**
  String get jadeSlip_flowEventCancelled;

  /// No description provided for @tasks_title.
  ///
  /// In zh, this message translates to:
  /// **'交出去的活'**
  String get tasks_title;

  /// No description provided for @tasks_empty.
  ///
  /// In zh, this message translates to:
  /// **'还没有交出去的活'**
  String get tasks_empty;

  /// No description provided for @tasks_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'主机没有回应，稍后再试'**
  String get tasks_loadFailed;

  /// No description provided for @tasks_noHost.
  ///
  /// In zh, this message translates to:
  /// **'还没有连上主机'**
  String get tasks_noHost;

  /// No description provided for @tasks_statusRunning.
  ///
  /// In zh, this message translates to:
  /// **'进行中'**
  String get tasks_statusRunning;

  /// No description provided for @tasks_statusWaiting.
  ///
  /// In zh, this message translates to:
  /// **'等你确认'**
  String get tasks_statusWaiting;

  /// No description provided for @tasks_statusDone.
  ///
  /// In zh, this message translates to:
  /// **'已完成'**
  String get tasks_statusDone;

  /// No description provided for @tasks_statusFailed.
  ///
  /// In zh, this message translates to:
  /// **'失败'**
  String get tasks_statusFailed;

  /// No description provided for @tasks_statusCancelled.
  ///
  /// In zh, this message translates to:
  /// **'已取消'**
  String get tasks_statusCancelled;

  /// No description provided for @tasks_executorAgent.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get tasks_executorAgent;

  /// No description provided for @tasks_executorGroup.
  ///
  /// In zh, this message translates to:
  /// **'群'**
  String get tasks_executorGroup;

  /// No description provided for @tasks_executorFlow.
  ///
  /// In zh, this message translates to:
  /// **'流程'**
  String get tasks_executorFlow;

  /// No description provided for @tasks_cancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get tasks_cancel;

  /// No description provided for @tasks_cancelConfirm.
  ///
  /// In zh, this message translates to:
  /// **'取消这条委派？'**
  String get tasks_cancelConfirm;

  /// No description provided for @tasks_cancelFailed.
  ///
  /// In zh, this message translates to:
  /// **'取消失败，稍后再试'**
  String get tasks_cancelFailed;

  /// No description provided for @tasks_detailTitle.
  ///
  /// In zh, this message translates to:
  /// **'委派详情'**
  String get tasks_detailTitle;

  /// No description provided for @tasks_detailBrief.
  ///
  /// In zh, this message translates to:
  /// **'交代的事'**
  String get tasks_detailBrief;

  /// No description provided for @tasks_detailResult.
  ///
  /// In zh, this message translates to:
  /// **'结果'**
  String get tasks_detailResult;

  /// No description provided for @tasks_detailNoResult.
  ///
  /// In zh, this message translates to:
  /// **'还没有结果'**
  String get tasks_detailNoResult;

  /// No description provided for @tasks_parent.
  ///
  /// In zh, this message translates to:
  /// **'来自上一环'**
  String get tasks_parent;

  /// No description provided for @tasks_from.
  ///
  /// In zh, this message translates to:
  /// **'发起于'**
  String get tasks_from;

  /// No description provided for @tasks_retry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get tasks_retry;

  /// No description provided for @flow_authorBuiltin.
  ///
  /// In zh, this message translates to:
  /// **'内置'**
  String get flow_authorBuiltin;

  /// No description provided for @flow_authorMe.
  ///
  /// In zh, this message translates to:
  /// **'我建的'**
  String get flow_authorMe;

  /// No description provided for @flow_authorAgent.
  ///
  /// In zh, this message translates to:
  /// **'{name} 建的'**
  String flow_authorAgent(String name);

  /// No description provided for @flow_archived.
  ///
  /// In zh, this message translates to:
  /// **'已归档'**
  String get flow_archived;

  /// No description provided for @flow_archive.
  ///
  /// In zh, this message translates to:
  /// **'归档'**
  String get flow_archive;

  /// No description provided for @flow_unarchive.
  ///
  /// In zh, this message translates to:
  /// **'恢复'**
  String get flow_unarchive;

  /// No description provided for @flow_showArchived.
  ///
  /// In zh, this message translates to:
  /// **'显示已归档'**
  String get flow_showArchived;

  /// No description provided for @agentProfile_title.
  ///
  /// In zh, this message translates to:
  /// **'成员画像'**
  String get agentProfile_title;

  /// No description provided for @agentProfile_empty.
  ///
  /// In zh, this message translates to:
  /// **'还没有画像'**
  String get agentProfile_empty;

  /// No description provided for @agentProfile_add.
  ///
  /// In zh, this message translates to:
  /// **'添加'**
  String get agentProfile_add;

  /// No description provided for @agentProfile_edit.
  ///
  /// In zh, this message translates to:
  /// **'编辑'**
  String get agentProfile_edit;

  /// No description provided for @agentProfile_delete.
  ///
  /// In zh, this message translates to:
  /// **'删除'**
  String get agentProfile_delete;

  /// No description provided for @agentProfile_lock.
  ///
  /// In zh, this message translates to:
  /// **'锁定'**
  String get agentProfile_lock;

  /// No description provided for @agentProfile_unlock.
  ///
  /// In zh, this message translates to:
  /// **'解锁'**
  String get agentProfile_unlock;

  /// No description provided for @agentProfile_tag.
  ///
  /// In zh, this message translates to:
  /// **'标签'**
  String get agentProfile_tag;

  /// No description provided for @agentProfile_text.
  ///
  /// In zh, this message translates to:
  /// **'说明'**
  String get agentProfile_text;

  /// No description provided for @agentProfile_save.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get agentProfile_save;

  /// No description provided for @agentProfile_deleteConfirm.
  ///
  /// In zh, this message translates to:
  /// **'删除这条画像？'**
  String get agentProfile_deleteConfirm;

  /// No description provided for @agentProfile_failed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败，稍后再试'**
  String get agentProfile_failed;

  /// No description provided for @agentProfile_evidence.
  ///
  /// In zh, this message translates to:
  /// **'证据'**
  String get agentProfile_evidence;

  /// No description provided for @agentProfile_sourceUser.
  ///
  /// In zh, this message translates to:
  /// **'用户'**
  String get agentProfile_sourceUser;

  /// No description provided for @agentProfile_sourceSelf.
  ///
  /// In zh, this message translates to:
  /// **'自报'**
  String get agentProfile_sourceSelf;

  /// No description provided for @agentProfile_sourceShe.
  ///
  /// In zh, this message translates to:
  /// **'惜宝观察'**
  String get agentProfile_sourceShe;

  /// No description provided for @flow_startRoleNoPicker.
  ///
  /// In zh, this message translates to:
  /// **'请先在流程设计器绑定执行角色'**
  String get flow_startRoleNoPicker;

  /// No description provided for @flow_startRoleBindInDesigner.
  ///
  /// In zh, this message translates to:
  /// **'角色「{role}」还没绑定。请先在流程设计器里指定执行角色。'**
  String flow_startRoleBindInDesigner(String role);

  /// No description provided for @chat_groupFallback.
  ///
  /// In zh, this message translates to:
  /// **'群聊'**
  String get chat_groupFallback;

  /// No description provided for @chat_groupMemberCount.
  ///
  /// In zh, this message translates to:
  /// **'{count, plural, other{{count} 个 Agent}}'**
  String chat_groupMemberCount(int count);

  /// No description provided for @chat_groupMembersMention.
  ///
  /// In zh, this message translates to:
  /// **'{count, plural, other{{count} 个 Agent · 仅 @ 提及}}'**
  String chat_groupMembersMention(int count);

  /// No description provided for @chat_groupMembersAll.
  ///
  /// In zh, this message translates to:
  /// **'{count, plural, other{{count} 个 Agent · 全体提及}}'**
  String chat_groupMembersAll(int count);

  /// No description provided for @chat_typingNamed.
  ///
  /// In zh, this message translates to:
  /// **'{names} 正在输入…'**
  String chat_typingNamed(String names);

  /// No description provided for @search_prompt.
  ///
  /// In zh, this message translates to:
  /// **'搜索 Agent、群和消息'**
  String get search_prompt;

  /// No description provided for @search_noResults.
  ///
  /// In zh, this message translates to:
  /// **'没有找到结果'**
  String get search_noResults;

  /// No description provided for @search_sectionAgents.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get search_sectionAgents;

  /// No description provided for @search_sectionGroups.
  ///
  /// In zh, this message translates to:
  /// **'群'**
  String get search_sectionGroups;

  /// No description provided for @search_sectionMessages.
  ///
  /// In zh, this message translates to:
  /// **'聊天消息'**
  String get search_sectionMessages;

  /// No description provided for @search_sectionPeerMessages.
  ///
  /// In zh, this message translates to:
  /// **'设备消息'**
  String get search_sectionPeerMessages;

  /// No description provided for @image_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'图片加载失败'**
  String get image_loadFailed;

  /// No description provided for @group_rolePlaceholder.
  ///
  /// In zh, this message translates to:
  /// **'设置群角色…'**
  String get group_rolePlaceholder;

  /// No description provided for @audit_unknownAgent.
  ///
  /// In zh, this message translates to:
  /// **'未知 Agent'**
  String get audit_unknownAgent;

  /// No description provided for @audit_title.
  ///
  /// In zh, this message translates to:
  /// **'权限审计'**
  String get audit_title;

  /// No description provided for @audit_approved.
  ///
  /// In zh, this message translates to:
  /// **'已通过'**
  String get audit_approved;

  /// No description provided for @audit_rejected.
  ///
  /// In zh, this message translates to:
  /// **'已拒绝'**
  String get audit_rejected;

  /// No description provided for @audit_unknownAction.
  ///
  /// In zh, this message translates to:
  /// **'未知操作'**
  String get audit_unknownAction;

  /// No description provided for @audit_requester.
  ///
  /// In zh, this message translates to:
  /// **'请求方'**
  String get audit_requester;

  /// No description provided for @audit_action.
  ///
  /// In zh, this message translates to:
  /// **'操作'**
  String get audit_action;

  /// No description provided for @audit_session.
  ///
  /// In zh, this message translates to:
  /// **'会话'**
  String get audit_session;

  /// No description provided for @audit_time.
  ///
  /// In zh, this message translates to:
  /// **'时间'**
  String get audit_time;

  /// No description provided for @file_unknown.
  ///
  /// In zh, this message translates to:
  /// **'未知文件'**
  String get file_unknown;

  /// No description provided for @file_tapSelect.
  ///
  /// In zh, this message translates to:
  /// **'点此选择文件'**
  String get file_tapSelect;

  /// No description provided for @file_tapAdd.
  ///
  /// In zh, this message translates to:
  /// **'点此添加更多文件'**
  String get file_tapAdd;

  /// No description provided for @file_maxReached.
  ///
  /// In zh, this message translates to:
  /// **'已达到文件数量上限'**
  String get file_maxReached;

  /// No description provided for @file_accepted.
  ///
  /// In zh, this message translates to:
  /// **'接受：{types}'**
  String file_accepted(String types);

  /// No description provided for @file_limits.
  ///
  /// In zh, this message translates to:
  /// **'最多 {count} 个，每个 {size}MB'**
  String file_limits(int count, int size);

  /// No description provided for @file_tooLarge.
  ///
  /// In zh, this message translates to:
  /// **'{name} 超过 {size}MB 限制'**
  String file_tooLarge(String name, int size);

  /// No description provided for @file_upload.
  ///
  /// In zh, this message translates to:
  /// **'上传'**
  String get file_upload;

  /// No description provided for @file_uploadCount.
  ///
  /// In zh, this message translates to:
  /// **'上传（{count}）'**
  String file_uploadCount(int count);

  /// No description provided for @file_genericName.
  ///
  /// In zh, this message translates to:
  /// **'文件'**
  String get file_genericName;

  /// No description provided for @multi_submit.
  ///
  /// In zh, this message translates to:
  /// **'提交'**
  String get multi_submit;

  /// No description provided for @multi_submitCount.
  ///
  /// In zh, this message translates to:
  /// **'提交（已选 {count}）'**
  String multi_submitCount(int count);

  /// No description provided for @action_offlineHint.
  ///
  /// In zh, this message translates to:
  /// **'Agent 离线，点按后会先重连'**
  String get action_offlineHint;

  /// No description provided for @peerQr_serverUrl.
  ///
  /// In zh, this message translates to:
  /// **'服务器地址'**
  String get peerQr_serverUrl;

  /// No description provided for @peerQr_channelId.
  ///
  /// In zh, this message translates to:
  /// **'频道 ID'**
  String get peerQr_channelId;

  /// No description provided for @peerQr_secret.
  ///
  /// In zh, this message translates to:
  /// **'密钥'**
  String get peerQr_secret;

  /// No description provided for @addAgent_noHost.
  ///
  /// In zh, this message translates to:
  /// **'还没有可用的主机'**
  String get addAgent_noHost;

  /// No description provided for @addAgent_noHostHint.
  ///
  /// In zh, this message translates to:
  /// **'先连接或配对一台主机，才能在上面新建 Agent。'**
  String get addAgent_noHostHint;

  /// No description provided for @addAgent_hostOfflineNamed.
  ///
  /// In zh, this message translates to:
  /// **'已配对的主机「{name}」现在离线'**
  String addAgent_hostOfflineNamed(String name);

  /// No description provided for @addAgent_hostOfflineHint.
  ///
  /// In zh, this message translates to:
  /// **'连接恢复后会自动刷新名单。'**
  String get addAgent_hostOfflineHint;

  /// No description provided for @addAgent_connectHost.
  ///
  /// In zh, this message translates to:
  /// **'连接主机'**
  String get addAgent_connectHost;

  /// No description provided for @addAgent_goPair.
  ///
  /// In zh, this message translates to:
  /// **'去配对'**
  String get addAgent_goPair;

  /// No description provided for @addAgent_hostRestored.
  ///
  /// In zh, this message translates to:
  /// **'主机已恢复，名单已更新'**
  String get addAgent_hostRestored;

  /// No description provided for @sheMemory_title.
  ///
  /// In zh, this message translates to:
  /// **'惜宝的长期记忆'**
  String get sheMemory_title;

  /// No description provided for @sheMemory_label.
  ///
  /// In zh, this message translates to:
  /// **'长期记忆'**
  String get sheMemory_label;

  /// No description provided for @sheMemory_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'没有读到主机上的长期记忆'**
  String get sheMemory_loadFailed;

  /// No description provided for @sheMemory_saved.
  ///
  /// In zh, this message translates to:
  /// **'已保存到主机'**
  String get sheMemory_saved;

  /// No description provided for @sheMemory_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败'**
  String get sheMemory_saveFailed;

  /// No description provided for @groupSession_hostDown.
  ///
  /// In zh, this message translates to:
  /// **'没有连上主机'**
  String get groupSession_hostDown;

  /// No description provided for @groupSession_hostSilent.
  ///
  /// In zh, this message translates to:
  /// **'主机没有回应'**
  String get groupSession_hostSilent;

  /// No description provided for @groupSession_createFailed.
  ///
  /// In zh, this message translates to:
  /// **'新建失败'**
  String get groupSession_createFailed;

  /// No description provided for @groupSession_renameTitle.
  ///
  /// In zh, this message translates to:
  /// **'重命名'**
  String get groupSession_renameTitle;

  /// No description provided for @groupSession_renameFailed.
  ///
  /// In zh, this message translates to:
  /// **'改名失败'**
  String get groupSession_renameFailed;

  /// No description provided for @groupSession_archiveFailed.
  ///
  /// In zh, this message translates to:
  /// **'归档失败'**
  String get groupSession_archiveFailed;

  /// No description provided for @groupSession_nameHint.
  ///
  /// In zh, this message translates to:
  /// **'会话名'**
  String get groupSession_nameHint;

  /// No description provided for @groupSession_title.
  ///
  /// In zh, this message translates to:
  /// **'群会话'**
  String get groupSession_title;

  /// No description provided for @groupSession_subtitle.
  ///
  /// In zh, this message translates to:
  /// **'切换只影响这一端之后的群回合'**
  String get groupSession_subtitle;

  /// No description provided for @groupSession_designFlow.
  ///
  /// In zh, this message translates to:
  /// **'设计流程'**
  String get groupSession_designFlow;

  /// No description provided for @groupSession_empty.
  ///
  /// In zh, this message translates to:
  /// **'还没有会话'**
  String get groupSession_empty;

  /// No description provided for @groupSession_archivedReadonly.
  ///
  /// In zh, this message translates to:
  /// **'已归档（只读）'**
  String get groupSession_archivedReadonly;

  /// No description provided for @groupSession_files.
  ///
  /// In zh, this message translates to:
  /// **'会话文件'**
  String get groupSession_files;

  /// No description provided for @flowArtifact_title.
  ///
  /// In zh, this message translates to:
  /// **'工作流产物'**
  String get flowArtifact_title;

  /// No description provided for @flowArtifact_thisRun.
  ///
  /// In zh, this message translates to:
  /// **'本次运行'**
  String get flowArtifact_thisRun;

  /// No description provided for @flowArtifact_thisInstance.
  ///
  /// In zh, this message translates to:
  /// **'本实例'**
  String get flowArtifact_thisInstance;

  /// No description provided for @flowArtifact_loadFailed.
  ///
  /// In zh, this message translates to:
  /// **'产物加载失败'**
  String get flowArtifact_loadFailed;

  /// No description provided for @flowArtifact_empty.
  ///
  /// In zh, this message translates to:
  /// **'还没有产物'**
  String get flowArtifact_empty;

  /// No description provided for @flowArtifact_unnamed.
  ///
  /// In zh, this message translates to:
  /// **'未命名文件'**
  String get flowArtifact_unnamed;

  /// No description provided for @flowArtifact_collapse.
  ///
  /// In zh, this message translates to:
  /// **'收起'**
  String get flowArtifact_collapse;

  /// No description provided for @flowArtifact_expand.
  ///
  /// In zh, this message translates to:
  /// **'展开'**
  String get flowArtifact_expand;

  /// No description provided for @flowArtifact_versionLine.
  ///
  /// In zh, this message translates to:
  /// **'版本：v{version} · 大小：{size} · 创建：{created}'**
  String flowArtifact_versionLine(String version, String size, String created);

  /// No description provided for @flowArtifact_filename.
  ///
  /// In zh, this message translates to:
  /// **'文件名：{name}'**
  String flowArtifact_filename(String name);

  /// No description provided for @flowArtifact_note.
  ///
  /// In zh, this message translates to:
  /// **'备注：{note}'**
  String flowArtifact_note(String note);

  /// No description provided for @flowArtifact_uri.
  ///
  /// In zh, this message translates to:
  /// **'地址：{uri}'**
  String flowArtifact_uri(String uri);

  /// No description provided for @flowArtifact_sha.
  ///
  /// In zh, this message translates to:
  /// **'SHA256：{hash}'**
  String flowArtifact_sha(String hash);

  /// No description provided for @flowArtifact_timeUnknown.
  ///
  /// In zh, this message translates to:
  /// **'时间未知'**
  String get flowArtifact_timeUnknown;

  /// No description provided for @flowArtifact_latest.
  ///
  /// In zh, this message translates to:
  /// **'最新 v{version}'**
  String flowArtifact_latest(String version);

  /// No description provided for @flowArtifact_deleteWarning.
  ///
  /// In zh, this message translates to:
  /// **'该运行或实例下的产物（含所有版本）也会一起删除，无法恢复。'**
  String get flowArtifact_deleteWarning;

  /// No description provided for @workspace_saved.
  ///
  /// In zh, this message translates to:
  /// **'已保存工作区绑定'**
  String get workspace_saved;

  /// No description provided for @workspace_saveFailed.
  ///
  /// In zh, this message translates to:
  /// **'保存失败'**
  String get workspace_saveFailed;

  /// No description provided for @workspace_title.
  ///
  /// In zh, this message translates to:
  /// **'{name} · 工作区'**
  String workspace_title(String name);

  /// No description provided for @workspace_hint.
  ///
  /// In zh, this message translates to:
  /// **'勾选要绑定到这个 Agent 或群的工作区。'**
  String get workspace_hint;

  /// No description provided for @workspace_advanced.
  ///
  /// In zh, this message translates to:
  /// **'高级信息'**
  String get workspace_advanced;

  /// No description provided for @workspace_advancedBody.
  ///
  /// In zh, this message translates to:
  /// **'绑定写在 runtime/workspace.md，并更新 ContextBundle。地址形如 pouch://workspaces/…'**
  String get workspace_advancedBody;

  /// No description provided for @workspace_empty.
  ///
  /// In zh, this message translates to:
  /// **'这台设备上还没有工作区。可以先在储物袋里创建，再回来绑定。'**
  String get workspace_empty;

  /// No description provided for @workspace_path.
  ///
  /// In zh, this message translates to:
  /// **'workspaces/{id}'**
  String workspace_path(String id);

  /// No description provided for @group_defaultBio.
  ///
  /// In zh, this message translates to:
  /// **'默认：{bio}'**
  String group_defaultBio(String bio);

  /// No description provided for @group_adminBadge.
  ///
  /// In zh, this message translates to:
  /// **'管理员'**
  String get group_adminBadge;

  /// No description provided for @image_previous.
  ///
  /// In zh, this message translates to:
  /// **'上一张'**
  String get image_previous;

  /// No description provided for @image_next.
  ///
  /// In zh, this message translates to:
  /// **'下一张'**
  String get image_next;

  /// No description provided for @file_uploadedCount.
  ///
  /// In zh, this message translates to:
  /// **'已上传 {count} 个文件'**
  String file_uploadedCount(int count);

  /// No description provided for @search_groupFallback.
  ///
  /// In zh, this message translates to:
  /// **'群'**
  String get search_groupFallback;

  /// No description provided for @search_chatFallback.
  ///
  /// In zh, this message translates to:
  /// **'聊天'**
  String get search_chatFallback;

  /// No description provided for @search_unknown.
  ///
  /// In zh, this message translates to:
  /// **'未知'**
  String get search_unknown;

  /// No description provided for @miniapp_myApps.
  ///
  /// In zh, this message translates to:
  /// **'我的应用'**
  String get miniapp_myApps;

  /// No description provided for @miniapp_installToDevice.
  ///
  /// In zh, this message translates to:
  /// **'安装到本机'**
  String get miniapp_installToDevice;

  /// No description provided for @miniapp_installConfirm.
  ///
  /// In zh, this message translates to:
  /// **'确认安装'**
  String get miniapp_installConfirm;

  /// No description provided for @miniapp_installUpgrade.
  ///
  /// In zh, this message translates to:
  /// **'升级'**
  String get miniapp_installUpgrade;

  /// No description provided for @miniapp_installPermissions.
  ///
  /// In zh, this message translates to:
  /// **'权限授权'**
  String get miniapp_installPermissions;

  /// No description provided for @miniapp_installTrust.
  ///
  /// In zh, this message translates to:
  /// **'本机自装 · trust_tier = self'**
  String get miniapp_installTrust;

  /// No description provided for @miniapp_installNoShare.
  ///
  /// In zh, this message translates to:
  /// **'本机自装不支持分享或提交 channel'**
  String get miniapp_installNoShare;

  /// No description provided for @miniapp_installFailed.
  ///
  /// In zh, this message translates to:
  /// **'安装失败'**
  String get miniapp_installFailed;

  /// No description provided for @miniapp_installDone.
  ///
  /// In zh, this message translates to:
  /// **'已安装到本机'**
  String get miniapp_installDone;

  /// No description provided for @miniapp_myAppsSub.
  ///
  /// In zh, this message translates to:
  /// **'装在这台主机上的 AI 应用'**
  String get miniapp_myAppsSub;

  /// No description provided for @miniapp_empty.
  ///
  /// In zh, this message translates to:
  /// **'还没有安装应用'**
  String get miniapp_empty;

  /// No description provided for @miniapp_open.
  ///
  /// In zh, this message translates to:
  /// **'打开'**
  String get miniapp_open;

  /// No description provided for @miniapp_cancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get miniapp_cancel;

  /// No description provided for @miniapp_resident.
  ///
  /// In zh, this message translates to:
  /// **'常驻能力'**
  String get miniapp_resident;

  /// No description provided for @miniapp_version.
  ///
  /// In zh, this message translates to:
  /// **'版本'**
  String get miniapp_version;

  /// No description provided for @miniapp_installing.
  ///
  /// In zh, this message translates to:
  /// **'正在安装…'**
  String get miniapp_installing;

  /// No description provided for @miniapp_permissionDenied.
  ///
  /// In zh, this message translates to:
  /// **'已拒绝'**
  String get miniapp_permissionDenied;

  /// No description provided for @jadeSlip_contractSummary.
  ///
  /// In zh, this message translates to:
  /// **'契约 v{version} · {decisions} 条决定 · {handoffs} 次交接 · {deliverables} 份产物'**
  String jadeSlip_contractSummary(
    int version,
    int decisions,
    int handoffs,
    int deliverables,
  );

  /// No description provided for @jadeSlip_contractDetails.
  ///
  /// In zh, this message translates to:
  /// **'契约与审计详情'**
  String get jadeSlip_contractDetails;

  /// No description provided for @jadeSlip_decisions.
  ///
  /// In zh, this message translates to:
  /// **'决定'**
  String get jadeSlip_decisions;

  /// No description provided for @jadeSlip_addDecision.
  ///
  /// In zh, this message translates to:
  /// **'+ 添加决定'**
  String get jadeSlip_addDecision;

  /// No description provided for @jadeSlip_decisionTitle.
  ///
  /// In zh, this message translates to:
  /// **'添加决定'**
  String get jadeSlip_decisionTitle;

  /// No description provided for @jadeSlip_decisionHint.
  ///
  /// In zh, this message translates to:
  /// **'写下这条决定…'**
  String get jadeSlip_decisionHint;

  /// No description provided for @jadeSlip_noDecisions.
  ///
  /// In zh, this message translates to:
  /// **'暂无决定'**
  String get jadeSlip_noDecisions;

  /// No description provided for @jadeSlip_decisionItems.
  ///
  /// In zh, this message translates to:
  /// **'{count} 项'**
  String jadeSlip_decisionItems(int count);

  /// No description provided for @jadeSlip_inputs.
  ///
  /// In zh, this message translates to:
  /// **'输入'**
  String get jadeSlip_inputs;

  /// No description provided for @jadeSlip_noInputs.
  ///
  /// In zh, this message translates to:
  /// **'暂无输入'**
  String get jadeSlip_noInputs;

  /// No description provided for @jadeSlip_inputVersion.
  ///
  /// In zh, this message translates to:
  /// **'v{version}'**
  String jadeSlip_inputVersion(int version);

  /// No description provided for @jadeSlip_inputFrom.
  ///
  /// In zh, this message translates to:
  /// **'来自 {id}'**
  String jadeSlip_inputFrom(String id);

  /// No description provided for @jadeSlip_deliverables.
  ///
  /// In zh, this message translates to:
  /// **'产物约定'**
  String get jadeSlip_deliverables;

  /// No description provided for @jadeSlip_noDeliverables.
  ///
  /// In zh, this message translates to:
  /// **'暂无产物约定'**
  String get jadeSlip_noDeliverables;

  /// No description provided for @jadeSlip_deliverableDoc.
  ///
  /// In zh, this message translates to:
  /// **'文档'**
  String get jadeSlip_deliverableDoc;

  /// No description provided for @jadeSlip_deliverableCode.
  ///
  /// In zh, this message translates to:
  /// **'代码'**
  String get jadeSlip_deliverableCode;

  /// No description provided for @jadeSlip_deliverableArtifact.
  ///
  /// In zh, this message translates to:
  /// **'产物'**
  String get jadeSlip_deliverableArtifact;

  /// No description provided for @jadeSlip_deliverableOther.
  ///
  /// In zh, this message translates to:
  /// **'其他'**
  String get jadeSlip_deliverableOther;

  /// No description provided for @jadeSlip_deliverableRequired.
  ///
  /// In zh, this message translates to:
  /// **'必交'**
  String get jadeSlip_deliverableRequired;

  /// No description provided for @jadeSlip_handoffs.
  ///
  /// In zh, this message translates to:
  /// **'交接'**
  String get jadeSlip_handoffs;

  /// No description provided for @jadeSlip_handoffCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 次交接'**
  String jadeSlip_handoffCount(int count);

  /// No description provided for @jadeSlip_noHandoffs.
  ///
  /// In zh, this message translates to:
  /// **'暂无交接'**
  String get jadeSlip_noHandoffs;

  /// No description provided for @jadeSlip_wakePending.
  ///
  /// In zh, this message translates to:
  /// **'待唤醒'**
  String get jadeSlip_wakePending;

  /// No description provided for @jadeSlip_wakeSent.
  ///
  /// In zh, this message translates to:
  /// **'已唤醒'**
  String get jadeSlip_wakeSent;

  /// No description provided for @jadeSlip_wakeFailed.
  ///
  /// In zh, this message translates to:
  /// **'唤醒失败'**
  String get jadeSlip_wakeFailed;

  /// No description provided for @jadeSlip_wakeSkipped.
  ///
  /// In zh, this message translates to:
  /// **'跳过唤醒'**
  String get jadeSlip_wakeSkipped;

  /// No description provided for @jadeSlip_wakeNone.
  ///
  /// In zh, this message translates to:
  /// **'未记录'**
  String get jadeSlip_wakeNone;

  /// No description provided for @jadeSlip_unknownActor.
  ///
  /// In zh, this message translates to:
  /// **'未知执行者'**
  String get jadeSlip_unknownActor;

  /// No description provided for @jadeSlip_handoffNote.
  ///
  /// In zh, this message translates to:
  /// **'备注：{note}'**
  String jadeSlip_handoffNote(String note);

  /// No description provided for @jadeSlip_handoffItem.
  ///
  /// In zh, this message translates to:
  /// **'事项：{item}'**
  String jadeSlip_handoffItem(String item);

  /// No description provided for @jadeSlip_openHandoffSession.
  ///
  /// In zh, this message translates to:
  /// **'打开交接会话'**
  String get jadeSlip_openHandoffSession;

  /// No description provided for @jadeSlip_eventEvidence.
  ///
  /// In zh, this message translates to:
  /// **'附上证据 {name}'**
  String jadeSlip_eventEvidence(String name);

  /// No description provided for @jadeSlip_noEvents.
  ///
  /// In zh, this message translates to:
  /// **'暂无动态'**
  String get jadeSlip_noEvents;

  /// No description provided for @jadeSlip_rev.
  ///
  /// In zh, this message translates to:
  /// **'r{rev}'**
  String jadeSlip_rev(int rev);

  /// No description provided for @jadeSlip_contractVersion.
  ///
  /// In zh, this message translates to:
  /// **'契约 v{version}'**
  String jadeSlip_contractVersion(int version);

  /// No description provided for @jadeSlip_submissionContractUnknown.
  ///
  /// In zh, this message translates to:
  /// **'契约版本未记录'**
  String get jadeSlip_submissionContractUnknown;

  /// No description provided for @jadeSlip_sheProxyPending.
  ///
  /// In zh, this message translates to:
  /// **'She 代记（待确认）'**
  String get jadeSlip_sheProxyPending;

  /// No description provided for @jadeSlip_reviewSection.
  ///
  /// In zh, this message translates to:
  /// **'待办审核'**
  String get jadeSlip_reviewSection;

  /// No description provided for @jadeSlip_reviewCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 项待验收'**
  String jadeSlip_reviewCount(int count);

  /// No description provided for @jadeSlip_reviewAccept.
  ///
  /// In zh, this message translates to:
  /// **'验收通过'**
  String get jadeSlip_reviewAccept;

  /// No description provided for @jadeSlip_reviewReturn.
  ///
  /// In zh, this message translates to:
  /// **'退回修改'**
  String get jadeSlip_reviewReturn;

  /// No description provided for @jadeSlip_reviewPendingAcceptance.
  ///
  /// In zh, this message translates to:
  /// **'验收标准待确认：{text}'**
  String jadeSlip_reviewPendingAcceptance(String text);

  /// No description provided for @jadeSlip_reviewSheProxy.
  ///
  /// In zh, this message translates to:
  /// **'She 代记事项：{text}'**
  String jadeSlip_reviewSheProxy(String text);

  /// No description provided for @jadeSlip_confirmAcceptance.
  ///
  /// In zh, this message translates to:
  /// **'确认验收标准'**
  String get jadeSlip_confirmAcceptance;

  /// No description provided for @jadeSlip_acceptancePending.
  ///
  /// In zh, this message translates to:
  /// **'验收标准待确认'**
  String get jadeSlip_acceptancePending;

  /// No description provided for @jadeSlip_currentConclusion.
  ///
  /// In zh, this message translates to:
  /// **'当前结论'**
  String get jadeSlip_currentConclusion;

  /// No description provided for @jadeSlip_addConclusion.
  ///
  /// In zh, this message translates to:
  /// **'+ 添加当前结论'**
  String get jadeSlip_addConclusion;

  /// No description provided for @jadeSlip_conclusionTitle.
  ///
  /// In zh, this message translates to:
  /// **'编辑当前结论'**
  String get jadeSlip_conclusionTitle;

  /// No description provided for @jadeSlip_conclusionHint.
  ///
  /// In zh, this message translates to:
  /// **'写下当前结论…'**
  String get jadeSlip_conclusionHint;

  /// No description provided for @jadeSlip_conclusionMeta.
  ///
  /// In zh, this message translates to:
  /// **'{by} · {stamp}'**
  String jadeSlip_conclusionMeta(String by, String stamp);

  /// No description provided for @jadeSlip_conclusionEvidence.
  ///
  /// In zh, this message translates to:
  /// **'{count} 份证据'**
  String jadeSlip_conclusionEvidence(int count);

  /// No description provided for @jadeSlip_expiredContract.
  ///
  /// In zh, this message translates to:
  /// **'基于旧版契约 v{oldVersion} 提交，当前契约 v{currentVersion}'**
  String jadeSlip_expiredContract(int oldVersion, int currentVersion);

  /// No description provided for @jadeSlip_acceptanceCriteria.
  ///
  /// In zh, this message translates to:
  /// **'验收标准'**
  String get jadeSlip_acceptanceCriteria;

  /// No description provided for @jadeSlip_submissionSummary.
  ///
  /// In zh, this message translates to:
  /// **'本次提交'**
  String get jadeSlip_submissionSummary;

  /// No description provided for @jadeSlip_submissionLine.
  ///
  /// In zh, this message translates to:
  /// **'r{rev}：{summary}'**
  String jadeSlip_submissionLine(int rev, String summary);

  /// No description provided for @jadeSlip_verifyLine.
  ///
  /// In zh, this message translates to:
  /// **'验证：{value}'**
  String jadeSlip_verifyLine(String value);

  /// No description provided for @jadeSlip_changedLine.
  ///
  /// In zh, this message translates to:
  /// **'改动：{value}'**
  String jadeSlip_changedLine(String value);

  /// No description provided for @jadeSlip_codeLine.
  ///
  /// In zh, this message translates to:
  /// **'代码：{value}'**
  String jadeSlip_codeLine(String value);

  /// No description provided for @jadeSlip_gapsLine.
  ///
  /// In zh, this message translates to:
  /// **'缺口：{value}'**
  String jadeSlip_gapsLine(String value);

  /// No description provided for @jadeSlip_acceptanceCriteriaLine.
  ///
  /// In zh, this message translates to:
  /// **'验收标准：{value}'**
  String jadeSlip_acceptanceCriteriaLine(String value);

  /// No description provided for @jadeSlip_acceptanceUnconfirmed.
  ///
  /// In zh, this message translates to:
  /// **'（待确认）'**
  String get jadeSlip_acceptanceUnconfirmed;

  /// No description provided for @jadeSlip_cancelledReason.
  ///
  /// In zh, this message translates to:
  /// **'已取消：{reason}'**
  String jadeSlip_cancelledReason(String reason);

  /// No description provided for @jadeSlip_gapLine.
  ///
  /// In zh, this message translates to:
  /// **'未做：{gap}'**
  String jadeSlip_gapLine(String gap);

  /// No description provided for @jadeSlip_childShort.
  ///
  /// In zh, this message translates to:
  /// **'子简'**
  String get jadeSlip_childShort;

  /// No description provided for @jadeSlip_gapToChild.
  ///
  /// In zh, this message translates to:
  /// **'转子简'**
  String get jadeSlip_gapToChild;

  /// No description provided for @jadeSlip_submissionEvidence.
  ///
  /// In zh, this message translates to:
  /// **'证据'**
  String get jadeSlip_submissionEvidence;

  /// No description provided for @jadeSlip_noSubmission.
  ///
  /// In zh, this message translates to:
  /// **'暂无提交快照'**
  String get jadeSlip_noSubmission;

  /// No description provided for @jadeSlip_revTabs.
  ///
  /// In zh, this message translates to:
  /// **'历史提交'**
  String get jadeSlip_revTabs;

  /// No description provided for @jadeSlip_cancelItem.
  ///
  /// In zh, this message translates to:
  /// **'取消此项（填原因）'**
  String get jadeSlip_cancelItem;

  /// No description provided for @jadeSlip_cancelItemTitle.
  ///
  /// In zh, this message translates to:
  /// **'取消此项'**
  String get jadeSlip_cancelItemTitle;

  /// No description provided for @jadeSlip_cancelItemHint.
  ///
  /// In zh, this message translates to:
  /// **'填写取消原因…'**
  String get jadeSlip_cancelItemHint;

  /// No description provided for @jadeSlip_commentItems.
  ///
  /// In zh, this message translates to:
  /// **'{count} 项'**
  String jadeSlip_commentItems(int count);

  /// No description provided for @jadeSlip_returnReason.
  ///
  /// In zh, this message translates to:
  /// **'退回：{reason}'**
  String jadeSlip_returnReason(String reason);

  /// No description provided for @quickCreateIntentStep.
  ///
  /// In zh, this message translates to:
  /// **'说意图'**
  String get quickCreateIntentStep;

  /// No description provided for @quickCreateConfirmStep.
  ///
  /// In zh, this message translates to:
  /// **'5 秒确认发车'**
  String get quickCreateConfirmStep;

  /// No description provided for @quickCreateIntentHint.
  ///
  /// In zh, this message translates to:
  /// **'说说你想做什么、有什么要求…'**
  String get quickCreateIntentHint;

  /// No description provided for @quickCreateAiDraft.
  ///
  /// In zh, this message translates to:
  /// **'AI 整理成玉简'**
  String get quickCreateAiDraft;

  /// No description provided for @quickCreateBlankSlip.
  ///
  /// In zh, this message translates to:
  /// **'直接建空白玉简'**
  String get quickCreateBlankSlip;

  /// No description provided for @quickCreateBlankForm.
  ///
  /// In zh, this message translates to:
  /// **'切到空白表单'**
  String get quickCreateBlankForm;

  /// No description provided for @quickCreatePickFromPouch.
  ///
  /// In zh, this message translates to:
  /// **'从储物袋选附件'**
  String get quickCreatePickFromPouch;

  /// No description provided for @quickCreateAttachmentCount.
  ///
  /// In zh, this message translates to:
  /// **'已带附件'**
  String get quickCreateAttachmentCount;

  /// No description provided for @quickCreateSkipDraft.
  ///
  /// In zh, this message translates to:
  /// **'跳过整理'**
  String get quickCreateSkipDraft;

  /// No description provided for @quickCreateDegradedNotice.
  ///
  /// In zh, this message translates to:
  /// **'主机未返回草稿，已用本地规则整理'**
  String get quickCreateDegradedNotice;

  /// No description provided for @quickCreateEmptyIntent.
  ///
  /// In zh, this message translates to:
  /// **'先写一句想做什么'**
  String get quickCreateEmptyIntent;

  /// No description provided for @quickCreateCreateAndDispatch.
  ///
  /// In zh, this message translates to:
  /// **'创建并派发'**
  String get quickCreateCreateAndDispatch;

  /// No description provided for @quickCreateSaveDraftOnly.
  ///
  /// In zh, this message translates to:
  /// **'仅保存草稿'**
  String get quickCreateSaveDraftOnly;

  /// No description provided for @quickCreateTitleLabel.
  ///
  /// In zh, this message translates to:
  /// **'标题'**
  String get quickCreateTitleLabel;

  /// No description provided for @quickCreateGoalLabel.
  ///
  /// In zh, this message translates to:
  /// **'目标'**
  String get quickCreateGoalLabel;

  /// No description provided for @quickCreateConstraintsLabel.
  ///
  /// In zh, this message translates to:
  /// **'约束'**
  String get quickCreateConstraintsLabel;

  /// No description provided for @quickCreateDoneWhenLabel.
  ///
  /// In zh, this message translates to:
  /// **'完成标准'**
  String get quickCreateDoneWhenLabel;

  /// No description provided for @quickCreateChecklistLabel.
  ///
  /// In zh, this message translates to:
  /// **'清单'**
  String get quickCreateChecklistLabel;

  /// No description provided for @quickCreateDeliverablesLabel.
  ///
  /// In zh, this message translates to:
  /// **'交付物'**
  String get quickCreateDeliverablesLabel;

  /// No description provided for @quickCreateExecutorLabel.
  ///
  /// In zh, this message translates to:
  /// **'建议执行者'**
  String get quickCreateExecutorLabel;

  /// No description provided for @quickCreateNone.
  ///
  /// In zh, this message translates to:
  /// **'未指定'**
  String get quickCreateNone;

  /// No description provided for @quickCreateEditDialogTitle.
  ///
  /// In zh, this message translates to:
  /// **'轻改一下'**
  String get quickCreateEditDialogTitle;

  /// No description provided for @quickCreateEditDialogHint.
  ///
  /// In zh, this message translates to:
  /// **'改完点保存'**
  String get quickCreateEditDialogHint;

  /// No description provided for @quickCreateSave.
  ///
  /// In zh, this message translates to:
  /// **'保存'**
  String get quickCreateSave;

  /// No description provided for @quickCreateCancel.
  ///
  /// In zh, this message translates to:
  /// **'取消'**
  String get quickCreateCancel;

  /// No description provided for @quickCreateBack.
  ///
  /// In zh, this message translates to:
  /// **'返回'**
  String get quickCreateBack;

  /// No description provided for @quickCreateErrorPrefix.
  ///
  /// In zh, this message translates to:
  /// **'创建失败'**
  String get quickCreateErrorPrefix;

  /// No description provided for @quickCreateConvertToSlip.
  ///
  /// In zh, this message translates to:
  /// **'转为玉简'**
  String get quickCreateConvertToSlip;

  /// No description provided for @quickCreateConvertDiscussion.
  ///
  /// In zh, this message translates to:
  /// **'将当前讨论转为玉简'**
  String get quickCreateConvertDiscussion;

  /// No description provided for @chat_saveAsInstruction.
  ///
  /// In zh, this message translates to:
  /// **'存为指令'**
  String get chat_saveAsInstruction;

  /// No description provided for @quickCreateReviewFilter.
  ///
  /// In zh, this message translates to:
  /// **'待验收'**
  String get quickCreateReviewFilter;

  /// No description provided for @quickCreateAgentFilter.
  ///
  /// In zh, this message translates to:
  /// **'归属 Agent'**
  String get quickCreateAgentFilter;

  /// No description provided for @quickCreateAgentFilterAll.
  ///
  /// In zh, this message translates to:
  /// **'全部 Agent'**
  String get quickCreateAgentFilterAll;

  /// No description provided for @quickCreateAgentFilterUnassigned.
  ///
  /// In zh, this message translates to:
  /// **'未指派'**
  String get quickCreateAgentFilterUnassigned;

  /// No description provided for @quickCreateBadgeReview.
  ///
  /// In zh, this message translates to:
  /// **'待验收'**
  String get quickCreateBadgeReview;

  /// No description provided for @quickCreateBadgeBlocked.
  ///
  /// In zh, this message translates to:
  /// **'阻塞'**
  String get quickCreateBadgeBlocked;

  /// No description provided for @quickCreateBadgeGaps.
  ///
  /// In zh, this message translates to:
  /// **'有 gaps'**
  String get quickCreateBadgeGaps;

  /// No description provided for @quickCreateChangeSession.
  ///
  /// In zh, this message translates to:
  /// **'更改会话'**
  String get quickCreateChangeSession;

  /// No description provided for @quickCreateSessionReuse.
  ///
  /// In zh, this message translates to:
  /// **'会话：复用原会话'**
  String get quickCreateSessionReuse;

  /// No description provided for @quickCreateSessionFresh.
  ///
  /// In zh, this message translates to:
  /// **'会话：新开任务会话'**
  String get quickCreateSessionFresh;

  /// No description provided for @quickCreateDraftSaved.
  ///
  /// In zh, this message translates to:
  /// **'草稿已保存'**
  String get quickCreateDraftSaved;

  /// No description provided for @quickCreateNewSlipTitle.
  ///
  /// In zh, this message translates to:
  /// **'新玉简'**
  String get quickCreateNewSlipTitle;

  /// No description provided for @quickCreateDiscussionPrefix.
  ///
  /// In zh, this message translates to:
  /// **'讨论片段：'**
  String get quickCreateDiscussionPrefix;

  /// No description provided for @quickCreateAttachmentsPrefix.
  ///
  /// In zh, this message translates to:
  /// **'附件：'**
  String get quickCreateAttachmentsPrefix;

  /// No description provided for @quickCreateDegradedSuffix.
  ///
  /// In zh, this message translates to:
  /// **'（reason）'**
  String get quickCreateDegradedSuffix;

  /// No description provided for @chat_minimapMe.
  ///
  /// In zh, this message translates to:
  /// **'我'**
  String get chat_minimapMe;

  /// No description provided for @chat_minimapImage.
  ///
  /// In zh, this message translates to:
  /// **'[图片]'**
  String get chat_minimapImage;

  /// No description provided for @chat_minimapImageCount.
  ///
  /// In zh, this message translates to:
  /// **'[图片 ×{count}]'**
  String chat_minimapImageCount(String count);

  /// No description provided for @chat_minimapFile.
  ///
  /// In zh, this message translates to:
  /// **'[文件] {fileName}'**
  String chat_minimapFile(String fileName);

  /// No description provided for @chat_minimapVoice.
  ///
  /// In zh, this message translates to:
  /// **'[语音]'**
  String get chat_minimapVoice;

  /// No description provided for @chat_minimapPermissionRecord.
  ///
  /// In zh, this message translates to:
  /// **'[权限记录]'**
  String get chat_minimapPermissionRecord;

  /// No description provided for @chat_minimapSystemMessage.
  ///
  /// In zh, this message translates to:
  /// **'[系统消息]'**
  String get chat_minimapSystemMessage;

  /// No description provided for @chat_minimapWaitingAnswer.
  ///
  /// In zh, this message translates to:
  /// **'[等待回答]'**
  String get chat_minimapWaitingAnswer;

  /// No description provided for @chat_minimapWaitingConfirmation.
  ///
  /// In zh, this message translates to:
  /// **'[等待确认]'**
  String get chat_minimapWaitingConfirmation;

  /// No description provided for @chat_minimapLoadOlder.
  ///
  /// In zh, this message translates to:
  /// **'点击加载更早消息'**
  String get chat_minimapLoadOlder;

  /// No description provided for @chat_minimapLoadingOlder.
  ///
  /// In zh, this message translates to:
  /// **'正在加载更早消息…'**
  String get chat_minimapLoadingOlder;

  /// No description provided for @chat_minimapRepliesCount.
  ///
  /// In zh, this message translates to:
  /// **'{count} 条回复'**
  String chat_minimapRepliesCount(String count);

  /// No description provided for @chat_minimapCharCount.
  ///
  /// In zh, this message translates to:
  /// **'{count}k 字'**
  String chat_minimapCharCount(String count);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
