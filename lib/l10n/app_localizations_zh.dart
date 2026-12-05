// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => '惜宝';

  @override
  String get appVersion => 'ShePaw v1.0.0';

  @override
  String get appDescription => '专为 AI Agent 设计的即时通讯软件';

  @override
  String get about_content =>
      '惜宝（ShePaw）是一款专为 AI Agent 设计的即时通讯软件。她可以是你的 AI 灵宠。相处越久，会越懂你。\n\n每个人都可以有多个 AI 助手，和一个「她」。数据默认留在本机，由你掌控。';

  @override
  String get about_legalese => '© 2026 ShePaw Contributors。以 MIT 许可证发布。';

  @override
  String get about_sourceRepo => '查看开源仓库';

  @override
  String get common_cancel => '取消';

  @override
  String get common_confirm => '确认';

  @override
  String get common_save => '保存';

  @override
  String get common_delete => '删除';

  @override
  String get common_edit => '编辑';

  @override
  String get common_modify => '修改';

  @override
  String get common_close => '关闭';

  @override
  String get common_loading => '正在加载...';

  @override
  String get common_retry => '重试';

  @override
  String get common_ok => '知道了';

  @override
  String get common_copy => '复制';

  @override
  String get common_reply => '回复';

  @override
  String get common_search => '搜索';

  @override
  String get common_savedStatus => '已保存';

  @override
  String get common_refresh => '刷新';

  @override
  String get common_clear => '清除';

  @override
  String get common_optional => '可选';

  @override
  String get common_listSeparator => '、';

  @override
  String get common_featureComingSoon => '功能即将推出';

  @override
  String common_operationFailed(String error) {
    return '操作失败: $error';
  }

  @override
  String common_error(String error) {
    return '错误: $error';
  }

  @override
  String get splash_loading => '正在加载...';

  @override
  String get login_title => '惜宝';

  @override
  String get login_subtitle => '请输入密码解锁';

  @override
  String get login_password => '密码';

  @override
  String get login_passwordHint => '请输入您的密码';

  @override
  String get login_button => '登录';

  @override
  String get login_forgotPassword => '忘记密码？';

  @override
  String get login_emptyPassword => '请输入密码';

  @override
  String get login_tooManyAttempts => '密码错误次数过多，请稍后再试';

  @override
  String login_wrongPassword(int attempts) {
    return '密码错误，请重试 ($attempts/3)';
  }

  @override
  String login_failed(String error) {
    return '登录失败: $error';
  }

  @override
  String get login_resetPasswordTitle => '重置密码';

  @override
  String get login_resetPasswordContent => '重置密码后将进入全新的数据空间。';

  @override
  String get login_resetPasswordVaultHint =>
      '旧数据会被安全加密保存，您可以随时通过 设置 → 历史数据保险库 用旧密码恢复。';

  @override
  String get login_confirmReset => '确认重置';

  @override
  String get passwordSetup_title => '设置登录密码';

  @override
  String get passwordSetup_subtitle => '请设置一个安全的密码来保护您的账户';

  @override
  String get passwordSetup_password => '设置密码';

  @override
  String get passwordSetup_passwordHint => '至少6位，包含字母和数字';

  @override
  String get passwordSetup_confirmPassword => '确认密码';

  @override
  String get passwordSetup_confirmPasswordHint => '请再次输入密码';

  @override
  String get passwordSetup_submit => '完成设置';

  @override
  String get passwordSetup_requirementsTitle => '密码要求：';

  @override
  String get passwordSetup_reqLength => '长度6-20位';

  @override
  String get passwordSetup_reqAlphaNum => '包含字母和数字';

  @override
  String get passwordSetup_reqSpecialChars => '建议使用特殊字符增强安全性';

  @override
  String get passwordSetup_emptyPassword => '请输入密码';

  @override
  String get passwordSetup_tooShort => '密码长度至少6位';

  @override
  String get passwordSetup_tooLong => '密码长度不超过20位';

  @override
  String get passwordSetup_needAlphaNum => '密码必须包含字母和数字';

  @override
  String get passwordSetup_mismatch => '两次输入的密码不一致';

  @override
  String get passwordSetup_setFailed => '密码设置失败，请重试';

  @override
  String passwordSetup_errorOccurred(String error) {
    return '发生错误: $error';
  }

  @override
  String get passwordSetup_agreePrefix => '我已阅读并同意';

  @override
  String get passwordSetup_and => '和';

  @override
  String get passwordSetup_termsNotAccepted => '请先阅读并同意服务条款和隐私政策';

  @override
  String get changePassword_title => '修改密码';

  @override
  String get changePassword_currentPassword => '当前密码';

  @override
  String get changePassword_currentPasswordHint => '请输入当前密码';

  @override
  String get changePassword_newPassword => '新密码';

  @override
  String get changePassword_newPasswordHint => '至少6位，包含字母和数字';

  @override
  String get changePassword_confirmNewPassword => '确认新密码';

  @override
  String get changePassword_confirmNewPasswordHint => '请再次输入新密码';

  @override
  String get changePassword_submit => '确认修改';

  @override
  String get changePassword_requirementsTitle => '新密码要求：';

  @override
  String get changePassword_reqLength => '长度6-20位';

  @override
  String get changePassword_reqAlphaNum => '包含字母和数字';

  @override
  String get changePassword_reqDifferent => '不能与当前密码相同';

  @override
  String get changePassword_emptyCurrentPassword => '请输入当前密码';

  @override
  String get changePassword_sameAsOld => '新密码不能与当前密码相同';

  @override
  String get changePassword_newMismatch => '两次输入的新密码不一致';

  @override
  String get changePassword_success => '密码修改成功';

  @override
  String get changePassword_wrongCurrent => '当前密码错误，请重试';

  @override
  String changePassword_failed(String error) {
    return '修改失败: $error';
  }

  @override
  String get home_noAgents => '暂无 Agent';

  @override
  String get home_noAgentsHint => '连上 Hub 后，它的 Agent 会出现在这里';

  @override
  String get home_noMessages => '暂无消息';

  @override
  String get home_draftPrefix => '[草稿]';

  @override
  String get home_typing => '对方正在输入...';

  @override
  String get home_statusOnline => '在线';

  @override
  String get home_statusOffline => '离线';

  @override
  String get home_statusThinking => '思考中';

  @override
  String get home_yesterday => '昨天';

  @override
  String get home_weekMon => '周一';

  @override
  String get home_weekTue => '周二';

  @override
  String get home_weekWed => '周三';

  @override
  String get home_weekThu => '周四';

  @override
  String get home_weekFri => '周五';

  @override
  String get home_weekSat => '周六';

  @override
  String get home_weekSun => '周日';

  @override
  String get home_addAgent => '添加智能体';

  @override
  String get home_createGroup => '创建群组';

  @override
  String get home_addDevice => '设备配对';

  @override
  String get home_markRead => '标为已读';

  @override
  String get home_deleteConversation => '删除会话';

  @override
  String get home_deleteConversationConfirm => '删除后该会话的历史消息不可恢复。';

  @override
  String get home_scanConnect => '扫码连接';

  @override
  String get home_addAgentInstance => '添加 Agent 实例';

  @override
  String get home_searchEmptyHint => '搜索 Agent、群组、消息和设备聊天';

  @override
  String get home_searchNoResults => '未找到相关结果';

  @override
  String get home_searchSectionAgents => 'Agent';

  @override
  String get home_searchSectionGroups => '群组';

  @override
  String get home_searchSectionMessages => '消息';

  @override
  String get home_searchSectionPeerMessages => '设备聊天';

  @override
  String home_agentsCount(int count) {
    return '$count agents';
  }

  @override
  String get home_collapsePeerAgents => '折叠 Agent';

  @override
  String get home_expandPeerAgents => '展开 Agent';

  @override
  String get drawer_myProfile => '我的资料';

  @override
  String get drawer_newAgent => '新建 Agent';

  @override
  String get drawer_newGroup => '新建群组';

  @override
  String get drawer_newDevice => '新建设备';

  @override
  String get drawer_settings => '设置';

  @override
  String get nav_chats => '对话';

  @override
  String get nav_agents => '智能体';

  @override
  String get nav_settings => '设置';

  @override
  String get nav_mine => '我的';

  @override
  String get nav_flows => '工作流';

  @override
  String get mine_sectionContent => '我的内容';

  @override
  String get mine_sectionCapabilities => '能力';

  @override
  String get mine_profileUnnamed => '未填写昵称';

  @override
  String get drawer_logout => '退出登录';

  @override
  String get logout_confirmTitle => '确认退出';

  @override
  String get logout_confirmContent => '确定要退出登录吗？';

  @override
  String get settings_title => '设置';

  @override
  String get settings_security => '安全';

  @override
  String get settings_changePassword => '修改密码';

  @override
  String get settings_changePasswordSub => '修改您的登录密码';

  @override
  String get settings_dataVault => '历史数据保险库';

  @override
  String get settings_dataVaultSub => '查看并恢复重置密码前的数据备份';

  @override
  String get vault_emptyTitle => '暂无历史备份';

  @override
  String get vault_emptyDesc => '每次重置密码时，旧数据会自动\n加密保存到此处';

  @override
  String get vault_infoBanner => '每次重置密码时，旧数据会自动加密保存。\n点击「恢复」并输入对应的旧密码即可还原数据。';

  @override
  String get vault_restoreTitle => '恢复旧数据';

  @override
  String vault_backupTime(String date) {
    return '备份时间: $date';
  }

  @override
  String vault_fileSize(String size) {
    return '文件大小: $size';
  }

  @override
  String vault_size(String size) {
    return '大小: $size';
  }

  @override
  String get vault_restorePasswordPrompt => '请输入该备份对应的旧密码以解锁：';

  @override
  String get vault_oldPassword => '旧密码';

  @override
  String get vault_restoreWarning => '恢复将覆盖当前所有数据，此操作不可撤销。';

  @override
  String get vault_confirmRestore => '确认恢复';

  @override
  String get vault_emptyPassword => '请输入旧密码';

  @override
  String get vault_restoreFailed => '密码错误或备份文件损坏，请重试';

  @override
  String get vault_restoreSuccess => '数据恢复成功！请重启应用以加载恢复的数据。';

  @override
  String get vault_deleteTitle => '删除备份';

  @override
  String vault_deleteConfirm(String date) {
    return '确定要永久删除此备份？\n\n备份时间: $date\n删除后数据将无法恢复。';
  }

  @override
  String get vault_deleted => '备份已删除';

  @override
  String get vault_restore => '恢复';

  @override
  String get vault_deleteTooltip => '删除备份';

  @override
  String vault_count(int count) {
    return '$count 个备份';
  }

  @override
  String get settings_biometric => '生物识别认证';

  @override
  String get settings_biometricSub => '使用指纹或面容 ID';

  @override
  String get settings_biometricComingSoon => '生物识别认证即将推出';

  @override
  String get settings_biometricNotSupported => '此设备不支持生物识别认证';

  @override
  String get settings_biometricEnablePrompt => '请先验证身份以启用生物识别';

  @override
  String get settings_biometricEnabled => '生物识别已启用';

  @override
  String get settings_biometricDisabled => '生物识别已关闭';

  @override
  String get login_biometricPrompt => '验证身份以登录惜宝';

  @override
  String get login_useBiometric => '使用生物识别登录';

  @override
  String get settings_account => '账户';

  @override
  String get settings_general => '通用';

  @override
  String get settings_hostPouchSection => '主机与储物袋';

  @override
  String get settings_sheMemory => '惜宝的长期记忆';

  @override
  String get settings_sheMemorySub => '存在主机上，换一台设备也能看到';

  @override
  String get settings_profile => '个人资料';

  @override
  String get settings_profileSub => '管理您的个人信息';

  @override
  String get settings_notifications => '通知';

  @override
  String get settings_notificationsSub => '管理推送通知';

  @override
  String get settings_dataManagement => '数据管理';

  @override
  String get settings_toolsSection => '工具与能力';

  @override
  String get settings_batteryOptimization => '电池优化';

  @override
  String get settings_batteryOptimizationSub => '关闭后可减少后台任务被系统中断';

  @override
  String get settings_batteryOptimizationIgnored => '已关闭，后台任务不易被系统中断';

  @override
  String get settings_batteryOptimizationError => '无法打开系统电池优化设置';

  @override
  String get settings_skillsSub => '导入与管理 Agent 技能包';

  @override
  String get settings_cliSub => '配置系统 CLI 与 OS 工具';

  @override
  String get settings_exportData => '导出数据';

  @override
  String get settings_exportDataSub => '备份所有应用数据到文件';

  @override
  String get settings_clearAllData => '清除所有数据';

  @override
  String get settings_clearAllDataSub => '删除所有 Agent、消息和文件';

  @override
  String get settings_about => '关于';

  @override
  String get settings_aboutVersion => '版本 1.0.0';

  @override
  String get settings_checkForUpdates => '检查更新';

  @override
  String get settings_checkForUpdatesSub => '检查是否有最新版本';

  @override
  String get settings_checkForUpdatesNew => '新';

  @override
  String update_checkUrlSub(String url) {
    return '检查地址：$url';
  }

  @override
  String update_checkingFromUrl(String url) {
    return '正在从 $url 检查更新...';
  }

  @override
  String get update_editCheckDomain => '修改更新服务器';

  @override
  String get update_checkDomainTitle => '更新服务器域名';

  @override
  String get update_checkDomainHint => 'release.shepaw.com';

  @override
  String get update_checkDomainInvalid => '请输入有效的域名或 http/https 地址';

  @override
  String update_checkUrlFixedPath(String path) {
    return '检查路径：$path（固定）';
  }

  @override
  String get update_checkUrlReset => '恢复默认';

  @override
  String get update_checking => '正在检查更新...';

  @override
  String get update_upToDate => '已是最新版本';

  @override
  String update_upToDateSub(String version) {
    return 'Paw $version 已是最新版本。';
  }

  @override
  String get update_available => '发现新版本';

  @override
  String update_availableVersion(String version) {
    return 'Paw $version 现在可用';
  }

  @override
  String get update_mandatoryTitle => '强制更新';

  @override
  String update_mandatoryMessage(String version) {
    return '此更新为必须更新，请升级到 $version 版本才能继续使用 Paw。';
  }

  @override
  String get update_releaseNotes => '更新内容';

  @override
  String get update_downloadNow => '立即下载';

  @override
  String get update_remindLater => '稍后提醒';

  @override
  String get update_skipVersion => '跳过此版本';

  @override
  String get update_checkFailed => '无法检查更新，请检查网络连接。';

  @override
  String update_currentVersion(String version) {
    return '当前版本：$version';
  }

  @override
  String get update_downloading => '正在下载...';

  @override
  String update_downloadingFile(String fileName) {
    return '正在下载 $fileName';
  }

  @override
  String update_downloadProgress(String downloaded, String total) {
    return '$downloaded / $total';
  }

  @override
  String update_downloadSpeed(String speed) {
    return '$speed/秒';
  }

  @override
  String update_downloadTimeRemaining(String time) {
    return '剩余 $time';
  }

  @override
  String get update_downloadCompleted => '下载完成';

  @override
  String get update_downloadFailed => '下载失败';

  @override
  String get update_retryDownload => '重试下载';

  @override
  String update_notification_availableTitle(String version) {
    return '发现新版本 $version';
  }

  @override
  String get update_notification_availableBody => '点击查看更新详情';

  @override
  String get update_notification_readyTitle => '更新已就绪';

  @override
  String update_notification_readyBody(String version) {
    return '点击安装 $version';
  }

  @override
  String get update_action_accept => '立即下载';

  @override
  String get update_action_decline => '拒绝';

  @override
  String get update_action_installNow => '立即安装';

  @override
  String get update_action_installLater => '稍后';

  @override
  String get update_pendingInstallTitle => '更新已就绪';

  @override
  String update_pendingInstallBody(String version) {
    return '$version 已下载完成，是否立即安装？';
  }

  @override
  String get settings_privacyPolicy => '隐私政策';

  @override
  String get settings_termsOfService => '服务条款';

  @override
  String get settings_language => '语言';

  @override
  String get settings_languageSub => '更改应用显示语言';

  @override
  String get settings_languageFollowSystem => '跟随系统';

  @override
  String get settings_languageEnglish => 'English';

  @override
  String get settings_languageChinese => '中文';

  @override
  String get settings_languageDialogTitle => '选择语言';

  @override
  String get settings_appearance => '外观';

  @override
  String get settings_appearanceSub => '浅色、深色或跟随系统';

  @override
  String get settings_appearanceLight => '浅色';

  @override
  String get settings_appearanceDark => '深色';

  @override
  String get settings_appearanceDialogTitle => '选择外观';

  @override
  String get settings_location => '地理位置';

  @override
  String get settings_locationSub => 'Agent 需要时查询当前位置，不后台追踪';

  @override
  String get settings_locationHint =>
      'Agent 仅在你提问「我在哪」或需要本地信息时读取一次位置，不会后台持续追踪。';

  @override
  String get settings_locationStatus => '权限状态';

  @override
  String get settings_locationGranted => '已允许，Agent 可按需查询当前位置';

  @override
  String get settings_locationDenied => '未授权，点此申请';

  @override
  String get settings_locationDeniedForever => '已拒绝，请到系统设置开启';

  @override
  String get settings_locationServiceOff => '系统定位服务已关闭';

  @override
  String get settings_locationUnavailable => '无法读取定位状态';

  @override
  String get settings_locationGrant => '允许定位';

  @override
  String get settings_locationGrantSub => '弹出系统定位权限申请';

  @override
  String get settings_locationOpenSettings => '打开应用设置';

  @override
  String get settings_locationOpenSettingsSub => '在系统设置中更改定位权限';

  @override
  String get settings_locationOpenLocationSettings => '打开定位服务';

  @override
  String get settings_locationError => '无法请求定位权限';

  @override
  String settings_locationSheAutoApprove(String sheName) {
    return '$sheName 读取位置时免确认';
  }

  @override
  String get settings_locationSheAutoApproveSub =>
      '关闭后每次都会先征求你同意。其他 Agent 始终需要确认。';

  @override
  String get settings_exportDataTitle => '导出数据';

  @override
  String get settings_exportDataContent =>
      '将导出所有应用数据（包括 Agent 配置、聊天记录、文件等）为一个备份文件。\n\n导出完成后可以通过系统分享发送到其他位置。';

  @override
  String get settings_exportingData => '正在导出数据...';

  @override
  String get settings_exportSuccess => '数据导出成功';

  @override
  String settings_exportFailed(String error) {
    return '导出失败: $error';
  }

  @override
  String get settings_clearAllDataTitle => '清除所有数据';

  @override
  String get settings_clearAllDataContent =>
      '这将删除所有数据，包括：\n\n• 所有 Agent 配置\n• 所有聊天记录和消息\n• 所有文件和图片\n\n此操作不可恢复！建议先导出备份。\n\n是否继续？';

  @override
  String get settings_clearAllDataButton => '清除所有数据';

  @override
  String get settings_clearingAllData => '正在清除所有数据...';

  @override
  String get settings_clearAllDataSuccess => '所有数据已清除';

  @override
  String settings_clearAllDataFailed(String error) {
    return '清除数据失败: $error';
  }

  @override
  String get addAgent_connectTitle => '连接远端助手';

  @override
  String get addAgent_createTitle => '创建助手配置';

  @override
  String get addAgent_modeConnect => '连接远端 Agent';

  @override
  String get addAgent_modeCreate => '创建本地配置';

  @override
  String get addAgent_basicInfo => '基本信息';

  @override
  String get addAgent_agentName => '助手名称';

  @override
  String get addAgent_agentNameHint => '例如：我的 AI 助手';

  @override
  String get addAgent_agentNameRequired => '请输入助手名称';

  @override
  String get addAgent_agentBio => 'Agent 简历';

  @override
  String get addAgent_agentBioHint =>
      '介绍这个 Agent 的定位、擅长领域与工作方式；其他成员会看到它，聊天中 Agent 也可自行修改';

  @override
  String get addAgent_systemPrompt => 'Soul（可选）';

  @override
  String get addAgent_systemPromptHint => '定义 Agent 的身份、角色与原则（写入 soul.md）';

  @override
  String get addAgent_connectConfig => '连接配置';

  @override
  String get addAgent_tokenAuth => 'Token 认证';

  @override
  String get addAgent_tokenHint => '输入 Token 或点击右侧按钮随机生成';

  @override
  String get addAgent_generateToken => '随机生成 Token';

  @override
  String get addAgent_tokenRequired => '请输入或生成 Token';

  @override
  String get addAgent_endpointUrl => '端点 URL';

  @override
  String get addAgent_endpointUrlHint => 'ws://example.com:8080/acp/ws';

  @override
  String get addAgent_endpointHelper => '远端 Agent 的服务地址';

  @override
  String get addAgent_endpointRequired => '请输入端点 URL';

  @override
  String get addAgent_endpointInvalid =>
      '请输入有效的 URL（http://, https://, ws://, wss://）';

  @override
  String get addAgent_modelConfig => '模型配置';

  @override
  String get addAgent_modelConfigHint => '选择主对话模型；各场景未单独配置时，输入类场景默认继承主模型。';

  @override
  String get agentModelConfig_mainChat => '主对话模型';

  @override
  String get agentModelConfig_selectMainChat => '选择主对话模型';

  @override
  String get agentModelConfig_attachmentsSection => '按场景配置模型';

  @override
  String get addAgent_modelName => '模型名称';

  @override
  String get addAgent_modelNameHint => '输入模型名称';

  @override
  String get addAgent_selectModel => '选择模型';

  @override
  String get addAgent_apiKeyNotRequired => '本地服务无需 API Key';

  @override
  String get addAgent_apiKeyHint => '输入 API Key';

  @override
  String get addAgent_connectSteps => '连接步骤';

  @override
  String get addAgent_connectStep1 => '输入远端 Agent 提供的 Token 或随机生成';

  @override
  String get addAgent_connectStep2 => '填写远端 Agent 的服务地址';

  @override
  String get addAgent_connectStep3 => '连接成功后可以开始对话';

  @override
  String get addAgent_connectButton => '连接远端助手';

  @override
  String get addAgent_createButton => '创建助手配置';

  @override
  String addAgent_createFailed(String error) {
    return '创建失败: $error';
  }

  @override
  String get addAgent_testingConnection => '正在测试 Agent 连接...';

  @override
  String get addAgent_connectSuccess => '连接成功！Agent 在线可用';

  @override
  String get addAgent_createSuccess => '助手创建成功！';

  @override
  String get addAgent_connectFailTitle => '连接测试失败';

  @override
  String get addAgent_connectFailContent =>
      'Agent 健康检查失败，无法建立连接。\n\n可能的原因：\n• Endpoint URL 不正确\n• Token 无效\n• Agent 服务未运行\n• 网络连接问题\n\n是否仍要保留此 Agent 配置？';

  @override
  String get addAgent_deleteConfig => '删除配置';

  @override
  String get addAgent_keepConfig => '保留配置';

  @override
  String get addAgent_configDeleted => '已删除 Agent 配置';

  @override
  String get addAgent_configKeptOffline => '已保留 Agent 配置（离线状态）';

  @override
  String addAgent_operationFailed(String error) {
    return '操作失败: $error';
  }

  @override
  String get addAgent_duplicateTitle => 'Agent 已存在';

  @override
  String get addAgent_existingInfo => '已有 Agent 信息：';

  @override
  String addAgent_existingName(String name) {
    return '名称: $name';
  }

  @override
  String addAgent_existingProtocol(String protocol) {
    return '协议: $protocol';
  }

  @override
  String get addAgent_selectAvatar => '选择头像';

  @override
  String get addAgent_endpointConfigTitle => '端点配置';

  @override
  String get addAgent_endpointOptional => '端点 URL（可选）';

  @override
  String get addAgent_endpointOptionalHelper => '可以稍后配置';

  @override
  String get addAgent_remoteAgentId => '远端 Agent ID';

  @override
  String get addAgent_remoteAgentIdHint => '可选，对方 Agent 的 ID';

  @override
  String get addAgent_remoteAgentIdHelper => '填写后可精确连接指定 Agent（可选）';

  @override
  String get createGroup_title => '创建群聊';

  @override
  String get createGroup_create => '创建';

  @override
  String get createGroup_groupName => '群聊名称';

  @override
  String get createGroup_purpose => '群聊目的（可选）';

  @override
  String get createGroup_purposeHint => '例如：协作完成前端开发任务';

  @override
  String get createGroup_selectAgent => '选择 Agent';

  @override
  String createGroup_agentCount(int selected, int total) {
    return '($selected/$total 个)';
  }

  @override
  String get createGroup_noAgents => '暂无 Agent，请先添加 Agent';

  @override
  String get createGroup_nodeOfflineHint => '所在工作节点离线，节点重新连上之前它在群里不能发言';

  @override
  String get createGroup_setAsAdmin => '设为管理员';

  @override
  String get createGroup_nameRequired => '请输入群聊名称';

  @override
  String get createGroup_agentRequired => '请至少选择一个 Agent';

  @override
  String get createGroup_adminRequired => '请选择一个 Admin（管理员）';

  @override
  String get createGroup_button => '创建群聊';

  @override
  String get createGroup_systemPrompt => '系统提示词（可选）';

  @override
  String get createGroup_systemPromptHint => '为群内 Agent 定义约束或指令';

  @override
  String get createGroup_groupRole => '群内职责（可选）';

  @override
  String get createGroup_groupRoleHint => '描述该 Agent 在本群中的职责';

  @override
  String get createGroup_fillRoleFromResume => '从简历填充';

  @override
  String get createGroup_resumeReference => '成员简历';

  @override
  String get createGroup_maxLoopRounds => '最大编排轮次';

  @override
  String get createGroup_maxLoopRoundsHint => '管理员循环编排的最大轮次（默认 50）';

  @override
  String get permission_title => '权限请求管理';

  @override
  String get permission_filterLabel => '状态筛选：';

  @override
  String get permission_noRequests => '暂无权限请求';

  @override
  String permission_noRequestsOfType(String status) {
    return '暂无$status的权限请求';
  }

  @override
  String permission_loadFailed(String error) {
    return '加载失败: $error';
  }

  @override
  String get permission_approved => '权限已批准';

  @override
  String get permission_rejected => '权限已拒绝';

  @override
  String get permission_typeLabel => '权限类型';

  @override
  String get permission_reasonLabel => '请求原因';

  @override
  String get permission_timeLabel => '请求时间';

  @override
  String get permission_expiryLabel => '有效期至';

  @override
  String get permission_reject => '拒绝';

  @override
  String get permission_approve => '批准';

  @override
  String get permission_revoke => '撤销';

  @override
  String get permission_approveTitle => '批准权限';

  @override
  String permission_approveContent(String agentName, String permissionType) {
    return '确定要批准 $agentName 的 $permissionType 权限吗？';
  }

  @override
  String get permission_rejectTitle => '拒绝权限';

  @override
  String permission_rejectContent(String agentName) {
    return '确定要拒绝 $agentName 的权限请求吗？';
  }

  @override
  String get permission_revokeTitle => '撤销权限';

  @override
  String permission_revokeContent(String agentName) {
    return '确定要撤销 $agentName 的权限吗？撤销后该 Agent 将无法继续访问相关功能。';
  }

  @override
  String get permission_statusPending => '待审批';

  @override
  String get permission_statusApproved => '已批准';

  @override
  String get permission_statusRejected => '已拒绝';

  @override
  String get permission_statusExpired => '已过期';

  @override
  String get permission_typeInitiateChat => '发起聊天';

  @override
  String get permission_typeGetAgentList => '获取 Agent 列表';

  @override
  String get permission_typeGetCapabilities => '获取 Agent 能力';

  @override
  String get permission_typeSubscribeChannel => '订阅 Channel';

  @override
  String get permission_typeSendFile => '发送文件';

  @override
  String get permission_typeGetSessions => '获取会话列表';

  @override
  String get permission_typeGetSessionMessages => '获取会话消息';

  @override
  String get permission_typeGetAttachmentContent => '获取附件内容';

  @override
  String get permissionDialog_title => '权限请求';

  @override
  String get permissionDialog_agent => 'Agent';

  @override
  String get permissionDialog_action => '操作';

  @override
  String get permissionDialog_reason => '原因';

  @override
  String get permissionDialog_time => '时间';

  @override
  String get permissionDialog_reject => '拒绝';

  @override
  String get permissionDialog_approve => '批准';

  @override
  String get log_title => '系统日志';

  @override
  String get log_filterTooltip => '筛选日志级别';

  @override
  String get log_all => '全部';

  @override
  String get log_enableAutoScroll => '启用自动滚动';

  @override
  String get log_disableAutoScroll => '禁用自动滚动';

  @override
  String get log_export => '导出日志';

  @override
  String get log_exported => '日志已导出';

  @override
  String get log_clearTitle => '清除日志';

  @override
  String get log_clearContent => '确定要清除所有日志吗？此操作不可恢复。';

  @override
  String get log_clearButton => '清除';

  @override
  String get log_noLogs => '暂无日志';

  @override
  String get log_total => '总计';

  @override
  String get log_searchHint => '搜索消息、标签或错误';

  @override
  String get log_problemsOnly => '仅问题';

  @override
  String get log_copied => '已复制日志';

  @override
  String get chat_copyDiagnostics => '复制诊断信息';

  @override
  String get diag_copied => '诊断信息已复制';

  @override
  String get settings_diagBundle => '打包日志并分享';

  @override
  String get settings_diagBundleSub => '把近 14 天日志与问题上下文打成压缩包，由你决定发给谁';

  @override
  String get diag_bundleWorking => '正在打包日志…';

  @override
  String get diag_bundleDone => '日志包已生成';

  @override
  String get diag_bundleFailed => '打包失败';

  @override
  String get settings_diagScan => '运行诊断巡检';

  @override
  String get settings_diagScanSub => '扫描近期错误签名与卡住的回合，列出隐藏问题候选';

  @override
  String get diag_scanWorking => '正在扫描日志…';

  @override
  String get diag_scanDone => '巡检完成';

  @override
  String get diag_scanEmpty => '没有发现新的可疑问题';

  @override
  String get diag_scanFailed => '巡检失败';

  @override
  String get diag_ack => '静默该签名';

  @override
  String get log_cleared => '日志已清除';

  @override
  String get log_noMatch => '没有匹配的日志';

  @override
  String get log_noMatchHint => '试试清空搜索，或切换「仅问题」筛选';

  @override
  String get log_emptyHint => '应用运行后，错误、警告和系统事件会显示在这里';

  @override
  String get log_filterByTag => '按标签筛选';

  @override
  String get log_allTags => '全部标签';

  @override
  String get log_levelDebug => 'Debug';

  @override
  String get log_levelInfo => 'Info';

  @override
  String get log_levelWarning => 'Warning';

  @override
  String get log_levelError => 'Error';

  @override
  String get log_visible => '当前';

  @override
  String get agentDetail_title => 'Agent 详情';

  @override
  String get agentDetail_editTitle => '编辑 Agent';

  @override
  String get agentDetail_editTooltip => '编辑';

  @override
  String get agentDetail_storageBagSub => '产物、附件、记忆与已挂载的工作区';

  @override
  String get agentDetail_startConversation => '发起对话';

  @override
  String agentDetail_deleteFailed(String error) {
    return '删除失败: $error';
  }

  @override
  String get agentDetail_capabilities => '能力';

  @override
  String get agentDetail_systemPrompt => 'Soul';

  @override
  String get agentDetail_model => '模型';

  @override
  String get agentDetail_mode => '模式';

  @override
  String get agentDetail_createdAt => '创建时间';

  @override
  String get agentDetail_updatedAt => '更新时间';

  @override
  String get agentDetail_sourceDevice => '来源设备';

  @override
  String agentDetail_saveFailed(String error) {
    return '保存失败: $error';
  }

  @override
  String get agentDetail_regenerateResume => '重新生成简历';

  @override
  String get agentDetail_regeneratingResume => '正在重新生成…';

  @override
  String get agentDetail_regenerateResumeConfirm =>
      '将调用远端 agent 重新扫描工作区并生成简历，然后覆盖本地的描述。继续？';

  @override
  String get agentDetail_editResume => '编辑简历';

  @override
  String agentDetail_regenerateResumeFailed(String error) {
    return '重新生成简历失败: $error';
  }

  @override
  String get agentDetail_changeAvatar => '更换头像';

  @override
  String get resumeEdit_emptyHint => '点击编辑简历';

  @override
  String get resumeEdit_unsavedConfirm => '简历有未保存的修改，放弃更改？';

  @override
  String get resumeEdit_promptLabel => '重新生成提示词';

  @override
  String get resumeEdit_promptHint => '描述希望如何改写简历，例如「更突出项目经验」';

  @override
  String get resumeEdit_regenerateDone => '已生成新简历，请检查后保存';

  @override
  String get resumeEdit_saved => '简历已保存';

  @override
  String resumeEdit_saveFailed(String error) {
    return '简历保存失败: $error';
  }

  @override
  String get resumeEdit_peerDenied => '配对设备未授权修改该 Agent 的简历';

  @override
  String get resumeEdit_peerOffline => '配对设备未连接，无法读取简历';

  @override
  String get agent_allowPeerResumeEdit => '允许配对设备修改简历';

  @override
  String get agent_allowPeerResumeEditDesc =>
      '开启后，已分享该 agent 的配对设备可远程读取、修改并重新生成其简历';

  @override
  String get agentDetail_selectBuiltinAvatar => '选择内置图标';

  @override
  String get agentDetail_selectFromGallery => '从相册选择';

  @override
  String get agentDetail_takePhoto => '拍照';

  @override
  String agentDetail_galleryFailed(String error) {
    return '选择图片失败: $error';
  }

  @override
  String agentDetail_cameraFailed(String error) {
    return '拍照失败: $error';
  }

  @override
  String get agentDetail_justNow => '刚刚';

  @override
  String agentDetail_minutesAgo(int minutes) {
    return '$minutes 分钟前';
  }

  @override
  String agentDetail_hoursAgo(int hours) {
    return '$hours 小时前';
  }

  @override
  String get profile_title => '我的资料';

  @override
  String get profile_email => '邮箱';

  @override
  String get profile_phone => '电话';

  @override
  String get profile_birthday => '生日';

  @override
  String get profile_location => '位置';

  @override
  String get profile_notSet => '未设置';

  @override
  String get profile_agents => 'Agent';

  @override
  String get profile_groups => '群组';

  @override
  String get profile_messages => '消息';

  @override
  String get profile_editProfile => '编辑资料';

  @override
  String get collaboration_title => 'Agent 协作';

  @override
  String get collaboration_description => '让多个 Agent 协作完成复杂任务，支持多种协作策略。';

  @override
  String get collaboration_taskName => '任务名称';

  @override
  String get collaboration_taskNameHint => '例: 市场调研报告';

  @override
  String get collaboration_taskNameRequired => '请输入任务名称';

  @override
  String get collaboration_taskDescription => '任务描述';

  @override
  String get collaboration_taskDescriptionHint => '详细描述要完成的任务';

  @override
  String get collaboration_taskDescriptionRequired => '请输入任务描述';

  @override
  String get collaboration_initialMessage => '初始消息';

  @override
  String get collaboration_initialMessageHint => '开始协作的消息';

  @override
  String get collaboration_initialMessageRequired => '请输入初始消息';

  @override
  String get collaboration_strategy => '协作策略';

  @override
  String get collaboration_selectAgent => '选择 Agent';

  @override
  String collaboration_selectedCount(int selected, int total) {
    return '已选择 $selected/$total';
  }

  @override
  String get collaboration_noAgents => '暂无可用的 Agent';

  @override
  String get collaboration_noDescription => '无描述';

  @override
  String get collaboration_start => '开始协作';

  @override
  String get collaboration_result => '协作结果';

  @override
  String get collaboration_finalOutput => '最终输出';

  @override
  String get collaboration_agentResults => '各 Agent 结果';

  @override
  String get collaboration_success => '协作任务执行成功';

  @override
  String collaboration_taskFailed(String error) {
    return '协作任务执行失败: $error';
  }

  @override
  String get collaboration_loadAgentFailed => '加载 Agent 失败';

  @override
  String get collaboration_executeFailed => '执行协作任务失败';

  @override
  String get collaboration_selectAgentWarning => '请至少选择一个 Agent';

  @override
  String get collaboration_strategySequential => '顺序执行';

  @override
  String get collaboration_strategyParallel => '并行执行';

  @override
  String get collaboration_strategyVoting => '投票机制';

  @override
  String get collaboration_strategyPipeline => '流水线';

  @override
  String get collaboration_strategySequentialDesc =>
      'Agent 按顺序依次处理，上一个的输出作为下一个的输入';

  @override
  String get collaboration_strategyParallelDesc => '所有 Agent 同时处理相同的输入';

  @override
  String get collaboration_strategyVotingDesc => '多个 Agent 投票选择最佳结果';

  @override
  String get collaboration_strategyPipelineDesc => '每个 Agent 处理特定阶段';

  @override
  String get collaboration_helpTitle => '协作策略说明';

  @override
  String get collaboration_helpSequential => 'Agent 按顺序依次处理，适合需要逐步优化的任务。';

  @override
  String get collaboration_helpParallel => '所有 Agent 同时处理，适合需要多角度分析的任务。';

  @override
  String get collaboration_helpVoting => '多个 Agent 投票选择最佳方案，适合决策类任务。';

  @override
  String get collaboration_helpPipeline => '每个 Agent 处理特定阶段，适合复杂的分步任务。';

  @override
  String get incoming_title => '主动消息';

  @override
  String incoming_unreadCount(int count) {
    return '$count 条未读';
  }

  @override
  String get incoming_clearAll => '清空所有消息';

  @override
  String get incoming_noMessages => '暂无主动消息';

  @override
  String get incoming_noMessagesHint => '当 Agent 主动联系您时，消息会显示在这里';

  @override
  String get incoming_markAsRead => '标记已读';

  @override
  String get incoming_view => '查看';

  @override
  String incoming_time(String time) {
    return '时间: $time';
  }

  @override
  String get incoming_clearAllTitle => '清空所有消息';

  @override
  String get incoming_clearAllContent => '确定要清空所有消息吗？此操作不可撤销。';

  @override
  String get incoming_clearButton => '清空';

  @override
  String get incoming_justNow => '刚刚';

  @override
  String incoming_minutesAgo(int minutes) {
    return '$minutes 分钟前';
  }

  @override
  String incoming_hoursAgo(int hours) {
    return '$hours 小时前';
  }

  @override
  String incoming_daysAgo(int days) {
    return '$days 天前';
  }

  @override
  String get chat_noAgentSelected => '未选择 Agent';

  @override
  String get chat_modalityNotSupported_image =>
      '此 Agent 未配置图片理解。请在 Agent 设置 → 模型配置中指定，或为主模型勾选「图片理解」。';

  @override
  String get chat_modalityNotSupported_audio =>
      '此 Agent 未配置音频理解。请在 Agent 设置 → 模型配置中配置。';

  @override
  String get chat_modalityNotSupported_video =>
      '此 Agent 未配置视频理解。请在 Agent 设置 → 模型配置中配置。';

  @override
  String chat_loadFailed(String error) {
    return '加载消息失败: $error';
  }

  @override
  String get chat_checkingHealth => '正在检查 Agent 状态...';

  @override
  String chat_reconnectingAttempt(int attempt, int total) {
    return '正在重连… ($attempt/$total)';
  }

  @override
  String get chat_reconnectFailed => '无法连接到 Agent，请检查 Agent 是否在线。';

  @override
  String chat_responseError(String agentName) {
    return '获取 $agentName 的回复失败';
  }

  @override
  String get chat_voiceTooShort => '语音消息太短';

  @override
  String get chat_historyRequestTitle => 'Agent 请求查看更多聊天记录';

  @override
  String get chat_historyIgnore => '忽略';

  @override
  String get chat_historyApprove => '同意';

  @override
  String get chat_loadingHistory => '正在加载更多聊天记录...';

  @override
  String get chat_noMoreHistory => '没有更多历史记录可加载';

  @override
  String get chat_historyLoaded => '历史记录已加载，Agent 正在重新回答...';

  @override
  String chat_historyLoadFailed(String error) {
    return '加载历史记录失败: $error';
  }

  @override
  String get chat_historyIgnored => '已忽略历史记录请求';

  @override
  String get chat_messageHint => '输入消息...';

  @override
  String get chat_send => '发送';

  @override
  String get chat_holdToRecord => '按住录制语音消息';

  @override
  String get chat_holdToTalk => '按住 说话';

  @override
  String get chat_releaseToSend => '松开 发送';

  @override
  String get chat_releaseToCancel => '松开 取消';

  @override
  String get chat_micNotAvailable => '无法开始录音，麦克风可能不可用。';

  @override
  String get chat_photoLibrary => '相册';

  @override
  String get chat_camera => '相机';

  @override
  String get chat_emoji => '表情';

  @override
  String get chat_file => '文件';

  @override
  String get chat_storageBag => '储物袋';

  @override
  String get chat_storageFilePickerTitle => '选择储物袋文件';

  @override
  String get chat_storageFilePickerHint => '从本机储物袋空间选择文件作为聊天附件。';

  @override
  String get chat_storageFilePickerConfirm => '添加';

  @override
  String get chat_storageFilePickerEmpty => '当前空间暂无文件';

  @override
  String chat_storageFilePickerSelected(int count) {
    return '已选 $count';
  }

  @override
  String chat_sendImageError(String error) {
    return '发送图片失败: $error';
  }

  @override
  String chat_sendFileError(String error) {
    return '发送文件失败: $error';
  }

  @override
  String chat_searchError(String error) {
    return '搜索出错: $error';
  }

  @override
  String get chat_copiedToClipboard => '已复制到剪贴板';

  @override
  String get chat_download => '下载';

  @override
  String chat_sendQueueCount(int count) {
    return '待发送 $count 条';
  }

  @override
  String chat_hostQueueNotice(int count) {
    return '已交给主机排队 $count 条 · 上一轮结束后自动开始';
  }

  @override
  String get chat_queueClearAll => '清空队列';

  @override
  String get chat_queueEditHint => '消息内容';

  @override
  String get chat_queueEditTitle => '编辑待发送消息';

  @override
  String get chat_queueCollapse => '收起';

  @override
  String get chat_queueExpand => '展开';

  @override
  String chat_queueBadge(int count) {
    return '排队 $count';
  }

  @override
  String chat_queueExpandedTitle(int count) {
    return '待发送队列 ($count)';
  }

  @override
  String get chat_queueAutoSendHint => '回复完成后自动发送';

  @override
  String get chat_queueRetract => '撤回编辑';

  @override
  String get chat_queuePinTop => '置顶';

  @override
  String get chat_queueSave => '保存';

  @override
  String get chat_queueAlreadyStarted => '该消息已开始回复';

  @override
  String get chat_queuePersistWarning => '队列已更新，但未能写入磁盘，重启后可能恢复';

  @override
  String get chat_queueDeleteFailed => '删除失败，请重试';

  @override
  String get chat_queueEditFailed => '编辑失败，请重试';

  @override
  String get chat_queueReorderFailed => '调整顺序失败，请重试';

  @override
  String get chat_queueFull => '当前会话排队已达上限（50 条）';

  @override
  String get chat_queueAttachmentTooLarge => '附件超过 20MB，无法发送给 Agent';

  @override
  String get chat_queueAttachmentBuildFailed => '附件处理失败，未能发送给 Agent';

  @override
  String get chat_queueClearAllShort => '清空全部';

  @override
  String get chat_queueQuote => '引用';

  @override
  String get chat_queueInstruction => '指令';

  @override
  String chat_queueAttachmentCount(int count) {
    return '📎$count';
  }

  @override
  String get chat_pendingFormDockTitle => '等待你的回答';

  @override
  String get chat_pendingFormInDock => '在输入框上方作答';

  @override
  String get chat_pendingApprovalDockTitle => '等待你的确认';

  @override
  String get chat_pendingApprovalInDock => '在输入框上方处理';

  @override
  String get widget_formPrevQuestion => '上一题';

  @override
  String get widget_formNextQuestion => '下一题';

  @override
  String get chat_editGroupInfo => '编辑群组信息';

  @override
  String get chat_groupName => '群组名称';

  @override
  String get chat_groupDescription => '描述（可选）';

  @override
  String get chat_groupNameEmpty => '群组名称不能为空';

  @override
  String get chat_groupMembers => '群组成员';

  @override
  String chat_groupMembersCount(int count) {
    return '$count 个 Agent';
  }

  @override
  String get chat_addMember => '添加成员';

  @override
  String get chat_noMoreAgents => '没有更多可添加的 Agent';

  @override
  String get chat_changeAdmin => '更换管理员';

  @override
  String chat_currentAdmin(String name) {
    return '当前: $name';
  }

  @override
  String chat_adminChanged(String name) {
    return '$name 已成为管理员';
  }

  @override
  String get chat_removeMember => '移除成员';

  @override
  String chat_removeMemberContent(String name) {
    return '确定要将 $name 移出群组吗？';
  }

  @override
  String get chat_removeButton => '移除';

  @override
  String get chat_cannotRemoveLast => '无法移除最后一个成员';

  @override
  String get chat_waitingForAction => '等待你的操作';

  @override
  String get chat_searchMessages => '搜索消息';

  @override
  String get chat_searchSessions => '搜索会话';

  @override
  String get chat_messageResults => '消息';

  @override
  String chat_messageMatchesCount(int count) {
    return '$count 条匹配';
  }

  @override
  String get chat_workflow => '工作流';

  @override
  String get chat_tasks => '任务';

  @override
  String get chat_newSession => '新建会话';

  @override
  String get menu_file => '文件';

  @override
  String get menu_window => '窗口';

  @override
  String get chat_sessionList => '会话列表';

  @override
  String get chat_sessionHistory => '会话历史';

  @override
  String get chat_clearSessionHistory => '清除会话历史';

  @override
  String get chat_clearSessionSub => '清除当前会话并重置 Agent';

  @override
  String get chat_clearSessionSubSingle => '清除当前会话并重置远端 Agent';

  @override
  String get chat_clearAllSessions => '清除所有会话';

  @override
  String get chat_clearAllSessionsSub => '清除所有会话并重置 Agent';

  @override
  String get chat_clearAllSessionsSubSingle => '清除所有会话并重置远端 Agent';

  @override
  String get chat_resetSession => '重置会话';

  @override
  String get chat_editAgent => '编辑 Agent';

  @override
  String get chat_regenerateResume => '重新生成简历';

  @override
  String get chat_viewDetails => '查看详情';

  @override
  String get chat_storageSpace => '储物袋';

  @override
  String get chat_customSystemPrompt => '编辑 Soul';

  @override
  String get chat_systemPromptTitle => '编辑 Soul';

  @override
  String get chat_systemPromptHint => 'Agent 的身份与角色定义（soul.md）';

  @override
  String get chat_systemPromptSaved => 'Soul 已保存';

  @override
  String get chat_soulTitle => '编辑 Soul';

  @override
  String get chat_soulHint => 'Agent 的身份与角色定义（soul.md）';

  @override
  String get chat_soulSaved => 'Soul 已保存';

  @override
  String get chat_soulDenied => '对端未允许修改 Soul';

  @override
  String get chat_soulReadOnlyPeer => '只读：宿主未开启配对设备修改 Soul';

  @override
  String get chat_soulEmpty => '尚未设置 Soul';

  @override
  String get chat_soulEmptyDesc =>
      '宿主端还没有为该 Agent 写入 Soul（cognition/soul.md）。可在宿主详情页编辑后同步查看。';

  @override
  String get chat_soulFetchFailed => '无法从配对设备获取 Soul，请确认已连接后重试';

  @override
  String get chat_moreActions => '更多操作';

  @override
  String get chat_pinPanel => '固定面板';

  @override
  String get chat_unpinPanel => '取消固定';

  @override
  String get chat_discussionTools => '当前讨论转化';

  @override
  String get chat_distillDiscussion => '将当前讨论沉淀为指令';

  @override
  String get chat_clearSessionTitle => '清除会话历史';

  @override
  String get chat_clearSessionContent => '这将删除当前会话的所有消息并重置远端 Agent 连接，此操作不可撤销。';

  @override
  String get chat_clearSessionGroupContent =>
      '这将删除当前会话的所有消息并重置所有 Agent 连接，此操作不可撤销。';

  @override
  String get chat_sessionCleared => '会话历史已清除';

  @override
  String chat_clearSessionFailed(String error) {
    return '清除会话失败: $error';
  }

  @override
  String get chat_clearAllSessionsTitle => '清除所有会话';

  @override
  String get chat_clearAllSessionsContent => '这将删除所有会话及其消息，仅保留默认会话，此操作不可撤销。';

  @override
  String get chat_clearAllGroupSessionsContent =>
      '这将删除此群组的所有会话及其消息，仅保留默认会话，此操作不可撤销。';

  @override
  String get chat_allSessionsCleared => '所有会话历史已清除';

  @override
  String get chat_allGroupSessionsCleared => '所有群组会话已清除';

  @override
  String get chat_groupSessionCleared => '群组会话历史已清除';

  @override
  String chat_clearGroupSessionFailed(String error) {
    return '清除群组会话失败: $error';
  }

  @override
  String chat_clearAllGroupSessionsFailed(String error) {
    return '清除所有群组会话失败: $error';
  }

  @override
  String get chat_clearingSession => '正在清除会话...';

  @override
  String get chat_clearingAllSessions => '正在清除所有会话...';

  @override
  String get chat_clearingGroupSession => '正在清除群组会话...';

  @override
  String get chat_clearingAllGroupSessions => '正在清除所有群组会话...';

  @override
  String get chat_noAdminSet => '未设置管理员';

  @override
  String get chat_groupBoundInputDisabled => '此会话由群聊产生，不能在此直接对话';

  @override
  String get chat_openLinkedGroup => '打开群聊';

  @override
  String chat_openLinkedGroupNamed(String name) {
    return '打开群聊「$name」';
  }

  @override
  String get chat_sheBoundInputDisabled => '此会话来自 She 与助手的对话，不能在此直接发消息';

  @override
  String get chat_openLinkedShe => '打开 She 会话';

  @override
  String get chat_sessions => '会话';

  @override
  String get chat_markAllSessionsRead => '全部已读';

  @override
  String get chat_mentionAll => '全部';

  @override
  String chat_mentionAllSub(int count) {
    return '提及全部 $count 个 Agent';
  }

  @override
  String get chat_mentionNotify => '通知 TA（触发回复）';

  @override
  String get chat_mentionCcOnly => '仅提及（不触发回复）';

  @override
  String get chat_add => '添加';

  @override
  String get chat_groupDescriptionOptional => '描述（可选）';

  @override
  String get chat_groupSystemPrompt => '系统提示词（可选）';

  @override
  String get chat_groupSystemPromptHint => '为群内 Agent 定义约束或指令';

  @override
  String chat_switchSession(String sessionId) {
    return '会话已清除，切换至 $sessionId';
  }

  @override
  String chat_allSessionsSwitched(String sessionId) {
    return '所有会话已清除，切换至 $sessionId';
  }

  @override
  String chat_clearAllSessionsFailed(String error) {
    return '清除所有会话失败: $error';
  }

  @override
  String get chat_deleteSession => '删除会话';

  @override
  String get chat_deleteSessionContent => '会话会从所有设备移除。若之后在同一会话里继续对话，它会重新出现。';

  @override
  String get chat_deleteGroupSessionContent => '这将删除此群子会话及其所有消息，此操作不可撤销。';

  @override
  String get chat_sessionDeleteFailed => '删除失败：主机没有确认，会话未删除。';

  @override
  String get chat_deleteAllSessions => '删除所有会话';

  @override
  String get chat_deleteAllSessionsContent => '这将删除所有会话及其消息，仅保留默认会话，此操作不可撤销。';

  @override
  String get chat_deleteAllGroupSessionsContent =>
      '这将删除此群组的所有会话及其消息，仅保留默认会话，此操作不可撤销。';

  @override
  String chat_newSessionFailed(String error) {
    return '创建新会话失败: $error';
  }

  @override
  String chat_newGroupSessionFailed(String error) {
    return '创建新群组会话失败: $error';
  }

  @override
  String chat_loadSessionsFailed(String error) {
    return '加载会话失败: $error';
  }

  @override
  String chat_loadGroupSessionsFailed(String error) {
    return '加载群组会话失败: $error';
  }

  @override
  String chat_groupRoleTitle(String name) {
    return '$name - 群组角色';
  }

  @override
  String get chat_groupCapabilityLabel => '群组能力描述';

  @override
  String get chat_groupCapabilityHint => '留空则使用 Agent 的默认描述';

  @override
  String get chat_resetButton => '重置';

  @override
  String get chat_stopped => '已停止';

  @override
  String chat_groupChatError(String error) {
    return '群聊出错: $error';
  }

  @override
  String chat_fileMessageFailed(String error) {
    return '文件消息失败: $error';
  }

  @override
  String get status_online => '在线';

  @override
  String get status_offline => '离线';

  @override
  String get status_connecting => '连接中...';

  @override
  String get status_error => '错误';

  @override
  String get status_protocolAcp => 'ACP';

  @override
  String get status_protocolCustom => '自定义';

  @override
  String get widget_typing => '正在输入...';

  @override
  String get widget_collapseMessage => '折叠消息';

  @override
  String get widget_expandMessage => '展开消息';

  @override
  String widget_expandFullMessage(int count) {
    return '展开全文（$count 字）';
  }

  @override
  String get widget_stop => '停止';

  @override
  String widget_cannotOpenLink(String url) {
    return '无法打开链接: $url';
  }

  @override
  String get widget_originalMessageUnavailable => '原消息不可用';

  @override
  String get widget_retry => '重试';

  @override
  String get widget_formSubmitted => '表单已提交';

  @override
  String get widget_formDecline => '不回答';

  @override
  String get widget_formDeferredHint => '本轮对话已结束，提交后将开启新一轮';

  @override
  String get widget_interactionExpired => '已作废：没等到回答，主机已按默认继续';

  @override
  String get widget_interactionCancelled => '已作废：回合已停止';

  @override
  String get widget_interactionClosed => '已作废：回合已结束，这张卡片不再有效';

  @override
  String get widget_interactionAnsweredElsewhere => '已作废：这个问题已在别处作答';

  @override
  String get widget_submit => '提交';

  @override
  String get widget_confirm => '确认';

  @override
  String get widget_changeFiles => '更换文件';

  @override
  String get widget_details => '详情';

  @override
  String get progress_steps_thinking => '思考中…';

  @override
  String get progress_steps_working => '处理中…';

  @override
  String get progress_steps_thought => '已思考';

  @override
  String progress_steps_thought_for(String duration) {
    return '思考 $duration';
  }

  @override
  String progress_steps_tool_calls(int count) {
    return '$count 次工具调用';
  }

  @override
  String progress_steps_failed(int count) {
    return '$count 次失败';
  }

  @override
  String progress_steps_earlier(int count) {
    return '更早的 $count 个步骤';
  }

  @override
  String get privacy_title => '隐私政策';

  @override
  String get privacy_content =>
      '隐私政策\n\n最后更新：2026-08-28\n\nShePaw / 惜宝（以下简称“我们”）致力于保护您的隐私。本应用采用本地优先设计：我们不运营收集用户数据的云后端，不内置广告或追踪分析，也不会在未经您配置的情况下上传您的个人数据。您的应用数据默认保留在本机，由您掌控。\n\n1. 本机存储的数据\n\n本应用不设强制云账号，也不运营自有的用户数据服务器。使用过程中产生的数据默认仅保存在您的设备上，可能包括：\n- 本地身份、设备配对与信任关系\n- Agent / 模型配置、技能包\n- 聊天消息、附件与对话历史\n- 用户资料、She 记忆与 Agent 记忆\n- 储物袋（Store）中的文件、工作区与产物\n- 推理日志、系统日志等诊断信息\n- 应用锁相关的密码哈希与生物识别偏好\n\n我们无法也不会访问这些本地数据，也不会出售您的个人数据。\n\n2. 何时数据会离开本机\n\n仅在您主动使用相关功能时，数据才会离开本机：\n- 您配置的 LLM、Agent 或 Hub 端点：消息、附件以及您授权的上下文会直接发往该端点\n- 设备配对与群组：按您的配对与授权，在设备间同步消息；储物袋中按信任关系或您显式分享的内容，可被已配对设备读取\n- 检查更新：应用可能向更新服务器（默认 release.shepaw.com，可自定义）发送平台类型、当前版本号与构建号，不含聊天内容或身份数据\n- 从 URL 导入技能包：会向您指定的地址发起下载请求\n\n我们不对第三方服务的数据处理行为负责。请只连接您信任的端点。\n\n3. 设备权限与本地能力\n\n按功能需要，应用可能请求：\n- 相机 / 相册：拍摄、选择或保存聊天图片\n- 麦克风：录制语音消息\n- 通知：Agent 消息与待审核提醒\n- 生物识别：解锁应用\n- 本地网络与后台：局域网 ACP、设备配对与本地服务（需您在设置中开启）\n- 位置：仅在 Agent 查询当前位置时请求，不持续后台追踪\n\n系统工具（OS Tools）仅在您授权时访问本机文件、进程或系统信息。\n\n4. 数据安全（与实现对齐）\n\n- API Key、Noise 身份私钥等敏感凭证：优先使用平台安全存储（如 Keychain / Keystore）保管主密钥\n- 聊天记录、储物袋与一般业务数据：默认以本机 SQLite / 文件形式存储，当前不提供全库静态加密；设备备份、越狱/Root 或他人获得本机文件系统访问权时，可能读到这些内容\n- 可选应用锁（密码 / 生物识别）用于限制打开应用\n- 与远端 Agent / LLM 通信时，请使用您信任的端点；生产路径要求有效 TLS 证书\n\n5. 您的权利\n\n由于核心数据默认在本机，您可以随时：\n- 在应用内查看与管理资料、记忆、储物袋与聊天数据\n- 使用应用内导出功能备份数据\n- 通过清除应用数据或卸载应用删除本地数据\n- 解除设备配对，以停止与对端的同步及储物袋共享\n\n6. 儿童隐私\n\n本应用不面向未满 14 周岁的儿童，也不会故意收集儿童的个人信息。\n\n7. 政策变更\n\n我们可能会不时更新本隐私政策，并通过更新“最后更新”日期进行提示。如有疑问，请通过开源仓库 https://github.com/shepaw/shepaw 联系我们。';

  @override
  String get terms_title => '服务条款';

  @override
  String get terms_content =>
      '服务条款\n\n最后更新：2026-08-15\n\n请在使用 ShePaw / 惜宝（以下简称“本应用”或“我们”）之前仔细阅读这些服务条款。访问或使用本应用，即表示您同意受这些条款以及配套《隐私政策》的约束。如果您不同意，请勿使用本应用。\n\n1. 服务描述\n\n惜宝是一款专为 AI Agent 设计的即时通讯软件，允许您：\n- 与本机或您配置的远端 AI Agent / 模型对话\n- 管理多个 Agent、技能包与系统工具\n- 在群组中编排多 Agent 协作\n- 在已配对设备之间同步消息，并按信任关系或显式分享读取储物袋内容\n- 在本机保存聊天、记忆、资料与文件\n\n本应用不提供强制云账号，也不运营代您托管聊天内容的云服务。功能可用性因平台、配置与您连接的第三方端点而异。\n\n2. 开源许可与知识产权\n\n本应用以 MIT 许可证发布，版权归 ShePaw Contributors 所有。您可以按照 LICENSE 的条款使用、复制、修改和分发本软件。第三方库、模型与服务仍受其各自许可与条款约束。\n\n您在本应用中创建或导入的内容（包括聊天、附件、记忆、资料与储物袋文件）归您所有。您授予本应用仅在设备本地（以及您主动启用的配对、导出或第三方端点范围内）处理这些内容所必需的有限权限。\n\nShePaw、惜宝及相关标识用于识别本应用；未经允许，请勿以引人误解的方式使用这些标识。\n\n3. 用户责任\n\n您同意：\n- 遵守所有适用法律使用本应用\n- 不将本应用用于任何非法、侵权或未经授权的目的\n- 不试图破坏、干扰或未经授权访问本应用及其他用户的设备\n- 自行保管本机应用锁、API Key、配对信息与设备安全\n- 对您发送、存储、分享或授权 Agent 处理的内容负责\n- 对您配置的第三方端点、技能包来源以及授权系统工具执行的操作负责\n- 仅与您信任的设备配对；分享储物袋或开启本地服务前，请确认对端与网络环境可信\n\n系统工具可能在您授权后读写本机文件、执行命令或获取系统信息，相关风险由您承担。\n\n4. 第三方服务与端点\n\n本应用允许您连接第三方 LLM、Agent、Hub、技能包地址或更新服务器。这些服务由相应提供方运营，我们不控制其内容、可用性、收费或数据处理，也不对其条款或损害负责。使用这些服务时，您还需遵守对方的条款与政策。\n\n5. 免责声明\n\n本应用按“原样”和“可用”提供，不提供任何明示或默示保证，包括适销性、特定用途适用性与不侵权。我们不保证本应用将不间断、及时、安全或无错误地运行，也不保证 AI 生成内容准确、完整或适合您的用途。\n\n6. 责任限制\n\n在适用法律允许的最大范围内，我们不对因使用或无法使用本应用而产生的任何间接、偶发、特殊、后果性或惩罚性损害承担责任，包括数据丢失、业务中断，或因第三方服务、已配对设备、系统工具或您自行配置的端点造成的损失。\n\n7. 儿童使用\n\n本应用不面向未满 14 周岁的儿童。如果您未满该年龄，请不要使用本应用。\n\n8. 条款变更\n\n我们可能会不时更新这些条款，并通过更新“最后更新”日期进行提示。您在变更后继续使用本应用，即表示接受更新后的条款。\n\n9. 联系我们\n\n如有疑问，请通过开源仓库 https://github.com/shepaw/shepaw 联系我们。';

  @override
  String get notif_enableAll => '启用通知';

  @override
  String get notif_enableAllSub => '接收 Agent 消息通知';

  @override
  String get notif_sound => '声音';

  @override
  String get notif_soundSub => '通知时播放提示音';

  @override
  String get notif_showPreview => '显示预览';

  @override
  String get notif_showPreviewSub => '在通知中显示消息内容';

  @override
  String get notif_permissionDenied => '通知权限被拒绝，请在系统设置中开启。';

  @override
  String get notif_osPermissionOffTitle => '系统通知未开启';

  @override
  String get notif_osPermissionOffBody =>
      '请在系统设置中允许本应用发送通知，否则无法在离开 App 时提醒你审核。';

  @override
  String get notif_openSystemSettings => '去系统设置';

  @override
  String get notif_newMessage => '新消息';

  @override
  String notif_newMessageFrom(String name) {
    return '来自 $name 的新消息';
  }

  @override
  String get osTool_configTitle => 'CLI 管理';

  @override
  String get osTool_configHint => '启用 OS 级别工具，让 Agent 可以操作您的本地设备（文件、命令、剪贴板等）。';

  @override
  String get osTool_selectAll => '全选';

  @override
  String get osTool_deselectAll => '全不选';

  @override
  String get osTool_catCommand => '命令与系统';

  @override
  String get osTool_catFile => '文件操作';

  @override
  String get osTool_catApp => '应用与浏览器';

  @override
  String get osTool_catClipboard => '剪贴板';

  @override
  String get osTool_catLocation => '地理位置';

  @override
  String get osTool_catMacos => 'macOS 专属';

  @override
  String get osTool_catProcess => '进程管理';

  @override
  String osTool_notSupported(String platform) {
    return '当前平台 ($platform) 不支持';
  }

  @override
  String get osTool_confirmTitle => '确认操作';

  @override
  String get osTool_confirmDescription => '此操作将在您的设备上执行。是否继续？';

  @override
  String get osTool_highRisk => '高风险';

  @override
  String get osTool_tool => '工具';

  @override
  String get osTool_approve => '批准';

  @override
  String get osTool_deny => '拒绝';

  @override
  String get osTool_rememberSession => '本次会话允许此命令';

  @override
  String get osTool_expired => '已过期';

  @override
  String get osTool_approvalExpired => '该审核已过期，命令未执行';

  @override
  String osTool_auditFolded(int count) {
    return '已审核 $count 个工具';
  }

  @override
  String get skill_configTitle => '技能';

  @override
  String get skill_configHint => '启用基于 Markdown 的技能，引导 Agent 完成复杂的多步骤任务。';

  @override
  String get skill_selectAll => '全选';

  @override
  String get skill_deselectAll => '全不选';

  @override
  String get skill_rescan => '重新扫描';

  @override
  String get skill_noSkillsFound => '未找到技能。可导入技能 ZIP 包或将技能子目录添加到技能文件夹。';

  @override
  String get settings_agentConfig => 'Agent 配置';

  @override
  String get settings_skillDirectory => '技能管理';

  @override
  String get skillMgmt_title => '技能管理';

  @override
  String get skillMgmt_importZip => '导入技能 (ZIP)';

  @override
  String get skillMgmt_importing => '正在导入技能...';

  @override
  String skillMgmt_importSuccess(String name) {
    return '技能「$name」导入成功';
  }

  @override
  String skillMgmt_importFailed(String error) {
    return '导入失败: $error';
  }

  @override
  String get skillMgmt_deleteTitle => '删除技能';

  @override
  String skillMgmt_deleteContent(String name) {
    return '确定要删除技能「$name」吗？这将删除技能目录中的所有文件，且不可恢复。';
  }

  @override
  String skillMgmt_deleted(String name) {
    return '技能「$name」已删除';
  }

  @override
  String skillMgmt_deleteFailed(String error) {
    return '删除失败: $error';
  }

  @override
  String get skillMgmt_noSkills => '未找到技能';

  @override
  String get skillMgmt_noSkillsHint => '导入技能 ZIP 包，或将技能子目录添加到配置的目录中。';

  @override
  String skillMgmt_fileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个文件',
    );
    return '$_temp0';
  }

  @override
  String skillMgmt_skillCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个技能',
    );
    return '$_temp0';
  }

  @override
  String get skillMgmt_conflictTitle => '技能已存在';

  @override
  String skillMgmt_conflictContent(String name) {
    return '名为「$name」的技能已存在。是否替换？';
  }

  @override
  String get skillMgmt_replace => '替换';

  @override
  String get skillMgmt_rescan => '重新扫描';

  @override
  String get skillMgmt_openDirectory => '打开技能目录';

  @override
  String get skillMgmt_importUrl => '从 URL 导入';

  @override
  String get skillMgmt_importUrlTitle => '从 URL 导入技能';

  @override
  String get skillMgmt_importUrlHint => '输入 .zip 或 .md 文件的直链 URL';

  @override
  String skillMgmt_downloading(int percent) {
    return '下载中... $percent%';
  }

  @override
  String get skillMgmt_downloadingIndeterminate => '下载中...';

  @override
  String get skillMgmt_invalidUrl => 'URL 无效，请输入 .zip 或 .md 文件的 http/https 直链';

  @override
  String get settings_developerTools => '开发者工具';

  @override
  String get settings_inferenceLog => '推理日志';

  @override
  String get settings_inferenceLogSub => '查看请求、工具调用与错误，便于定位对话问题';

  @override
  String get settings_systemLog => '系统日志';

  @override
  String get settings_systemLogSub => '查看错误、警告与运行日志，便于定位应用问题';

  @override
  String get inferenceLog_title => '推理日志';

  @override
  String get inferenceLog_empty => '暂无推理日志';

  @override
  String get inferenceLog_emptyHint => '与 Agent 对话后，推理过程会显示在这里（含本地、远程与群组）';

  @override
  String get inferenceLog_searchHint => '搜索 Agent、模型、用户消息或错误';

  @override
  String get inferenceLog_problemsOnly => '仅问题';

  @override
  String get inferenceLog_noMatch => '没有匹配的推理日志';

  @override
  String get inferenceLog_noMatchHint => '试试清空搜索，或切换「仅问题」筛选';

  @override
  String get inferenceLog_filterCancelled => '已取消';

  @override
  String get inferenceLog_persistedTraces => '持久化 Trace';

  @override
  String get inferenceLog_filterAll => '全部';

  @override
  String get inferenceLog_filterCompleted => '已完成';

  @override
  String get inferenceLog_filterError => '错误';

  @override
  String get inferenceLog_filterInProgress => '进行中';

  @override
  String get inferenceLog_total => '总计';

  @override
  String get inferenceLog_completed => '已完成';

  @override
  String get inferenceLog_errors => '错误';

  @override
  String get inferenceLog_inProgress => '进行中';

  @override
  String inferenceLog_rounds(int count) {
    return '$count 轮';
  }

  @override
  String inferenceLog_toolCalls(int count) {
    return '$count 次工具调用';
  }

  @override
  String get inferenceLog_clearTitle => '清除推理日志';

  @override
  String get inferenceLog_clearContent => '确定要清除所有推理日志吗？此操作不可恢复。';

  @override
  String get inferenceLog_clearButton => '清除';

  @override
  String get inferenceLog_cleared => '推理日志已清除';

  @override
  String get inferenceLog_exported => '推理日志已导出';

  @override
  String inferenceLog_exportFailed(String error) {
    return '导出失败: $error';
  }

  @override
  String get inferenceLog_loggingEnabled => '推理日志记录已启用';

  @override
  String get inferenceLog_loggingDisabled => '推理日志记录已关闭';

  @override
  String get inferenceLog_userMessage => '用户消息';

  @override
  String get inferenceLog_systemPrompt => '系统提示词';

  @override
  String inferenceLog_roundLabel(int number) {
    return '第 $number 轮';
  }

  @override
  String get inferenceLog_response => '响应';

  @override
  String inferenceLog_toolCall(String name) {
    return '工具调用: $name';
  }

  @override
  String inferenceLog_toolResult(String name) {
    return '工具结果: $name';
  }

  @override
  String get inferenceLog_stopReason => '停止原因';

  @override
  String get inferenceLog_error => '错误';

  @override
  String get inferenceLog_detailTitle => '推理详情';

  @override
  String get inferenceLog_timeline => '时间线';

  @override
  String get inferenceLog_noText => '（无文本）';

  @override
  String get chat_selectSessions => '选择会话';

  @override
  String chat_selectedCount(int count) {
    return '已选 $count 个';
  }

  @override
  String get chat_invertSelection => '反选';

  @override
  String chat_deleteSelected(int count) {
    return '删除 ($count)';
  }

  @override
  String chat_batchDeleteContent(int count) {
    return '确定删除 $count 个会话及其所有消息？此操作不可撤销。';
  }

  @override
  String chat_batchDeleteSuccess(int count) {
    return '已删除 $count 个会话';
  }

  @override
  String chat_maxAttachments(int count) {
    return '最多只能添加 $count 个附件';
  }

  @override
  String get chat_connectionInterrupted => '后台运行期间连接中断';

  @override
  String get chat_connectionInterruptedRetry => '重试';

  @override
  String get chat_answerAfterReply => '回复还没结束，等它说完再提交，已填的内容会保留';

  @override
  String get chat_peerTurnStillRunning => '上一轮回复仍在继续，完成后即可发送';

  @override
  String chat_loopRoundLimitReached(int count) {
    return '编排循环已达到最大轮次 $count 次，已自动停止。';
  }

  @override
  String get scenarioModels_title => '按场景配置模型';

  @override
  String get scenarioModels_hint =>
      '为图片/音频/视频理解，以及图片生成、语音合成、视频生成等场景指定模型；输入类场景未配置时继承主模型。';

  @override
  String get scenarioModels_inheritMain => '继承主模型';

  @override
  String get scenarioModels_inheritMainCovered => '继承主模型（已支持）';

  @override
  String get scenarioModels_notConfigured => '未配置';

  @override
  String get scenarioModels_coveredByMain => '主模型已支持全部输入场景，无需额外配置';

  @override
  String get scenarioModels_expandToOverride => '可展开为各附件类型单独指定模型';

  @override
  String scenarioModels_needsConfig(String modalities) {
    return '主模型未支持：$modalities';
  }

  @override
  String get scenarioModels_selectMainFirst => '请先选择主模型';

  @override
  String scenarioModels_configuredCount(int count) {
    return '已配置 $count 项';
  }

  @override
  String get modelRouting_title => '多模态模型路由';

  @override
  String get modelRouting_hint => '为不同内容类型配置不同的模型，未配置的项使用上方的默认模型。';

  @override
  String get modelRouting_text => '文本聊天';

  @override
  String get modelRouting_image => '图片理解';

  @override
  String get modelRouting_audio => '音频理解';

  @override
  String get modelRouting_video => '视频理解';

  @override
  String get modelRouting_modelHint => '模型名称（留空则继承默认）';

  @override
  String get modelRouting_providerHint => '服务商（留空则继承默认）';

  @override
  String get modelRouting_apiBaseHint => 'API Base（留空则继承默认）';

  @override
  String get modelRouting_apiKeyHint => 'API Key（留空则继承默认）';

  @override
  String get modelRouting_advanced => '高级';

  @override
  String get modelRouting_selectFromRegistry => '从模型列表选择';

  @override
  String get modelRouting_usingDefault => '使用默认模型';

  @override
  String get modelRouting_configured => '已配置';

  @override
  String get modelRouting_enableStreaming => '启用流式传输 (SSE)';

  @override
  String get modelRouting_apiPath => 'API 路径';

  @override
  String get modelRouting_apiPathHint => '覆盖端点路径（如 /images/generations）';

  @override
  String get modelRouting_requestBodyTemplate => '请求体模板';

  @override
  String get modelRouting_requestBodyTemplateHint =>
      'JSON 模板，支持 \$model、\$prompt 变量替换';

  @override
  String get modelRouting_responseBodyPath => '响应提取路径';

  @override
  String get modelRouting_responseBodyPathHint => 'JSON 路径提取内容（如 data[0].url）';

  @override
  String get modelRouting_customModalities => '自定义模态';

  @override
  String get modelRouting_customModalitiesHint => '定义自定义任务类型，通过意图识别自动路由';

  @override
  String get modelRouting_addCustomModality => '添加自定义模态';

  @override
  String get modelRouting_modalityKey => '标识符';

  @override
  String get modelRouting_modalityKeyHint => '如 image_gen、tts';

  @override
  String get modelRouting_modalityLabel => '显示名称';

  @override
  String get modelRouting_modalityLabelHint => '如 图片生成';

  @override
  String get modelRouting_modalityDescription => '意图描述';

  @override
  String get modelRouting_modalityDescriptionHint => '描述何时使用此模态（用于意图分类）';

  @override
  String get modelRouting_deleteModality => '删除';

  @override
  String addAgent_osToolsCount(int count) {
    return '已启用 $count 个工具';
  }

  @override
  String get addAgent_noOsTools => '未选择工具';

  @override
  String addAgent_skillsCount(int count) {
    return '已启用 $count 个技能';
  }

  @override
  String get addAgent_noSkills => '未选择技能';

  @override
  String addAgent_modelRoutingCount(int count) {
    return '已配置 $count 个模态';
  }

  @override
  String get addAgent_noModelRouting => '未配置';

  @override
  String get addAgent_configureTools => '配置工具';

  @override
  String get addAgent_configureSkills => '配置技能';

  @override
  String get addAgent_configureModelRouting => '配置模型路由';

  @override
  String get contacts_title => '通讯录';

  @override
  String get contacts_agents => 'App 内置';

  @override
  String get contacts_groups => '群聊';

  @override
  String get contacts_devices => '设备';

  @override
  String get contacts_host => '主机';

  @override
  String get contacts_workerNodes => '工作节点';

  @override
  String get contacts_clients => '客户端';

  @override
  String get contacts_nodeOffline => '节点离线';

  @override
  String get contacts_thisDevice => '本机';

  @override
  String get contacts_thisComputer => '这台电脑';

  @override
  String get contacts_listFailed => '读不到设备名单 · 重试';

  @override
  String get contacts_noHost => '还没有连接主机 · 去设置';

  @override
  String get contacts_offlineReconnect => '离线 · 重新连接';

  @override
  String get contacts_other => '其他';

  @override
  String get hostOffline_banner => '主机离线 · 连上后会自动登录';

  @override
  String get hostAttach_unresponsive => '主机没有响应';

  @override
  String get hostAttach_restart => '重启主机';

  @override
  String get contacts_startPairing => '开始配对';

  @override
  String get contacts_addPairingDevice => '添加配对设备';

  @override
  String get contacts_noAgents => '暂无 Agent';

  @override
  String get contacts_noGroups => '暂无群聊';

  @override
  String contacts_agentCount(int count) {
    return '$count 个 Agent';
  }

  @override
  String contacts_groupCount(int count) {
    return '$count 个群聊';
  }

  @override
  String contacts_memberCount(int count) {
    return '$count 个成员';
  }

  @override
  String get groupDetail_title => '群组详情';

  @override
  String get groupDetail_editTitle => '编辑群组';

  @override
  String get groupDetail_editGroup => '编辑';

  @override
  String get groupDetail_members => '成员';

  @override
  String get groupDetail_admin => '管理员';

  @override
  String get groupDetail_member => '成员';

  @override
  String get groupDetail_systemPrompt => '系统提示词';

  @override
  String get groupDetail_maxLoopRounds => '最大编排轮次';

  @override
  String get groupDetail_avatar => '群头像';

  @override
  String get groupDetail_changeAvatar => '更换头像';

  @override
  String get groupDetail_removeAvatar => '移除头像';

  @override
  String get groupDetail_bagEmpty => '未初始化（群聊发消息后自动创建）';

  @override
  String groupDetail_bagReady(int count) {
    return '已就绪 · $count 名成员';
  }

  @override
  String get groupDetail_sessions => '群会话';

  @override
  String get groupDetail_sessionsSub => '新建、切换、改名或归档这一轮的会话';

  @override
  String get groupDetail_bindWorkspace => '绑定工作区';

  @override
  String get groupDetail_bindWorkspaceSub =>
      '写入 runtime/workspace.md，供 ContextBundle 引用';

  @override
  String get groupDetail_shareRuntime => '分享运行时上下文';

  @override
  String get groupDetail_startChat => '发起聊天';

  @override
  String get groupDetail_deleteGroup => '删除群组';

  @override
  String get groupDetail_confirmDelete => '删除群组？';

  @override
  String groupDetail_deleteContent(String name) {
    return '确定要删除群组「$name」吗？这将删除所有消息。';
  }

  @override
  String groupDetail_deleted(String name) {
    return '群组「$name」已删除';
  }

  @override
  String groupDetail_deleteFailed(String error) {
    return '删除群组失败: $error';
  }

  @override
  String get groupMemberDetail_title => '群成员详情';

  @override
  String get groupMemberDetail_groupRole => '本群职责';

  @override
  String get groupMemberDetail_groupRoleHint => '描述该成员在本群的职责，留空则使用 Agent 默认描述';

  @override
  String get groupMemberDetail_groupRoleEmpty => '未设置';

  @override
  String get groupMemberDetail_resume => 'Agent 简历';

  @override
  String get groupMemberDetail_bioEmpty => '未填写描述';

  @override
  String get groupMemberDetail_role => '群内角色';

  @override
  String get groupMemberDetail_mention => '在群聊中提及';

  @override
  String get groupMemberDetail_viewSoul => '查看 Soul';

  @override
  String get groupMemberDetail_saved => '已保存';

  @override
  String get groupMemberDetail_keepAdmin => '至少保留一位管理员';

  @override
  String get drawer_contacts => '通讯录';

  @override
  String get toolModel_managementTitle => '模型管理';

  @override
  String get toolModel_configTitle => '生成能力';

  @override
  String get toolModel_configHint =>
      'AI 在对话中可主动调用的能力，如图片生成、语音合成。处理用户附件请在上方「模型配置」中设置。';

  @override
  String get toolModel_configureTitle => '选择生成能力';

  @override
  String get toolModel_addTitle => '添加模型';

  @override
  String get toolModel_editTitle => '编辑模型';

  @override
  String get toolModel_displayName => '显示名称';

  @override
  String get toolModel_displayNameHint => '例如：图片生成、GPT-4o';

  @override
  String get toolModel_displayNameRequired => '请输入显示名称';

  @override
  String get toolModel_description => '描述';

  @override
  String get toolModel_descriptionHint => '作为工具模型时，此描述帮助 LLM 判断何时调用（可选）';

  @override
  String get toolModel_descriptionRequired => '请输入描述';

  @override
  String get toolModel_model => '模型';

  @override
  String get toolModel_modelHint => '例如：dall-e-3、gpt-4o';

  @override
  String get toolModel_modelRequired => '请输入模型名称';

  @override
  String get toolModel_apiBase => 'API 地址';

  @override
  String get toolModel_apiBaseHint => '例如：https://api.openai.com/v1';

  @override
  String get toolModel_apiBaseRequired => '请输入 API 地址';

  @override
  String get toolModel_apiKey => 'API Key';

  @override
  String get toolModel_apiKeyHint => '输入 API Key（可选）';

  @override
  String get toolModel_apiKeyKeptOnHost => '主机已保存密钥，留空则沿用';

  @override
  String get toolModel_hostCatalogNote => '这些是主机上惜宝共用的模型，电脑端和手机端聊天用的是同一份名单。';

  @override
  String get toolModel_hostSaveFailed => '保存失败，请检查主机连接后重试';

  @override
  String get toolModel_hostDeleteFailed => '删除失败，请检查主机连接后重试';

  @override
  String get toolModel_hostOffline => '连不上主机，暂时读不到模型名单。';

  @override
  String get toolModel_provider => '服务商';

  @override
  String get toolModel_providerHint => '例如：openai';

  @override
  String get toolModel_selectProvider => '选择服务商（自动填充 API 地址）';

  @override
  String get toolModel_customProvider => '自定义';

  @override
  String get toolModel_noModels => '暂无模型';

  @override
  String get toolModel_noModelsHint => '点击 + 添加模型配置，可供各 Agent 复用。';

  @override
  String get toolModel_noModelsAvailable => '尚未配置模型。请在设置 > 模型管理中添加。';

  @override
  String toolModel_count(int count) {
    return '$count 个模型';
  }

  @override
  String get toolModel_deleteTitle => '删除模型';

  @override
  String toolModel_deleteContent(String name) {
    return '确定要删除模型 $name 吗？';
  }

  @override
  String get toolModel_deleteReferencedTitle => '模型仍在使用';

  @override
  String toolModel_deleteReferencedContent(String name, String agents) {
    return '模型 $name 仍被以下 Agent 引用：\n$agents\n\n删除后这些 Agent 需要重新选择模型（其余配置不会丢失），期间会提示主模型已失效。确定继续删除吗？';
  }

  @override
  String agentModelConfig_danglingModel(String name) {
    return '原主模型（$name）已不存在，请重新选择';
  }

  @override
  String toolModel_deleted(String name) {
    return '模型 $name 已删除';
  }

  @override
  String get toolModel_selectAll => '全选';

  @override
  String get toolModel_deselectAll => '取消全选';

  @override
  String get toolModel_scenarioLabel => '使用场景';

  @override
  String get toolModel_scenarioHint => '描述何时应调用此模型（覆盖全局描述）';

  @override
  String get toolModel_scenarioPlaceholder => '例如：用于图片生成任务';

  @override
  String get toolModel_noGenerationModels =>
      '暂无可用的生成模型。请在设置 > 模型管理中添加图片生成、语音合成等模型。';

  @override
  String get addAgent_noToolModels => '未启用生成能力';

  @override
  String addAgent_toolModelsCount(int count) {
    return '已启用 $count 项生成能力';
  }

  @override
  String get chat_mentionMode => '提及模式';

  @override
  String get chat_mentionModeAdminOnly => '仅管理员';

  @override
  String get chat_mentionModeAllMembers => '所有成员';

  @override
  String get chat_mentionModeAdminOnlyDesc => '仅管理员可以 @提及并激活其他成员';

  @override
  String get chat_mentionModeAllMembersDesc => '任何成员都可以 @提及并激活其他成员';

  @override
  String get createGroup_mentionMode => '提及模式';

  @override
  String get chat_flowMode => 'Flow 模式';

  @override
  String get chat_flowModeDesc => 'Admin 生成阶段化 FlowPlan，各阶段串行、阶段内步骤并行执行';

  @override
  String get chat_enableStageGate => '阶段门闸';

  @override
  String get chat_enableStageGateDesc =>
      '每个阶段执行完暂停，等待管理员「继续 / 中止 / 换人」决策后再进入下一阶段';

  @override
  String get chat_viewTrace => '查看 Trace';

  @override
  String get chat_traces => 'Trace';

  @override
  String get chat_emojiPanel => '表情';

  @override
  String get chat_attachments => '附件';

  @override
  String get groupMembers_editRole => '修改群角色';

  @override
  String get scheduledTask_notifyTitle => '定时任务';

  @override
  String scheduledTask_notifyFired(String desc) {
    return '定时任务已触发：$desc';
  }

  @override
  String get scheduledTask_notifyNoDesc => '定时任务已在群聊触发';

  @override
  String get chat_viewSession => '查看会话';

  @override
  String get chat_copySessionInfo => '复制会话信息';

  @override
  String chat_copySessionInfoPayload(
    String title,
    String sessionId,
    String channelId,
  ) {
    return '标题：$title\n会话 ID：$sessionId\nchannel ID：$channelId';
  }

  @override
  String get chat_listeningEventsTitle => '正在监听的事件';

  @override
  String get chat_eventListenKindSubscribe => '订阅';

  @override
  String get chat_eventListenKindWait => '等待';

  @override
  String get event_family_peer => '设备配对';

  @override
  String get event_family_chatGroup => '群聊编排';

  @override
  String get event_family_chatMessage => '聊天消息';

  @override
  String get event_family_workflow => '工作流';

  @override
  String get event_family_store => '存储';

  @override
  String get event_family_system => '系统';

  @override
  String get event_family_test => '测试';

  @override
  String get event_family_agent => 'Agent 自定义';

  @override
  String get event_deliveryPollOnly => '轮询';

  @override
  String get event_deliveryPassive => '被动';

  @override
  String get event_deliveryActive => '主动';

  @override
  String get event_type_peerPairingInbound => '设备配对请求';

  @override
  String get event_type_peerPairingCompleted => '配对成功';

  @override
  String get event_type_peerPairingRejected => '配对被拒绝';

  @override
  String get event_type_peerConnectionChanged => '设备连接变化';

  @override
  String get event_type_chatGroupMemberJoined => '成员加入群聊';

  @override
  String get event_type_chatGroupMemberLeft => '成员退出群聊';

  @override
  String get event_type_chatGroupStageStarted => '编排阶段开始';

  @override
  String get event_type_chatGroupStepCompleted => '编排步骤完成';

  @override
  String get event_type_chatGroupStepFailed => '编排步骤失败';

  @override
  String get event_type_chatGroupStepSkipped => '编排步骤跳过';

  @override
  String get event_type_chatGroupWorkflowCompleted => '编排完成';

  @override
  String get event_type_chatGroupWorkflowFailed => '编排失败';

  @override
  String get event_type_chatGroupLoopRoundCompleted => '循环轮次完成';

  @override
  String get event_type_chatGroupMemberPending => '成员等待中';

  @override
  String get event_type_chatGroupMemberStalled => '成员停滞';

  @override
  String get event_type_chatMessageMention => '被提及';

  @override
  String get event_type_workflowApprovalPending => '工作流待审批';

  @override
  String get event_type_workflowApprovalResolved => '工作流审批已决';

  @override
  String get event_type_storeFileChanged => '存储文件变更';

  @override
  String get event_type_storeBackupCompleted => '备份完成';

  @override
  String get event_type_storeBackupFailed => '备份失败';

  @override
  String get event_type_systemAppLifecycle => '应用前后台切换';

  @override
  String get event_type_testEventPing => '测试事件 Ping';

  @override
  String get event_type_testEventPong => '测试事件 Pong';

  @override
  String get eventMgmt_title => '事件管理';

  @override
  String get eventMgmt_subtitle => '收件箱、订阅、类型与实时事件流';

  @override
  String get eventMgmt_tabInbox => '收件箱';

  @override
  String get eventMgmt_tabListen => '监听';

  @override
  String get eventMgmt_tabTypes => '类型';

  @override
  String get eventMgmt_tabEmit => '发送';

  @override
  String get eventMgmt_tabRecent => '最近事件';

  @override
  String get eventMgmt_agentLabel => 'Agent';

  @override
  String get eventMgmt_agentPick => '选择 Agent';

  @override
  String get eventMgmt_unknownAgent => '未知 Agent';

  @override
  String get eventMgmt_memoryOnly => '事件仅存在内存中，重启后清空';

  @override
  String eventMgmt_error(String error) {
    return '出错了：$error';
  }

  @override
  String get eventMgmt_copied => '已复制到剪贴板';

  @override
  String get eventMgmt_inboxUnreadOnly => '仅未读';

  @override
  String get eventMgmt_inboxEmpty => '收件箱为空';

  @override
  String get eventMgmt_inboxNoUnread => '没有未确认的事件';

  @override
  String get eventMgmt_inboxAck => '确认收到';

  @override
  String get eventMgmt_inboxAcked => '已确认';

  @override
  String get eventMgmt_inboxLoadMore => '加载更多';

  @override
  String get eventMgmt_inboxNoMore => '没有更多了';

  @override
  String eventMgmt_inboxAckedCount(int count) {
    return '已确认 $count 条';
  }

  @override
  String eventMgmt_inboxCount(int count) {
    return '$count 条';
  }

  @override
  String eventMgmt_inboxAckFailed(String error) {
    return '确认失败：$error';
  }

  @override
  String get eventMgmt_listenSubscriptions => '订阅';

  @override
  String get eventMgmt_listenLeases => '等待租约';

  @override
  String get eventMgmt_listenNoSubscriptions => '暂无订阅';

  @override
  String get eventMgmt_listenNoLeases => '暂无等待租约';

  @override
  String get eventMgmt_listenCreate => '新建订阅';

  @override
  String get eventMgmt_listenUnsubscribe => '取消订阅';

  @override
  String get eventMgmt_listenUnsubscribeConfirm => '取消这条订阅？';

  @override
  String get eventMgmt_listenCancelLease => '取消等待';

  @override
  String get eventMgmt_listenCancelLeaseConfirm => '取消这条等待租约？正在等待的一方会收到取消异常。';

  @override
  String get eventMgmt_listenLeaseCancelled => '等待租约已取消';

  @override
  String eventMgmt_listenExpiresAt(String time) {
    return '$time 到期';
  }

  @override
  String get eventMgmt_listenPersistent => '持久化';

  @override
  String get eventMgmt_listenUntilRestart => '仅本次运行';

  @override
  String get eventMgmt_pattern => '事件模式';

  @override
  String get eventMgmt_patternHint => 'chat.group.* 或 peer.pairing.inbound';

  @override
  String get eventMgmt_patternRequired => '请填写事件模式';

  @override
  String get eventMgmt_deliveryLabel => '投递档位';

  @override
  String get eventMgmt_deliveryPollOnlyHint => '仅写入收件箱，需要 Agent 主动轮询';

  @override
  String get eventMgmt_deliveryPassiveHint => '写入收件箱，并注入下一回合上下文';

  @override
  String get eventMgmt_deliveryActiveHint => '写入收件箱，并主动唤醒一次感知回合';

  @override
  String get eventMgmt_persist => '持久化订阅';

  @override
  String get eventMgmt_persistHint => '重启后自动恢复';

  @override
  String get eventMgmt_scopeOptional => '作用域过滤（可选）';

  @override
  String get eventMgmt_scopeChannel => '频道 ID';

  @override
  String get eventMgmt_scopeOwner => '属主 ID';

  @override
  String get eventMgmt_scopePeer => '设备 ID';

  @override
  String eventMgmt_subscribeFailed(String error) {
    return '订阅失败：$error';
  }

  @override
  String eventMgmt_unsubscribeFailed(String error) {
    return '取消订阅失败：$error';
  }

  @override
  String get eventMgmt_subscribeCreated => '订阅已创建';

  @override
  String get eventMgmt_typesSearch => '搜索事件类型';

  @override
  String get eventMgmt_typesEmpty => '没有匹配的事件类型';

  @override
  String eventMgmt_typesCount(int count) {
    return '共 $count 个类型';
  }

  @override
  String get eventMgmt_typesDefaultDelivery => '默认档位';

  @override
  String get eventMgmt_typesScopeKeys => '必需作用域';

  @override
  String get eventMgmt_typesEnvelopeKeys => '必需信封字段';

  @override
  String get eventMgmt_typesRequiredNone => '无';

  @override
  String get eventMgmt_emitType => '事件类型';

  @override
  String get eventMgmt_emitTypeHint => 'agent.<agentId>.custom.<name>';

  @override
  String get eventMgmt_emitTypeRequired => '请填写事件类型';

  @override
  String get eventMgmt_emitRegistered => '已注册类型';

  @override
  String get eventMgmt_emitPayload => '载荷 JSON';

  @override
  String get eventMgmt_emitPayloadMustBeObject => '顶层必须是 JSON 对象';

  @override
  String get eventMgmt_emitCorrelation => '关联 ID（可选）';

  @override
  String get eventMgmt_emitChannel => '频道 ID（可选）';

  @override
  String get eventMgmt_emitSend => '发送事件';

  @override
  String eventMgmt_emitSuccess(int seq) {
    return '已发送 · seq $seq';
  }

  @override
  String eventMgmt_emitDeduplicated(String id) {
    return '已去重，复用事件 $id';
  }

  @override
  String eventMgmt_emitFailed(String error) {
    return '发送失败：$error';
  }

  @override
  String eventMgmt_emitInvalidJson(String error) {
    return '载荷不是合法 JSON 对象：$error';
  }

  @override
  String eventMgmt_emitTypePrefix(String agentId) {
    return '类型必须以 agent.$agentId. 开头';
  }

  @override
  String get eventMgmt_recentEmpty => '本次运行还没有事件';

  @override
  String eventMgmt_recentCount(int count) {
    return '最近 $count 条';
  }

  @override
  String get eventMgmt_recentSource => '来源';

  @override
  String get eventMgmt_payloadExpand => '展开';

  @override
  String get eventMgmt_payloadCollapse => '收起';

  @override
  String get chat_forkSession => '分叉';

  @override
  String get chat_forkingSession => '正在分叉会话…';

  @override
  String chat_forkSessionFailed(String error) {
    return '分叉会话失败：$error';
  }

  @override
  String get chat_copySessionTo => '复制到';

  @override
  String get chat_copySessionToTitle => '复制到 Agent';

  @override
  String get chat_copyingSession => '正在复制会话…';

  @override
  String chat_copySessionFailed(String error) {
    return '复制会话失败：$error';
  }

  @override
  String get modelType_sectionLabel => '模型类型';

  @override
  String get modelType_sectionHint => '选择此模型支持的能力类型（可多选）';

  @override
  String get modelType_text => '文本';

  @override
  String get modelType_imageUnderstanding => '图片理解';

  @override
  String get modelType_audioUnderstanding => '语音理解';

  @override
  String get modelType_videoUnderstanding => '视频理解';

  @override
  String get modelType_imageGeneration => '图片生成';

  @override
  String get modelType_tts => '语音合成';

  @override
  String get modelType_videoGeneration => '视频生成';

  @override
  String get common_required => '必填';

  @override
  String get addAgent_modelRequired => '请选择模型';

  @override
  String get addAgent_noModels => '未配置模型，请先在设置中添加模型';

  @override
  String get toolModel_goToManagement => '前往模型管理';

  @override
  String get ollama_testConnection => '测试连接';

  @override
  String get ollama_testConnectionSuccess => 'Ollama 连接成功';

  @override
  String ollama_testConnectionFailed(String error) {
    return 'Ollama 连接失败: $error';
  }

  @override
  String get agent_allowExternalAccess => '分享给配对设备';

  @override
  String get agent_allowExternalAccessDesc => '开启后，已配对的设备可在会话列表中看到并与该 agent 对话';

  @override
  String get agent_allowPeerSoulEdit => '允许配对设备修改 Soul';

  @override
  String get agent_allowPeerSoulEditDesc =>
      '开启后，已分享该 agent 的配对设备可远程读取并修改其 Soul';

  @override
  String get agent_allowPeerMemoryEdit => '允许配对设备修改记忆';

  @override
  String get agent_allowPeerMemoryEditDesc =>
      '开启后，已分享该 agent 的配对设备可远程查看并增删其结构化记忆';

  @override
  String get agent_memoryReadOnlyPeer => '配对设备仅可查看记忆（未开放编辑）';

  @override
  String get agent_externalAccessPeerEnabled =>
      '已开启：已配对的设备可在会话列表中看到并与该 agent 对话';

  @override
  String get agent_externalAccessDisabled => '未分享给配对设备';

  @override
  String get she_pinned_label => '置顶';

  @override
  String get she_name => '惜宝';

  @override
  String get she_bio => '主人的专属灵宠';

  @override
  String get settings_userProfile => '个人档案';

  @override
  String get settings_userProfileSub => '管理你的个人信息';

  @override
  String get settings_agentMemories => 'Agent 记忆';

  @override
  String get settings_agentMemoriesSub => '查看和管理每个 Agent 的记忆';

  @override
  String get memory_title => '记忆';

  @override
  String get memory_add => '添加笔记';

  @override
  String get memory_structured => '结构化视图';

  @override
  String get memory_timeline => '时间线';

  @override
  String get memory_export => '导出';

  @override
  String get memory_json => 'JSON';

  @override
  String get memory_markdown => 'Markdown';

  @override
  String get memory_clearAll => '清除全部';

  @override
  String get memory_delete => '删除';

  @override
  String get memory_noMemories => '暂无记忆';

  @override
  String get memory_addNoteHint => '添加笔记以保存记忆';

  @override
  String get memory_view => '查看';

  @override
  String get memory_noAgents => '没有可用的 Agent';

  @override
  String get memory_addAgents => '添加 Agent 以管理其记忆';

  @override
  String get memory_created => '创建于';

  @override
  String get memory_updated => '更新于';

  @override
  String get profile_personalTitle => '个人档案';

  @override
  String get profile_coreInfo => '核心信息';

  @override
  String get profile_extendedInfo => '附加信息';

  @override
  String get profile_customAttrs => '自定义属性';

  @override
  String get profile_add => '添加';

  @override
  String get profile_reset => '重置全部';

  @override
  String get profile_nameField => '姓名';

  @override
  String get profile_ageField => '年龄';

  @override
  String get profile_genderField => '性别';

  @override
  String get profile_occupationField => '职业';

  @override
  String get profile_cityField => '城市';

  @override
  String get profile_interestsField => '兴趣爱好';

  @override
  String get profile_interestsHint => '用逗号分隔';

  @override
  String get profile_valuesField => '价值观';

  @override
  String get profile_valuesHint => '对你最重要的是什么';

  @override
  String get profile_goalsField => '目标和需求';

  @override
  String get profile_goalsHint => '你的愿景和抱负';

  @override
  String get profile_communicationStyleField => '沟通风格';

  @override
  String get profile_communicationStyleHint => '你偏好的沟通方式';

  @override
  String get profile_workStyleField => '工作风格';

  @override
  String get profile_workStyleHint => '你的工作习惯和偏好';

  @override
  String get profile_lifeStageField => '人生阶段';

  @override
  String get profile_lifeStageHint => '如：学生、职场人士、退休人员';

  @override
  String get profile_importantPeopleField => '重要的人';

  @override
  String get profile_importantPeopleHint => '家人、朋友、导师';

  @override
  String get profile_healthField => '健康状况';

  @override
  String get profile_healthHint => '健康问题、过敏情况';

  @override
  String get profile_languageField => '语言偏好';

  @override
  String get profile_languageHint => '如：中文、English、日本語';

  @override
  String get profile_timezoneField => '时区';

  @override
  String get profile_timezoneHint => '如：CST、PST、UTC+8';

  @override
  String get profile_notesField => '其他备注';

  @override
  String get profile_notesHint => '其他任何补充信息';

  @override
  String get profile_addCustomTitle => '添加自定义属性';

  @override
  String get profile_attributeName => '属性名称';

  @override
  String get profile_attributeNameHint => '如：宠物名、最喜欢的食物';

  @override
  String get profile_attributeValue => '值';

  @override
  String get profile_attributeValueHint => '输入属性值';

  @override
  String get profile_removeAttrTitle => '删除属性';

  @override
  String profile_removeAttrContent(String name) {
    return '删除「$name」？';
  }

  @override
  String get profile_customLabel => '自定义';

  @override
  String get profile_noCustomAttrs => '暂无自定义属性，点击「添加」创建';

  @override
  String get profile_resetTitle => '重置档案';

  @override
  String get profile_resetContent => '这将清除所有个人信息，此操作不可撤销。';

  @override
  String get profile_saved => '档案已保存';

  @override
  String profile_saveFailed(String error) {
    return '保存出错: $error';
  }

  @override
  String get profile_loadFailed => '加载档案失败';

  @override
  String get profile_resetSuccess => '档案已重置';

  @override
  String get profile_resetFailed => '重置档案失败';

  @override
  String get profile_nameEmpty => '属性名称不能为空';

  @override
  String profile_nameReserved(String name) {
    return '「$name」是保留字段名';
  }

  @override
  String profile_nameDuplicate(String name) {
    return '「$name」已存在';
  }

  @override
  String get profile_nameStartWithUnderscore => '名称不能以下划线开头';

  @override
  String get profile_nameInvalidChars => '只允许使用字母、数字和下划线';

  @override
  String get profile_nameTooLong => '名称过长（最多 50 个字符）';

  @override
  String get profile_loadingProfile => '正在加载档案...';

  @override
  String get scheduledTasks_title => '定时任务';

  @override
  String get scheduledTasks_description => '管理自动执行的定时任务';

  @override
  String get scheduledTasks_noTasks => '还没有定时任务';

  @override
  String get scheduledTasks_noTasksHint => '创建一个新任务来开始';

  @override
  String get scheduledTasks_createTask => '创建任务';

  @override
  String get scheduledTasks_editTask => '编辑任务';

  @override
  String get scheduledTasks_deleteTask => '删除任务';

  @override
  String get scheduledTasks_activateTask => '启用';

  @override
  String get scheduledTasks_pauseTask => '暂停';

  @override
  String get scheduledTasks_executeNow => '立即执行';

  @override
  String get scheduledTasks_form_title => '任务详情';

  @override
  String get scheduledTasks_form_description => '描述';

  @override
  String get scheduledTasks_form_descriptionHint => '这个任务的用途是什么？';

  @override
  String get scheduledTasks_form_instruction => '指令';

  @override
  String get scheduledTasks_form_instructionHint => '输入任务指令或提示';

  @override
  String get scheduledTasks_form_selectAgent => '选择智能体';

  @override
  String get scheduledTasks_form_scheduleType => '计划类型';

  @override
  String get scheduledTasks_form_schedulePattern => '时间安排';

  @override
  String get scheduledTasks_form_schedulePatternHint =>
      'Cron: 0 9 * * * 或 Duration: PT5M';

  @override
  String get scheduledTasks_form_optional => '可选';

  @override
  String get scheduledTasks_form_selectChannel => '选择频道（可选）';

  @override
  String get scheduledTasks_scheduleType_cron => 'Cron 表达式';

  @override
  String get scheduledTasks_scheduleType_interval => '间隔时长';

  @override
  String get scheduledTasks_scheduleType_once => '一次性';

  @override
  String get scheduledTasks_cronExamples => 'Cron 示例';

  @override
  String get scheduledTasks_cronExample_daily => '每天早上 9 点: 0 9 * * *';

  @override
  String get scheduledTasks_cronExample_hourly => '每小时: 0 * * * *';

  @override
  String get scheduledTasks_cronExample_weekdays => '工作日早上 9 点: 0 9 * * 1-5';

  @override
  String get scheduledTasks_cronExample_everyMinute => '每分钟: * * * * *';

  @override
  String get scheduledTasks_intervalExamples => '时长示例';

  @override
  String get scheduledTasks_intervalExample_5min => '每 5 分钟: PT5M';

  @override
  String get scheduledTasks_intervalExample_1hour => '每 1 小时: PT1H';

  @override
  String get scheduledTasks_intervalExample_30min => '每 30 分钟: PT30M';

  @override
  String get scheduledTasks_status_pending => '待处理';

  @override
  String get scheduledTasks_status_active => '活跃';

  @override
  String get scheduledTasks_status_paused => '已暂停';

  @override
  String get scheduledTasks_status_completed => '已完成';

  @override
  String get scheduledTasks_status_failed => '失败';

  @override
  String scheduledTasks_nextRun(String time) {
    return '下次运行: $time';
  }

  @override
  String scheduledTasks_lastRun(String time) {
    return '最后运行: $time';
  }

  @override
  String scheduledTasks_executionCount(String count) {
    return '执行次数: $count';
  }

  @override
  String scheduledTasks_failureCount(String count) {
    return '失败次数: $count';
  }

  @override
  String get scheduledTasks_noLastError => '无错误';

  @override
  String scheduledTasks_lastError(String error) {
    return '最后错误: $error';
  }

  @override
  String get scheduledTasks_confirmDelete => '删除任务？';

  @override
  String scheduledTasks_confirmDeleteMsg(String name) {
    return '确定要删除「$name」吗？此操作无法撤销。';
  }

  @override
  String get scheduledTasks_confirmPause => '暂停任务？';

  @override
  String get scheduledTasks_confirmPauseMsg => '任务将停止执行。您可以稍后恢复。';

  @override
  String get scheduledTasks_invalidSchedule => '无效的时间安排';

  @override
  String get scheduledTasks_invalidScheduleMsg => '请检查您的 cron 表达式或时长格式';

  @override
  String get scheduledTasks_missingInstruction => '指令不能为空';

  @override
  String get scheduledTasks_missingAgent => '请选择一个智能体';

  @override
  String get scheduledTasks_createSuccess => '任务创建成功';

  @override
  String get scheduledTasks_updateSuccess => '任务更新成功';

  @override
  String get scheduledTasks_deleteSuccess => '任务删除成功';

  @override
  String get scheduledTasks_activateSuccess => '任务已启用';

  @override
  String get scheduledTasks_pauseSuccess => '任务已暂停';

  @override
  String get scheduledTasks_executeNowSuccess => '任务执行已开始';

  @override
  String get scheduledTasks_filterByAgent => '按智能体筛选';

  @override
  String get scheduledTasks_filterAll => '全部';

  @override
  String scheduledTasks_createError(String error) {
    return '创建任务失败: $error';
  }

  @override
  String scheduledTasks_updateError(String error) {
    return '更新任务失败: $error';
  }

  @override
  String scheduledTasks_deleteError(String error) {
    return '删除任务失败: $error';
  }

  @override
  String scheduledTasks_activateError(String error) {
    return '启用任务失败: $error';
  }

  @override
  String get scheduledTasks_targetAgent => 'Agent 任务';

  @override
  String get scheduledTasks_targetGroup => '群任务';

  @override
  String get scheduledTasks_form_optionalChannel => '指定频道（可选）';

  @override
  String get scheduledTasks_form_selectGroupChannel => '选择群频道';

  @override
  String get scheduledTasks_form_selectGroup => '选择群';

  @override
  String get scheduledTasks_form_selectGroupAgents => '群内 Agent';

  @override
  String get scheduledTasks_form_selectMentions => '@提及的 Agent（可选）';

  @override
  String get scheduledTasks_missingChannel => '请选择频道';

  @override
  String get scheduledTasks_missingGroupAgents => '请至少选择一个 Agent';

  @override
  String get scheduledTasks_form_scheduleTypeLabel => '时间规则类型';

  @override
  String get scheduledTasks_form_scheduleType_interval => '间隔重复';

  @override
  String get scheduledTasks_form_scheduleType_cron => 'Cron 计划';

  @override
  String get scheduledTasks_form_scheduleType_once => '一次性';

  @override
  String get scheduledTasks_form_interval_value => '间隔数值';

  @override
  String get scheduledTasks_form_interval_unit_minutes => '分钟';

  @override
  String get scheduledTasks_form_interval_unit_hours => '小时';

  @override
  String get scheduledTasks_form_interval_unit_days => '天';

  @override
  String scheduledTasks_form_interval_preview(String value, String unit) {
    return '每 $value $unit执行一次';
  }

  @override
  String get scheduledTasks_form_preset_label => '快捷预设';

  @override
  String get scheduledTasks_form_preset_5min => '5分钟';

  @override
  String get scheduledTasks_form_preset_30min => '30分钟';

  @override
  String get scheduledTasks_form_preset_1h => '1小时';

  @override
  String get scheduledTasks_form_preset_6h => '6小时';

  @override
  String get scheduledTasks_form_preset_1d => '每天';

  @override
  String get scheduledTasks_form_cron_frequency => '执行频率';

  @override
  String get scheduledTasks_form_cron_freq_daily => '每天';

  @override
  String get scheduledTasks_form_cron_freq_weekly => '每周';

  @override
  String get scheduledTasks_form_cron_freq_monthly => '每月';

  @override
  String get scheduledTasks_form_cron_freq_custom => '自定义';

  @override
  String get scheduledTasks_form_cron_time => '执行时间';

  @override
  String get scheduledTasks_form_cron_weekdays => '执行星期';

  @override
  String get scheduledTasks_form_cron_monthdays => '执行日期';

  @override
  String get scheduledTasks_form_cron_advanced => '查看 Cron 表达式';

  @override
  String get scheduledTasks_form_cron_preview => '接下来的执行时间';

  @override
  String get scheduledTasks_form_cron_custom_hint => '分 时 日 月 周（如：0 9 * * 1-5）';

  @override
  String get scheduledTasks_form_cron_weekday_mon => '一';

  @override
  String get scheduledTasks_form_cron_weekday_tue => '二';

  @override
  String get scheduledTasks_form_cron_weekday_wed => '三';

  @override
  String get scheduledTasks_form_cron_weekday_thu => '四';

  @override
  String get scheduledTasks_form_cron_weekday_fri => '五';

  @override
  String get scheduledTasks_form_cron_weekday_sat => '六';

  @override
  String get scheduledTasks_form_cron_weekday_sun => '日';

  @override
  String get scheduledTasks_form_once_datetime => '执行时间';

  @override
  String get scheduledTasks_form_once_pickDate => '选择日期';

  @override
  String get scheduledTasks_form_once_pickTime => '选择时间';

  @override
  String get scheduledTasks_form_saveAndActivate => '保存并启用';

  @override
  String get scheduledTasks_form_scheduleSection => '时间规则';

  @override
  String get scheduledTasks_form_targetSection => '执行目标';

  @override
  String get scheduledTasks_form_contentSection => '任务内容';

  @override
  String get scheduledTasks_form_invalidInterval => '请输入有效的间隔数值（最小 1）';

  @override
  String get scheduledTasks_form_invalidCron => '请完善 Cron 规则配置';

  @override
  String get scheduledTasks_form_invalidOnce => '请选择一个未来的执行时间';

  @override
  String get scheduledTasks_form_oncePastError => '执行时间必须在当前时间之后';

  @override
  String get scheduledTasks_form_agentConversation => '指定会话';

  @override
  String get scheduledTasks_form_agentConversationHint => '选择该智能体的会话（默认当前激活会话）';

  @override
  String get scheduledTasks_form_agentNoConversation => '该智能体暂无会话记录';

  @override
  String get peerPairing_title => '配对设备';

  @override
  String get peerPairing_tabConnect => '我连它';

  @override
  String get peerPairing_tabBeConnected => '它连我';

  @override
  String get peerPairing_copyLink => '复制配对链接';

  @override
  String get peerPairing_linkCopied => '配对链接已复制';

  @override
  String get peerConnect_scanTitle => '扫码连接';

  @override
  String get peerConnect_scanSubtitle => '扫描对方设备上的配对二维码';

  @override
  String get peerConnect_scanDesktopHint => '桌面端没有摄像头，请用手机扫码，或改用下面的方式';

  @override
  String get peerConnect_pasteTitle => '粘贴链接或 Hub 地址';

  @override
  String get peerConnect_pasteSubtitle =>
      '对方 App 或 shepaw pair 打印的配对链接，也可填 Hub 地址';

  @override
  String get peerConnect_guideTitle => '对方电脑还没有 Shepaw Hub？';

  @override
  String get peerConnect_guideAction => '查看启动方法';

  @override
  String get peerManual_title => '输入配对信息';

  @override
  String get peerManual_desc => '粘贴对方「我的二维码」或 shepaw pair 打印的配对链接，也可以填 Hub 地址。';

  @override
  String get peerManual_inputHint => 'shepaw://peer?... 或 192.168.1.5:4000';

  @override
  String get peerManual_paste => '粘贴';

  @override
  String get peerManual_submit => '发起配对';

  @override
  String get peerManual_guideHint => '在对方电脑上执行这些命令，然后扫描终端里的二维码，或把打印出的配对链接贴回来。';

  @override
  String get peerManual_recognizedLink => '配对链接';

  @override
  String get peerManual_recognizedHub => 'Hub 地址';

  @override
  String get peerManual_emptyError => '请粘贴配对链接或填写 Hub 地址';

  @override
  String get peerManual_invalidError =>
      '无法识别。请粘贴完整配对链接（shepaw://peer?...），或填写 Hub 地址（如 192.168.1.5:4000）';

  @override
  String get peerManual_connecting => '正在连接...';

  @override
  String get peerManual_waitingConfirm => '等待对方确认...';

  @override
  String get peerManual_success => '配对成功!';

  @override
  String get peerManual_rejected => '对方拒绝了配对请求';

  @override
  String get peerManual_timeout => '配对超时，请重试';

  @override
  String peerManual_failed(String error) {
    return '配对失败: $error';
  }

  @override
  String get peerManual_confirmTitle => '确认配对对象';

  @override
  String peerManual_targetName(String name) {
    return '设备名称：$name';
  }

  @override
  String get peerManual_targetNameUnknown => '对方未提供名称';

  @override
  String get peerManual_targetNameUnverified => '名称由对方自填，未经校验；请以指纹为准';

  @override
  String peerManual_fingerprint(String fingerprint) {
    return '指纹：$fingerprint';
  }

  @override
  String peerManual_viaLocal(String endpoint) {
    return '内网直连：$endpoint';
  }

  @override
  String peerManual_viaChannel(String endpoint) {
    return '外网中继：$endpoint';
  }

  @override
  String get peerManual_confirmConnect => '确认并配对';

  @override
  String get peerManual_cancel => '取消';

  @override
  String get peerRole_initiatorShort => '我发起';

  @override
  String get peerRole_responderShort => '对方发起';

  @override
  String get peerRole_initiatorDesc => '本机扫码发起连接';

  @override
  String get peerRole_responderDesc => '对方扫码发起连接';

  @override
  String get peerChat_emptyMessages => '暂无消息\n发送第一条消息开始对话';

  @override
  String peerChat_searchInConversation(String peerName) {
    return '搜索与 $peerName 的聊天记录';
  }

  @override
  String get peerChat_hintOnline => '输入消息...';

  @override
  String get peerChat_hintOffline => '离线 · 消息将在连接后发送';

  @override
  String get peerChat_statusOnlinePrefix => '在线 · ';

  @override
  String get peerChat_e2eEncryption => '端到端加密';

  @override
  String get peerChat_statusOnline => '在线 · 端到端加密';

  @override
  String get peerChat_statusConnecting => '连接中...';

  @override
  String get peerChat_statusOffline => '离线';

  @override
  String get peerChat_agentList => '共享 Agent';

  @override
  String peerChat_tabFromPeerCount(int count) {
    return '对方分享 ($count)';
  }

  @override
  String peerChat_tabSharedByMeCount(int count) {
    return '我分享的 ($count)';
  }

  @override
  String peerChat_yesterday(String time) {
    return '昨天 $time';
  }

  @override
  String get peerSettings_title => '设备设置';

  @override
  String get peerSettings_online => '在线';

  @override
  String get peerSettings_offline => '离线';

  @override
  String get peerSettings_sectionBasic => '基本信息';

  @override
  String get peerSettings_aliasName => '备注名称';

  @override
  String get peerSettings_fingerprint => '设备指纹';

  @override
  String get peerSettings_pairedAt => '配对时间';

  @override
  String get peerSettings_connectionInitiator => '连接发起方';

  @override
  String get peerSettings_sectionConnection => '连接信息';

  @override
  String get peerSettings_localAddress => '内网地址';

  @override
  String get peerSettings_relayAddress => '外网中继';

  @override
  String get peerSettings_encryption => '加密方式';

  @override
  String get peerSettings_encryptionValue =>
      'Noise IK (X25519 + ChaCha20-Poly1305)';

  @override
  String get peerSettings_startChat => '发起对话';

  @override
  String get peerSettings_deletePairing => '删除配对';

  @override
  String get peerSettings_editAliasTitle => '修改备注名称';

  @override
  String get peerSettings_editAliasHint => '输入备注名称';

  @override
  String peerSettings_deleteFailed(String error) {
    return '删除配对失败: $error';
  }

  @override
  String peerSettings_deleteConfirm(String name) {
    return '确定要删除与 $name 的配对吗？\n所有消息记录也会被删除。';
  }

  @override
  String peerSettings_deleteHostConfirm(String name) {
    return '确定要删除与主机 $name 的配对吗？\n删除后这台主机上的 Agent、群聊和文件都将不可用，需要重新配对才能恢复。';
  }

  @override
  String peerSettings_deleteSelfConfirm(String name) {
    return '确定要删除本机（$name）在主机名单里的配对吗？\n删除后本 App 将无法再通过这台主机工作，需要重新配对。';
  }

  @override
  String get peerDevice_renameUnsupported => '当前主机不支持修改这台设备的备注';

  @override
  String get peerDevice_renameFailed => '修改备注失败，本机没有这台设备的配对记录';

  @override
  String get peerSettings_noShareableAgents => '暂无可分享的 Agent';

  @override
  String get peerSettings_enableExternalAccessHint =>
      '在 Agent 设置中开启「允许外部访问」后即可在此分享给该设备';

  @override
  String get peerSettings_shareAgentsTitle => '分享给此设备的 Agent';

  @override
  String peerSettings_shareAgentsTitleCount(int shared, int total) {
    return '分享给此设备的 Agent ($shared/$total)';
  }

  @override
  String get peerSettings_noPeerAgentsConnected => '这台 Hub 还没有 Agent';

  @override
  String get peerSettings_noPeerAgentsOffline => '设备离线，暂无可连接的 Agent';

  @override
  String get peerSettings_peerEnableExternalHint => '在 Hub 上添加实例后，会经这条连接出现在这里';

  @override
  String get peerSettings_syncAgentsOnConnect => '连上后会同步这台 Hub 的 Agent';

  @override
  String get peerSettings_connectableAgentsTitle => '可连接的 Agent';

  @override
  String peerSettings_connectableAgentsTitleCount(int count) {
    return '可连接的 Agent ($count)';
  }

  @override
  String get peerSettings_sectionAgents => 'Agent 管理';

  @override
  String get peerSettings_sectionAbout => '关于此设备';

  @override
  String peerSettings_hiddenAgentCount(int count) {
    return '已在本 App 隐藏 $count 个';
  }

  @override
  String get peerSettings_showHiddenAgents => '显示';

  @override
  String get peerSettings_agentCacheOffline => '设备离线，显示的是本机缓存';

  @override
  String get peerSettings_engineOfflineHint => '设备离线，无法管理引擎';

  @override
  String get peerSettings_copied => '已复制';

  @override
  String get peerSettings_reconnect => '重新连接';

  @override
  String get peerSettings_agentVisibilityHint =>
      '只控制本 App 是否展示该 Agent，不会在远端 Hub 上停用或下线。';

  @override
  String get peerSettings_agentShowOnApp => '在本机显示';

  @override
  String get peerSettings_agentHiddenOnApp => '本机已隐藏';

  @override
  String get peerSettings_agentEnabled => '启用';

  @override
  String get peerSettings_agentDisabled => '已禁用';

  @override
  String get peerSettings_agentStart => '启动';

  @override
  String get peerSettings_agentStop => '停止';

  @override
  String get peerSettings_agentRunning => '运行中';

  @override
  String get peerSettings_agentStopped => '已停止';

  @override
  String get peerSettings_agentManageOffline => '设备离线，暂无已同步的 Agent';

  @override
  String get peerSettings_agentManageUnsupported => '这台设备不支持管理 Agent';

  @override
  String get peerSettings_agentOpTimeout => '操作超时，设备可能已离线';

  @override
  String get peerSettings_newAgent => '新建 Agent';

  @override
  String get peerSettings_newAgentTitle => '在这台设备上新建 Agent';

  @override
  String get peerSettings_engineLabel => '引擎';

  @override
  String get peerSettings_engineUnavailable => '未安装';

  @override
  String get peerSettings_noEnginesAvailable =>
      '这台设备上没有找到可用的引擎，请先安装一个（例如 Cursor 的 agent、Claude Code、Codex）';

  @override
  String get peerSettings_agentNameLabel => '名称';

  @override
  String get peerSettings_agentNameHint => '留空则使用引擎名';

  @override
  String get peerSettings_workspaceLabel => '工作目录';

  @override
  String get peerSettings_chooseWorkspace => '选择设备上的目录';

  @override
  String get peerSettings_create => '创建';

  @override
  String get peerSettings_removeAgent => '删除 Agent';

  @override
  String peerSettings_removeAgentConfirm(String name) {
    return '从这台设备上删除「$name」？引擎自己的会话记录不会被删除。';
  }

  @override
  String get peerSettings_noManagedAgents => '该设备上还没有 Agent';

  @override
  String peerSettings_agentOpFailed(String error) {
    return '操作失败：$error';
  }

  @override
  String get engineManagement_title => '引擎管理';

  @override
  String get engineManagement_entryHint => '查看引擎安装状态与占用';

  @override
  String get engineManagement_offline => '设备离线，暂时读不到引擎状态';

  @override
  String get engineManagement_nodeOffline => '工作节点离线';

  @override
  String get engineManagement_unsupported => '主机版本不支持引擎管理';

  @override
  String get engineManagement_empty => '这台设备上还没有引擎';

  @override
  String get engineManagement_availableEngines => '可用引擎';

  @override
  String get engineManagement_connections => '连接';

  @override
  String get engineManagement_activeConversations => '对话中';

  @override
  String get engineManagement_queued => '排队';

  @override
  String get engineManagement_queuedConversations => '排队对话';

  @override
  String engineManagement_perEngine(
    int instances,
    int connections,
    int active,
    int queued,
  ) {
    return '$instances 个实例 · $connections 个连接 · $active 个对话 · $queued 排队';
  }

  @override
  String get engineManagement_instances => '实例';

  @override
  String engineManagement_instanceUsage(
    int connections,
    int active,
    int queued,
  ) {
    return '$connections 个连接 · $active 个对话中 · $queued 排队';
  }

  @override
  String get engineManagement_sessions => '会话';

  @override
  String get engineManagement_noSessions => '暂无会话';

  @override
  String get engineManagement_running => '运行中';

  @override
  String get engineManagement_idle => '空闲';

  @override
  String get engineManagement_killInstance => '杀掉进程';

  @override
  String engineManagement_killInstanceConfirm(String name) {
    return '杀掉「$name」的全部引擎进程？正在跑的对话会立刻结束。';
  }

  @override
  String get engineManagement_killSession => '结束对话';

  @override
  String get engineManagement_killSessionConfirm =>
      '结束这段对话？正在跑的回合会立刻结束，排队中的消息会被清掉。';

  @override
  String engineManagement_killFailed(String error) {
    return '操作失败：$error';
  }

  @override
  String get engineManagement_configure => '配置引擎';

  @override
  String engineManagement_updatedAt(String time) {
    return '扫描于 $time';
  }

  @override
  String get engineManagement_loadFailed => '引擎状态读取失败';

  @override
  String get engineManagement_refresh => '刷新';

  @override
  String get peerList_connected => '已连接';

  @override
  String get peerList_connectedE2e => '已连接 (端到端加密)';

  @override
  String get peerList_disconnected => '未连接';

  @override
  String get common_done => '完成';

  @override
  String get common_more => '更多';

  @override
  String get common_back => '返回';

  @override
  String get common_connect => '连接';

  @override
  String get common_submit => '提交';

  @override
  String get common_next => '下一步';

  @override
  String get common_allow => '允许';

  @override
  String get common_processing => '处理中...';

  @override
  String get common_fetching => '获取中...';

  @override
  String get common_selectAll => '全选';

  @override
  String get common_openSettings => '打开设置';

  @override
  String get common_sync => '同步';

  @override
  String get common_busy => '忙碌';

  @override
  String get common_enter => '进入';

  @override
  String common_daysAgo(int count) {
    return '$count 天前';
  }

  @override
  String common_minutesAgo(int count) {
    return '$count 分钟前';
  }

  @override
  String common_hoursAgo(int count) {
    return '$count 小时前';
  }

  @override
  String get toolModel_needOpenRouterKey => '请先填写 OpenRouter API Key';

  @override
  String get toolModel_selectOpenRouter => '选择 OpenRouter 模型';

  @override
  String get toolModel_fetchOpenRouterFailed => '获取 OpenRouter 模型失败';

  @override
  String get toolModel_needOllamaBase => '请先填写 Ollama API Base 地址';

  @override
  String get toolModel_ollamaNoModels =>
      'Ollama 中暂无已安装的模型，请先运行 ollama pull <model>';

  @override
  String get toolModel_selectOllama => '选择 Ollama 本地模型';

  @override
  String get toolModel_fetchOllamaFailed => '获取 Ollama 模型失败';

  @override
  String get toolModel_fetchOllamaList => '获取 Ollama 本地模型列表';

  @override
  String get toolModel_fetchOpenRouterList => '获取 OpenRouter 模型列表';

  @override
  String get toolModel_needProviderBase => '请先填写 API Base 地址';

  @override
  String toolModel_needProviderKey(String provider) {
    return '请先填写 $provider API Key';
  }

  @override
  String toolModel_selectProviderModel(String provider) {
    return '选择 $provider 模型';
  }

  @override
  String toolModel_fetchProviderList(String provider) {
    return '获取 $provider 模型列表';
  }

  @override
  String toolModel_providerNoModels(String provider) {
    return '$provider 未返回可用模型';
  }

  @override
  String toolModel_catalogAvailable(int count) {
    return '发现 $count 个可用模型';
  }

  @override
  String get toolModel_catalogEmpty => '官方模型目录暂无可用模型';

  @override
  String get toolModel_catalogImportSuccess => '已从官方目录导入';

  @override
  String get toolModel_catalogTitle => '官方模型目录';

  @override
  String get toolModel_enterApiKey => '请填入你的 API Key';

  @override
  String get toolModel_importFromCatalog => '从官方目录导入';

  @override
  String get toolModel_noApiKeyTag => '无需Key';

  @override
  String get toolModel_selectCatalogModel => '选择官方目录模型';

  @override
  String get toolModel_searchHint => '搜索模型名称或 ID...';

  @override
  String get toolModel_noMatch => '无匹配模型';

  @override
  String toolModel_fetchFailed(String error) {
    return '获取模型失败: $error';
  }

  @override
  String toolModel_filteredCount(int filtered, int total) {
    return '$filtered / $total 个模型';
  }

  @override
  String get remoteAgent_title => '远端助手';

  @override
  String get remoteAgent_checkingHealth => '正在检查 Agent 健康状态...';

  @override
  String remoteAgent_healthDone(int online, int total) {
    return '健康检查完成，在线: $online/$total';
  }

  @override
  String remoteAgent_healthFailed(String error) {
    return '健康检查失败: $error';
  }

  @override
  String remoteAgent_deleteConfirm(String name) {
    return '确定要删除助手 $name 吗？\n\n删除后，远端助手将无法再使用此 Token 连接。';
  }

  @override
  String get remoteAgent_checkHealth => '检查健康状态';

  @override
  String get remoteAgent_add => '添加助手';

  @override
  String get remoteAgent_empty => '还没有远端助手';

  @override
  String get remoteAgent_emptyHint => '点击下方按钮添加第一个助手';

  @override
  String get remoteAgent_viewToken => '查看 Token';

  @override
  String remoteAgent_loadFailed(String error) {
    return '加载失败: $error';
  }

  @override
  String remoteAgent_deleted(String name) {
    return '已删除 $name';
  }

  @override
  String remoteAgent_deleteFailed(String error) {
    return '删除失败: $error';
  }

  @override
  String remoteAgent_lastActive(String time) {
    return '最后活跃: $time';
  }

  @override
  String get workflow_detailTitle => '工作流详情';

  @override
  String get workflow_notFound => '工作流不存在';

  @override
  String get workflow_approvalSubmitted => '审批已提交，请返回群聊继续工作流';

  @override
  String workflow_approvalFailed(String error) {
    return '审批提交失败: $error';
  }

  @override
  String get workflow_triggerMessage => '触发消息';

  @override
  String get workflow_returnToChatForApproval => '请返回群聊消息中完成审批';

  @override
  String get workflow_lowRiskOp => '低风险操作';

  @override
  String get workflow_execSummary => '执行摘要';

  @override
  String get workflow_noSteps => '暂无步骤信息';

  @override
  String get workflow_execStages => '执行阶段';

  @override
  String get workflow_timeInfo => '时间信息';

  @override
  String get workflow_startTime => '开始时间';

  @override
  String get workflow_endTime => '完成时间';

  @override
  String get workflow_totalDuration => '总耗时';

  @override
  String workflow_stepsCompleted(int done, int total) {
    return '$done/$total 步骤完成';
  }

  @override
  String workflow_stepsCompletedSlash(int done, int total) {
    return '$done / $total 步骤完成';
  }

  @override
  String workflow_runningFor(String duration) {
    return '已运行 $duration';
  }

  @override
  String workflow_totalDurationValue(String duration) {
    return '总耗时 $duration';
  }

  @override
  String workflow_waitingToolApproval(String agentName) {
    return '等待 @$agentName 工具审批';
  }

  @override
  String workflow_stageN(int n) {
    return '阶段 $n';
  }

  @override
  String get workflow_inProgressBanner => '工作流进行中，点击查看进度与审批';

  @override
  String workflow_waitingApprovalSteps(int total) {
    return '等待审批 · $total 步骤';
  }

  @override
  String get workflow_allDone => '全部完成';

  @override
  String get workflow_execFailed => '执行失败';

  @override
  String get workflow_needToolConfirm => '需要确认工具操作';

  @override
  String get workflow_waitingToolApprovalShort => '等待工具审批';

  @override
  String get workflow_viewRelatedMessage => '查看相关消息';

  @override
  String get workflow_goReview => '去审核';

  @override
  String get approval_goReview => '去审核';

  @override
  String get approval_waitingReview => '等待审核';

  @override
  String get approval_needsReviewTitle => '需要你审核';

  @override
  String get approval_needsPlanReview => '工作流计划等待你批准';

  @override
  String get approval_needsActionReview => '操作等待你确认';

  @override
  String get approval_kindPlan => '计划';

  @override
  String get approval_kindAction => '操作';

  @override
  String approval_bannerTitle(String agentName, String kind) {
    return '$agentName 等待审核（$kind）';
  }

  @override
  String approval_morePending(int count) {
    return '还有 $count 条待审';
  }

  @override
  String get approval_dismissReminder => '忽略';

  @override
  String get workflow_approveExec => '批准执行';

  @override
  String get workflow_revisionComment => '修改意见';

  @override
  String get workflow_revisionHint => '请描述你的修改意见...';

  @override
  String get workflow_waitingToolTap => '等待工具审批 · 点击查看';

  @override
  String workflow_stagesSteps(int stages, int steps) {
    return '$stages 阶段 · $steps 步骤';
  }

  @override
  String workflow_completedOf(int done, int total) {
    return '$done/$total 完成';
  }

  @override
  String workflow_groupTitle(String name) {
    return '$name - 工作流';
  }

  @override
  String get workflow_empty => '暂无工作流记录';

  @override
  String get workflow_emptyHint => '工作流计划获批并执行后，记录会显示在此处';

  @override
  String group_task_listTitle(String name) {
    return '$name - 任务';
  }

  @override
  String get group_task_empty => '还没有任务';

  @override
  String get group_task_emptyHint => '在群里提出一个目标后，任务会显示在这里';

  @override
  String get group_task_detailTitle => '任务详情';

  @override
  String get group_task_notFound => '任务不存在';

  @override
  String get group_task_requirement => '需求';

  @override
  String get group_task_plan => '计划';

  @override
  String get group_task_results => '成员结果';

  @override
  String get group_task_archive => '卷宗';

  @override
  String get group_task_workflows => '工作流';

  @override
  String get group_task_noWorkflows => '这个任务还没有走工作流';

  @override
  String get group_task_orphanWorkflows => '未归入任务的工作流';

  @override
  String group_task_workflowCount(int count) {
    return '$count 个工作流';
  }

  @override
  String get group_task_artifacts => '产物';

  @override
  String get group_task_acceptance => '验收标准';

  @override
  String get group_task_constraints => '约束';

  @override
  String get group_task_archiveHint => '卷宗是执行结束后的派生快照，不是任务的主数据';

  @override
  String group_task_planStep(int step) {
    return '步骤 $step';
  }

  @override
  String group_task_memberRound(int round) {
    return '第 $round 轮';
  }

  @override
  String get group_task_planConcurrent => '并行';

  @override
  String get group_task_planSequential => '串行';

  @override
  String get group_task_memberFailed => '失败';

  @override
  String get group_task_memberStalled => '停滞';

  @override
  String get group_taskStateClarifying => '澄清中';

  @override
  String get group_taskStatePlanned => '已规划';

  @override
  String get group_taskStateExecuting => '执行中';

  @override
  String get group_taskStateSummarizing => '汇总中';

  @override
  String get group_taskStateDone => '已完成';

  @override
  String get group_taskStatePaused => '已暂停';

  @override
  String get group_taskStateFailed => '失败';

  @override
  String get workflow_statusPendingApproval => '待审批';

  @override
  String get workflow_statusRunning => '运行中';

  @override
  String get workflow_statusCompleted => '已完成';

  @override
  String get workflow_statusFailed => '失败';

  @override
  String get workflow_statusCancelled => '已取消';

  @override
  String get workflow_stepPending => '待执行';

  @override
  String get workflow_stepRunning => '执行中';

  @override
  String get workflow_stepCompleted => '已完成';

  @override
  String get workflow_stepFailed => '失败';

  @override
  String get workflow_stepSkipped => '已跳过';

  @override
  String chat_syncedRemoteSessions(int count) {
    return '已同步 $count 个远端会话';
  }

  @override
  String get chat_syncRemoteSessionsTitle => '同步远端会话';

  @override
  String chat_syncRemoteSessionsBody(String agentName, int count) {
    return '在 $agentName 上发现 $count 个尚未同步的远端会话。\n\n是否同步到本地？同步后可在会话列表中查看并继续这些会话，本地会话将与远端保持一致。\n\n此选择会记住，之后可在 Agent 设置中修改。';
  }

  @override
  String get chat_doNotSync => '不同步';

  @override
  String get chat_sheNoModel => 'She 还没有配置 AI 模型';

  @override
  String get chat_sheNoModelTapSettings => '点击这里前往设置，为 She 选择一个 LLM 模型';

  @override
  String get chat_sheTagline => '你的专属灵宠，会越来越懂你';

  @override
  String get chat_sheConfigModelCta => '配置 AI 模型，开始对话';

  @override
  String get chat_sheNeedModelHint => 'She 使用本地 LLM 运行，请先在设置中\n为她选择一个 AI 模型';

  @override
  String get chat_syncingRemote => '同步远端…';

  @override
  String get chat_toolPendingInPanel => '工具操作待确认：请在下方工作流面板中批准或拒绝';

  @override
  String get agentToken_createdSuccess => '助手创建成功';

  @override
  String get agentToken_nextSteps => '下一步';

  @override
  String get agentToken_step1 => '复制上方的 Token';

  @override
  String get agentToken_step2 => '在远端助手的配置中粘贴 Token';

  @override
  String get agentToken_step3 => '启动远端助手，等待连接';

  @override
  String get agentToken_step4 => '连接成功后，助手将显示为在线状态';

  @override
  String get agentToken_keepSafe => '请妥善保管 Token，不要泄露给他人';

  @override
  String get channel_loadFailed => '加载频道列表失败';

  @override
  String get channel_management => '频道管理';

  @override
  String get channel_create => '创建频道';

  @override
  String get channel_empty => '暂无频道';

  @override
  String get channel_emptyHint => '点击下方按钮创建您的第一个频道';

  @override
  String get channel_knotBridge => 'Knot 桥接';

  @override
  String get channel_open => '打开频道';

  @override
  String get channel_knotRemoved => 'Knot 桥接功能已移除，请使用远端助手功能';

  @override
  String get channel_name => '频道名称';

  @override
  String get channel_nameHint => '输入频道名称';

  @override
  String get channel_descOptional => '频道描述（可选）';

  @override
  String get channel_descHint => '输入频道描述';

  @override
  String get channel_nameRequired => '请输入频道名称';

  @override
  String channel_createdSuccess(String name) {
    return '频道 $name 创建成功';
  }

  @override
  String get channel_createFailed => '创建频道失败';

  @override
  String channel_loaded(int count) {
    return '加载了 $count 个频道';
  }

  @override
  String channel_opening(String name) {
    return '打开频道: $name';
  }

  @override
  String channel_createdLog(String name) {
    return '成功创建频道: $name';
  }

  @override
  String get login_backingUp => '正在安全备份数据...';

  @override
  String get agentList_loadFailed => '加载 Agent 列表失败';

  @override
  String agentList_deleteConfirm(String name) {
    return '确定要删除 Agent $name 吗？';
  }

  @override
  String get agentList_deleteFailed => '删除 Agent 失败';

  @override
  String get agentList_title => 'Agent 管理';

  @override
  String get agentList_emptyHint => '点击下方按钮添加您的第一个 Agent';

  @override
  String get agentList_selectType => '选择 Agent 类型';

  @override
  String get agentList_typeOpenClaw => '通过 ACP 协议连接 OpenClaw Gateway';

  @override
  String get agentList_typeA2a => '支持 A2A 协议的通用 Agent';

  @override
  String get agentList_typeCustom => '自定义 Agent';

  @override
  String get agentList_typeCustomDesc => '手动配置的其他类型 Agent';

  @override
  String get agentList_createConversationFailed => '创建对话失败';

  @override
  String agentList_createConversationFailedDetail(String error) {
    return '创建对话失败: $error';
  }

  @override
  String agentList_loaded(int count) {
    return '加载了 $count 个 Agent';
  }

  @override
  String agentList_typeLabel(String type) {
    return '类型: $type';
  }

  @override
  String agentList_conversationWith(String name) {
    return '与 $name 的对话';
  }

  @override
  String agentList_dmCreated(String name, String id) {
    return '创建了与 $name 的 DM 频道: $id';
  }

  @override
  String agentList_conversationCreated(String name) {
    return '已创建与 $name 的对话';
  }

  @override
  String agentList_deleted(String name) {
    return '已删除 $name';
  }

  @override
  String get agentDetail_peerOffline => '配对设备未连接';

  @override
  String get agentDetail_soulChangedElsewhere => '已在其他设备修改';

  @override
  String get agentDetail_modelSwitchFailed => '切换模型失败';

  @override
  String get agentDetail_sessionSync => '同步客户端会话';

  @override
  String get agentDetail_sessionSyncHint =>
      '开或关都记在主机上，已登录的客户端看到的是同一个状态。开启后，这个 Agent 自己的官方终端和 IDE 会话会出现在会话列表里。ShePaw 自己的会话始终同步';

  @override
  String get agentDetail_sessionSyncFailed => '没能改主机上的同步开关';

  @override
  String get session_originIde => 'IDE';

  @override
  String get session_originCli => 'CLI';

  @override
  String get session_originExternal => '外部';

  @override
  String get agentDetail_refreshModels => '刷新模型列表';

  @override
  String get agentDetail_switchModelHint => '切换远端 agent 使用的 LLM 模型（作用于后续对话）';

  @override
  String get agentDetail_noModels => '暂无可用模型';

  @override
  String get agentDetail_modeSwitchFailed => '切换模式失败';

  @override
  String get agentDetail_noModes => '暂无可用模式';

  @override
  String agentDetail_fromSource(String name) {
    return '来自 $name';
  }

  @override
  String get agentPair_unsupportedPlatform =>
      '当前平台不支持扫码。请返回手动粘贴 URL + 填写配对码，或改用手机扫码。';

  @override
  String get agentPair_scanTitle => '扫描配对二维码';

  @override
  String get agentPair_torch => '手电筒';

  @override
  String get agentPair_scanHint => '对准主机上 `shepaw pair` 打印的二维码';

  @override
  String get agentPair_cameraDeniedTitle => '无法访问相机';

  @override
  String get agentPair_cameraDeniedBody =>
      '扫码配对需要相机权限。请到系统设置中允许 Shepaw 访问相机，或返回手动输入配对码。';

  @override
  String get agentPair_unsupportedShort => '当前平台暂不支持扫码';

  @override
  String agentPair_scanFailed(String error) {
    return '扫描失败：$error';
  }

  @override
  String agentPair_cameraInitFailed(String error) {
    return '相机初始化失败：$error';
  }

  @override
  String get addAgent_scannedHintPrefix => '已扫码：URL 与配对码已填入。点击';

  @override
  String get addAgent_scannedHintSuffix => '完成配对。';

  @override
  String get addAgent_missingFingerprint =>
      'URL 缺失指纹（`#fp=…`）。请使用 agent 终端启动时打印的完整 URL。';

  @override
  String get addAgent_devicePubkeyTitle => '本设备公钥（v2.1 授权凭证）';

  @override
  String get addAgent_loadingDeviceIdentity => '正在加载设备身份…';

  @override
  String get addAgent_fingerprintLabel => '指纹: ';

  @override
  String get addAgent_copyPubkey => '复制公钥';

  @override
  String get addAgent_pubkeyCopied => '公钥已复制到剪贴板';

  @override
  String get addAgent_runOnHost => '在 agent 主机上执行：';

  @override
  String get addAgent_myPhone => '我的手机';

  @override
  String get addAgent_agentFingerprintLabel => 'Agent 指纹: ';

  @override
  String get addAgent_verifyFingerprint =>
      '请对照 agent 终端启动时打印的 Fingerprint 是否一致';

  @override
  String get addAgent_missingFpWarning =>
      '⚠ URL 缺失 #fp=… 指纹段，配对将失败。请使用 agent 启动时打印的完整 URL。';

  @override
  String get addAgent_pairingCodeOptional => '配对码（可选，用于一键配对）';

  @override
  String get dispatch_timeout => '执行超时';

  @override
  String get dispatch_failed => '执行失败';

  @override
  String get dispatch_waitingConfirm => '等待操作确认';

  @override
  String get dispatch_running => '执行中';

  @override
  String get dispatch_goConfirm => '前往处理确认';

  @override
  String get dispatch_viewDetails => '查看执行详情';

  @override
  String get dispatch_awaitingConfirm => '等待确认';

  @override
  String get dispatch_confirmed => '已确认';

  @override
  String get dispatch_cancelled => '已取消';

  @override
  String get dispatch_confirmDispatch => '确认派发';

  @override
  String group_approvalBridgeTitle(String groupName) {
    return '群审核 · $groupName';
  }

  @override
  String get group_approvalBridgePending => '待审核';

  @override
  String group_approvalBridgeBody(String agentName, String kind) {
    return '$agentName 在绑定群会话中需要你进行$kind。';
  }

  @override
  String get group_approvalBridgeOpen => '打开群会话';

  @override
  String get group_sessionSwitchTitle => '新会话已就绪';

  @override
  String get group_sessionSwitchBody => '已用交接摘要创建新会话。打开后继续；在新会话发消息即可接着聊。';

  @override
  String get group_sessionSwitchOpen => '打开新会话';

  @override
  String group_sessionSwitchReason(String reason) {
    return '原因：$reason';
  }

  @override
  String get group_approvalKindPlan => '工作流计划审批';

  @override
  String get group_approvalKindAction => '操作确认';

  @override
  String get group_approvalKindForm => '表单填写';

  @override
  String get group_approvalKindSelect => '选项确认';

  @override
  String get group_approvalKindUpload => '文件上传';

  @override
  String get group_taskStatusDone => '已完成';

  @override
  String get group_taskStatusPending => '未完成';

  @override
  String get group_taskStatusUnmarked => '未标注';

  @override
  String dispatch_title(String agentName) {
    return '任务派发 · $agentName';
  }

  @override
  String dispatch_pendingConfirm(String title) {
    return '待确认：$title';
  }

  @override
  String dispatch_confirmTitle(String agentName) {
    return '派发确认 · $agentName';
  }

  @override
  String get dispatch_completed => '已完成';

  @override
  String get relay_waiting => '等待审批';

  @override
  String get relay_processed => '已处理';

  @override
  String get relay_expired => '已过期';

  @override
  String get relay_failed => '处理失败';

  @override
  String get relay_goReview => '去助手会话审核';

  @override
  String relay_title(String agentName) {
    return '操作确认 · $agentName';
  }

  @override
  String relay_yourChoice(String label) {
    return '你的选择：$label';
  }

  @override
  String get plan_title => '执行计划';

  @override
  String get plan_approved => '已批准';

  @override
  String get plan_feedbackGiven => '已反馈';

  @override
  String get plan_revisionHint => '请描述你对计划的修改意见...';

  @override
  String get plan_submitFeedback => '提交意见';

  @override
  String get plan_requestRevision => '提出修改';

  @override
  String get plan_approveAndRun => '批准并执行';

  @override
  String plan_dependencies(String deps) {
    return '依赖: $deps';
  }

  @override
  String get update_emptyDownloadUrl => '下载链接为空，请联系管理员检查接口返回';

  @override
  String update_cannotOpenUrl(String url) {
    return '无法打开下载链接: $url';
  }

  @override
  String update_downloadComplete(String fileName) {
    return '$fileName 下载完成';
  }

  @override
  String get peerPairing_requestTitle => '配对请求';

  @override
  String get peerPairing_requestBody => '以下设备想要与你配对：';

  @override
  String get peerPairing_selectAgents => '选择要分享给该设备的 Agent';

  @override
  String get peerPairing_selectAgentsHint =>
      '对方将能通过配对连接使用你选中的 Agent（需已开启「允许外部访问」）';

  @override
  String get peerPairing_confirmHint => '确认配对后，双方可以直接通讯';

  @override
  String get peerPairing_confirm => '确认配对';

  @override
  String peerPairing_confirmWithCount(int count) {
    return '确认配对 ($count)';
  }

  @override
  String peerPairing_failed(String error) {
    return '配对失败: $error';
  }

  @override
  String get peerPairing_trustLevel => '信任级别';

  @override
  String get peerPairing_trustLevelHint =>
      '自己的设备选「本人」可默认开放更大储物袋分区；他人设备选「好友」默认不共享，需手动勾选。';

  @override
  String get peerPairing_trustOwner => '本人';

  @override
  String get peerPairing_trustFriend => '好友';

  @override
  String get peerPairing_selectStoreSpaces => '选择要分享的储物袋空间';

  @override
  String get peerPairing_selectStoreSpacesHint =>
      '仅勾选的分区/目录可被对方只读访问；attachments 与 backups 不可在此分享。';

  @override
  String get peerStoreShare_wholeSpace => '整区共享';

  @override
  String get peerStoreShare_wholeSpaceToggle => '共享整个分区';

  @override
  String get peerStoreShare_notShared => '未共享';

  @override
  String get peerStoreShare_noFolders => '该分区暂无顶层目录';

  @override
  String peerStoreShare_foldersCount(int count) {
    return '已选 $count 个目录';
  }

  @override
  String get peerStoreShare_panelTitle => '储物袋分享';

  @override
  String get peerStoreShare_panelHint => '管理本机储物袋对该设备的可见范围（分享仅可读，对方不能删除）';

  @override
  String get peerSettings_trustLevel => '信任级别';

  @override
  String get peerSettings_trustOwnerHint =>
      '切换为本人后，是否套用默认的 files+artifacts 整区分享？';

  @override
  String get peerSettings_applyOwnerDefaults => '套用默认分享';

  @override
  String get peerSettings_keepShares => '保留现有分享';

  @override
  String get peerSettings_trustFriendHint => '降为好友后，未分享的空间将不可被对方访问；已有分享不会自动清空。';

  @override
  String get peerScan_desktopUnsupported => '桌面端暂不支持摄像头扫描';

  @override
  String get peerScan_useMobile => '请在移动设备上使用扫码功能';

  @override
  String get peerScan_frameHint => '将对方的二维码放入框内';

  @override
  String get peerScan_notPairingQr => '这不是配对二维码';

  @override
  String get peerHub_tokenLabel => '访问令牌';

  @override
  String get peerHub_tokenHint => 'SHEPAW_HUB_TOKEN';

  @override
  String get peerHub_tokenHelp =>
      '对方 Hub 设了 SHEPAW_HUB_TOKEN 时才需要填。令牌只用于本次请求，不会被保存。';

  @override
  String get peerHub_probing => '正在向 Hub 请求配对码…';

  @override
  String get peerHub_invalidError => '地址格式不对，示例：192.168.1.5:4000';

  @override
  String get peerHub_unreachableError => '连不上这个地址。请确认对方 Hub 正在运行，且两台设备网络互通。';

  @override
  String get peerHub_notHubError => '这个地址有响应，但不是 Shepaw Agent Hub 仪表盘。';

  @override
  String get peerHub_tokenRequired => '对方 Hub 要求访问令牌，请填写后重试。';

  @override
  String get peerHub_tokenInvalid => '访问令牌不正确。';

  @override
  String peerHub_startFailed(String error) {
    return '对方 Hub 起不来 peer 服务：$error';
  }

  @override
  String peerHub_ticketFailed(String error) {
    return '对方 Hub 的响应不完整：$error';
  }

  @override
  String get peerHub_ticketMismatch => '配对码校验失败（响应与二维码对不上），已中止。';

  @override
  String peerHub_confirmHub(String url) {
    return 'Hub 地址：$url';
  }

  @override
  String get peerHub_confirmWarning =>
      '对方 Hub 会自动接受持有此配对码的设备，不会二次确认。请先核对 Hub 地址与指纹。';

  @override
  String get peerHub_insecureWarning => '这是公网地址且走明文 http，访问令牌会以明文发送。';

  @override
  String get peerHub_guideTitle => '对方电脑还没有 Shepaw Hub？';

  @override
  String get peerHub_guideBody => '# 在对方电脑上执行\nshepaw start\nshepaw pair';

  @override
  String get peerHub_guideCopy => '复制命令';

  @override
  String get peerHub_guideCopied => '命令已复制';

  @override
  String peerList_pairedSuccess(String name) {
    return '已与 $name 配对成功';
  }

  @override
  String get peerList_editAlias => '修改备注';

  @override
  String get peerQr_fillAllFields => '请填写所有字段';

  @override
  String get peerQr_cannotStart => '无法启动配对';

  @override
  String get peerQr_scanHint => '让对方扫描此二维码完成配对';

  @override
  String get peerQr_codeLabel => '配对码';

  @override
  String get peerQr_codeCopied => '配对码已复制';

  @override
  String get peerQr_waitingScan => '等待对方扫描...';

  @override
  String get peerQr_validFiveMin => '二维码 5 分钟内有效';

  @override
  String get peerQr_wanConnect => '外网连接';

  @override
  String get peerQr_wanConnectHint => '开启后可通过外网配对，不限同一局域网';

  @override
  String get peerQr_channelConnected => 'Channel 已连接';

  @override
  String get peerQr_channelConnecting => '正在连接 Channel...';

  @override
  String get peerQr_channelReconnecting => '连接断开，正在重连...';

  @override
  String get peerQr_editConfig => '修改配置';

  @override
  String get peerQr_connectFailed => '连接失败';

  @override
  String get peerQr_starting => '正在启动...';

  @override
  String get peerQr_configureChannel => '配置 Channel 服务以启用外网连接';

  @override
  String get peerQr_channelIdHint => '输入 Channel ID';

  @override
  String get peerQr_signingKeyHint => '输入签名密钥';

  @override
  String peerChat_cannotConnect(String name) {
    return '无法连接到 $name，请确认对方在线后重试';
  }

  @override
  String get memory_typeConversation => '对话';

  @override
  String get memory_typeKnowledge => '知识';

  @override
  String get memory_typeBehavior => '行为';

  @override
  String get memory_typeEvent => '事件';

  @override
  String get memory_typeEmotion => '情感';

  @override
  String get peerApproval_superseded => '被后续审批取代';

  @override
  String get peerApproval_allow => '允许';

  @override
  String get peerApproval_deny => '拒绝';

  @override
  String get status_protocolPeer => '配对设备';

  @override
  String get status_custom => '自定义';

  @override
  String get home_statusError => '错误';

  @override
  String get addAgent_pairingCodeHelper =>
      'Agent 主机运行 `<gateway> enroll` 得到类似 XXX-XXX-XXX 的短码，粘贴到这里即可自动授权本设备。不填写则走上方的「复制公钥 → peers add」手动流程。';

  @override
  String get storage_title => '储物袋';

  @override
  String get storage_subtitle => '管理本机快照、附件与产物占用';

  @override
  String get instructionSet_title => '指令集';

  @override
  String get instructionSet_subtitle => '可复用的任务指令，随时一键执行';

  @override
  String get instructionSet_empty => '暂无指令。可以让 Agent 帮忙把任务总结保存成指令。';

  @override
  String get instructionSet_create => '新建指令';

  @override
  String get chat_instructionAdd => '新增指令';

  @override
  String get chat_instructionCurrentAgent => '当前 Agent 的指令';

  @override
  String get chat_instructionOthers => '其他指令';

  @override
  String get chat_instructionPublic => '公共指令';

  @override
  String get chat_instructionLoadFailed => '指令加载失败，请重试';

  @override
  String get chat_instructionBodyNotCached => '指令正文未缓存，请联网后再试';

  @override
  String get instructionSet_permissionDenied => '只读：当前设备无权管理指令集';

  @override
  String instructionSet_syncFailed(String error) {
    return '离线修改尚未上传：$error';
  }

  @override
  String get chat_instructionManage => '管理全部指令';

  @override
  String get chat_instructionGroup => '指令';

  @override
  String get chat_instructionPillHint => '补充说明…';

  @override
  String get chat_instructionVariablesRequired => '请先填写指令变量';

  @override
  String get instructionSet_builtin => '内置';

  @override
  String get instructionSet_history => '历史版本';

  @override
  String get instructionSet_historyEmpty => '暂无历史版本';

  @override
  String get instructionSet_restore => '恢复此版本';

  @override
  String get instructionSet_restored => '已恢复版本';

  @override
  String get instructionSet_saveNewVersion => '保存新版本';

  @override
  String get instructionSet_copyContent => '复制正文';

  @override
  String get instructionSet_editOriginal => '编辑原指令';

  @override
  String get instructionSet_distill => '沉淀为指令';

  @override
  String get instructionSet_expandInstruction => '展开指令正文';

  @override
  String get instructionSet_collapseInstruction => '收起指令正文';

  @override
  String get storage_settingsEntrySub => '用量、回收站、快照与恢复';

  @override
  String get instructionSet_nameLabel => '指令名称';

  @override
  String get instructionSet_descLabel => '指令描述（可选）';

  @override
  String get instructionSet_contentLabel => '指令内容';

  @override
  String get instructionSet_ownerLabel => '指定 Agent（可选）';

  @override
  String get instructionSet_ownerHint =>
      '不指定 Agent 时为公共指令，所有 Agent 都能看到并执行；指定后只有该 Agent 可见。';

  @override
  String get instructionSet_public => '公共（所有 Agent）';

  @override
  String get instructionSet_publicShort => '公共';

  @override
  String get instructionSet_updatedLabel => '更新于';

  @override
  String get instructionSet_run => '执行';

  @override
  String get instructionSet_runHint =>
      '将打开与指定 Agent 的会话，并预填指令内容；公共指令在当前会话或惜宝处执行。';

  @override
  String get instructionSet_createHint =>
      '不指定 Agent 时所有 Agent 都能使用；指定后只有该 Agent 可见。';

  @override
  String get instructionSet_deleteTitle => '删除指令';

  @override
  String instructionSet_deleteBody(String name) {
    return '确定删除「$name」吗？删除后不可恢复。';
  }

  @override
  String get instructionSet_nameRequired => '请输入指令名称';

  @override
  String get instructionSet_contentRequired => '请输入指令内容';

  @override
  String instructionSet_saved(String name) {
    return '已保存指令「$name」';
  }

  @override
  String instructionSet_deleted(String name) {
    return '已删除指令「$name」';
  }

  @override
  String get instructionSet_pickHint => '选择一条指令，或新建';

  @override
  String get instructionSet_noMatch => '没有匹配的指令';

  @override
  String get instructionSet_fillCurrent => '填入当前对话';

  @override
  String instructionSet_fillCurrentHint(String owner) {
    return '这条指令属于 $owner。在此对话中使用时，会发给当前会话。';
  }

  @override
  String get instructionSet_fillCurrentPublicHint => '公共指令可在任意对话中使用，会发给当前会话。';

  @override
  String instructionSet_saveFailed(String error) {
    return '保存失败：$error';
  }

  @override
  String get jadeSlip_title => '玉简';

  @override
  String get jadeSlip_entryHint => '记下待办，交给 Agent 去办';

  @override
  String get jadeSlip_empty => '玉简还是空的。写下想做的事，打开后可以交给 Agent 执行。';

  @override
  String get jadeSlip_create => '新玉简';

  @override
  String get jadeSlip_untitled => '未题玉简';

  @override
  String get jadeSlip_captureHint => '记下一条待办…';

  @override
  String get jadeSlip_pickHint => '从左侧选一条玉简，或点 + 新建';

  @override
  String get jadeSlip_filterOpen => '未完成';

  @override
  String get jadeSlip_filterDoing => '进行中';

  @override
  String get jadeSlip_filterDone => '已完成';

  @override
  String get jadeSlip_filterAll => '全部';

  @override
  String get jadeSlip_filter => '筛选';

  @override
  String jadeSlip_progress(int done, int total) {
    return '$done/$total 已完成';
  }

  @override
  String get jadeSlip_run => '执行';

  @override
  String get jadeSlip_copyInfo => '复制玉简信息';

  @override
  String get jadeSlip_copyFullInfo => '复制完整信息（排查 / 执行）';

  @override
  String get jadeSlip_copyRawJson => '复制 JSON（当前屏幕）';

  @override
  String get jadeSlip_copied => '玉简信息已复制到剪贴板';

  @override
  String jadeSlip_copyFailed(String error) {
    return '复制失败：$error';
  }

  @override
  String get jadeSlip_runHint => '已交给 Agent，正在会话中按清单执行。';

  @override
  String get jadeSlip_sendFailed => '找不到该 Agent，内容已预填到输入框，可手动发送。';

  @override
  String get jadeSlip_pickAgent => '选择执行的 Agent';

  @override
  String get jadeSlip_searchAgent => '搜索 Agent';

  @override
  String get jadeSlip_deviceLocal => '本机';

  @override
  String jadeSlip_noAgentMatch(String query) {
    return '没有匹配「$query」的 Agent';
  }

  @override
  String get jadeSlip_comments => '评论';

  @override
  String get jadeSlip_commentHint => '写条评论…';

  @override
  String get jadeSlip_commentEmpty => '还没有评论';

  @override
  String get jadeSlip_commentMine => '我';

  @override
  String get jadeSlip_titleHint => '标题';

  @override
  String jadeSlip_createdAt(String time) {
    return '创建时间 $time';
  }

  @override
  String jadeSlip_updatedAt(String time) {
    return '最近更新 $time';
  }

  @override
  String get jadeSlip_titleRequired => '请填写玉简标题';

  @override
  String get jadeSlip_checklist => '清单';

  @override
  String get jadeSlip_itemHint => '添加一项…';

  @override
  String get jadeSlip_itemAdd => '添加清单项';

  @override
  String get jadeSlip_noOpenItems => '清单已全部完成，没有待办项可以交给 Agent';

  @override
  String get jadeSlip_handOffTitle => '执行';

  @override
  String get jadeSlip_handOffAgent => '执行 Agent';

  @override
  String get jadeSlip_handOffScope => '交给它的内容';

  @override
  String jadeSlip_handOffScopeItem(String text) {
    return '清单项「$text」';
  }

  @override
  String get jadeSlip_handOffScopeNoItems => '全部内容（无清单）';

  @override
  String jadeSlip_handOffScopeAll(int total) {
    return '全部 $total 项';
  }

  @override
  String jadeSlip_handOffScopeOpen(int open, int total) {
    return '待办 $open 项（共 $total 项）';
  }

  @override
  String get jadeSlip_handOffSession => '目标会话';

  @override
  String get jadeSlip_sessionCurrent => '当前会话';

  @override
  String get jadeSlip_sessionCurrentHint => '该 Agent 最近活跃的会话';

  @override
  String get jadeSlip_sessionFresh => '新开会话';

  @override
  String get jadeSlip_sessionFreshHint => '新开一条空白会话';

  @override
  String get jadeSlip_sessionPick => '指定会话';

  @override
  String get jadeSlip_sessionPickHint => '从该 Agent 的历史会话中选择';

  @override
  String get jadeSlip_sessionEmpty => '该 Agent 还没有历史会话';

  @override
  String get jadeSlip_sessionNoMessage => '空会话';

  @override
  String get jadeSlip_sessionCurrentTag => '当前';

  @override
  String get jadeSlip_notes => '备注';

  @override
  String get jadeSlip_contract => '给 Agent 的说明';

  @override
  String get jadeSlip_contractHint => '不写也可以。要交代目标、约束或完成标准时再展开';

  @override
  String get jadeSlip_goal => '目标';

  @override
  String get jadeSlip_goalHint => '要 Agent 达成的结果';

  @override
  String get jadeSlip_constraints => '约束';

  @override
  String get jadeSlip_constraintsHint => '不能做什么、必须遵守什么';

  @override
  String get jadeSlip_doneWhen => '完成标准';

  @override
  String get jadeSlip_doneWhenHint => '怎样算做完';

  @override
  String get jadeSlip_acceptItem => '验收';

  @override
  String get jadeSlip_addEvidence => '添加证据';

  @override
  String get jadeSlip_evidenceHint => 'pouch:// 或产物地址';

  @override
  String get jadeSlip_activity => '动态';

  @override
  String get jadeSlip_sourceSession => '查看来源会话';

  @override
  String jadeSlip_sourceInstruction(String id) {
    return '来自指令 $id';
  }

  @override
  String get jadeSlip_returnItem => '退回';

  @override
  String get jadeSlip_blockItem => '标记阻塞';

  @override
  String get jadeSlip_itemSubmitted => '待验收';

  @override
  String get jadeSlip_itemSession => '查看干活会话';

  @override
  String jadeSlip_itemBlocked(String reason) {
    return '阻塞：$reason';
  }

  @override
  String get jadeSlip_parent => '父简';

  @override
  String get jadeSlip_child => '子简';

  @override
  String get jadeSlip_assignItem => '指派给其他 Agent';

  @override
  String get jadeSlip_splitItem => '拆成子简';

  @override
  String get jadeSlip_openChild => '打开子简';

  @override
  String get jadeSlip_unassignItem => '取消这项指派';

  @override
  String jadeSlip_itemAssignee(String name) {
    return '协作：$name';
  }

  @override
  String get jadeSlip_notesHint => '补充说明、链接、验收标准…';

  @override
  String get jadeSlip_attachments => '附件';

  @override
  String get jadeSlip_addAttachment => '添加附件…';

  @override
  String get jadeSlip_attachLocal => '本地文件';

  @override
  String get jadeSlip_attachStore => '储物袋文件';

  @override
  String jadeSlip_attachmentCount(int count) {
    return '$count 个附件';
  }

  @override
  String jadeSlip_attachmentFailed(String error) {
    return '添加附件失败：$error';
  }

  @override
  String get jadeSlip_dueNone => '截止日期';

  @override
  String get jadeSlip_assigneeNone => '指定 Agent';

  @override
  String get jadeSlip_priorityNone => '无优先级';

  @override
  String get jadeSlip_priorityLow => '低';

  @override
  String get jadeSlip_priorityMedium => '中';

  @override
  String get jadeSlip_priorityHigh => '高';

  @override
  String get jadeSlip_deleteTitle => '删除玉简';

  @override
  String jadeSlip_deleteBody(String name) {
    return '确定删除「$name」吗？删除后可从储物袋回收站找回。';
  }

  @override
  String jadeSlip_deleteManyBody(int count) {
    return '确定删除选中的 $count 条玉简吗？删除后可从储物袋回收站找回。';
  }

  @override
  String jadeSlip_saveFailed(String error) {
    return '保存失败：$error';
  }

  @override
  String get storage_snapshotSection => '本机快照';

  @override
  String get storage_snapshotDesc => '加密快照（数据库 + 设备身份）。恢复将全量替换当前数据。';

  @override
  String get storage_snapshotNow => '立即快照';

  @override
  String get storage_noSnapshots => '暂无快照';

  @override
  String get storage_restore => '恢复';

  @override
  String get storage_export => '导出';

  @override
  String get storage_dangerZone => '危险区';

  @override
  String get storage_exportTree => '导出本机存储目录';

  @override
  String get storage_exportTreeTitle => '导出本机存储目录';

  @override
  String get storage_exportTreeDesc => '将本机四分区正式文件复制到所选目录（不含未提交暂存）。与单份快照导出不同。';

  @override
  String get storage_exportTreeHint =>
      '导出完整本机 store 目录树（artifacts / files / attachments / backups）。请选择目标文件夹。';

  @override
  String storage_exportTreeDone(String path, int count, String size) {
    return '已导出到 $path（$count 个文件，$size）';
  }

  @override
  String storage_exportTreeFailed(String error) {
    return '导出失败：$error';
  }

  @override
  String get storage_exportWebdav => '导出到 WebDAV';

  @override
  String get storage_exportWebdavTitle => '导出到 WebDAV';

  @override
  String get storage_exportWebdavDesc => '将本机四分区正式文件上传到 WebDAV（手动兜底，不占自动路径）。';

  @override
  String get storage_exportWebdavHint =>
      '输入 WebDAV 根地址与凭据。文件将上传到「前缀/device_id/…」。凭据仅用于本次导出，不会保存。';

  @override
  String get storage_exportWebdavUrl => '服务器 URL';

  @override
  String get storage_exportWebdavUser => '用户名';

  @override
  String get storage_exportWebdavPassword => '密码';

  @override
  String get storage_exportWebdavPrefix => '远程目录前缀';

  @override
  String storage_exportWebdavDone(String path, int count, String size) {
    return '已上传到 $path（$count 个文件，$size）';
  }

  @override
  String storage_exportWebdavFailed(String error) {
    return 'WebDAV 导出失败：$error';
  }

  @override
  String get storage_wipeSelf => '删除本机存储数据';

  @override
  String get storage_wipeSelfTitle => '删除本机存储数据';

  @override
  String get storage_wipeSelfDesc => '清空本机四分区正式文件与暂存（不删回收站、数据库与设备身份）。建议先导出。';

  @override
  String get storage_wipeSelfConfirm => '此操作不可从回收站还原。请输入 DELETE 确认。';

  @override
  String get storage_wipeSelfTypeHint => '输入 DELETE';

  @override
  String storage_wipeSelfDone(String size) {
    return '已清空本机存储（释放 $size）';
  }

  @override
  String storage_wipeSelfFailed(String error) {
    return '删除失败：$error';
  }

  @override
  String get storage_clearAllData => '清除所有应用数据';

  @override
  String get storage_clearAllDataSub => '删除聊天、Agent、记忆与储物袋文件。建议先创建并导出快照。';

  @override
  String get storage_clearAllDataContent =>
      '这将删除：\n\n• 所有 Agent 配置与聊天记录\n• 用户档案与 Agent 记忆\n• 储物袋中的本机文件与快照\n\n不会删除应用锁密码与设备身份。\n\n此操作不可恢复。请输入 DELETE 确认。';

  @override
  String get storage_clearAllDataSuccess => '所有应用数据已清除';

  @override
  String storage_clearAllDataFailed(String error) {
    return '清除数据失败：$error';
  }

  @override
  String get storage_browseFiles => '浏览文件';

  @override
  String get storage_browserTitle => '存储文件';

  @override
  String get storage_browserHint => '浏览本机 store 正式文件（删除后进入回收站）。多设备镜像请在同步节点管理。';

  @override
  String get storage_browserDevice => '设备';

  @override
  String get storage_browserPrefix => '路径前缀';

  @override
  String get storage_browserPrefixHint => '例如 docs/ 或 task/';

  @override
  String get storage_browserEmpty => '该分区暂无文件';

  @override
  String get storage_browserHome => '首页';

  @override
  String get storage_browserTabFlat => '全部';

  @override
  String get storage_browserTabSpace => '空间';

  @override
  String get storage_browserTabRecent => '最近';

  @override
  String get storage_browserTabMine => '我的';

  @override
  String get storage_spaceRecent => '最近';

  @override
  String get storage_recentTitle => '最近文件';

  @override
  String get storage_recentViewAll => '查看全部';

  @override
  String get storage_recentEmpty => '最近还没有文件';

  @override
  String get storage_filesAllFiles => '全部文件';

  @override
  String get storage_filesFolders => '文件夹';

  @override
  String storage_filesSummary(int folders, int files) {
    return '$folders 个文件夹 · $files 个文件';
  }

  @override
  String get storage_sortBy => '排序';

  @override
  String get storage_sortName => '名称';

  @override
  String get storage_sortModified => '修改时间';

  @override
  String get storage_sortSize => '大小';

  @override
  String get storage_folderChat => '聊天附件';

  @override
  String get storage_folderGeneral => '通用';

  @override
  String get storage_folderImported => '导入';

  @override
  String get storage_folderImportedArtifacts => '导入产物';

  @override
  String get storage_folderImportedAttachments => '导入附件';

  @override
  String get storage_folderUploads => '我上传的';

  @override
  String get storage_continueTitle => '接着打开';

  @override
  String get storage_spaceWorkspaces => '工作区';

  @override
  String get storage_categoryMine => '我的';

  @override
  String get storage_categoryAgents => '智能体';

  @override
  String get storage_categoryManage => '管理';

  @override
  String get storage_spaceRuntime => '运行时';

  @override
  String get storage_runtimeAttachments => '附件';

  @override
  String get storage_runtimeSessions => '会话';

  @override
  String get storage_runtimeEmptyArtifacts => '还没有产物';

  @override
  String get storage_runtimeEmptyAttachments => '还没有附件';

  @override
  String get storage_spaceFiles => '文件';

  @override
  String get storage_spacePublic => '公开';

  @override
  String get storage_spaceCognition => '认知';

  @override
  String get storage_spaceArtifacts => '产物';

  @override
  String get storage_spaceAdvanced => '高级';

  @override
  String get storage_spaceTools => '工具';

  @override
  String get storage_spaceToolsHint => 'App 与各智能体的 MCP、规则和技能';

  @override
  String get agentBag_runtimeHint => '产物、附件与会话';

  @override
  String agentBag_title(String name) {
    return '$name · 储物袋';
  }

  @override
  String get agentBag_cognitionHint => 'Soul 与结构化记忆';

  @override
  String get agentBag_toolsHint => '这个智能体自己的 MCP、规则和技能';

  @override
  String get agentBag_workspaceEmpty => '尚未挂载';

  @override
  String get agentBag_legacyMemory => '旧认知';

  @override
  String get agentBag_legacyMemoryHint => '迁移前的记忆，只读';

  @override
  String get storage_toolsFolderMcp => 'MCP';

  @override
  String get storage_toolsFolderRules => '规则';

  @override
  String get storage_toolsFolderSkills => '技能';

  @override
  String get storage_toolsFolderAgents => '智能体';

  @override
  String storage_browserLastAccessed(String time) {
    return '最近访问于 $time';
  }

  @override
  String storage_browserLastModified(String time) {
    return '最近修改于 $time';
  }

  @override
  String get storage_browserFolderEmpty => '这里还没有任何文件';

  @override
  String get storage_browserNewFolder => '新建文件夹';

  @override
  String get storage_browserCreate => '新建';

  @override
  String get storage_browserUploadLocal => '上传本地文件';

  @override
  String get storage_browserNewDocument => '新建文档';

  @override
  String get storage_browserNewSpreadsheet => '新建表格';

  @override
  String get storage_browserNewFolderHint => '文件夹名称';

  @override
  String storage_browserNewFolderFailed(Object error) {
    return '创建文件夹失败：$error';
  }

  @override
  String storage_browserUploadFailed(Object error) {
    return '上传失败：$error';
  }

  @override
  String storage_browserUploadDone(String name) {
    return '已上传 $name';
  }

  @override
  String storage_browserNewFileFailed(Object error) {
    return '创建失败：$error';
  }

  @override
  String storage_browserCount(int count) {
    return '显示 $count 个文件';
  }

  @override
  String get storage_browserLoadMore => '加载更多';

  @override
  String get storage_browserRefresh => '刷新';

  @override
  String get storage_browserPreview => '预览';

  @override
  String get storage_browserEdit => '编辑内容';

  @override
  String get storage_browserSaved => '已保存';

  @override
  String storage_browserSaveFailed(String error) {
    return '保存失败：$error';
  }

  @override
  String get storage_browserNotText => '这个文件不是可编辑的文本文件';

  @override
  String get storage_browserTooLarge => '文件超过 1 MB，暂不支持在线编辑';

  @override
  String get storage_browserRename => '重命名';

  @override
  String get storage_browserRenameTitle => '重命名文件';

  @override
  String get storage_browserFileNameHint => '文件名';

  @override
  String storage_browserRenamed(String name) {
    return '已重命名为 $name';
  }

  @override
  String storage_browserRenameFailed(String error) {
    return '重命名失败：$error';
  }

  @override
  String get storage_browserCopyPath => '复制路径';

  @override
  String get storage_browserShareLink => '分享链接';

  @override
  String get storage_browserPathCopied => '路径已复制';

  @override
  String get storage_browserLinkCopied => '分享链接已复制';

  @override
  String get storage_browserReveal => '在储物袋中显示';

  @override
  String get storage_browserMembersFolder => '成员储物袋';

  @override
  String storage_browserGroupMemberBag(String name) {
    return '$name 的群储物袋';
  }

  @override
  String get storage_browserExport => '导出到…';

  @override
  String storage_browserExportDone(String path) {
    return '已导出到 $path';
  }

  @override
  String storage_browserExportFailed(String error) {
    return '导出失败：$error';
  }

  @override
  String storage_browserExportConfirmLarge(String name, String size) {
    return '「$name」约 $size。导出将复制到所选目录，是否继续？';
  }

  @override
  String get storage_browserDelete => '删除';

  @override
  String get storage_browserDeleteTitle => '删除文件';

  @override
  String storage_browserDeleteConfirm(String path) {
    return '将删除 $path 并移入回收站。确认？';
  }

  @override
  String storage_browserDeleted(String path) {
    return '已删除 $path';
  }

  @override
  String storage_browserDeleteFailed(String error) {
    return '删除失败：$error';
  }

  @override
  String get storage_browserDeleteDenied => '无权删除他端文件（仅 master 本机）';

  @override
  String get storage_browserVersions => '版本';

  @override
  String get storage_browserManifest => '血缘';

  @override
  String get storage_browserVersionsTitle => '版本历史';

  @override
  String get storage_browserVersionsEmpty => '暂无版本记录（覆盖写入后才会产生）';

  @override
  String storage_browserVersionsFailed(String error) {
    return '加载版本失败：$error';
  }

  @override
  String get storage_browserManifestTitle => '任务血缘';

  @override
  String get storage_browserManifestEmpty => '无血缘信息';

  @override
  String storage_browserManifestFailed(String error) {
    return '加载血缘失败：$error';
  }

  @override
  String get storage_browserSearchTitle => '搜索产物';

  @override
  String get storage_browserSearchHint => '关键词';

  @override
  String get storage_browserSearchEmpty => '无匹配结果';

  @override
  String storage_browserSearchFailed(String error) {
    return '搜索失败：$error';
  }

  @override
  String get storage_browserSearchSemantic => '语义';

  @override
  String get storage_browserSearchKeyword => '关键词';

  @override
  String get storage_browserSearchDegraded => '已降级为关键词检索';

  @override
  String get storage_browserNeedMaster => '请先连接 NAS/节点作为 master';

  @override
  String get storage_deviceOffline => '设备未连接，无法查看';

  @override
  String get storage_fileKindImage => '图片';

  @override
  String get storage_fileKindAudio => '音频';

  @override
  String get storage_fileKindVideo => '视频';

  @override
  String get storage_fileKindPdf => 'PDF';

  @override
  String get storage_fileKindDocument => '文档';

  @override
  String get storage_fileKindSpreadsheet => '表格';

  @override
  String get storage_fileKindPresentation => '演示文稿';

  @override
  String get storage_fileKindText => '文本';

  @override
  String get storage_fileKindArchive => '压缩包';

  @override
  String get storage_fileKindFile => '文件';

  @override
  String storage_chatAttachmentLabel(String kind, String hash) {
    return '聊天$kind · $hash';
  }

  @override
  String get storage_fileSoul => '灵魂设定';

  @override
  String get storage_fileMemory => '长期记忆';

  @override
  String get storage_fileWorkspace => '工作区说明';

  @override
  String get storage_fileContextManifest => '上下文清单';

  @override
  String get storage_fileGroupWorkspace => '群工作区元数据';

  @override
  String get storage_fileSessionRecord => '会话记录';

  @override
  String get storage_fileSessionArchive => '会话归档';

  @override
  String get storage_fileDispatch => '任务分派';

  @override
  String get storage_fileOrchestrationState => '编排状态';

  @override
  String get storage_recentHideInternal => '隐藏内部文件';

  @override
  String get storage_recentAllHidden => '最近均为内部文件，已隐藏。关闭上方开关即可查看。';

  @override
  String storage_alertHandoffs(int count) {
    return '有 $count 条交接通知';
  }

  @override
  String get storage_handoffTitle => '交接通知';

  @override
  String get storage_handoffEmpty => '暂无交接通知';

  @override
  String get storage_handoffClear => '清除';

  @override
  String get storage_agentsAdmin => '节点 Admin（Agents）';

  @override
  String get storage_agentsAdminHint => '在浏览器管理 agent 身份与配额';

  @override
  String get storage_agentsAdminMissing => '未发现可用节点地址';

  @override
  String get storage_mirroredDevices => '他端镜像目录';

  @override
  String get storage_purgeDevice => '删除';

  @override
  String get storage_purgeDeviceTitle => '删除旧设备镜像';

  @override
  String storage_purgeDeviceConfirm(String deviceId, String size) {
    return '将永久删除 master 上设备 $deviceId 的镜像目录（约 $size），不可从回收站还原。确认继续？';
  }

  @override
  String storage_purgeDeviceDone(String deviceId, String size) {
    return '已删除 $deviceId（释放 $size）';
  }

  @override
  String storage_purgeDeviceFailed(String error) {
    return '删除失败：$error';
  }

  @override
  String get storage_purgeDeviceMasterOnly => '仅 master 本机可删除他端镜像';

  @override
  String get storage_passwordTitle => '输入主密码';

  @override
  String get storage_passwordHint => '快照以主密码派生密钥加密。';

  @override
  String get storage_passwordWrong => '密码错误';

  @override
  String get storage_snapshotDone => '快照已生成';

  @override
  String storage_snapshotFailed(String error) {
    return '快照失败：$error';
  }

  @override
  String get storage_restoreTitle => '恢复快照';

  @override
  String get storage_restoreWarning =>
      '恢复是全量替换、不合并。当前数据会先自动做一次安全快照，然后被所选快照整体替换。恢复后需要重启 App。';

  @override
  String get storage_restoreConfirm => '替换并恢复';

  @override
  String get storage_restoreDone => '恢复完成，请重启 App。';

  @override
  String storage_restoreFailed(String error) {
    return '恢复失败：$error';
  }

  @override
  String storage_exportDone(String path) {
    return '已导出到 $path';
  }

  @override
  String storage_exportDoneWithAttachments(String path, int count) {
    return '已导出到 $path（含 $count 个附件）';
  }

  @override
  String storage_exportDonePartial(String path, int packed, int missing) {
    return '已导出到 $path（打包附件 $packed，缺失 $missing）';
  }

  @override
  String get storage_verifyOk => '校验通过';

  @override
  String get storage_verifyFileTampered => '文件被篡改';

  @override
  String get storage_verifyManifestTampered => '清单被篡改';

  @override
  String get storage_verifyUnreadable => '无法读取';

  @override
  String get storage_verifyUnknown => '未校验';

  @override
  String get storage_spaceSection => '存储空间';

  @override
  String get storage_masterNode => '主存储节点（master）';

  @override
  String get storage_thisDevice => '本机';

  @override
  String get storage_migrateMaster => '迁移 Master';

  @override
  String get storage_becomeMaster => '本机升为 Master';

  @override
  String get storage_migratePick => '选择新的 Master 设备';

  @override
  String storage_migrateConfirm(String device) {
    return '将 Master 迁移到 $device？各端将按游标差量重放。';
  }

  @override
  String get storage_migrateGapWarning =>
      '当前 Master 离线：升主只迁移游标，不搬运他端历史文件；镜像可能不完整。建议等旧 Master 在线后再迁移。';

  @override
  String storage_migrateDone(int epoch) {
    return 'Master 已切换（epoch $epoch）';
  }

  @override
  String storage_migrateDoneGap(int epoch) {
    return 'Master 已切换（epoch $epoch）。旧 Master 当时不可达，镜像可能不完整，请确认各端稍后同步。';
  }

  @override
  String storage_migrateDoneHashMismatch(int epoch, int count) {
    return 'Master 已切换（epoch $epoch）。内容对账发现 $count 处差异，镜像可能不完整。';
  }

  @override
  String storage_migrateFailed(String error) {
    return '迁移失败：$error';
  }

  @override
  String get storage_reprotectNow => '立即再保护镜像树';

  @override
  String storage_reprotectDone(String id) {
    return '镜像再保护已完成：$id';
  }

  @override
  String get storage_reprotectSkipped => '再保护跳过（需本机为 Master 且已缓存密码）';

  @override
  String get storage_usageTitle => '用量';

  @override
  String get storage_usageSystemTotal => '系统总空间';

  @override
  String get storage_usageSystemUsed => '已使用空间';

  @override
  String get storage_usageBagUsed => '储物袋使用空间';

  @override
  String get storage_usageRuntimeBreakdown => '运行时构成';

  @override
  String get storage_usageRuntimeMirrors => '镜像';

  @override
  String get storage_usageRuntimeVersions => '历史版本';

  @override
  String storage_agentQuotaWarning(int percent) {
    return '运行时占用已达配额约 $percent%。产物不会自动删除，请手动清理不需要的文件。';
  }

  @override
  String storage_volumeFree(String free, String total) {
    return '卷剩余 $free / $total';
  }

  @override
  String storage_volumeWarning(int percent) {
    return '存储卷已用约 $percent%（≥80%）。请清理文件或回收站，避免同步与快照失败。';
  }

  @override
  String get storage_recycleSection => '回收站';

  @override
  String get storage_recycleEmptyHint => '回收站为空';

  @override
  String get storage_recycleRestore => '还原';

  @override
  String get storage_recycleRestored => '已还原到原路径';

  @override
  String storage_recycleRestoreFailed(String error) {
    return '还原失败：$error';
  }

  @override
  String get storage_recyclePurgeAll => '清空回收站';

  @override
  String get storage_recyclePurgeConfirm => '清空后不可恢复，确定清空回收站？';

  @override
  String storage_recyclePurged(String size) {
    return '已清理 $size';
  }

  @override
  String get storage_recyclePurgeMasterOnly => '清空回收站仅限当前 Master 本机操作';

  @override
  String storage_recyclePurgeFailed(String error) {
    return '清空失败：$error';
  }

  @override
  String storage_recycleShowMore(int count) {
    return '显示全部（$count）';
  }

  @override
  String get storage_recycleShowLess => '收起';

  @override
  String storage_deletedAt(String time) {
    return '删除于 $time';
  }

  @override
  String get storage_entrySnapshots => '备份与恢复';

  @override
  String get storage_entrySnapshotsSub => '加密快照、全量恢复与清除数据';

  @override
  String get storage_createBackup => '备份当前数据';

  @override
  String get storage_noSnapshotsHint => '创建第一份加密快照，即可随时恢复本机数据。';

  @override
  String get storage_entrySpace => '本机空间';

  @override
  String get storage_moreSettings => '更多设置';

  @override
  String get storage_browseByScope => '按 scope 浏览';

  @override
  String get storage_scopeTitle => '袋子 scope';

  @override
  String get storage_pickScopeHint => '从左边选一个空间';

  @override
  String get storage_scopeNameUnknown => '名称未同步';

  @override
  String get storage_searchFiles => '搜索文件';

  @override
  String get storage_deleteFileTitle => '删除文件';

  @override
  String storage_deleteFileConfirm(String name) {
    return '确定删除「$name」？';
  }

  @override
  String get storage_upload => '上传文件';

  @override
  String get storage_batchActions => '批量操作';

  @override
  String get storage_entryOpen => '打开';

  @override
  String storage_deleteManyConfirm(int count) {
    return '确定删除这 $count 项？';
  }

  @override
  String storage_selectedCount(int count) {
    return '已选 $count 项';
  }

  @override
  String get storage_legacyData => '旧数据（space 目录）';

  @override
  String get storage_legacyDataSub => 'v2 的 space/device 视图，只用来翻迁移前的东西';

  @override
  String get storage_notPaired => '还没有登录袋子';

  @override
  String get chat_notificationPreviewOff => '新消息';

  @override
  String get storage_manageTitle => '储物袋管理';

  @override
  String storage_usedBadge(String size) {
    return '已使用 $size';
  }

  @override
  String get storage_bindingsSection => '目录绑定';

  @override
  String get storage_entryAdvanced => '高级与危险区';

  @override
  String get storage_entryNas => '共享储物袋';

  @override
  String get storage_nasEntryHint => '查看配对设备储物袋，并可指定 master 备份';

  @override
  String get storage_nasHint =>
      '配对成功后即可浏览对方 files/artifacts。将 PC 等设备设为 master 后，本机变更会定期镜像备份到该端。下方还可发现局域网 Nexus Pouch 节点。';

  @override
  String get storage_nasScanning => '正在扫描局域网…';

  @override
  String get storage_nasEmpty => '未发现 Nexus Pouch 节点。也可直接配对手机/电脑互相浏览储物袋。';

  @override
  String get storage_nasConnect => '连接并设为 master';

  @override
  String storage_nasConnectConfirm(String name) {
    return '连接 $name，并把它设为备份目标？本机会开始向它镜像同步。';
  }

  @override
  String storage_nasConnected(String name) {
    return '已连接 $name 并设为 master';
  }

  @override
  String storage_nasConnectFailed(String error) {
    return '连接失败：$error';
  }

  @override
  String get storage_nasMissingFingerprint => '发现结果缺少指纹，请改用扫码配对。';

  @override
  String get storage_nasNotPairedTitle => '尚未配对';

  @override
  String storage_nasNotPairedBody(String name) {
    return '$name 在局域网中，但尚未与本 App 配对。请先扫描节点二维码完成配对。';
  }

  @override
  String get storage_nasOpenPairing => '打开配对';

  @override
  String get storage_nasAddDevice => '添加设备';

  @override
  String get storage_nasPaired => '已配对';

  @override
  String get storage_pairedSection => '已配对设备';

  @override
  String get storage_pairedEmpty => '暂无配对设备。扫码配对后即可互读储物袋。';

  @override
  String get storage_discoveredSection => '局域网发现';

  @override
  String get storage_sharedDevicesSection => '共享设备';

  @override
  String get storage_sharedThisDevice => '本机';

  @override
  String get storage_sharedBrowse => '浏览储物袋';

  @override
  String get storage_sharedBrowseHint =>
      '只读浏览该设备共享分区（files / artifacts）。属主在线直读；离线时尝试 master 镜像。';

  @override
  String get storage_sharedSetMaster => '设为 master（备份目标）';

  @override
  String storage_sharedSetMasterConfirm(String name) {
    return '确定把 $name 设为备份目标？本机会开始向它镜像同步。';
  }

  @override
  String get storage_sharedSetMasterFailed => '没能设为备份目标，请重试';

  @override
  String get storage_nasConnectFailedRetry => '连接失败，请重试';

  @override
  String get storage_setMasterExplainBody =>
      '将某台设备设为主存储节点（master）后，本机储物袋的 files/artifacts 变更会定期镜像备份到该端。设备离线时，可尝试从 master 读取镜像副本。';

  @override
  String get storage_browseLocalSpace => '浏览本机储物袋';

  @override
  String get storage_peerSpaceEntry => '设备储物袋';

  @override
  String storage_sharedMasterSet(String name) {
    return '已将 $name 设为 master，本机将开始镜像备份';
  }

  @override
  String storage_sharedSyncPending(int count, String bytes) {
    return '待同步到 master：$count 项（约 $bytes）';
  }

  @override
  String get storage_sharedSyncPendingHint => '手机等移动端可将储物袋备份到 PC master';

  @override
  String get storage_sharedSyncNow => '立即同步';

  @override
  String get storage_pendingToMaster => '待同步到 master';

  @override
  String get storage_pendingWaitingMaster => '等待 master 上线';

  @override
  String get storage_pendingUploading => '正在上传';

  @override
  String storage_syncFailed(String error) {
    return '同步失败：$error';
  }

  @override
  String storage_syncStillPending(int count) {
    return '同步结束，仍有 $count 个文件待发送';
  }

  @override
  String get storage_pendingKindCommit => '上传';

  @override
  String get storage_pendingKindDelete => '删除';

  @override
  String storage_pendingMore(int count) {
    return '还有 $count 项';
  }

  @override
  String get storage_pendingSeeAll => '查看全部';

  @override
  String get storage_pendingEmpty => '已与 master 同步';

  @override
  String get storage_mirroredDevicesHint => '配对设备把本机设为 master 后，其储物袋会镜像到这里。';

  @override
  String get storage_mirroredDevicesNote => '删除镜像只释放本机空间；源设备仍在时可能再次同步过来。';

  @override
  String get storage_mirroredBrowse => '浏览';

  @override
  String get storage_mirroredEmpty => '尚无他端镜像';

  @override
  String storage_mirrorCount(int count) {
    return '$count 台镜像';
  }

  @override
  String get storage_masterBadge => 'master';

  @override
  String get storage_importEntryHint => '从旧设备迁入快照与数据';

  @override
  String get storage_advancedEntryHint => '目录导出 · WebDAV · 抹除';

  @override
  String storage_snapshotCount(int count) {
    return '$count 份快照';
  }

  @override
  String storage_alertPendingImports(int count) {
    return '$count 条导入请求待审批';
  }

  @override
  String storage_ownerPeerCount(int count) {
    return '$count 位 owner 设备';
  }

  @override
  String get storage_synced => '已同步';

  @override
  String get storage_masterIsSelf => '主节点为本机';

  @override
  String get storage_autoShortOn => '自动开';

  @override
  String get storage_autoShortOff => '自动关';

  @override
  String get storage_autoSnapshot => '每日自动快照';

  @override
  String get storage_autoSnapshotOff => '已关闭';

  @override
  String get storage_autoSnapshotRetention =>
      '不会无限堆积：按 GFS 保留最近 7 日、4 周、12 个月快照，更早的会自动清理。';

  @override
  String storage_lastSuccess(String time) {
    return '最近成功 $time';
  }

  @override
  String get storage_noKeyHint => '先手动创建一次快照以启用自动快照';

  @override
  String get storage_enableSnapshotPasswordTitle => '开启自动快照需验证主密码';

  @override
  String get storage_decryptCheck => '解密自检';

  @override
  String get storage_decryptCheckTitle => '验证主密码能否解密快照';

  @override
  String get storage_decryptCheckOk => '主密码正确，最新快照可解密；自动快照密钥已缓存';

  @override
  String get storage_decryptCheckOkNoSnapshot => '主密码正确；尚无快照可解密，密钥已缓存';

  @override
  String storage_decryptCheckFailed(String error) {
    return '解密自检失败：$error';
  }

  @override
  String get storage_snapshotWarning => '自动快照已连续失败 3 天以上，请检查存储空间或手动快照一次。';

  @override
  String get storage_needsOldPassword => '需旧密码';

  @override
  String get storage_importSection => '换机导入';

  @override
  String get storage_importRequestHint =>
      '扫码或输入旧设备 ID 发送导入请求；在旧设备（或 master）上确认。未配对时会先完成配对。';

  @override
  String get storage_oldDeviceId => '旧设备 ID（16 位十六进制）';

  @override
  String get storage_importSend => '发送导入请求';

  @override
  String get storage_importScan => '扫码';

  @override
  String get storage_importPaste => '粘贴链接';

  @override
  String get storage_importPasteHint =>
      '桌面端请粘贴旧设备「我的二维码」对应的配对链接（shepaw://peer?...）。';

  @override
  String get storage_importScanTitle => '扫描旧设备二维码';

  @override
  String get storage_importScanHint => '对准旧设备上的配对二维码';

  @override
  String get storage_importShowQr => '显示本机二维码';

  @override
  String get storage_importPairing => '正在与旧设备配对…';

  @override
  String get storage_importSent => '请求已发送，请在旧设备（或 master）上确认。';

  @override
  String get storage_importMyGrants => '我获得的导入授权';

  @override
  String get storage_importBrowse => '浏览快照';

  @override
  String get storage_importPending => '待审批的导入请求';

  @override
  String get storage_importRequestNotifyTitle => '换机导入请求';

  @override
  String storage_importRequestNotifyBody(String device) {
    return '设备 $device 请求读取本机备份与附件，请在存储空间页审批。';
  }

  @override
  String get storage_importGrantNotifyTitle => '导入授权已批准';

  @override
  String storage_importGrantNotifyBody(String device) {
    return '设备 $device 已授权你读取备份与附件，可在存储空间页导入。';
  }

  @override
  String get storage_importApprove => '批准';

  @override
  String get storage_importReject => '拒绝';

  @override
  String storage_importFrom(String device) {
    return '来自 $device';
  }

  @override
  String get storage_importPickSnapshot => '选择要导入的快照';

  @override
  String get storage_importDownloading => '正在下载快照…';

  @override
  String get storage_importDone => '快照已取回。恢复将全量替换当前数据（保留本机设备身份）。';

  @override
  String get storage_importRestore => '导入并恢复';

  @override
  String storage_importFailed(String error) {
    return '导入失败：$error';
  }

  @override
  String get storage_noRemoteSnapshots => '旧设备上没有快照';

  @override
  String storage_importExpires(String time) {
    return '有效期至 $time';
  }

  @override
  String storage_unsynced(int count, String size) {
    return '未同步 $count 条 · $size';
  }

  @override
  String storage_syncCursor(int ack, int change) {
    return '同步游标 $ack/$change';
  }

  @override
  String get storage_unsyncedWarning => '大量数据仍占用本机待上传队列，可清理本机文件或等待同步节点接收。';

  @override
  String get storage_sheCircleSection => '她的朋友圈';

  @override
  String get storage_sheCircleHint => '仅与 owner 级设备交换蒸馏摘要；关闭类别后该类别不出机。';

  @override
  String get storage_exchangeEnabled => '启用记忆交换';

  @override
  String get storage_exchangeKinds => '交换类别';

  @override
  String get storage_kindPreference => '偏好';

  @override
  String get storage_kindOngoing => '进行中';

  @override
  String get storage_kindFact => '事实';

  @override
  String get storage_exchangeNow => '立即交换';

  @override
  String get storage_exchangeDone => '摘要已推送';

  @override
  String get storage_exchangeSkipped => '未推送（未开启、无条目或无 owner 设备）';

  @override
  String get storage_renameShe => '为本机的她命名';

  @override
  String get storage_renameSheHint => '多设备时可为每台的她起名（默认按场景）。';

  @override
  String get storage_sheNameSaved => '已更新本机 she 名称';

  @override
  String storage_peerTrust(String level) {
    return '信任：$level';
  }

  @override
  String storage_externalMemories(int count) {
    return '已收摘要 $count 条';
  }

  @override
  String get storage_presenceOffline => '暂无在线画像';

  @override
  String get storage_noOwnerPeers => '暂无 owner 级配对设备';

  @override
  String get storage_sharePresenceRoster => '向圈子分享 Agent 名单';

  @override
  String get storage_sharePresenceRosterHint =>
      '关闭时仅广播类别与数量；开启后 owner 可见本机 Agent 名称并可点名委托。';

  @override
  String storage_presenceAgents(String names) {
    return 'Agent：$names';
  }

  @override
  String get storage_pickDelegateAgent => '选择委托 Agent';

  @override
  String get chat_sessionMode => '会话模式';

  @override
  String get chat_planModeOn => '规划中';

  @override
  String get chat_planModeHint => '描述你想做什么，Agent 会先给计划';

  @override
  String get chat_planModeUnsupported => '该 Agent 没有原生规划模式';

  @override
  String get chat_sessionModeSwitchFailed => '切换会话模式失败';

  @override
  String get chat_mainModelUnset => '未设置模型';

  @override
  String get chat_mainModelSwitchFailed => '切换主模型失败';

  @override
  String get chat_peerDeviceOffline => '设备离线，暂不能切换模型';

  @override
  String get chat_modelConfiguredOnComputer => '这个 Agent 的模型在电脑上配置';

  @override
  String get chat_peerFastMode => 'Fast 模式';

  @override
  String get chat_peerFastModeHint => '响应更快，价格更高';

  @override
  String get chat_peerFastSwitchFailed => '切换 Fast 模式失败';

  @override
  String get chat_peerOptionSwitchFailed => '切换失败';

  @override
  String get common_discardUnsaved => '有未保存的修改，放弃更改？';

  @override
  String get chat_resetDmConfirm => '将向当前会话发送重置指令，清空远端上下文。';

  @override
  String get chat_resetGroupConfirm => '这将删除当前群会话的所有消息，此操作不可撤销。';

  @override
  String get chat_currentSessionCannotDelete => '正在查看，无法删除';

  @override
  String get chat_queueClearConfirm => '确定清空队列中的全部待发送消息？';

  @override
  String get chat_voiceSwipeToCancel => '上滑取消';

  @override
  String get chat_voiceReleaseToCancel => '松手取消';

  @override
  String get chat_voiceHoldToTalk => '按住说话';

  @override
  String get jadeSlip_deleteItemTitle => '删除待办';

  @override
  String get jadeSlip_deleteItemBody => '确定删除这条待办？';

  @override
  String get jadeSlip_deleteAttachmentTitle => '删除附件';

  @override
  String get jadeSlip_deleteAttachmentBody => '确定删除这个附件？文件会从储物袋中删除。';

  @override
  String get storage_browserDeleteFolderTitle => '删除文件夹';

  @override
  String storage_browserDeleteFolderConfirm(String path) {
    return '将删除文件夹 $path 及其内容，并移入回收站。确认？';
  }

  @override
  String get storage_browserDeletePermanentTitle => '永久删除';

  @override
  String storage_browserDeletePermanentConfirm(String path) {
    return '将永久删除 $path，不会进入回收站。确认？';
  }

  @override
  String get createGroup_invalidMaxRounds => '最大轮次请输入正整数';

  @override
  String get createGroup_failed => '创建群聊失败，请重试';

  @override
  String get groupDetail_saveFailed => '保存失败，请重试';

  @override
  String get scheduledTasks_saveFailed => '保存失败，请重试';

  @override
  String get scheduledTasks_executeFailed => '执行失败，请重试';

  @override
  String get chat_emptyStart => '发一条消息开始聊天';

  @override
  String get chat_emptyTitle => '还没有消息';

  @override
  String get chat_emptyGroupTitle => '开始群聊';

  @override
  String chat_emptyWithAgent(String name) {
    return '给 $name 发一条消息开始聊天';
  }

  @override
  String get chat_agentFallbackName => '智能体';

  @override
  String get chat_groupBoundSession => '群绑定会话';

  @override
  String login_retryIn(int seconds) {
    return '$seconds 秒后可再试';
  }

  @override
  String get contacts_loadFailed => '通讯录加载失败';

  @override
  String get contacts_noSearchResults => '没有匹配的结果';

  @override
  String get contacts_tabPeople => '联系人';

  @override
  String get contacts_tabDevices => '设备';

  @override
  String get contacts_unassigned => '未归属';

  @override
  String contacts_deviceCount(int count) {
    return '$count 台';
  }

  @override
  String get contacts_reconnect => '重新连接';

  @override
  String get contacts_reconnectFailed => '连不上主机，请检查主机是否在运行';

  @override
  String get contacts_noSessionTitle => '还没有连接主机';

  @override
  String get contacts_noSessionBody => '连接主机后才能看到它的 Agent、群聊和设备';

  @override
  String get contacts_connectHost => '连接主机';

  @override
  String get contacts_rosterRetry => '重试';

  @override
  String get contacts_actionSendMessage => '发消息';

  @override
  String get contacts_actionViewDetail => '查看详情';

  @override
  String get contacts_actionHideOnApp => '在通讯录中隐藏';

  @override
  String get contacts_actionShowOnApp => '在通讯录中显示';

  @override
  String get contacts_actionEnterGroup => '进入群聊';

  @override
  String get contacts_actionGroupDetail => '群详情';

  @override
  String get contacts_actionAddAgentHere => '在此节点添加 Agent';

  @override
  String get contacts_searchAgents => 'Agent';

  @override
  String get contacts_searchDevices => '设备';

  @override
  String get chat_attachImageFailed => '发送图片失败，请重试';

  @override
  String get chat_attachFileFailed => '发送文件失败，请重试';

  @override
  String get chat_attachFilesPartialFailed => '有文件没能添加，请重试';

  @override
  String get chat_sessionsLoadFailed => '加载会话失败，请重试';

  @override
  String get chat_groupSessionsLoadFailed => '加载群组会话失败，请重试';

  @override
  String get chat_downloadFailed => '下载失败，请重试';

  @override
  String get chat_openFileFailed => '无法打开这个文件';

  @override
  String get chat_fileNotFound => '找不到这个文件';

  @override
  String get chat_fileTooLargeToOpen => '文件太大，无法在这里打开';

  @override
  String get chat_storeFileMissing => '找不到储物袋里的这个文件';

  @override
  String get chat_storeLocationFailed => '无法在储物袋中定位这个文件';

  @override
  String get peer_pairingFailedRetry => '配对失败，请重试';

  @override
  String get peerSettings_trustUpdateFailed => '修改信任级别失败，请重试';

  @override
  String get groupMemberDetail_adminFailed => '修改管理员失败，请重试';

  @override
  String get scheduledTasks_actionFailed => '操作失败，请重试';

  @override
  String get pouch_title => '选择储物袋';

  @override
  String get pouch_intro => '选一只储物袋登录。登录态会留下来，业务帧用这次登录的密钥加密。';

  @override
  String get pouch_hostSection => '主机';

  @override
  String get pouch_pouchSection => '这台主机上的袋子';

  @override
  String get pouch_thisComputer => '这台电脑';

  @override
  String get pouch_startCli => '启动 shepaw';

  @override
  String get pouch_redetect => '重新检测';

  @override
  String get pouch_noPouches => '还没有袋子';

  @override
  String get pouch_newName => '新袋子的名字';

  @override
  String get pouch_createAndEnter => '新建并进入';

  @override
  String get pouch_current => '当前';

  @override
  String get pouch_busy => '请稍候';

  @override
  String get pouch_loginFailed => '登录失败';

  @override
  String get pouch_createFailed => '没能建好袋子';

  @override
  String get pouch_nameRequired => '袋子需要一个名字';

  @override
  String get pouch_hostOffline => '连不上这台主机';

  @override
  String get pouch_startFailed => '没能启动 shepaw';

  @override
  String get pouch_pairFirst => '先和一台装了 shepaw 的电脑配对';

  @override
  String get pouch_pair => '去配对';

  @override
  String get pouch_addHost => '添加主机';

  @override
  String get pouch_reloginTitle => '主机要求重新登录';

  @override
  String get pouch_reloginBody => '输入主机密码，恢复后会自动继续';

  @override
  String get pouch_reloginAction => '去登录';

  @override
  String get settings_switchPouch => '切换储物袋';

  @override
  String settings_switchPouchCurrent(String pouch, String host) {
    return '当前：$pouch · $host';
  }

  @override
  String get settings_renamePouch => '储物袋名称';

  @override
  String settings_renamePouchFailed(String reason) {
    return '没能改名：$reason';
  }

  @override
  String get settings_switchPouchConfirmTitle => '切换储物袋';

  @override
  String get settings_switchPouchConfirm =>
      '会断开当前主机，并清除这台设备上的登录凭据。当前会话会结束，未发送的草稿和待审批也会离开这一页，之后需要重新登录。';

  @override
  String get addAgent_title => '添加 Agent 实例';

  @override
  String get addAgent_device => '设备';

  @override
  String get addAgent_engine => '引擎';

  @override
  String get addAgent_sessionMode => '会话模式';

  @override
  String get addAgent_name => '名称';

  @override
  String get addAgent_cwd => '工作目录';

  @override
  String get addAgent_browse => '浏览';

  @override
  String get addAgent_additional => '附加目录';

  @override
  String get addAgent_addDirectory => '添加目录';

  @override
  String get addAgent_submit => '创建并打开';

  @override
  String get addAgent_noEngines => '这台设备上还没有装好的引擎';

  @override
  String get addAgent_syncing => '已创建，名单同步中';

  @override
  String get addAgent_searchEngines => '搜索引擎';

  @override
  String get addAgent_online => '在线';

  @override
  String get addAgent_offline => '离线';

  @override
  String get addAgent_available => '可用';

  @override
  String get addAgent_unavailable => '不可用';

  @override
  String get addAgent_configure => '去配置';

  @override
  String addAgent_setupTitle(String name) {
    return '配置 $name';
  }

  @override
  String get addAgent_setupIntro => '这台主机上还不能启动这个引擎。按文档装好并登录之后，回到添加页面再选一次。';

  @override
  String get addAgent_node => '节点';

  @override
  String addAgent_nodeOffline(String name) {
    return '$name 离线，重新连上之前不能在上面添加实例';
  }

  @override
  String addAgent_setupIntroOnNode(String node) {
    return '$node 上还不能启动这个引擎。在这个节点上按文档装好并登录之后，回到添加页面再选一次。';
  }

  @override
  String get addAgent_setupCommand => '启动命令';

  @override
  String get addAgent_openDocs => '查看文档';

  @override
  String get addAgent_redetect => '重新检测';

  @override
  String get pouchGate_initTitle => '创建储物袋';

  @override
  String get pouchGate_initBody => '这台电脑会成为主机。名称只是给人看的，储物袋 ID 才是身份。';

  @override
  String get pouchGate_unlockTitle => '进入储物袋';

  @override
  String get pouchGate_unlockBody => '选择要进入的储物袋，再输入密码。';

  @override
  String get pouchGate_name => '储物袋名称';

  @override
  String get pouchGate_nameHint => '例如：我的储物袋';

  @override
  String get pouchGate_create => '创建并进入';

  @override
  String get pouchGate_enter => '进入';

  @override
  String get pouchGate_missing => '没有这只储物袋';

  @override
  String get pouchGate_ambiguous => '有多只同名储物袋。名称不是身份，请改用上次进入的那一只。';

  @override
  String get pouchGate_remote => '主机在另一台电脑上';

  @override
  String get hostConfig_title => '主机配置';

  @override
  String get hostConfig_subtitle => '外网 Channel，让别的网络上的手机连上这台主机';

  @override
  String get hostConfig_enabled => '启用外网连接';

  @override
  String get hostConfig_server => 'Channel 服务地址';

  @override
  String get hostConfig_serverHint => 'https://channel.example.com';

  @override
  String get hostConfig_id => 'Channel ID';

  @override
  String get hostConfig_secret => '密钥';

  @override
  String get hostConfig_alias => '别名';

  @override
  String get hostConfig_aliasHint => '可选。有别名时外网地址用 /c/别名';

  @override
  String get hostConfig_publicUrl => '外网地址';

  @override
  String get hostConfig_hint => '保存后主机会连上 Channel。同一局域网仍走本机地址，外网手机用上面的地址配对。';

  @override
  String get hostConfig_saved => '已保存';

  @override
  String get hostConfig_needCli => '这台电脑上没有主机程序';

  @override
  String hostConfig_failed(String error) {
    return '保存失败: $error';
  }

  @override
  String get hostSetup_title => '把主机放在哪里？';

  @override
  String get hostSetup_intro => '主机保存你的储物袋、惜宝和智能体，需要一直开着。';

  @override
  String get hostSetup_thisComputer => '用这台电脑当主机';

  @override
  String get hostSetup_thisComputerDesc => '安装应用自带的 Shepaw 主机并启动';

  @override
  String get hostSetup_recommended => '推荐';

  @override
  String get hostSetup_installAndStart => '一键安装并开始';

  @override
  String get hostSetup_remote => '连接另一台电脑上的主机';

  @override
  String get hostSetup_remoteDesc => '主机已经装在家里或公司的电脑上';

  @override
  String get hostSetup_goConnect => '去连接';

  @override
  String get hostSetup_redetect => '我已经装过 shepaw · 重新检测';

  @override
  String get hostSetup_afterCopy => '装好后点重新检测';

  @override
  String get hostSetup_switchRemote => '不想放在这台电脑？连接另一台电脑上的主机';

  @override
  String get hostInstall_copyCommand => '复制安装命令';

  @override
  String get hostStart_starting => '正在启动主机…';

  @override
  String get onboarding_agentCardTitle => '让惜宝有帮手';

  @override
  String get onboarding_agentCardBody => '在主机上添加一个编程智能体，比如 Claude Code、Codex。';

  @override
  String get onboarding_agentCardLater => '稍后';

  @override
  String get remoteHost_intro => '在主机那台电脑上打开终端，执行：';

  @override
  String get remoteHost_pasteHint => '把终端里打印出来的 shepaw://peer?... 链接粘贴到下面：';

  @override
  String get remoteHost_connect => '连接';

  @override
  String get remoteHost_scan => '扫描二维码';

  @override
  String get remoteHost_offline => '主机已记下，但现在连不上。确认那台电脑开着、和这台在同一网络，或者已经开启隧道';

  @override
  String get remoteHost_enterAnyway => '仍然进入';

  @override
  String get pouch_notInstalled => '未安装 · 去安装';

  @override
  String get pouch_defaultName => '我的储物袋';

  @override
  String get phoneAuth_setTitle => '先在电脑上创建储物袋';

  @override
  String get phoneAuth_setBody => '这台主机还没有初始化。在电脑上打开惜宝，创建储物袋并设置密码，然后回到这里。';

  @override
  String get phoneAuth_confirmTitle => '确认登录密码';

  @override
  String get phoneAuth_confirmBody => '这只储物袋已经设了密码，配对之后再确认一次。';

  @override
  String get phoneAuth_loginBody => '输入储物袋名称和密码。名称只是给人看的，身份是储物袋 ID。';

  @override
  String get phoneAuth_forgotBody =>
      '手机不能重设密码。在主机那台电脑上执行 shepaw password set，或打开那台电脑上的惜宝，用「忘记密码」重设。';

  @override
  String get phoneAuth_repair => '重新配对';

  @override
  String get phoneAuth_setAndEnter => '我已经创建好了';

  @override
  String get phoneAuth_hostResetTitle => '重设主机密码';

  @override
  String get phoneAuth_hostResetBody =>
      '这会改掉主机上的登录密码，之后每台手机和电脑都用新密码。也可以在终端执行 shepaw password set。';

  @override
  String get phoneAuth_newPassword => '新密码';

  @override
  String get phoneAuth_confirmPassword => '再输入一次';

  @override
  String pouch_namedBag(String name) {
    return '$name的储物袋';
  }

  @override
  String flow_kindSeq(String id) {
    return '依次 · $id';
  }

  @override
  String flow_kindPar(int count) {
    return '并行 · $count 项';
  }

  @override
  String flow_kindLoop(String id) {
    return '循环 · $id';
  }

  @override
  String flow_kindLoopRound(int round) {
    return '循环 · 第 $round 轮';
  }

  @override
  String flow_kindIf(String id) {
    return '条件 · $id';
  }

  @override
  String flow_kindMap(String id) {
    return '逐项 · $id';
  }

  @override
  String flow_kindPlan(String id) {
    return '运行时生成 · $id';
  }

  @override
  String flow_kindCall(String id) {
    return '子流程 · $id';
  }

  @override
  String flow_kindGate(String id) {
    return '等你确认 · $id';
  }

  @override
  String flow_kindSet(String id) {
    return '赋值 · $id';
  }

  @override
  String flow_kindOther(String kind, String id) {
    return '$kind · $id';
  }

  @override
  String get flow_nodePending => '等待';

  @override
  String get flow_nodeRunning => '进行中';

  @override
  String get flow_nodeDone => '完成';

  @override
  String get flow_nodeHalted => '已停下';

  @override
  String get flow_nodeFailed => '失败';

  @override
  String get flow_nodeSkipped => '跳过';

  @override
  String get flow_nodeCancelled => '已取消';

  @override
  String get flow_runRunning => '进行中';

  @override
  String get flow_runSucceeded => '已完成';

  @override
  String get flow_runFailed => '失败';

  @override
  String get flow_runCancelled => '已取消';

  @override
  String get flow_runTitle => '工作流运行';

  @override
  String get flow_cancelRun => '取消运行';

  @override
  String get flow_cancelRunTitle => '取消这次运行？';

  @override
  String get flow_cancelRunBody => '正在做的步骤会被叫停，已经完成的不受影响。';

  @override
  String get flow_keepWaiting => '再等等';

  @override
  String get flow_refresh => '刷新';

  @override
  String get flow_runLoadFailed => '读不到这次运行（主机不在线或运行不存在）';

  @override
  String get flow_noData => '没有数据';

  @override
  String get flow_answerFailed => '作答失败';

  @override
  String get flow_cancelFailed => '取消失败';

  @override
  String get flow_hostNoReply => '主机没有回应';

  @override
  String flow_statusLine(String status) {
    return '状态：$status';
  }

  @override
  String flow_attemptSuffix(int n) {
    return ' · 第 $n 次尝试';
  }

  @override
  String get flow_viewSession => '查看会话';

  @override
  String get flow_sessionPreparing => '正在准备会话，请稍后再点';

  @override
  String flow_tasksUsed(int count) {
    return '已派活 $count 次';
  }

  @override
  String get folder_group => '群聊';

  @override
  String get folder_delegated => '其他 Agent 发起';

  @override
  String get folder_flow => '工作流';

  @override
  String get folder_ide => '引擎客户端';

  @override
  String get folder_terminal => '引擎终端';

  @override
  String folder_tileTitle(String label, int count) {
    return '$label · $count';
  }

  @override
  String get folder_retry => '读取失败，点此重试';

  @override
  String get folder_empty => '这里还没有会话';

  @override
  String get folder_loadMore => '加载更多';

  @override
  String get folder_fork => '分叉到私聊';

  @override
  String get folder_more => '更多';

  @override
  String get folder_forked => '已分叉到私聊';

  @override
  String get folder_forkFailed => '分叉失败';

  @override
  String folder_runHeader(String run) {
    return '运行 $run';
  }

  @override
  String folder_node(String node) {
    return '节点 $node';
  }

  @override
  String folder_from(String agent) {
    return '来自 $agent';
  }

  @override
  String folder_messageCount(int count) {
    return '$count 条';
  }

  @override
  String get folder_groupViewTitle => '群聊中的发言';

  @override
  String get folder_groupViewEmpty => '这个 Agent 在这个群会话里还没有发言';

  @override
  String get folder_historyEmpty => '主机上没有这个会话可显示的记录';

  @override
  String get folder_chipPrivate => '私聊';

  @override
  String get folder_chipGroup => '群聊';

  @override
  String get folder_chipDelegated => 'Agent 发起';

  @override
  String get folder_chipFlow => '工作流';

  @override
  String get folder_chipIde => 'IDE';

  @override
  String get folder_chipTerminal => '终端';

  @override
  String get folder_readOnlyHintDesktop => '只读记录 · 悬停点击 ⋮ 可分叉到私聊';

  @override
  String get folder_readOnlyHintMobile => '只读记录 · 长按可分叉到私聊';

  @override
  String get folder_unknownAgent => '其他 Agent';

  @override
  String get folder_unknownSession => '会话记录';

  @override
  String flow_designTitle(String name) {
    return '设计：$name';
  }

  @override
  String flow_revisionLabel(int n) {
    return '第 $n 版';
  }

  @override
  String get flow_rehearse => '演练';

  @override
  String get flow_rehearseStop => '结束演练';

  @override
  String get flow_rehearsing => '演练中：不调用任何 Agent';

  @override
  String flow_rehearseFailed(String error) {
    return '演练走不通：$error';
  }

  @override
  String get flow_diffToggle => '与上一版对比';

  @override
  String flow_diffSummary(int count) {
    return '$count 处改动';
  }

  @override
  String get flow_diffNone => '没有改动';

  @override
  String get flow_diffAdded => '新增';

  @override
  String flow_diffRemoved(String ids) {
    return '已删除：$ids';
  }

  @override
  String get flow_diffChanged => '有改动';

  @override
  String get flow_save => '保存';

  @override
  String flow_saved(int n) {
    return '已保存为第 $n 版';
  }

  @override
  String get flow_saveFailed => '保存失败';

  @override
  String flow_conflictOverwrite(int revision) {
    return '覆盖为第 $revision 版之后的新一版';
  }

  @override
  String get flow_conflictSaveAs => '另存为';

  @override
  String flow_hasProblems(int count) {
    return '还有 $count 个问题，先改好再保存';
  }

  @override
  String get flow_inspectorApply => '应用';

  @override
  String get flow_inspectorDelete => '删除这一步';

  @override
  String get flow_wrapPar => '包成并行';

  @override
  String get flow_wrapLoop => '包成循环';

  @override
  String get flow_unwrap => '拆开';

  @override
  String get flow_addAfter => '在后面加一步';

  @override
  String get flow_newStepPrompt => '新的一步';

  @override
  String get flow_editFailed => '这个改动做不了';

  @override
  String get flow_designLoadFailed => '读不到这个流程';

  @override
  String get flow_libraryTitle => '流程库';

  @override
  String get flow_outlineMoveUp => '上移';

  @override
  String get flow_outlineMoveDown => '下移';

  @override
  String get flow_outlineCollapse => '展开 / 收起';

  @override
  String get flow_outlineThen => '则';

  @override
  String get flow_outlineElse => '否则';

  @override
  String get flow_new => '新建';

  @override
  String get flow_newTitle => '新建流程';

  @override
  String get flow_newName => '流程名';

  @override
  String get flow_newNameHint => '字母、数字、下划线、点、短横线';

  @override
  String get flow_newNameInvalid => '只能用字母、数字、下划线、点、短横线';

  @override
  String get flow_newNameReserved => '这个名字是系统占着的，换一个';

  @override
  String get flow_newNameTaken => '已经有同名的流程了，换一个';

  @override
  String get flow_newBlank => '空白流程';

  @override
  String get flow_newBlankHint => '从一个空流程开始，自己加步骤';

  @override
  String get flow_executorLabel => '谁来做';

  @override
  String get flow_executorRole => '角色';

  @override
  String get flow_executorAgent => 'Agent';

  @override
  String get flow_executorPickAgent => '选一个 Agent';

  @override
  String get flow_executorShe => '惜宝';

  @override
  String get flow_draftRestoreTitle => '有没保存的改动';

  @override
  String get flow_draftRestoreBody => '上次改的还没保存。要接着改吗？';

  @override
  String get flow_draftRestore => '接着改';

  @override
  String get flow_draftDiscard => '不用了';

  @override
  String get flow_draftSwitchBody => '这个流程还有改了没保存的地方，切走会丢掉它们。';

  @override
  String get flow_draftSwitchGo => '仍然切走';

  @override
  String get flow_undo => '撤销';

  @override
  String get flow_redo => '重做';

  @override
  String flow_diagnosticsTitle(int count) {
    return '$count 条诊断';
  }

  @override
  String get flow_diagnosticsNone => '没有诊断：这份定义没问题';

  @override
  String get flow_diagnosticsCopy => '复制';

  @override
  String get flow_diagnosticsCopied => '已复制';

  @override
  String get flow_newSource => '从哪开始';

  @override
  String get flow_newSourceBlank => '空白';

  @override
  String get flow_newSourceTemplate => '内置模板';

  @override
  String get flow_templateModified => '已修改';

  @override
  String get flow_newSourceCopy => '复制现有';

  @override
  String get flow_headerTitle => '流程设置';

  @override
  String get flow_renameTitle => '修改流程名';

  @override
  String get flow_renameAction => '改名';

  @override
  String get flow_renameLeftover => '新名字已经存上，但原来的那份没能删掉';

  @override
  String get flow_headerBasics => '基本信息';

  @override
  String get flow_headerDescription => '说明';

  @override
  String get flow_headerMaxTasks => '最多派多少活（0 不限）';

  @override
  String get flow_headerTimeout => '总超时';

  @override
  String get flow_headerInputs => '输入';

  @override
  String get flow_headerInputName => '输入名';

  @override
  String get flow_headerInputType => '类型';

  @override
  String get flow_headerInputRequired => '必填';

  @override
  String get flow_headerInputDefault => '默认值';

  @override
  String get flow_headerAddInput => '加一个输入';

  @override
  String get flow_headerRoles => '角色';

  @override
  String get flow_headerRoleName => '角色名';

  @override
  String get flow_headerRoleDesc => '说明';

  @override
  String get flow_headerAddRole => '加一个角色';

  @override
  String get flow_headerOutputs => '输出';

  @override
  String get flow_headerOutputName => '输出名';

  @override
  String get flow_headerOutputTemplate => '模板';

  @override
  String get flow_headerAddOutput => '加一个输出';

  @override
  String get flow_headerOpen => '流程设置';

  @override
  String get flow_refInsert => '插入引用';

  @override
  String get flow_historyTitle => '历史版本';

  @override
  String get flow_historyCurrent => '当前版本';

  @override
  String get flow_historyNoDiff => '和当前版本没有差异';

  @override
  String get flow_historyUseAsDraft => '以此版为草稿';

  @override
  String get flow_historyOpen => '历史版本';

  @override
  String get flow_runsTitle => '最近运行';

  @override
  String get flow_runsTab => '运行记录';

  @override
  String get flow_runPickHint => '从左侧选一条运行记录';

  @override
  String get flow_runsEmpty => '还没有运行过';

  @override
  String get flow_runsUnknownTime => '时间未知';

  @override
  String get flow_runsJustNow => '刚刚';

  @override
  String flow_runsMinutesAgo(int count) {
    return '$count 分钟前';
  }

  @override
  String flow_runsHoursAgo(int count) {
    return '$count 小时前';
  }

  @override
  String flow_runsDaysAgo(int count) {
    return '$count 天前';
  }

  @override
  String get flow_fieldRequired => '这个是必填的';

  @override
  String get flow_fieldPickInput => '引用一个整数输入';

  @override
  String get flow_fieldPickFlow => '从流程库选一个子流程';

  @override
  String get flow_fieldCondExpr => '表达式';

  @override
  String get flow_fieldCondJudge => '让人判断';

  @override
  String get flow_fieldCondWho => '问谁（如 owner）';

  @override
  String get flow_fieldCondAsk => '问题';

  @override
  String get flow_fieldAddRow => '加一行';

  @override
  String get flow_fieldKey => '名';

  @override
  String get flow_fieldValue => '值';

  @override
  String get flow_fieldType => '类型';

  @override
  String get flow_fieldEnum => '枚举';

  @override
  String get flow_fieldEnumValues => '可选项（逗号分隔）';

  @override
  String get flow_outlineMenu => '更多操作';

  @override
  String get flow_outlineAddChild => '加子步骤';

  @override
  String get flow_outlineRetype => '改类型';

  @override
  String get flow_outlineIndent => '缩进';

  @override
  String flow_outlineMoveInto(String id) {
    return '移进「$id」';
  }

  @override
  String get flow_outlineWrapWith => '和上一步一起包成';

  @override
  String get flow_outlineMoveToBranch => '移到另一支';

  @override
  String flow_startTitle(String name) {
    return '运行 $name';
  }

  @override
  String get flow_startRun => '运行';

  @override
  String flow_startRunsSaved(int revision) {
    return '开跑用的是库里保存的第 $revision 版，不是你正在改的草稿';
  }

  @override
  String get flow_startSaveFirst => '先保存成新一版再跑';

  @override
  String flow_startInputRequired(String name) {
    return '「$name」是必填的';
  }

  @override
  String flow_startRoleUnbound(String role) {
    return '角色「$role」还没选 Agent';
  }

  @override
  String get flow_startRolesAutoBound => '由群成员角色自动绑定';

  @override
  String flow_outlineDeleteBody(String id) {
    return '删掉 `$id` 和它下面的所有步骤。';
  }

  @override
  String get flow_libraryEmpty => '还没有流程';

  @override
  String get flow_workspaceNoHost => '没有连上主机';

  @override
  String get flow_workspaceSubtitle => '编排、演练、运行工作流';

  @override
  String get flow_startFailed => '开跑失败';

  @override
  String get flow_talkHint => '说说要怎么改这几个节点';

  @override
  String get flow_talkHintNoSelection => '长按节点选中它，再说要怎么改';

  @override
  String get flow_talkSend => '发给群主';

  @override
  String get flow_talkSelectHint => '长按节点可选中（可多选）';

  @override
  String get flow_rehearseChoose => '走到这儿要你选一下';

  @override
  String get flow_deleteRun => '删除运行';

  @override
  String get flow_deleteRunTitle => '删除这次运行？';

  @override
  String get flow_deleteRunBody => '运行记录、节点的输出和它的节点会话都会清掉，这一步做不回来。';

  @override
  String get flow_deleteRunFailed => '删除失败';

  @override
  String get sessionSearchFoldedSection => '群聊 / 工作流 / 引擎会话';

  @override
  String get flow_validate => '校验';

  @override
  String get flow_source => '源码';

  @override
  String get flow_sourceCommentHint => '改完应用会重新生成整份定义，注释不会保留';

  @override
  String get flow_readOnlyHostHint => '这台主机不支持部分编辑操作，当前为只读；升级主机后可编辑';

  @override
  String get flow_sourceApply => '用这份';

  @override
  String get flow_patchNode => '改写还没跑到的部分';

  @override
  String get flow_patchApply => '交给主机改写';

  @override
  String get flow_patchNotFound => '这段改不了（找不到它所在的容器）';

  @override
  String get flow_patchNotAList => '要写成一组步骤（JSON 数组）';

  @override
  String get flow_patchFailed => '改写失败';

  @override
  String get sessionSearchTitle => '搜索会话';

  @override
  String get sessionSearchHint => '私聊、群聊、工作流、终端都在这儿找';

  @override
  String get sessionSearchEmpty => '没有找到匹配的会话';

  @override
  String unlock_welcomeBack(String name) {
    return '欢迎回来，$name';
  }

  @override
  String get unlock_welcomeBackPlain => '欢迎回来';

  @override
  String unlock_hostLine(String host) {
    return '主机 $host';
  }

  @override
  String get unlock_hostThisComputer => '这台电脑';

  @override
  String get unlock_hostLocal => '本机';

  @override
  String get unlock_hostRemote => '远端';

  @override
  String get unlock_enter => '进入';

  @override
  String get unlock_entering => '正在进入…';

  @override
  String get unlock_whyCredential => '主机密码改过，或这台设备被移除过，请重新输入';

  @override
  String get unlock_whyRestarted => '主机重启了，输入密码后会接着刚才的对话';

  @override
  String get unlock_whyInvite => '加入码已失效，请输入主机密码，或在已登录的设备上换一个加入码';

  @override
  String unlock_lockedCountdown(String seconds) {
    return '$seconds 秒后再试';
  }

  @override
  String get unlock_wrongPassword => '密码不对';

  @override
  String get unlock_tooManyAttempts => '试错太多次';

  @override
  String get unlock_forgot => '忘记密码？';

  @override
  String get unlock_switchHost => '换一台主机';

  @override
  String get unlock_chooseHost => '选择主机';

  @override
  String get unlock_needPassword => '需要输入主机密码';

  @override
  String get password_label => '主机密码';

  @override
  String get password_minLength => '至少 6 位';

  @override
  String get password_capsLock => '大写已开启';

  @override
  String get password_show => '显示密码';

  @override
  String get password_hide => '隐藏密码';

  @override
  String get hostStatus_online => '在线';

  @override
  String get hostStatus_connecting => '连接中…';

  @override
  String get hostStatus_offline => '连不上';

  @override
  String get hostOffline_local => '这台电脑上的主机没有响应';

  @override
  String hostOffline_remote(String host) {
    return '连不上 $host。确认那台电脑开着、在同一网络，或者已经开启隧道';
  }

  @override
  String get gate_errorGeneric => '没能登录，请稍后再试';

  @override
  String get gate_errorUnreachable => '连不上主机';

  @override
  String get gate_errorInvite => '加入码已失效，请输主机密码';

  @override
  String get gate_errorPouchMissing => '主机上找不到你的储物袋，它可能被重建过';

  @override
  String get gate_errorPasswordFile => '主机的密码文件坏了';

  @override
  String get gate_errorHostOutdated => '主机版本太旧，请在主机上执行 shepaw update';

  @override
  String get gate_details => '详情';

  @override
  String get gate_retry => '重试';

  @override
  String get gate_camera => '需要相机权限才能扫码';

  @override
  String get forgot_localTitle => '重设主机密码';

  @override
  String get forgot_localBody => '在这台电脑上重设主机密码。其他设备当前的登录还能用到过期，之后要输新密码或者扫加入码。';

  @override
  String get forgot_remoteBody =>
      '密码只能在主机那台电脑上重设。打开那台电脑上的惜宝，点「忘记密码」；或者在那台电脑的终端执行 shepaw password set';

  @override
  String get forgot_remoteTitle => '在主机上重设';

  @override
  String get forgot_remoteLead => '密码只能在主机那台电脑上重设。';

  @override
  String get forgot_remoteApp => '打开那台电脑上的惜宝，点「忘记密码」。';

  @override
  String get forgot_remoteTerminal => '或者在那台电脑的终端执行';

  @override
  String get gate_cameraSettings => '去设置开启';

  @override
  String get gate_usePaste => '改用粘贴';

  @override
  String get gate_splashStarting => '正在启动…';

  @override
  String get gate_splashStartingHost => '正在启动主机…';

  @override
  String gate_splashConnecting(String host) {
    return '正在连接 $host…';
  }

  @override
  String get gate_splashRestoring => '正在恢复登录…';

  @override
  String get gate_skipOffline => '跳过，先进主页（离线）';

  @override
  String get welcome_title => '欢迎使用惜宝';

  @override
  String get welcome_desktopIntro => '你的数据、惜宝和智能体都放在「主机」上。主机需要一直开着，先选一台。';

  @override
  String get welcome_thisComputer => '这台电脑';

  @override
  String get welcome_thisComputerDesc => '适合常开的台式机，或者不常合盖的笔记本';

  @override
  String get welcome_useThisComputer => '用这台电脑';

  @override
  String get welcome_recommended => '推荐';

  @override
  String get welcome_otherComputer => '另一台电脑';

  @override
  String get welcome_otherComputerDesc => '主机已经装在家里或公司的电脑上';

  @override
  String get welcome_goConnect => '去连接';

  @override
  String get welcome_changeLater => '以后可以在「设置 → 主机」里更换';

  @override
  String get connect_title => '连接另一台电脑上的主机';

  @override
  String get connect_step1 => '在主机那台电脑上打开惜宝：设置 → 主机 → 添加设备，会出现加入码';

  @override
  String get connect_step1Terminal => '那台电脑没装惜宝 App？在终端执行：';

  @override
  String get connect_step2 => '把加入链接粘贴到这里';

  @override
  String get connect_clipboardDetected => '已从剪贴板读取';

  @override
  String get connect_invalidLink => '这不是有效的加入链接';

  @override
  String get connect_button => '连接';

  @override
  String connect_connecting(String host) {
    return '正在加入 $host…';
  }

  @override
  String connect_savedButOffline(String host) {
    return '已记下 $host，但现在连不上';
  }

  @override
  String get connect_offlineHint => '确认那台电脑开着、在同一网络，或者已经开启隧道';

  @override
  String get connect_tryAgain => '再试一次';

  @override
  String get connect_stillOffline => '还是连不上';

  @override
  String get connect_enterOffline => '先进入（离线）';

  @override
  String connect_joined(String pouch) {
    return '已加入 $pouch';
  }

  @override
  String get hostInstall_title => '正在准备这台电脑上的主机';

  @override
  String get hostInstall_stepInstall => '安装主机程序';

  @override
  String get hostInstall_stepStart => '启动主机';

  @override
  String get hostInstall_stepConnect => '连接主机';

  @override
  String hostInstall_bundled(String version) {
    return '应用自带 $version';
  }

  @override
  String get hostInstall_installFailed => '没能把主机程序放进这台电脑';

  @override
  String get hostInstall_installedIt => '我装好了';

  @override
  String get hostInstall_startFailed => '主机没有启动起来';

  @override
  String get hostInstall_unresponsive => '主机启动了，但没有响应';

  @override
  String get hostInstall_restart => '重启主机';

  @override
  String get hostInstall_openLog => '打开日志';

  @override
  String get hostInstall_useOther => '不想放在这台电脑？连接另一台电脑上的主机';

  @override
  String get createPassword_title => '设置主机密码';

  @override
  String get createPassword_body => '别的设备第一次连这台主机时，可以扫码加入，也可以输这个密码。这台电脑会记住登录。';

  @override
  String get createPassword_nickname => '称呼';

  @override
  String createPassword_nicknameHint(String name) {
    return '会显示为「$name」';
  }

  @override
  String get createPassword_submit => '完成设置';

  @override
  String get done_title => '准备好了';

  @override
  String get done_phonePrompt => '要在手机上也用惜宝吗？';

  @override
  String get done_phoneSteps => '1. 手机上安装并打开惜宝\n2. 点「扫码加入」\n3. 扫这个码，直接进入';

  @override
  String get done_enter => '进入惜宝';

  @override
  String get done_later => '以后再说';

  @override
  String get welcome_phoneTitle => '加入你的主机';

  @override
  String get welcome_phoneIntro => '惜宝的数据放在你的电脑上，扫电脑上的加入码就能用。';

  @override
  String get welcome_scan => '扫码加入';

  @override
  String get welcome_paste => '粘贴加入链接';

  @override
  String get welcome_whereCode => '加入码在哪？';

  @override
  String get welcome_whereCodeBody => '电脑上打开惜宝：设置 → 主机 → 添加设备';

  @override
  String get welcome_noDesktop => '电脑还没装惜宝？去 shepaw.com 下载';

  @override
  String get welcome_joinFailed => '没能连上这台主机，可以再试一次';

  @override
  String get waitHost_title => '这台主机还没设置好';

  @override
  String get waitHost_body => '在电脑上打开惜宝，按提示设置主机密码，设置好之后这里会自动继续。';

  @override
  String get waitHost_checkNow => '现在检查';

  @override
  String get waitHost_stale => '还在等吗？设置好后点下面的按钮';

  @override
  String get joinCode_title => '添加设备';

  @override
  String get joinCode_body => '用另一台设备扫这个码，直接进入，不用输密码';

  @override
  String joinCode_expiresIn(String time) {
    return '$time 后失效';
  }

  @override
  String get joinCode_refresh => '换一个';

  @override
  String get joinCode_replaced => '这个码已被新的码替代';

  @override
  String get joinCode_expired => '加入码已过期';

  @override
  String joinCode_joined(String device) {
    return '$device 已加入';
  }

  @override
  String get joinCode_notYou => '不是你？移除';

  @override
  String get joinCode_loopback => '主机现在只允许这台电脑连接，其他设备连不上';

  @override
  String get joinCode_unsupported => '主机版本太旧，暂不支持加入码';

  @override
  String get joinCode_copyLink => '复制链接';

  @override
  String get appLock_title => '惜宝已锁定';

  @override
  String appLock_unlock(String method) {
    return '使用 $method 解锁';
  }

  @override
  String get appLock_reason => '验证身份以打开惜宝';

  @override
  String get settings_privacy => '隐私与安全';

  @override
  String get settings_appLock => '打开惜宝时验证身份';

  @override
  String get settings_appLockSub => '手机默认开，电脑默认关';

  @override
  String get settings_appLockNotSupported => '这台设备没有设置锁屏方式';

  @override
  String settings_biometricUnlock(String method) {
    return '用 $method 解锁主机';
  }

  @override
  String get settings_biometricUnlockSub => '凭据失效时仍需输入主机密码';

  @override
  String get gate_enterOffline => '先进主页（离线）';

  @override
  String get agentDetail_runtimeSection => '运行设置';

  @override
  String get agentDetail_workspaceSection => '工作区';

  @override
  String get agentDetail_primaryWorkspace => '主工作区';

  @override
  String agentDetail_additionalWorkspace(int index) {
    return '附加工作区 $index';
  }

  @override
  String get agentDetail_noWorkspace => '尚未挂载工作区';

  @override
  String get agentDetail_workspaceEditHint => '可在编辑页设置';

  @override
  String get agentDetail_setPrimaryWorkspace => '设置主工作区';

  @override
  String get agentDetail_addWorkspace => '添加附加工作区';

  @override
  String get agentDetail_removeWorkspace => '移除附加工作区';

  @override
  String agentDetail_removeWorkspaceConfirm(String path) {
    return '确定移除：\n$path';
  }

  @override
  String get agentDetail_workspaceRestartHint => '修改后运行中的实例会自动重启';

  @override
  String get agentDetail_workspaceUpdated => '工作区已更新';

  @override
  String agentDetail_workspaceUpdateFailed(String error) {
    return '更新失败：$error';
  }

  @override
  String get agentDetail_workspaceUnresolved => '无法解析该工作区路径';

  @override
  String get agentDetail_workspaceDuplicate => '该目录已在附加工作区中';

  @override
  String get agentDetail_noWorkspaceToOpen => '该 Agent 还没有挂载工作区';

  @override
  String agentDetail_openWorkspaceFailed(String error) {
    return '无法打开工作区：$error';
  }

  @override
  String get agentDetail_browseUnsupported => 'Hub 未响应目录浏览，请升级并重启 peer 服务后重试';

  @override
  String get agentDetail_techInfo => '技术信息';

  @override
  String get agentDetail_agentId => 'Agent ID';

  @override
  String get agentDetail_hostAgentId => '主机上的 ID';

  @override
  String get agentDetail_node => '节点';

  @override
  String get agentDetail_nodeOffline => '节点离线';

  @override
  String get agentDetail_hostOffline => '主机离线';

  @override
  String get agentDetail_nameFromHost => '名称由主机提供';

  @override
  String get agentDetail_dangerSection => '危险操作';

  @override
  String get agentDetail_removeFromHost => '从主机移除';

  @override
  String get agentDetail_removeFromHostConfirm =>
      '将从主机上删除这个实例，无法恢复。本机的聊天记录会保留。';

  @override
  String get agentDetail_hideOnApp => '在本机隐藏';

  @override
  String get agentDetail_hideOnAppHint =>
      '隐藏后不再出现在本机的联系人与会话列表；可在 设置 › 主机 › Agent 管理 中恢复显示。';

  @override
  String get agentDetail_addSheModel => '添加模型';

  @override
  String get agentDetail_modeHint => '与聊天输入框里的模式是同一个设置';

  @override
  String get agentDetail_syncOn => '开';

  @override
  String get agentDetail_syncOff => '关';

  @override
  String get flow_dragHandle => '拖动排序';

  @override
  String get flow_outlineOutdent => '移出一层';

  @override
  String get flow_dropRefWarning => '这次移动可能断开引用';

  @override
  String flow_modelFollowDefault(String current) {
    return '跟随 agent 默认（当前：$current）';
  }

  @override
  String get flow_modelCurrentNone => '未设置';

  @override
  String get flow_modelNotSwitchable => '这个 agent 不支持切换模型';

  @override
  String get flow_modelUnavailable => '（不可用）';

  @override
  String get flow_modelManual => '手动输入';

  @override
  String get flow_modelPick => '从列表选择';

  @override
  String get flow_modelRuntimeBound => '运行时按绑定决定，无法预选';

  @override
  String get flow_modelCleared => '切换 agent 后已清空模型，请重新选择';

  @override
  String get flow_modelLoading => '正在加载模型…';

  @override
  String get flow_viewRun => '查看运行';

  @override
  String flow_sessionBanner(String node) {
    return '工作流 · 节点 $node';
  }

  @override
  String get flow_runSession => '运行会话';

  @override
  String get flow_runInputsTitle => '初始输入';

  @override
  String get flow_runInputsExpand => '展开全文';

  @override
  String get flow_runInputsCollapse => '收起';

  @override
  String get flow_nodeProgressTitle => '思考与工具调用';

  @override
  String get flow_nodeProgressLoading => '正在读取思考与工具调用…';

  @override
  String get flow_nodeProgressThought => '思考';

  @override
  String get flow_nodeProgressTool => '工具调用';

  @override
  String flow_nodeProgressSummary(int thoughts, int tools) {
    return '$thoughts 段思考 · $tools 次工具调用';
  }

  @override
  String flow_nodeProgressOmitted(int count) {
    return '更早的 $count 段步骤没有保留';
  }

  @override
  String get flow_nodeProgressUnavailable => '没有取到思考与工具调用';

  @override
  String get flow_nodeProgressEmpty => '没有记录到思考或工具调用';

  @override
  String flow_runsCancelReason(String reason) {
    return '取消原因：$reason';
  }

  @override
  String flow_runsFailureReason(String reason) {
    return '失败原因：$reason';
  }

  @override
  String get flow_gotoAnswer => '去回答';

  @override
  String get flow_nodeWaitingUser => '等你回答';

  @override
  String get flow_tabOverview => '概览';

  @override
  String get flow_tabEdit => '编辑';

  @override
  String get flow_tabRuns => '运行';

  @override
  String get flow_overviewStart => '开始运行';

  @override
  String get flow_overviewRehearse => '演练（不会真调用 agent）';

  @override
  String get flow_overviewRecentRuns => '最近运行';

  @override
  String get flow_overviewNoDescription => '暂无说明';

  @override
  String get flow_startConfirmTitle => '确认开始运行';

  @override
  String get flow_startRealCallHint => '这会真实调用 Agent 并发送消息；演练不会产生真实调用。';

  @override
  String get flow_startRoleSection => '这次要绑定的角色';

  @override
  String get flow_startNoRoles => '这个流程没有需要手动绑定的角色';

  @override
  String get flow_startGo => '确认并运行';

  @override
  String get flow_listDraft => '有未保存草稿';

  @override
  String get flow_listStatusRunning => '运行中';

  @override
  String get flow_listStatusFailed => '最近失败';

  @override
  String get flow_listStatusNeedsApproval => '待审批';

  @override
  String get flow_listStart => '开始运行';

  @override
  String get flow_listCopy => '复制';

  @override
  String get flow_listHistory => '历史版本';

  @override
  String get flow_listExecutions => '执行历史';

  @override
  String get flow_executionsUntitled => '未填写标题';

  @override
  String get flow_executionsSearchHint => '搜索标题或状态';

  @override
  String get flow_executionsFilterAll => '全部';

  @override
  String get flow_executionsNoMatch => '没有匹配的运行';

  @override
  String get flow_loopRounds => '每一轮';

  @override
  String flow_loopRound(int n) {
    return '第 $n 轮';
  }

  @override
  String flow_loopRoundCount(int count) {
    return '共 $count 轮';
  }

  @override
  String get flow_listDelete => '删除流程';

  @override
  String get flow_deleteFailed => '删除失败';

  @override
  String get flow_deleteConfirmTitle => '删除这个流程？';

  @override
  String flow_deleteConfirmBody(String name) {
    return '「$name」的定义会从这台主机上删掉，不能撤销。';
  }

  @override
  String get flow_libraryEmptyHint => '库里还没有流程';

  @override
  String get flow_libraryFromTemplate => '从模板新建';

  @override
  String get flow_toolbarUnsaved => '● 未保存的改动';

  @override
  String get flow_toolbarSaving => '保存中…';

  @override
  String get flow_toolbarMore => '更多操作';

  @override
  String get flow_drawerProblems => '问题';

  @override
  String get flow_drawerDiff => '对比';

  @override
  String get flow_drawerRehearsal => '演练';

  @override
  String get flow_drawerSource => '源码';

  @override
  String get flow_drawerClose => '收起侧栏';

  @override
  String get flow_drawerOpen => '打开侧栏';

  @override
  String get flow_rehearsalBanner => '演练中 · 不会产生真实调用';

  @override
  String get flow_rehearseHint => '演练只走流程结构，不会真的调用 agent';

  @override
  String get flow_rehearseStart => '开始演练';

  @override
  String get flow_sourceSyncHint => '源码与可视视图同步；源码有语法错误时无法应用';

  @override
  String get flow_draftBannerTitle => '有上次未保存的改动';

  @override
  String get flow_draftBannerRestore => '恢复';

  @override
  String get flow_draftBannerDiscard => '丢弃';

  @override
  String get flow_draftBannerReadOnly => '在桌面端可恢复';

  @override
  String get flow_runsGroupAttention => '需要你处理';

  @override
  String get flow_runsGroupRunning => '运行中';

  @override
  String get flow_runsGroupFinished => '已结束';

  @override
  String get flow_runMore => '更多';

  @override
  String flow_toolbarSaved(int n) {
    return '已保存第 $n 版';
  }

  @override
  String flow_toolbarProblems(int count) {
    return '有 $count 个问题';
  }

  @override
  String flow_drawerProblemsCount(int count) {
    return '问题 $count';
  }

  @override
  String flow_conflictBody(int revision) {
    return '别人已把它改到第 $revision 版';
  }

  @override
  String flow_overviewUpdated(String when) {
    return '最近修改 $when';
  }

  @override
  String flow_runElapsed(String duration) {
    return '已用 $duration';
  }

  @override
  String get flow_panelProperties => '属性';

  @override
  String get flow_idLocked => '创建后不可改';

  @override
  String get flow_copied => '已复制';

  @override
  String get flow_descPlaceholder => '添加描述…';

  @override
  String flow_nodeProblem(int count, String message) {
    return '$count 个问题：$message';
  }

  @override
  String get flow_locate => '定位';

  @override
  String get flow_rehearsalReadOnly => '演练中，结束后可编辑';

  @override
  String flow_invalidPending(int count) {
    return '有 $count 处输入无效，未生效';
  }

  @override
  String get flow_ifBranchHint => '满足时走「是」分支，否则走「否」分支';

  @override
  String get flow_seqHint => '顺序执行里面的步骤';

  @override
  String get flow_groupWhat => '做什么';

  @override
  String get flow_groupWho => '谁来做';

  @override
  String get flow_groupWhen => '什么时候执行';

  @override
  String get flow_groupOutput => '输出';

  @override
  String get flow_groupJoin => '怎么汇合';

  @override
  String get flow_groupUntil => '循环到什么时候';

  @override
  String get flow_groupCond => '判断条件';

  @override
  String get flow_groupOver => '对哪些数据';

  @override
  String get flow_groupAsk => '问谁';

  @override
  String get flow_groupShow => '给他看什么';

  @override
  String get flow_groupOptions => '可选的回答';

  @override
  String get flow_groupVars => '设置变量';

  @override
  String get flow_groupFlow => '调用哪个流程';

  @override
  String get flow_groupWhere => '在哪执行';

  @override
  String get flow_groupPlanWho => '谁来规划';

  @override
  String get flow_groupBrief => '规划要求';

  @override
  String get flow_groupAdvanced => '高级';

  @override
  String get flow_kindNameTask => '任务';

  @override
  String get flow_kindNameSeq => '顺序';

  @override
  String get flow_kindNamePar => '并行';

  @override
  String get flow_kindNameLoop => '循环';

  @override
  String get flow_kindNameIf => '条件';

  @override
  String get flow_kindNameMap => '逐项';

  @override
  String get flow_kindNameGate => '确认';

  @override
  String get flow_kindNameSet => '赋值';

  @override
  String get flow_kindNameCall => '子流程';

  @override
  String get flow_kindNamePlan => '规划';

  @override
  String get flow_pickExecutorFirst => '先选择执行者';

  @override
  String get flow_durationSeconds => '秒';

  @override
  String get flow_durationMinutes => '分';

  @override
  String get flow_durationHours => '时';

  @override
  String get flow_listEmpty => '还没有条目';

  @override
  String get flow_alwaysRun => '总是执行';

  @override
  String get flow_menuAddThen => '加到「是」分支';

  @override
  String get flow_menuAddElse => '加到「否」分支';

  @override
  String get flow_menuAddInside => '加到里面';

  @override
  String get flow_menuUnwrap => '拆开容器';

  @override
  String flow_menuRetypeKind(String kind) {
    return '改成 $kind';
  }

  @override
  String flow_multiSelectTitle(int count) {
    return '已选 $count 个步骤';
  }

  @override
  String get flow_multiSelectClear => '清除';

  @override
  String get flow_multiSelectHint => '在下方说话条里描述想怎么改，群主会针对这几步修改';

  @override
  String get flow_tabSteps => '步骤';

  @override
  String get flow_stepsReadOnly => '这台主机不支持编辑，当前只能查看';

  @override
  String flow_stepsSelected(int count) {
    return '已选 $count 步 · 完成';
  }

  @override
  String get flow_stepsSelect => '选择';

  @override
  String get flow_stepsDone => '完成';

  @override
  String get flow_stepsHint => '长按或点「选择」可以挑出步骤，再对群主说要怎么改';

  @override
  String get flow_phoneEditHint => '点步骤可以编辑，也可以挑几步跟群主说';

  @override
  String flow_phoneSelected(int count) {
    return '已选 $count 步';
  }

  @override
  String get flow_phoneAddFirstStep => '添加第一步';

  @override
  String get flow_talkAboutStep => '就这一步跟群主说…';

  @override
  String get flow_runtimeInputs => '运行时要填的参数';

  @override
  String get flow_noRuntimeInputs => '运行时不需要填写参数';

  @override
  String get flow_runtimeOutputs => '结果输出';

  @override
  String get flow_inputRequiredShort => '必填';

  @override
  String get flow_headerNamesBlocked => '有名称为空或重复，这一组还没保存';

  @override
  String get flow_headerLimitsBlocked => '最多任务数或超时还不是有效值，运行限制还没保存';

  @override
  String get flow_headerInputsHint => '开始运行时会请你填写这些';

  @override
  String get flow_headerTypeString => '文本';

  @override
  String get flow_headerTypeInt => '整数';

  @override
  String get flow_headerTypeBool => '是否';

  @override
  String get flow_headerTypeList => '列表';

  @override
  String flow_headerUsedBy(int count, String names) {
    return '被 $count 个步骤引用：$names';
  }

  @override
  String flow_headerRoleUsedBy(int count, String names) {
    return '被 $count 个步骤使用：$names';
  }

  @override
  String flow_headerDeleteRefs(String names) {
    return '删除后这些步骤里的引用会失效：$names';
  }

  @override
  String get flow_headerPreviewStart => '预览开跑对话框';

  @override
  String get flow_headerRoleDefault => '默认执行者';

  @override
  String get flow_headerClearDefault => '清除';

  @override
  String get flow_headerLimitsTitle => '运行限制';

  @override
  String get flow_headerNoLimit => '不限';

  @override
  String get flow_startPreviewBanner => '这是预览，不会真正开始运行';

  @override
  String get jadeSlip_executorKind => '执行者';

  @override
  String get jadeSlip_executorAgent => 'Agent';

  @override
  String get jadeSlip_executorFlow => '工作流';

  @override
  String get jadeSlip_flowNone => '未选工作流';

  @override
  String get jadeSlip_flowPick => '选择工作流模板';

  @override
  String jadeSlip_flowVersion(int revision) {
    return '版本 $revision';
  }

  @override
  String get jadeSlip_flowRevisionLatest => '最新版';

  @override
  String get jadeSlip_flowPresetInputs => '预设输入';

  @override
  String get jadeSlip_flowRoleBindings => '角色绑定';

  @override
  String get jadeSlip_flowMissing => '模板不存在或钉的版本已删除，请重新选择';

  @override
  String jadeSlip_flowDispatchTitle(String name) {
    return '开跑工作流 · $name';
  }

  @override
  String get jadeSlip_flowDispatchHint => '输入与角色齐全，确认后直接开跑';

  @override
  String get jadeSlip_flowGo => '开跑';

  @override
  String get jadeSlip_flowOldHost => '主机版本较旧，运行不会回写玉简';

  @override
  String jadeSlip_flowRunStatus(String status) {
    return '运行：$status';
  }

  @override
  String get jadeSlip_flowViewRun => '查看运行';

  @override
  String jadeSlip_flowFromSlip(String title) {
    return '来自玉简《$title》';
  }

  @override
  String get jadeSlip_flowBackToSlip => '回到玉简';

  @override
  String get jadeSlip_flowLibraryPublic => '公共库';

  @override
  String get jadeSlip_flowLibraryGroup => '所属群';

  @override
  String get jadeSlip_flowBadge => '工作流';

  @override
  String get jadeSlip_flowNoTemplates => '没有可用的工作流模板';

  @override
  String get jadeSlip_flowOffline => '主机离线，无法开跑';

  @override
  String jadeSlip_flowStartFailed(String error) {
    return '开跑失败：$error';
  }

  @override
  String get jadeSlip_flowRunAgain => '已有运行中的工作流，仍要再开一次？';

  @override
  String get jadeSlip_flowRole => '角色';

  @override
  String get jadeSlip_flowInput => '输入';

  @override
  String get jadeSlip_flowEventDone => '工作流运行完成，待验收';

  @override
  String get jadeSlip_flowEventFailed => '工作流运行失败';

  @override
  String get jadeSlip_flowEventCancelled => '工作流运行已取消';

  @override
  String get tasks_title => '交出去的活';

  @override
  String get tasks_empty => '还没有交出去的活';

  @override
  String get tasks_loadFailed => '主机没有回应，稍后再试';

  @override
  String get tasks_noHost => '还没有连上主机';

  @override
  String get tasks_statusRunning => '进行中';

  @override
  String get tasks_statusWaiting => '等你确认';

  @override
  String get tasks_statusDone => '已完成';

  @override
  String get tasks_statusFailed => '失败';

  @override
  String get tasks_statusCancelled => '已取消';

  @override
  String get tasks_executorAgent => 'Agent';

  @override
  String get tasks_executorGroup => '群';

  @override
  String get tasks_executorFlow => '流程';

  @override
  String get tasks_cancel => '取消';

  @override
  String get tasks_cancelConfirm => '取消这条委派？';

  @override
  String get tasks_cancelFailed => '取消失败，稍后再试';

  @override
  String get tasks_detailTitle => '委派详情';

  @override
  String get tasks_detailBrief => '交代的事';

  @override
  String get tasks_detailResult => '结果';

  @override
  String get tasks_detailNoResult => '还没有结果';

  @override
  String get tasks_parent => '来自上一环';

  @override
  String get tasks_from => '发起于';

  @override
  String get tasks_retry => '重试';

  @override
  String get flow_authorBuiltin => '内置';

  @override
  String get flow_authorMe => '我建的';

  @override
  String flow_authorAgent(String name) {
    return '$name 建的';
  }

  @override
  String get flow_archived => '已归档';

  @override
  String get flow_archive => '归档';

  @override
  String get flow_unarchive => '恢复';

  @override
  String get flow_showArchived => '显示已归档';

  @override
  String get agentProfile_title => '成员画像';

  @override
  String get agentProfile_empty => '还没有画像';

  @override
  String get agentProfile_add => '添加';

  @override
  String get agentProfile_edit => '编辑';

  @override
  String get agentProfile_delete => '删除';

  @override
  String get agentProfile_lock => '锁定';

  @override
  String get agentProfile_unlock => '解锁';

  @override
  String get agentProfile_tag => '标签';

  @override
  String get agentProfile_text => '说明';

  @override
  String get agentProfile_save => '保存';

  @override
  String get agentProfile_deleteConfirm => '删除这条画像？';

  @override
  String get agentProfile_failed => '保存失败，稍后再试';

  @override
  String get agentProfile_evidence => '证据';

  @override
  String get agentProfile_sourceUser => '用户';

  @override
  String get agentProfile_sourceSelf => '自报';

  @override
  String get agentProfile_sourceShe => '惜宝观察';

  @override
  String get flow_startRoleNoPicker => '请先在流程设计器绑定执行角色';

  @override
  String flow_startRoleBindInDesigner(String role) {
    return '角色「$role」还没绑定。请先在流程设计器里指定执行角色。';
  }

  @override
  String get chat_groupFallback => '群聊';

  @override
  String chat_groupMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个 Agent',
    );
    return '$_temp0';
  }

  @override
  String chat_groupMembersMention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个 Agent · 仅 @ 提及',
    );
    return '$_temp0';
  }

  @override
  String chat_groupMembersAll(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个 Agent · 全体提及',
    );
    return '$_temp0';
  }

  @override
  String chat_typingNamed(String names) {
    return '$names 正在输入…';
  }

  @override
  String get search_prompt => '搜索 Agent、群和消息';

  @override
  String get search_noResults => '没有找到结果';

  @override
  String get search_sectionAgents => 'Agent';

  @override
  String get search_sectionGroups => '群';

  @override
  String get search_sectionMessages => '聊天消息';

  @override
  String get search_sectionPeerMessages => '设备消息';

  @override
  String get image_loadFailed => '图片加载失败';

  @override
  String get group_rolePlaceholder => '设置群角色…';

  @override
  String get audit_unknownAgent => '未知 Agent';

  @override
  String get audit_title => '权限审计';

  @override
  String get audit_approved => '已通过';

  @override
  String get audit_rejected => '已拒绝';

  @override
  String get audit_unknownAction => '未知操作';

  @override
  String get audit_requester => '请求方';

  @override
  String get audit_action => '操作';

  @override
  String get audit_session => '会话';

  @override
  String get audit_time => '时间';

  @override
  String get file_unknown => '未知文件';

  @override
  String get file_tapSelect => '点此选择文件';

  @override
  String get file_tapAdd => '点此添加更多文件';

  @override
  String get file_maxReached => '已达到文件数量上限';

  @override
  String file_accepted(String types) {
    return '接受：$types';
  }

  @override
  String file_limits(int count, int size) {
    return '最多 $count 个，每个 ${size}MB';
  }

  @override
  String file_tooLarge(String name, int size) {
    return '$name 超过 ${size}MB 限制';
  }

  @override
  String get file_upload => '上传';

  @override
  String file_uploadCount(int count) {
    return '上传（$count）';
  }

  @override
  String get file_genericName => '文件';

  @override
  String get multi_submit => '提交';

  @override
  String multi_submitCount(int count) {
    return '提交（已选 $count）';
  }

  @override
  String get action_offlineHint => 'Agent 离线，点按后会先重连';

  @override
  String get peerQr_serverUrl => '服务器地址';

  @override
  String get peerQr_channelId => '频道 ID';

  @override
  String get peerQr_secret => '密钥';

  @override
  String get addAgent_noHost => '还没有可用的主机';

  @override
  String get addAgent_noHostHint => '先连接或配对一台主机，才能在上面新建 Agent。';

  @override
  String addAgent_hostOfflineNamed(String name) {
    return '已配对的主机「$name」现在离线';
  }

  @override
  String get addAgent_hostOfflineHint => '连接恢复后会自动刷新名单。';

  @override
  String get addAgent_connectHost => '连接主机';

  @override
  String get addAgent_goPair => '去配对';

  @override
  String get addAgent_hostRestored => '主机已恢复，名单已更新';

  @override
  String get sheMemory_title => '惜宝的长期记忆';

  @override
  String get sheMemory_label => '长期记忆';

  @override
  String get sheMemory_loadFailed => '没有读到主机上的长期记忆';

  @override
  String get sheMemory_saved => '已保存到主机';

  @override
  String get sheMemory_saveFailed => '保存失败';

  @override
  String get groupSession_hostDown => '没有连上主机';

  @override
  String get groupSession_hostSilent => '主机没有回应';

  @override
  String get groupSession_createFailed => '新建失败';

  @override
  String get groupSession_renameTitle => '重命名';

  @override
  String get groupSession_renameFailed => '改名失败';

  @override
  String get groupSession_archiveFailed => '归档失败';

  @override
  String get groupSession_nameHint => '会话名';

  @override
  String get groupSession_title => '群会话';

  @override
  String get groupSession_subtitle => '切换只影响这一端之后的群回合';

  @override
  String get groupSession_designFlow => '设计流程';

  @override
  String get groupSession_empty => '还没有会话';

  @override
  String get groupSession_archivedReadonly => '已归档（只读）';

  @override
  String get groupSession_files => '会话文件';

  @override
  String get flowArtifact_title => '工作流产物';

  @override
  String get flowArtifact_thisRun => '本次运行';

  @override
  String get flowArtifact_thisInstance => '本实例';

  @override
  String get flowArtifact_loadFailed => '产物加载失败';

  @override
  String get flowArtifact_empty => '还没有产物';

  @override
  String get flowArtifact_unnamed => '未命名文件';

  @override
  String get flowArtifact_collapse => '收起';

  @override
  String get flowArtifact_expand => '展开';

  @override
  String flowArtifact_versionLine(String version, String size, String created) {
    return '版本：v$version · 大小：$size · 创建：$created';
  }

  @override
  String flowArtifact_filename(String name) {
    return '文件名：$name';
  }

  @override
  String flowArtifact_note(String note) {
    return '备注：$note';
  }

  @override
  String flowArtifact_uri(String uri) {
    return '地址：$uri';
  }

  @override
  String flowArtifact_sha(String hash) {
    return 'SHA256：$hash';
  }

  @override
  String get flowArtifact_timeUnknown => '时间未知';

  @override
  String flowArtifact_latest(String version) {
    return '最新 v$version';
  }

  @override
  String get flowArtifact_deleteWarning => '该运行或实例下的产物（含所有版本）也会一起删除，无法恢复。';

  @override
  String get workspace_saved => '已保存工作区绑定';

  @override
  String get workspace_saveFailed => '保存失败';

  @override
  String workspace_title(String name) {
    return '$name · 工作区';
  }

  @override
  String get workspace_hint => '勾选要绑定到这个 Agent 或群的工作区。';

  @override
  String get workspace_advanced => '高级信息';

  @override
  String get workspace_advancedBody =>
      '绑定写在 runtime/workspace.md，并更新 ContextBundle。地址形如 pouch://workspaces/…';

  @override
  String get workspace_empty => '这台设备上还没有工作区。可以先在储物袋里创建，再回来绑定。';

  @override
  String workspace_path(String id) {
    return 'workspaces/$id';
  }

  @override
  String group_defaultBio(String bio) {
    return '默认：$bio';
  }

  @override
  String get group_adminBadge => '管理员';

  @override
  String get image_previous => '上一张';

  @override
  String get image_next => '下一张';

  @override
  String file_uploadedCount(int count) {
    return '已上传 $count 个文件';
  }

  @override
  String get search_groupFallback => '群';

  @override
  String get search_chatFallback => '聊天';

  @override
  String get search_unknown => '未知';

  @override
  String get miniapp_myApps => '我的应用';

  @override
  String get miniapp_installToDevice => '安装到本机';

  @override
  String get miniapp_installConfirm => '确认安装';

  @override
  String get miniapp_installUpgrade => '升级';

  @override
  String get miniapp_installPermissions => '权限授权';

  @override
  String get miniapp_installTrust => '本机自装 · trust_tier = self';

  @override
  String get miniapp_installNoShare => '本机自装不支持分享或提交 channel';

  @override
  String get miniapp_installFailed => '安装失败';

  @override
  String get miniapp_installDone => '已安装到本机';

  @override
  String get miniapp_myAppsSub => '装在这台主机上的 AI 应用';

  @override
  String get miniapp_empty => '还没有安装应用';

  @override
  String get miniapp_open => '打开';

  @override
  String get miniapp_cancel => '取消';

  @override
  String get miniapp_resident => '常驻能力';

  @override
  String get miniapp_version => '版本';

  @override
  String get miniapp_installing => '正在安装…';

  @override
  String get miniapp_permissionDenied => '已拒绝';

  @override
  String jadeSlip_contractSummary(
    int version,
    int decisions,
    int handoffs,
    int deliverables,
  ) {
    return '契约 v$version · $decisions 条决定 · $handoffs 次交接 · $deliverables 份产物';
  }

  @override
  String get jadeSlip_contractDetails => '契约与审计详情';

  @override
  String get jadeSlip_decisions => '决定';

  @override
  String get jadeSlip_addDecision => '+ 添加决定';

  @override
  String get jadeSlip_decisionTitle => '添加决定';

  @override
  String get jadeSlip_decisionHint => '写下这条决定…';

  @override
  String get jadeSlip_noDecisions => '暂无决定';

  @override
  String jadeSlip_decisionItems(int count) {
    return '$count 项';
  }

  @override
  String get jadeSlip_inputs => '输入';

  @override
  String get jadeSlip_noInputs => '暂无输入';

  @override
  String jadeSlip_inputVersion(int version) {
    return 'v$version';
  }

  @override
  String jadeSlip_inputFrom(String id) {
    return '来自 $id';
  }

  @override
  String get jadeSlip_deliverables => '产物约定';

  @override
  String get jadeSlip_noDeliverables => '暂无产物约定';

  @override
  String get jadeSlip_deliverableDoc => '文档';

  @override
  String get jadeSlip_deliverableCode => '代码';

  @override
  String get jadeSlip_deliverableArtifact => '产物';

  @override
  String get jadeSlip_deliverableOther => '其他';

  @override
  String get jadeSlip_deliverableRequired => '必交';

  @override
  String get jadeSlip_handoffs => '交接';

  @override
  String jadeSlip_handoffCount(int count) {
    return '$count 次交接';
  }

  @override
  String get jadeSlip_noHandoffs => '暂无交接';

  @override
  String get jadeSlip_wakePending => '待唤醒';

  @override
  String get jadeSlip_wakeSent => '已唤醒';

  @override
  String get jadeSlip_wakeFailed => '唤醒失败';

  @override
  String get jadeSlip_wakeSkipped => '跳过唤醒';

  @override
  String get jadeSlip_wakeNone => '未记录';

  @override
  String get jadeSlip_unknownActor => '未知执行者';

  @override
  String jadeSlip_handoffNote(String note) {
    return '备注：$note';
  }

  @override
  String jadeSlip_handoffItem(String item) {
    return '事项：$item';
  }

  @override
  String get jadeSlip_openHandoffSession => '打开交接会话';

  @override
  String jadeSlip_eventEvidence(String name) {
    return '附上证据 $name';
  }

  @override
  String get jadeSlip_noEvents => '暂无动态';

  @override
  String jadeSlip_rev(int rev) {
    return 'r$rev';
  }

  @override
  String jadeSlip_contractVersion(int version) {
    return '契约 v$version';
  }

  @override
  String get jadeSlip_submissionContractUnknown => '契约版本未记录';

  @override
  String get jadeSlip_sheProxyPending => 'She 代记（待确认）';

  @override
  String get jadeSlip_reviewSection => '待办审核';

  @override
  String jadeSlip_reviewCount(int count) {
    return '$count 项待验收';
  }

  @override
  String get jadeSlip_reviewAccept => '验收通过';

  @override
  String get jadeSlip_reviewReturn => '退回修改';

  @override
  String jadeSlip_reviewPendingAcceptance(String text) {
    return '验收标准待确认：$text';
  }

  @override
  String jadeSlip_reviewSheProxy(String text) {
    return 'She 代记事项：$text';
  }

  @override
  String get jadeSlip_confirmAcceptance => '确认验收标准';

  @override
  String get jadeSlip_acceptancePending => '验收标准待确认';

  @override
  String get jadeSlip_currentConclusion => '当前结论';

  @override
  String get jadeSlip_addConclusion => '+ 添加当前结论';

  @override
  String get jadeSlip_conclusionTitle => '编辑当前结论';

  @override
  String get jadeSlip_conclusionHint => '写下当前结论…';

  @override
  String jadeSlip_conclusionMeta(String by, String stamp) {
    return '$by · $stamp';
  }

  @override
  String jadeSlip_conclusionEvidence(int count) {
    return '$count 份证据';
  }

  @override
  String jadeSlip_expiredContract(int oldVersion, int currentVersion) {
    return '基于旧版契约 v$oldVersion 提交，当前契约 v$currentVersion';
  }

  @override
  String get jadeSlip_acceptanceCriteria => '验收标准';

  @override
  String get jadeSlip_submissionSummary => '本次提交';

  @override
  String jadeSlip_submissionLine(int rev, String summary) {
    return 'r$rev：$summary';
  }

  @override
  String jadeSlip_verifyLine(String value) {
    return '验证：$value';
  }

  @override
  String jadeSlip_changedLine(String value) {
    return '改动：$value';
  }

  @override
  String jadeSlip_codeLine(String value) {
    return '代码：$value';
  }

  @override
  String jadeSlip_gapsLine(String value) {
    return '缺口：$value';
  }

  @override
  String jadeSlip_acceptanceCriteriaLine(String value) {
    return '验收标准：$value';
  }

  @override
  String get jadeSlip_acceptanceUnconfirmed => '（待确认）';

  @override
  String jadeSlip_cancelledReason(String reason) {
    return '已取消：$reason';
  }

  @override
  String jadeSlip_gapLine(String gap) {
    return '未做：$gap';
  }

  @override
  String get jadeSlip_childShort => '子简';

  @override
  String get jadeSlip_gapToChild => '转子简';

  @override
  String get jadeSlip_submissionEvidence => '证据';

  @override
  String get jadeSlip_noSubmission => '暂无提交快照';

  @override
  String get jadeSlip_revTabs => '历史提交';

  @override
  String get jadeSlip_cancelItem => '取消此项（填原因）';

  @override
  String get jadeSlip_cancelItemTitle => '取消此项';

  @override
  String get jadeSlip_cancelItemHint => '填写取消原因…';

  @override
  String jadeSlip_commentItems(int count) {
    return '$count 项';
  }

  @override
  String jadeSlip_returnReason(String reason) {
    return '退回：$reason';
  }

  @override
  String get quickCreateIntentStep => '说意图';

  @override
  String get quickCreateConfirmStep => '5 秒确认发车';

  @override
  String get quickCreateIntentHint => '说说你想做什么、有什么要求…';

  @override
  String get quickCreateAiDraft => 'AI 整理成玉简';

  @override
  String get quickCreateBlankSlip => '直接建空白玉简';

  @override
  String get quickCreateBlankForm => '切到空白表单';

  @override
  String get quickCreatePickFromPouch => '从储物袋选附件';

  @override
  String get quickCreateAttachmentCount => '已带附件';

  @override
  String get quickCreateSkipDraft => '跳过整理';

  @override
  String get quickCreateDegradedNotice => '主机未返回草稿，已用本地规则整理';

  @override
  String get quickCreateEmptyIntent => '先写一句想做什么';

  @override
  String get quickCreateCreateAndDispatch => '创建并派发';

  @override
  String get quickCreateSaveDraftOnly => '仅保存草稿';

  @override
  String get quickCreateTitleLabel => '标题';

  @override
  String get quickCreateGoalLabel => '目标';

  @override
  String get quickCreateConstraintsLabel => '约束';

  @override
  String get quickCreateDoneWhenLabel => '完成标准';

  @override
  String get quickCreateChecklistLabel => '清单';

  @override
  String get quickCreateDeliverablesLabel => '交付物';

  @override
  String get quickCreateExecutorLabel => '建议执行者';

  @override
  String get quickCreateNone => '未指定';

  @override
  String get quickCreateEditDialogTitle => '轻改一下';

  @override
  String get quickCreateEditDialogHint => '改完点保存';

  @override
  String get quickCreateSave => '保存';

  @override
  String get quickCreateCancel => '取消';

  @override
  String get quickCreateBack => '返回';

  @override
  String get quickCreateErrorPrefix => '创建失败';

  @override
  String get quickCreateConvertToSlip => '转为玉简';

  @override
  String get quickCreateConvertDiscussion => '将当前讨论转为玉简';

  @override
  String get chat_saveAsInstruction => '存为指令';

  @override
  String get quickCreateReviewFilter => '待验收';

  @override
  String get quickCreateAgentFilter => '归属 Agent';

  @override
  String get quickCreateAgentFilterAll => '全部 Agent';

  @override
  String get quickCreateAgentFilterUnassigned => '未指派';

  @override
  String get quickCreateBadgeReview => '待验收';

  @override
  String get quickCreateBadgeBlocked => '阻塞';

  @override
  String get quickCreateBadgeGaps => '有 gaps';

  @override
  String get quickCreateChangeSession => '更改会话';

  @override
  String get quickCreateSessionReuse => '会话：复用原会话';

  @override
  String get quickCreateSessionFresh => '会话：新开任务会话';

  @override
  String get quickCreateDraftSaved => '草稿已保存';

  @override
  String get quickCreateNewSlipTitle => '新玉简';

  @override
  String get quickCreateDiscussionPrefix => '讨论片段：';

  @override
  String get quickCreateAttachmentsPrefix => '附件：';

  @override
  String get quickCreateDegradedSuffix => '（reason）';

  @override
  String get chat_minimapMe => '我';

  @override
  String get chat_minimapImage => '[图片]';

  @override
  String chat_minimapImageCount(String count) {
    return '[图片 ×$count]';
  }

  @override
  String chat_minimapFile(String fileName) {
    return '[文件] $fileName';
  }

  @override
  String get chat_minimapVoice => '[语音]';

  @override
  String get chat_minimapPermissionRecord => '[权限记录]';

  @override
  String get chat_minimapSystemMessage => '[系统消息]';

  @override
  String get chat_minimapWaitingAnswer => '[等待回答]';

  @override
  String get chat_minimapWaitingConfirmation => '[等待确认]';

  @override
  String get chat_minimapLoadOlder => '点击加载更早消息';

  @override
  String get chat_minimapLoadingOlder => '正在加载更早消息…';

  @override
  String chat_minimapRepliesCount(String count) {
    return '$count 条回复';
  }

  @override
  String chat_minimapCharCount(String count) {
    return '${count}k 字';
  }
}
