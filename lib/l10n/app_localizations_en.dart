// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'ShePaw';

  @override
  String get appVersion => 'ShePaw v1.0.0';

  @override
  String get appDescription => 'Instant messaging designed for AI agents';

  @override
  String get about_content =>
      'ShePaw is an instant messaging app designed for AI agents. She can be your AI spirit pet. The longer you spend together, the better she understands you.\n\nEveryone deserves multiple AI assistants, and one ShePaw. Your data stays on your device by default, under your control.';

  @override
  String get about_legalese =>
      '© 2026 ShePaw Contributors. Released under the MIT License.';

  @override
  String get about_sourceRepo => 'View source repository';

  @override
  String get common_cancel => 'Cancel';

  @override
  String get common_confirm => 'Confirm';

  @override
  String get common_save => 'Save';

  @override
  String get common_delete => 'Delete';

  @override
  String get common_edit => 'Edit';

  @override
  String get common_modify => 'Modify';

  @override
  String get common_close => 'Close';

  @override
  String get common_loading => 'Loading...';

  @override
  String get common_retry => 'Retry';

  @override
  String get common_ok => 'OK';

  @override
  String get common_copy => 'Copy';

  @override
  String get common_reply => 'Reply';

  @override
  String get common_search => 'Search';

  @override
  String get common_savedStatus => 'Saved';

  @override
  String get common_refresh => 'Refresh';

  @override
  String get common_clear => 'Clear';

  @override
  String get common_optional => 'Optional';

  @override
  String get common_listSeparator => ', ';

  @override
  String get common_featureComingSoon => 'Feature coming soon';

  @override
  String common_operationFailed(String error) {
    return 'Operation failed: $error';
  }

  @override
  String common_error(String error) {
    return 'Error: $error';
  }

  @override
  String get splash_loading => 'Loading...';

  @override
  String get login_title => 'ShePaw';

  @override
  String get login_subtitle => 'Enter password to unlock';

  @override
  String get login_password => 'Password';

  @override
  String get login_passwordHint => 'Enter your password';

  @override
  String get login_button => 'Login';

  @override
  String get login_forgotPassword => 'Forgot password?';

  @override
  String get login_emptyPassword => 'Please enter your password';

  @override
  String get login_tooManyAttempts =>
      'Too many failed attempts. Please try again later';

  @override
  String login_wrongPassword(int attempts) {
    return 'Wrong password. Please try again ($attempts/3)';
  }

  @override
  String login_failed(String error) {
    return 'Login failed: $error';
  }

  @override
  String get login_resetPasswordTitle => 'Reset Password';

  @override
  String get login_resetPasswordContent =>
      'After resetting your password, you will enter a completely new data space.';

  @override
  String get login_resetPasswordVaultHint =>
      'Your old data will be securely encrypted and saved. You can restore it anytime via Settings → Data Vault using your old password.';

  @override
  String get login_confirmReset => 'Confirm Reset';

  @override
  String get passwordSetup_title => 'Set Login Password';

  @override
  String get passwordSetup_subtitle =>
      'Set a secure password to protect your account';

  @override
  String get passwordSetup_password => 'Set Password';

  @override
  String get passwordSetup_passwordHint =>
      'At least 6 characters, including letters and numbers';

  @override
  String get passwordSetup_confirmPassword => 'Confirm Password';

  @override
  String get passwordSetup_confirmPasswordHint => 'Enter password again';

  @override
  String get passwordSetup_submit => 'Complete Setup';

  @override
  String get passwordSetup_requirementsTitle => 'Password requirements:';

  @override
  String get passwordSetup_reqLength => '6-20 characters';

  @override
  String get passwordSetup_reqAlphaNum => 'Must include letters and numbers';

  @override
  String get passwordSetup_reqSpecialChars =>
      'Special characters recommended for stronger security';

  @override
  String get passwordSetup_emptyPassword => 'Please enter a password';

  @override
  String get passwordSetup_tooShort => 'Password must be at least 6 characters';

  @override
  String get passwordSetup_tooLong => 'Password must not exceed 20 characters';

  @override
  String get passwordSetup_needAlphaNum =>
      'Password must include letters and numbers';

  @override
  String get passwordSetup_mismatch => 'Passwords do not match';

  @override
  String get passwordSetup_setFailed =>
      'Failed to set password. Please try again';

  @override
  String passwordSetup_errorOccurred(String error) {
    return 'An error occurred: $error';
  }

  @override
  String get passwordSetup_agreePrefix => 'I have read and agree to the';

  @override
  String get passwordSetup_and => 'and';

  @override
  String get passwordSetup_termsNotAccepted =>
      'Please read and agree to the Terms of Service and Privacy Policy';

  @override
  String get changePassword_title => 'Change Password';

  @override
  String get changePassword_currentPassword => 'Current Password';

  @override
  String get changePassword_currentPasswordHint => 'Enter current password';

  @override
  String get changePassword_newPassword => 'New Password';

  @override
  String get changePassword_newPasswordHint =>
      'At least 6 characters, including letters and numbers';

  @override
  String get changePassword_confirmNewPassword => 'Confirm New Password';

  @override
  String get changePassword_confirmNewPasswordHint =>
      'Enter new password again';

  @override
  String get changePassword_submit => 'Confirm Change';

  @override
  String get changePassword_requirementsTitle => 'New password requirements:';

  @override
  String get changePassword_reqLength => '6-20 characters';

  @override
  String get changePassword_reqAlphaNum => 'Must include letters and numbers';

  @override
  String get changePassword_reqDifferent => 'Must differ from current password';

  @override
  String get changePassword_emptyCurrentPassword =>
      'Please enter current password';

  @override
  String get changePassword_sameAsOld =>
      'New password must differ from current password';

  @override
  String get changePassword_newMismatch => 'New passwords do not match';

  @override
  String get changePassword_success => 'Password changed successfully';

  @override
  String get changePassword_wrongCurrent =>
      'Incorrect current password. Please try again';

  @override
  String changePassword_failed(String error) {
    return 'Failed to change password: $error';
  }

  @override
  String get home_noAgents => 'No Agents';

  @override
  String get home_noAgentsHint => 'Agents from a connected Hub show up here';

  @override
  String get home_noMessages => 'No messages';

  @override
  String get home_draftPrefix => '[Draft]';

  @override
  String get home_typing => 'Typing...';

  @override
  String get home_statusOnline => 'Online';

  @override
  String get home_statusOffline => 'Offline';

  @override
  String get home_statusThinking => 'Thinking';

  @override
  String get home_yesterday => 'Yesterday';

  @override
  String get home_weekMon => 'Mon';

  @override
  String get home_weekTue => 'Tue';

  @override
  String get home_weekWed => 'Wed';

  @override
  String get home_weekThu => 'Thu';

  @override
  String get home_weekFri => 'Fri';

  @override
  String get home_weekSat => 'Sat';

  @override
  String get home_weekSun => 'Sun';

  @override
  String get home_addAgent => 'Add Agent';

  @override
  String get home_createGroup => 'Create Group';

  @override
  String get home_addDevice => 'Device Pairing';

  @override
  String get home_markRead => 'Mark as read';

  @override
  String get home_deleteConversation => 'Delete conversation';

  @override
  String get home_deleteConversationConfirm =>
      'The history of this conversation cannot be recovered after deletion.';

  @override
  String get home_scanConnect => 'Scan to Connect';

  @override
  String get home_addAgentInstance => 'Add agent instance';

  @override
  String get home_searchEmptyHint =>
      'Search agents, groups, messages, and peer chats';

  @override
  String get home_searchNoResults => 'No results found';

  @override
  String get home_searchSectionAgents => 'Agents';

  @override
  String get home_searchSectionGroups => 'Groups';

  @override
  String get home_searchSectionMessages => 'Messages';

  @override
  String get home_searchSectionPeerMessages => 'Peer Chats';

  @override
  String home_agentsCount(int count) {
    return '$count agents';
  }

  @override
  String get home_collapsePeerAgents => 'Collapse agents';

  @override
  String get home_expandPeerAgents => 'Expand agents';

  @override
  String get drawer_myProfile => 'My Profile';

  @override
  String get drawer_newAgent => 'New Agent';

  @override
  String get drawer_newGroup => 'New Group';

  @override
  String get drawer_newDevice => 'New Device';

  @override
  String get drawer_settings => 'Settings';

  @override
  String get nav_chats => 'Chats';

  @override
  String get nav_agents => 'Agents';

  @override
  String get nav_settings => 'Settings';

  @override
  String get nav_mine => 'Me';

  @override
  String get nav_flows => 'Workflows';

  @override
  String get mine_sectionContent => 'My stuff';

  @override
  String get mine_sectionCapabilities => 'Capabilities';

  @override
  String get mine_profileUnnamed => 'No name yet';

  @override
  String get drawer_logout => 'Logout';

  @override
  String get logout_confirmTitle => 'Confirm Logout';

  @override
  String get logout_confirmContent => 'Are you sure you want to logout?';

  @override
  String get settings_title => 'Settings';

  @override
  String get settings_security => 'Security';

  @override
  String get settings_changePassword => 'Change Password';

  @override
  String get settings_changePasswordSub => 'Change your login password';

  @override
  String get settings_dataVault => 'Data Vault';

  @override
  String get settings_dataVaultSub =>
      'View and restore data backups from before password reset';

  @override
  String get vault_emptyTitle => 'No backups yet';

  @override
  String get vault_emptyDesc =>
      'Each time you reset your password,\nold data is automatically encrypted and saved here.';

  @override
  String get vault_infoBanner =>
      'Each time you reset your password, your old data is automatically encrypted and saved.\nTap \"Restore\" and enter the corresponding old password to recover your data.';

  @override
  String get vault_restoreTitle => 'Restore Old Data';

  @override
  String vault_backupTime(String date) {
    return 'Backup time: $date';
  }

  @override
  String vault_fileSize(String size) {
    return 'File size: $size';
  }

  @override
  String vault_size(String size) {
    return 'Size: $size';
  }

  @override
  String get vault_restorePasswordPrompt =>
      'Enter the old password for this backup to unlock:';

  @override
  String get vault_oldPassword => 'Old Password';

  @override
  String get vault_restoreWarning =>
      'Restoring will overwrite all current data. This cannot be undone.';

  @override
  String get vault_confirmRestore => 'Confirm Restore';

  @override
  String get vault_emptyPassword => 'Please enter the old password';

  @override
  String get vault_restoreFailed =>
      'Wrong password or corrupted backup. Please try again.';

  @override
  String get vault_restoreSuccess =>
      'Data restored successfully! Please restart the app to load the restored data.';

  @override
  String get vault_deleteTitle => 'Delete Backup';

  @override
  String vault_deleteConfirm(String date) {
    return 'Are you sure you want to permanently delete this backup?\n\nBackup time: $date\nThe data cannot be recovered after deletion.';
  }

  @override
  String get vault_deleted => 'Backup deleted';

  @override
  String get vault_restore => 'Restore';

  @override
  String get vault_deleteTooltip => 'Delete backup';

  @override
  String vault_count(int count) {
    return '$count backups';
  }

  @override
  String get settings_biometric => 'Biometric Authentication';

  @override
  String get settings_biometricSub => 'Use fingerprint or face ID';

  @override
  String get settings_biometricComingSoon =>
      'Biometric authentication coming soon';

  @override
  String get settings_biometricNotSupported =>
      'Biometric authentication is not supported on this device';

  @override
  String get settings_biometricEnablePrompt =>
      'Please verify your identity to enable biometric authentication';

  @override
  String get settings_biometricEnabled => 'Biometric authentication enabled';

  @override
  String get settings_biometricDisabled => 'Biometric authentication disabled';

  @override
  String get login_biometricPrompt => 'Verify your identity to unlock ShePaw';

  @override
  String get login_useBiometric => 'Use biometric authentication';

  @override
  String get settings_account => 'Account';

  @override
  String get settings_general => 'General';

  @override
  String get settings_hostPouchSection => 'Host & Pouch';

  @override
  String get settings_sheMemory => 'She\'s long-term memory';

  @override
  String get settings_sheMemorySub =>
      'Stored on the host — visible from any device';

  @override
  String get settings_profile => 'Profile';

  @override
  String get settings_profileSub => 'Manage your profile information';

  @override
  String get settings_notifications => 'Notifications';

  @override
  String get settings_notificationsSub => 'Manage push notifications';

  @override
  String get settings_dataManagement => 'Data Management';

  @override
  String get settings_toolsSection => 'Tools & Capabilities';

  @override
  String get settings_batteryOptimization => 'Battery Optimization';

  @override
  String get settings_batteryOptimizationSub =>
      'Disable to keep agent tasks running in the background';

  @override
  String get settings_batteryOptimizationIgnored =>
      'Disabled. Background tasks are less likely to be interrupted';

  @override
  String get settings_batteryOptimizationError =>
      'Could not open battery optimization settings';

  @override
  String get settings_skillsSub => 'Import and manage agent skill packs';

  @override
  String get settings_cliSub => 'Configure system CLI and OS tools';

  @override
  String get settings_exportData => 'Export Data';

  @override
  String get settings_exportDataSub => 'Backup all app data to a file';

  @override
  String get settings_clearAllData => 'Clear All Data';

  @override
  String get settings_clearAllDataSub =>
      'Delete all agents, messages, and files';

  @override
  String get settings_about => 'About';

  @override
  String get settings_aboutVersion => 'Version 1.0.0';

  @override
  String get settings_checkForUpdates => 'Check for Updates';

  @override
  String get settings_checkForUpdatesSub => 'Check for the latest version';

  @override
  String get settings_checkForUpdatesNew => 'NEW';

  @override
  String update_checkUrlSub(String url) {
    return 'Check URL: $url';
  }

  @override
  String update_checkingFromUrl(String url) {
    return 'Checking for updates from $url...';
  }

  @override
  String get update_editCheckDomain => 'Edit update server';

  @override
  String get update_checkDomainTitle => 'Update Server Domain';

  @override
  String get update_checkDomainHint => 'release.shepaw.com';

  @override
  String get update_checkDomainInvalid =>
      'Enter a valid domain or http/https URL';

  @override
  String update_checkUrlFixedPath(String path) {
    return 'Check path: $path (fixed)';
  }

  @override
  String get update_checkUrlReset => 'Reset to default';

  @override
  String get update_checking => 'Checking for updates...';

  @override
  String get update_upToDate => 'You\'re up to date!';

  @override
  String update_upToDateSub(String version) {
    return 'Paw $version is the latest version.';
  }

  @override
  String get update_available => 'Update Available';

  @override
  String update_availableVersion(String version) {
    return 'Paw $version is now available';
  }

  @override
  String get update_mandatoryTitle => 'Required Update';

  @override
  String update_mandatoryMessage(String version) {
    return 'This update is required to continue using Paw. Please update to version $version.';
  }

  @override
  String get update_releaseNotes => 'Release Notes';

  @override
  String get update_downloadNow => 'Download Now';

  @override
  String get update_remindLater => 'Remind Me Later';

  @override
  String get update_skipVersion => 'Skip This Version';

  @override
  String get update_checkFailed =>
      'Unable to check for updates. Please check your network connection.';

  @override
  String update_currentVersion(String version) {
    return 'Current version: $version';
  }

  @override
  String get update_downloading => 'Downloading...';

  @override
  String update_downloadingFile(String fileName) {
    return 'Downloading $fileName';
  }

  @override
  String update_downloadProgress(String downloaded, String total) {
    return '$downloaded / $total';
  }

  @override
  String update_downloadSpeed(String speed) {
    return '$speed/s';
  }

  @override
  String update_downloadTimeRemaining(String time) {
    return '$time remaining';
  }

  @override
  String get update_downloadCompleted => 'Download completed';

  @override
  String get update_downloadFailed => 'Download failed';

  @override
  String get update_retryDownload => 'Retry Download';

  @override
  String update_notification_availableTitle(String version) {
    return 'New version $version available';
  }

  @override
  String get update_notification_availableBody => 'Tap to view update details';

  @override
  String get update_notification_readyTitle => 'Update ready to install';

  @override
  String update_notification_readyBody(String version) {
    return 'Tap to install $version';
  }

  @override
  String get update_action_accept => 'Download Now';

  @override
  String get update_action_decline => 'Not Now';

  @override
  String get update_action_installNow => 'Install Now';

  @override
  String get update_action_installLater => 'Later';

  @override
  String get update_pendingInstallTitle => 'Update ready';

  @override
  String update_pendingInstallBody(String version) {
    return 'Version $version has been downloaded. Install now?';
  }

  @override
  String get settings_privacyPolicy => 'Privacy Policy';

  @override
  String get settings_termsOfService => 'Terms of Service';

  @override
  String get settings_language => 'Language';

  @override
  String get settings_languageSub => 'Change app display language';

  @override
  String get settings_languageFollowSystem => 'Follow System';

  @override
  String get settings_languageEnglish => 'English';

  @override
  String get settings_languageChinese => '中文';

  @override
  String get settings_languageDialogTitle => 'Select Language';

  @override
  String get settings_appearance => 'Appearance';

  @override
  String get settings_appearanceSub => 'Light, dark, or follow system';

  @override
  String get settings_appearanceLight => 'Light';

  @override
  String get settings_appearanceDark => 'Dark';

  @override
  String get settings_appearanceDialogTitle => 'Choose appearance';

  @override
  String get settings_location => 'Location';

  @override
  String get settings_locationSub =>
      'Agents can query the current place when needed';

  @override
  String get settings_locationHint =>
      'Agents read your location only when they need it (for example “where am I” or local weather). Location is not tracked in the background.';

  @override
  String get settings_locationStatus => 'Permission';

  @override
  String get settings_locationGranted =>
      'Allowed. Agents can query the current place';

  @override
  String get settings_locationDenied => 'Not allowed. Tap to request';

  @override
  String get settings_locationDeniedForever =>
      'Denied. Enable it in system settings';

  @override
  String get settings_locationServiceOff => 'Device location services are off';

  @override
  String get settings_locationUnavailable => 'Could not read location status';

  @override
  String get settings_locationGrant => 'Allow location';

  @override
  String get settings_locationGrantSub => 'Show the system permission prompt';

  @override
  String get settings_locationOpenSettings => 'Open app settings';

  @override
  String get settings_locationOpenSettingsSub =>
      'Change location permission in the system';

  @override
  String get settings_locationOpenLocationSettings => 'Open location services';

  @override
  String get settings_locationError => 'Could not request location permission';

  @override
  String settings_locationSheAutoApprove(String sheName) {
    return 'Let $sheName read location without asking';
  }

  @override
  String get settings_locationSheAutoApproveSub =>
      'Turn this off to review each request. Other agents always need confirmation.';

  @override
  String get settings_exportDataTitle => 'Export Data';

  @override
  String get settings_exportDataContent =>
      'This will export all app data (including agent configurations, chat history, files, etc.) as a backup file.\n\nOnce exported, you can share it to another location.';

  @override
  String get settings_exportingData => 'Exporting data...';

  @override
  String get settings_exportSuccess => 'Data exported successfully';

  @override
  String settings_exportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get settings_clearAllDataTitle => 'Clear All Data';

  @override
  String get settings_clearAllDataContent =>
      'This will delete ALL data, including:\n\n• All agent configurations\n• All chat history and messages\n• All files and images\n\nThis action cannot be undone! It is recommended to export a backup first.\n\nContinue?';

  @override
  String get settings_clearAllDataButton => 'Clear All Data';

  @override
  String get settings_clearingAllData => 'Clearing all data...';

  @override
  String get settings_clearAllDataSuccess => 'All data has been cleared';

  @override
  String settings_clearAllDataFailed(String error) {
    return 'Failed to clear data: $error';
  }

  @override
  String get addAgent_connectTitle => 'Connect Remote Agent';

  @override
  String get addAgent_createTitle => 'Create Agent Configuration';

  @override
  String get addAgent_modeConnect => 'Connect Remote Agent';

  @override
  String get addAgent_modeCreate => 'Create Local Configuration';

  @override
  String get addAgent_basicInfo => 'Basic Info';

  @override
  String get addAgent_agentName => 'Agent Name';

  @override
  String get addAgent_agentNameHint => 'e.g., My AI Assistant';

  @override
  String get addAgent_agentNameRequired => 'Please enter agent name';

  @override
  String get addAgent_agentBio => 'Agent Resume';

  @override
  String get addAgent_agentBioHint =>
      'Describe this agent\'s role, specialties, and working style. Others see this as its resume; the agent can also update it during chat.';

  @override
  String get addAgent_systemPrompt => 'Soul (optional)';

  @override
  String get addAgent_systemPromptHint =>
      'Define the agent\'s identity, role, and principles (stored in soul.md)';

  @override
  String get addAgent_connectConfig => 'Connection Configuration';

  @override
  String get addAgent_tokenAuth => 'Token Authentication';

  @override
  String get addAgent_tokenHint => 'Enter Token or click button to generate';

  @override
  String get addAgent_generateToken => 'Generate Random Token';

  @override
  String get addAgent_tokenRequired => 'Please enter or generate a Token';

  @override
  String get addAgent_endpointUrl => 'Endpoint URL';

  @override
  String get addAgent_endpointUrlHint => 'ws://example.com:8080/acp/ws';

  @override
  String get addAgent_endpointHelper => 'Remote agent service address';

  @override
  String get addAgent_endpointRequired => 'Please enter endpoint URL';

  @override
  String get addAgent_endpointInvalid =>
      'Please enter a valid URL (http://, https://, ws://, wss://)';

  @override
  String get addAgent_modelConfig => 'Model Configuration';

  @override
  String get addAgent_modelConfigHint =>
      'Choose the main chat model. Input scenarios inherit it by default; override per scenario if needed.';

  @override
  String get agentModelConfig_mainChat => 'Main Chat Model';

  @override
  String get agentModelConfig_selectMainChat => 'Select main chat model';

  @override
  String get agentModelConfig_attachmentsSection => 'Scenario Models';

  @override
  String get addAgent_modelName => 'Model Name';

  @override
  String get addAgent_modelNameHint => 'Enter model name';

  @override
  String get addAgent_selectModel => 'Select Model';

  @override
  String get addAgent_apiKeyNotRequired =>
      'No API Key required for local services';

  @override
  String get addAgent_apiKeyHint => 'Enter API Key';

  @override
  String get addAgent_connectSteps => 'Connection Steps';

  @override
  String get addAgent_connectStep1 =>
      'Enter Token provided by remote Agent or generate one';

  @override
  String get addAgent_connectStep2 => 'Enter the remote Agent service address';

  @override
  String get addAgent_connectStep3 =>
      'Start chatting after successful connection';

  @override
  String get addAgent_connectButton => 'Connect Remote Agent';

  @override
  String get addAgent_createButton => 'Create Agent Configuration';

  @override
  String addAgent_createFailed(String error) {
    return 'Creation failed: $error';
  }

  @override
  String get addAgent_testingConnection => 'Testing agent connection...';

  @override
  String get addAgent_connectSuccess =>
      'Connection successful! Agent is online';

  @override
  String get addAgent_createSuccess => 'Agent created successfully!';

  @override
  String get addAgent_connectFailTitle => 'Connection Test Failed';

  @override
  String get addAgent_connectFailContent =>
      'Agent health check failed. Cannot establish connection.\n\nPossible causes:\n• Incorrect Endpoint URL\n• Invalid Token\n• Agent service not running\n• Network connection issues\n\nDo you still want to keep this Agent configuration?';

  @override
  String get addAgent_deleteConfig => 'Delete Configuration';

  @override
  String get addAgent_keepConfig => 'Keep Configuration';

  @override
  String get addAgent_configDeleted => 'Agent configuration deleted';

  @override
  String get addAgent_configKeptOffline => 'Agent configuration kept (offline)';

  @override
  String addAgent_operationFailed(String error) {
    return 'Operation failed: $error';
  }

  @override
  String get addAgent_duplicateTitle => 'Agent Already Exists';

  @override
  String get addAgent_existingInfo => 'Existing agent info:';

  @override
  String addAgent_existingName(String name) {
    return 'Name: $name';
  }

  @override
  String addAgent_existingProtocol(String protocol) {
    return 'Protocol: $protocol';
  }

  @override
  String get addAgent_selectAvatar => 'Select Avatar';

  @override
  String get addAgent_endpointConfigTitle => 'Endpoint Configuration';

  @override
  String get addAgent_endpointOptional => 'Endpoint URL (optional)';

  @override
  String get addAgent_endpointOptionalHelper => 'Can be configured later';

  @override
  String get addAgent_remoteAgentId => 'Remote Agent ID';

  @override
  String get addAgent_remoteAgentIdHint => 'Optional, the remote agent\'s ID';

  @override
  String get addAgent_remoteAgentIdHelper =>
      'Specify the target agent ID (optional)';

  @override
  String get createGroup_title => 'Create Group';

  @override
  String get createGroup_create => 'Create';

  @override
  String get createGroup_groupName => 'Group Name';

  @override
  String get createGroup_purpose => 'Group Purpose (optional)';

  @override
  String get createGroup_purposeHint =>
      'e.g., Collaborate on frontend development tasks';

  @override
  String get createGroup_selectAgent => 'Select Agents';

  @override
  String createGroup_agentCount(int selected, int total) {
    return '($selected/$total)';
  }

  @override
  String get createGroup_noAgents =>
      'No agents available. Please add an agent first';

  @override
  String get createGroup_nodeOfflineHint =>
      'Its worker node is offline. It can\'t speak in the group until the node reconnects.';

  @override
  String get createGroup_setAsAdmin => 'Set as Admin';

  @override
  String get createGroup_nameRequired => 'Please enter group name';

  @override
  String get createGroup_agentRequired => 'Please select at least one agent';

  @override
  String get createGroup_adminRequired => 'Please select an admin';

  @override
  String get createGroup_button => 'Create Group';

  @override
  String get createGroup_systemPrompt => 'System Prompt (optional)';

  @override
  String get createGroup_systemPromptHint =>
      'Define constraints or instructions for agents in this group';

  @override
  String get createGroup_groupRole => 'Role in group (optional)';

  @override
  String get createGroup_groupRoleHint =>
      'Describe this agent\'s role in the group';

  @override
  String get createGroup_fillRoleFromResume => 'Fill from resume';

  @override
  String get createGroup_resumeReference => 'Member resume';

  @override
  String get createGroup_maxLoopRounds => 'Max Orchestration Rounds';

  @override
  String get createGroup_maxLoopRoundsHint =>
      'Max loop rounds for admin orchestration (default 50)';

  @override
  String get permission_title => 'Permission Request Management';

  @override
  String get permission_filterLabel => 'Filter by status:';

  @override
  String get permission_noRequests => 'No permission requests';

  @override
  String permission_noRequestsOfType(String status) {
    return 'No $status permission requests';
  }

  @override
  String permission_loadFailed(String error) {
    return 'Load failed: $error';
  }

  @override
  String get permission_approved => 'Permission approved';

  @override
  String get permission_rejected => 'Permission rejected';

  @override
  String get permission_typeLabel => 'Permission Type';

  @override
  String get permission_reasonLabel => 'Reason';

  @override
  String get permission_timeLabel => 'Request Time';

  @override
  String get permission_expiryLabel => 'Valid Until';

  @override
  String get permission_reject => 'Reject';

  @override
  String get permission_approve => 'Approve';

  @override
  String get permission_revoke => 'Revoke';

  @override
  String get permission_approveTitle => 'Approve Permission';

  @override
  String permission_approveContent(String agentName, String permissionType) {
    return 'Approve $permissionType permission for $agentName?';
  }

  @override
  String get permission_rejectTitle => 'Reject Permission';

  @override
  String permission_rejectContent(String agentName) {
    return 'Reject permission request from $agentName?';
  }

  @override
  String get permission_revokeTitle => 'Revoke Permission';

  @override
  String permission_revokeContent(String agentName) {
    return 'Revoke permission for $agentName? The agent will no longer be able to access related features.';
  }

  @override
  String get permission_statusPending => 'Pending';

  @override
  String get permission_statusApproved => 'Approved';

  @override
  String get permission_statusRejected => 'Rejected';

  @override
  String get permission_statusExpired => 'Expired';

  @override
  String get permission_typeInitiateChat => 'Initiate Chat';

  @override
  String get permission_typeGetAgentList => 'Get Agent List';

  @override
  String get permission_typeGetCapabilities => 'Get Agent Capabilities';

  @override
  String get permission_typeSubscribeChannel => 'Subscribe Channel';

  @override
  String get permission_typeSendFile => 'Send File';

  @override
  String get permission_typeGetSessions => 'Get Session List';

  @override
  String get permission_typeGetSessionMessages => 'Get Session Messages';

  @override
  String get permission_typeGetAttachmentContent => 'Get Attachment Content';

  @override
  String get permissionDialog_title => 'Permission Request';

  @override
  String get permissionDialog_agent => 'Agent';

  @override
  String get permissionDialog_action => 'Action';

  @override
  String get permissionDialog_reason => 'Reason';

  @override
  String get permissionDialog_time => 'Time';

  @override
  String get permissionDialog_reject => 'Reject';

  @override
  String get permissionDialog_approve => 'Approve';

  @override
  String get log_title => 'System Logs';

  @override
  String get log_filterTooltip => 'Filter log level';

  @override
  String get log_all => 'All';

  @override
  String get log_enableAutoScroll => 'Enable auto-scroll';

  @override
  String get log_disableAutoScroll => 'Disable auto-scroll';

  @override
  String get log_export => 'Export Logs';

  @override
  String get log_exported => 'Logs exported';

  @override
  String get log_clearTitle => 'Clear Logs';

  @override
  String get log_clearContent =>
      'Are you sure you want to clear all logs? This action cannot be undone.';

  @override
  String get log_clearButton => 'Clear';

  @override
  String get log_noLogs => 'No logs';

  @override
  String get log_total => 'Total';

  @override
  String get log_searchHint => 'Search message, tag, or error';

  @override
  String get log_problemsOnly => 'Problems only';

  @override
  String get log_copied => 'Log copied';

  @override
  String get chat_copyDiagnostics => 'Copy diagnostics';

  @override
  String get diag_copied => 'Diagnostics copied';

  @override
  String get settings_diagBundle => 'Package logs for support';

  @override
  String get settings_diagBundleSub =>
      'Bundle recent logs and issue context; you choose who to share it with';

  @override
  String get diag_bundleWorking => 'Packaging logs…';

  @override
  String get diag_bundleDone => 'Diagnostic bundle created';

  @override
  String get diag_bundleFailed => 'Failed to create bundle';

  @override
  String get settings_diagScan => 'Run diagnostics scan';

  @override
  String get settings_diagScanSub =>
      'Scan recent error signatures and stalled turns for hidden issues';

  @override
  String get diag_scanWorking => 'Scanning logs…';

  @override
  String get diag_scanDone => 'Scan complete';

  @override
  String get diag_scanEmpty => 'No new suspicious issues found';

  @override
  String get diag_scanFailed => 'Scan failed';

  @override
  String get diag_ack => 'Mute signature';

  @override
  String get log_cleared => 'Logs cleared';

  @override
  String get log_noMatch => 'No matching logs';

  @override
  String get log_noMatchHint =>
      'Clear the search or turn off the problems filter';

  @override
  String get log_emptyHint =>
      'Errors, warnings, and system events will appear here after the app runs';

  @override
  String get log_filterByTag => 'Filter by tag';

  @override
  String get log_allTags => 'All tags';

  @override
  String get log_levelDebug => 'Debug';

  @override
  String get log_levelInfo => 'Info';

  @override
  String get log_levelWarning => 'Warning';

  @override
  String get log_levelError => 'Error';

  @override
  String get log_visible => 'Visible';

  @override
  String get agentDetail_title => 'Agent Details';

  @override
  String get agentDetail_editTitle => 'Edit Agent';

  @override
  String get agentDetail_editTooltip => 'Edit';

  @override
  String get agentDetail_storageBagSub =>
      'Artifacts, attachments, memory and mounted workspaces';

  @override
  String get agentDetail_startConversation => 'Start Conversation';

  @override
  String agentDetail_deleteFailed(String error) {
    return 'Delete failed: $error';
  }

  @override
  String get agentDetail_capabilities => 'Capabilities';

  @override
  String get agentDetail_systemPrompt => 'Soul';

  @override
  String get agentDetail_model => 'Model';

  @override
  String get agentDetail_mode => 'Mode';

  @override
  String get agentDetail_createdAt => 'Created';

  @override
  String get agentDetail_updatedAt => 'Updated';

  @override
  String get agentDetail_sourceDevice => 'Source Device';

  @override
  String agentDetail_saveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get agentDetail_regenerateResume => 'Regenerate resume';

  @override
  String get agentDetail_regeneratingResume => 'Regenerating…';

  @override
  String get agentDetail_regenerateResumeConfirm =>
      'This will ask the remote agent to re-scan its workspace, regenerate its resume, and overwrite the local description. Continue?';

  @override
  String get agentDetail_editResume => 'Edit resume';

  @override
  String agentDetail_regenerateResumeFailed(String error) {
    return 'Failed to regenerate resume: $error';
  }

  @override
  String get agentDetail_changeAvatar => 'Change Avatar';

  @override
  String get resumeEdit_emptyHint => 'Tap to edit resume';

  @override
  String get resumeEdit_unsavedConfirm =>
      'Resume has unsaved changes. Discard them?';

  @override
  String get resumeEdit_promptLabel => 'Regeneration prompt';

  @override
  String get resumeEdit_promptHint =>
      'Describe how to rewrite the resume, e.g. \"highlight project experience\"';

  @override
  String get resumeEdit_regenerateDone =>
      'New resume generated — review and save';

  @override
  String get resumeEdit_saved => 'Resume saved';

  @override
  String resumeEdit_saveFailed(String error) {
    return 'Failed to save resume: $error';
  }

  @override
  String get resumeEdit_peerDenied =>
      'The paired device has not granted resume edit';

  @override
  String get resumeEdit_peerOffline =>
      'Paired device not connected, cannot load resume';

  @override
  String get agent_allowPeerResumeEdit => 'Allow Paired Devices to Edit Resume';

  @override
  String get agent_allowPeerResumeEditDesc =>
      'When enabled, paired devices this agent is shared with can read, edit and regenerate its resume remotely';

  @override
  String get agentDetail_selectBuiltinAvatar => 'Select Built-in Icon';

  @override
  String get agentDetail_selectFromGallery => 'Choose from Gallery';

  @override
  String get agentDetail_takePhoto => 'Take Photo';

  @override
  String agentDetail_galleryFailed(String error) {
    return 'Failed to pick image: $error';
  }

  @override
  String agentDetail_cameraFailed(String error) {
    return 'Failed to take photo: $error';
  }

  @override
  String get agentDetail_justNow => 'Just now';

  @override
  String agentDetail_minutesAgo(int minutes) {
    return '$minutes min ago';
  }

  @override
  String agentDetail_hoursAgo(int hours) {
    return '$hours hr ago';
  }

  @override
  String get profile_title => 'My Profile';

  @override
  String get profile_email => 'Email';

  @override
  String get profile_phone => 'Phone';

  @override
  String get profile_birthday => 'Birthday';

  @override
  String get profile_location => 'Location';

  @override
  String get profile_notSet => 'Not set';

  @override
  String get profile_agents => 'Agents';

  @override
  String get profile_groups => 'Groups';

  @override
  String get profile_messages => 'Messages';

  @override
  String get profile_editProfile => 'Edit Profile';

  @override
  String get collaboration_title => 'Agent Collaboration';

  @override
  String get collaboration_description =>
      'Have multiple agents collaborate on complex tasks with various strategies.';

  @override
  String get collaboration_taskName => 'Task Name';

  @override
  String get collaboration_taskNameHint => 'e.g., Market Research Report';

  @override
  String get collaboration_taskNameRequired => 'Please enter task name';

  @override
  String get collaboration_taskDescription => 'Task Description';

  @override
  String get collaboration_taskDescriptionHint => 'Describe the task in detail';

  @override
  String get collaboration_taskDescriptionRequired =>
      'Please enter task description';

  @override
  String get collaboration_initialMessage => 'Initial Message';

  @override
  String get collaboration_initialMessageHint =>
      'Message to start collaboration';

  @override
  String get collaboration_initialMessageRequired =>
      'Please enter initial message';

  @override
  String get collaboration_strategy => 'Collaboration Strategy';

  @override
  String get collaboration_selectAgent => 'Select Agents';

  @override
  String collaboration_selectedCount(int selected, int total) {
    return 'Selected $selected/$total';
  }

  @override
  String get collaboration_noAgents => 'No agents available';

  @override
  String get collaboration_noDescription => 'No description';

  @override
  String get collaboration_start => 'Start Collaboration';

  @override
  String get collaboration_result => 'Collaboration Result';

  @override
  String get collaboration_finalOutput => 'Final Output';

  @override
  String get collaboration_agentResults => 'Agent Results';

  @override
  String get collaboration_success => 'Collaboration completed successfully';

  @override
  String collaboration_taskFailed(String error) {
    return 'Collaboration failed: $error';
  }

  @override
  String get collaboration_loadAgentFailed => 'Failed to load agents';

  @override
  String get collaboration_executeFailed => 'Failed to execute collaboration';

  @override
  String get collaboration_selectAgentWarning =>
      'Please select at least one agent';

  @override
  String get collaboration_strategySequential => 'Sequential';

  @override
  String get collaboration_strategyParallel => 'Parallel';

  @override
  String get collaboration_strategyVoting => 'Voting';

  @override
  String get collaboration_strategyPipeline => 'Pipeline';

  @override
  String get collaboration_strategySequentialDesc =>
      'Agents process sequentially, each using the previous output as input';

  @override
  String get collaboration_strategyParallelDesc =>
      'All agents process the same input simultaneously';

  @override
  String get collaboration_strategyVotingDesc =>
      'Multiple agents vote for the best result';

  @override
  String get collaboration_strategyPipelineDesc =>
      'Each agent handles a specific stage';

  @override
  String get collaboration_helpTitle => 'Strategy Guide';

  @override
  String get collaboration_helpSequential =>
      'Agents process sequentially, suitable for tasks needing iterative refinement.';

  @override
  String get collaboration_helpParallel =>
      'All agents process simultaneously, suitable for multi-perspective analysis.';

  @override
  String get collaboration_helpVoting =>
      'Multiple agents vote for the best approach, suitable for decision-making tasks.';

  @override
  String get collaboration_helpPipeline =>
      'Each agent handles a specific stage, suitable for complex multi-step tasks.';

  @override
  String get incoming_title => 'Incoming Messages';

  @override
  String incoming_unreadCount(int count) {
    return '$count unread';
  }

  @override
  String get incoming_clearAll => 'Clear all messages';

  @override
  String get incoming_noMessages => 'No incoming messages';

  @override
  String get incoming_noMessagesHint => 'Messages from agents will appear here';

  @override
  String get incoming_markAsRead => 'Mark as read';

  @override
  String get incoming_view => 'View';

  @override
  String incoming_time(String time) {
    return 'Time: $time';
  }

  @override
  String get incoming_clearAllTitle => 'Clear All Messages';

  @override
  String get incoming_clearAllContent =>
      'Are you sure you want to clear all messages? This cannot be undone.';

  @override
  String get incoming_clearButton => 'Clear';

  @override
  String get incoming_justNow => 'Just now';

  @override
  String incoming_minutesAgo(int minutes) {
    return '$minutes min ago';
  }

  @override
  String incoming_hoursAgo(int hours) {
    return '$hours hr ago';
  }

  @override
  String incoming_daysAgo(int days) {
    return '$days days ago';
  }

  @override
  String get chat_noAgentSelected => 'No agent selected';

  @override
  String get chat_modalityNotSupported_image =>
      'This agent does not support image understanding. Configure it under Agent Settings → Model Configuration, or enable Image Understanding on the main model.';

  @override
  String get chat_modalityNotSupported_audio =>
      'This agent does not support audio understanding. Configure it under Agent Settings → Model Configuration.';

  @override
  String get chat_modalityNotSupported_video =>
      'This agent does not support video understanding. Configure it under Agent Settings → Model Configuration.';

  @override
  String chat_loadFailed(String error) {
    return 'Failed to load messages: $error';
  }

  @override
  String get chat_checkingHealth => 'Checking agent health...';

  @override
  String chat_reconnectingAttempt(int attempt, int total) {
    return 'Reconnecting… ($attempt/$total)';
  }

  @override
  String get chat_reconnectFailed =>
      'Unable to reach agent. Please verify the agent is online.';

  @override
  String chat_responseError(String agentName) {
    return 'Failed to get response from $agentName';
  }

  @override
  String get chat_voiceTooShort => 'Voice message too short';

  @override
  String get chat_historyRequestTitle =>
      'Agent requests to view more chat history';

  @override
  String get chat_historyIgnore => 'Ignore';

  @override
  String get chat_historyApprove => 'Approve';

  @override
  String get chat_loadingHistory => 'Loading more chat history...';

  @override
  String get chat_noMoreHistory => 'No more history to load';

  @override
  String get chat_historyLoaded => 'History loaded, agent is re-answering...';

  @override
  String chat_historyLoadFailed(String error) {
    return 'Failed to load history: $error';
  }

  @override
  String get chat_historyIgnored => 'History request ignored';

  @override
  String get chat_messageHint => 'Type a message...';

  @override
  String get chat_send => 'Send';

  @override
  String get chat_holdToRecord => 'Hold to record a voice message';

  @override
  String get chat_holdToTalk => 'Hold to Talk';

  @override
  String get chat_releaseToSend => 'Release to Send';

  @override
  String get chat_releaseToCancel => 'Release to Cancel';

  @override
  String get chat_micNotAvailable =>
      'Cannot start recording. Microphone may not be available on this device.';

  @override
  String get chat_photoLibrary => 'Photo Library';

  @override
  String get chat_camera => 'Camera';

  @override
  String get chat_emoji => 'Emoji';

  @override
  String get chat_file => 'File';

  @override
  String get chat_storageBag => 'Nexus Pouch';

  @override
  String get chat_storageFilePickerTitle => 'Pick from Nexus Pouch';

  @override
  String get chat_storageFilePickerHint =>
      'Select files from your local Nexus Pouch to attach in chat.';

  @override
  String get chat_storageFilePickerConfirm => 'Add';

  @override
  String get chat_storageFilePickerEmpty => 'No files in this space';

  @override
  String chat_storageFilePickerSelected(int count) {
    return '$count selected';
  }

  @override
  String chat_sendImageError(String error) {
    return 'Error sending image: $error';
  }

  @override
  String chat_sendFileError(String error) {
    return 'Error sending file: $error';
  }

  @override
  String chat_searchError(String error) {
    return 'Search error: $error';
  }

  @override
  String get chat_copiedToClipboard => 'Copied to clipboard';

  @override
  String get chat_download => 'Download';

  @override
  String chat_sendQueueCount(int count) {
    return '$count queued';
  }

  @override
  String chat_hostQueueNotice(int count) {
    return '$count queued on the host · starts after the current turn';
  }

  @override
  String get chat_queueClearAll => 'Clear all';

  @override
  String get chat_queueEditHint => 'Message content';

  @override
  String get chat_queueEditTitle => 'Edit queued message';

  @override
  String get chat_queueCollapse => 'Collapse';

  @override
  String get chat_queueExpand => 'Expand';

  @override
  String chat_queueBadge(int count) {
    return 'Queued $count';
  }

  @override
  String chat_queueExpandedTitle(int count) {
    return 'Queued messages ($count)';
  }

  @override
  String get chat_queueAutoSendHint => 'Auto-sends after the current reply';

  @override
  String get chat_queueRetract => 'Withdraw to edit';

  @override
  String get chat_queuePinTop => 'Pin to top';

  @override
  String get chat_queueSave => 'Save';

  @override
  String get chat_queueAlreadyStarted => 'This message has already started';

  @override
  String get chat_queuePersistWarning =>
      'Queue updated, but it could not be saved and may return after a restart';

  @override
  String get chat_queueDeleteFailed => 'Delete failed, please retry';

  @override
  String get chat_queueEditFailed => 'Edit failed, please retry';

  @override
  String get chat_queueReorderFailed => 'Reorder failed, please retry';

  @override
  String get chat_queueFull => 'This session\'s queue is full (50 messages)';

  @override
  String get chat_queueAttachmentTooLarge =>
      'Attachment is over 20MB and cannot be sent to the agent';

  @override
  String get chat_queueAttachmentBuildFailed =>
      'Attachment could not be prepared and was not sent to the agent';

  @override
  String get chat_queueClearAllShort => 'Clear all';

  @override
  String get chat_queueQuote => 'Quote';

  @override
  String get chat_queueInstruction => 'Instruction';

  @override
  String chat_queueAttachmentCount(int count) {
    return '📎$count';
  }

  @override
  String get chat_pendingFormDockTitle => 'Waiting for your answer';

  @override
  String get chat_pendingFormInDock => 'Answer above the input box';

  @override
  String get chat_pendingApprovalDockTitle => 'Waiting for your approval';

  @override
  String get chat_pendingApprovalInDock => 'Respond above the input box';

  @override
  String get widget_formPrevQuestion => 'Previous';

  @override
  String get widget_formNextQuestion => 'Next';

  @override
  String get chat_editGroupInfo => 'Edit Group Info';

  @override
  String get chat_groupName => 'Group Name';

  @override
  String get chat_groupDescription => 'Description (optional)';

  @override
  String get chat_groupNameEmpty => 'Group name cannot be empty';

  @override
  String get chat_groupMembers => 'Group Members';

  @override
  String chat_groupMembersCount(int count) {
    return '$count agents';
  }

  @override
  String get chat_addMember => 'Add Member';

  @override
  String get chat_noMoreAgents => 'No more agents available to add';

  @override
  String get chat_changeAdmin => 'Change Admin';

  @override
  String chat_currentAdmin(String name) {
    return 'Current: $name';
  }

  @override
  String chat_adminChanged(String name) {
    return '$name is now the admin';
  }

  @override
  String get chat_removeMember => 'Remove Member';

  @override
  String chat_removeMemberContent(String name) {
    return 'Remove $name from this group?';
  }

  @override
  String get chat_removeButton => 'Remove';

  @override
  String get chat_cannotRemoveLast => 'Cannot remove the last member';

  @override
  String get chat_waitingForAction => 'is waiting for your action';

  @override
  String get chat_searchMessages => 'Search Messages';

  @override
  String get chat_searchSessions => 'Search Sessions';

  @override
  String get chat_messageResults => 'Messages';

  @override
  String chat_messageMatchesCount(int count) {
    return '$count matches';
  }

  @override
  String get chat_workflow => 'Workflow';

  @override
  String get chat_tasks => 'Tasks';

  @override
  String get chat_newSession => 'New Session';

  @override
  String get menu_file => 'File';

  @override
  String get menu_window => 'Window';

  @override
  String get chat_sessionList => 'Session List';

  @override
  String get chat_sessionHistory => 'Session History';

  @override
  String get chat_clearSessionHistory => 'Clear Session History';

  @override
  String get chat_clearSessionSub => 'Clear current session and reset agents';

  @override
  String get chat_clearSessionSubSingle =>
      'Clear current session and reset remote agent';

  @override
  String get chat_clearAllSessions => 'Clear All Sessions';

  @override
  String get chat_clearAllSessionsSub => 'Clear all sessions and reset agents';

  @override
  String get chat_clearAllSessionsSubSingle =>
      'Clear all sessions and reset remote agent';

  @override
  String get chat_resetSession => 'Reset Session';

  @override
  String get chat_editAgent => 'Edit Agent';

  @override
  String get chat_regenerateResume => 'Regenerate Resume';

  @override
  String get chat_viewDetails => 'View Details';

  @override
  String get chat_storageSpace => 'Pouch';

  @override
  String get chat_customSystemPrompt => 'Edit Soul';

  @override
  String get chat_systemPromptTitle => 'Edit Soul';

  @override
  String get chat_systemPromptHint => 'Agent identity and persona (soul.md)';

  @override
  String get chat_systemPromptSaved => 'Soul saved';

  @override
  String get chat_soulTitle => 'Edit Soul';

  @override
  String get chat_soulHint => 'Agent identity and persona (soul.md)';

  @override
  String get chat_soulSaved => 'Soul saved';

  @override
  String get chat_soulDenied => 'Peer is not allowed to edit Soul';

  @override
  String get chat_soulReadOnlyPeer =>
      'Read-only: host has not enabled peer Soul editing';

  @override
  String get chat_soulEmpty => 'No Soul yet';

  @override
  String get chat_soulEmptyDesc =>
      'The host has not written a Soul for this agent (cognition/soul.md). Edit it on the host to view it here.';

  @override
  String get chat_soulFetchFailed =>
      'Could not fetch Soul from the paired device. Check the connection and try again.';

  @override
  String get chat_moreActions => 'More Actions';

  @override
  String get chat_pinPanel => 'Pin Panel';

  @override
  String get chat_unpinPanel => 'Unpin Panel';

  @override
  String get chat_discussionTools => 'Discussion actions';

  @override
  String get chat_distillDiscussion => 'Distill discussion to instruction';

  @override
  String get chat_clearSessionTitle => 'Clear Session History';

  @override
  String get chat_clearSessionContent =>
      'This will delete all messages in the current session and reset the remote agent connection. This action cannot be undone.';

  @override
  String get chat_clearSessionGroupContent =>
      'This will delete all messages in the current session and reset all agent connections. This action cannot be undone.';

  @override
  String get chat_sessionCleared => 'Session history cleared';

  @override
  String chat_clearSessionFailed(String error) {
    return 'Failed to clear session: $error';
  }

  @override
  String get chat_clearAllSessionsTitle => 'Clear All Sessions';

  @override
  String get chat_clearAllSessionsContent =>
      'This will delete ALL sessions and their messages. Only the default session will remain. This action cannot be undone.';

  @override
  String get chat_clearAllGroupSessionsContent =>
      'This will delete ALL sessions in this group and their messages. Only the default session will remain. This action cannot be undone.';

  @override
  String get chat_allSessionsCleared => 'All session history cleared';

  @override
  String get chat_allGroupSessionsCleared => 'All group sessions cleared';

  @override
  String get chat_groupSessionCleared => 'Group session history cleared';

  @override
  String chat_clearGroupSessionFailed(String error) {
    return 'Failed to clear group session: $error';
  }

  @override
  String chat_clearAllGroupSessionsFailed(String error) {
    return 'Failed to clear all group sessions: $error';
  }

  @override
  String get chat_clearingSession => 'Clearing session...';

  @override
  String get chat_clearingAllSessions => 'Clearing all sessions...';

  @override
  String get chat_clearingGroupSession => 'Clearing group session...';

  @override
  String get chat_clearingAllGroupSessions => 'Clearing all group sessions...';

  @override
  String get chat_noAdminSet => 'No admin set';

  @override
  String get chat_groupBoundInputDisabled =>
      'This session was created by a group chat and cannot be used for direct messaging';

  @override
  String get chat_openLinkedGroup => 'Open group chat';

  @override
  String chat_openLinkedGroupNamed(String name) {
    return 'Open group 「$name」';
  }

  @override
  String get chat_sheBoundInputDisabled =>
      'This session was created by She and cannot be used for direct messaging';

  @override
  String get chat_openLinkedShe => 'Open She chat';

  @override
  String get chat_sessions => 'Sessions';

  @override
  String get chat_markAllSessionsRead => 'Mark all read';

  @override
  String get chat_mentionAll => 'All';

  @override
  String chat_mentionAllSub(int count) {
    return 'Mention all $count agents';
  }

  @override
  String get chat_mentionNotify => 'Notify (trigger reply)';

  @override
  String get chat_mentionCcOnly => 'CC only (no reply)';

  @override
  String get chat_add => 'Add';

  @override
  String get chat_groupDescriptionOptional => 'Description (optional)';

  @override
  String get chat_groupSystemPrompt => 'System Prompt (optional)';

  @override
  String get chat_groupSystemPromptHint =>
      'Define constraints or instructions for agents in this group';

  @override
  String chat_switchSession(String sessionId) {
    return 'Session cleared. Switching to $sessionId';
  }

  @override
  String chat_allSessionsSwitched(String sessionId) {
    return 'All sessions cleared. Switching to $sessionId';
  }

  @override
  String chat_clearAllSessionsFailed(String error) {
    return 'Failed to clear all sessions: $error';
  }

  @override
  String get chat_deleteSession => 'Delete Session';

  @override
  String get chat_deleteSessionContent =>
      'This session will be removed from all devices. If the conversation continues in this same session later, it will reappear.';

  @override
  String get chat_deleteGroupSessionContent =>
      'This will delete this group session and all its messages. This action cannot be undone.';

  @override
  String get chat_sessionDeleteFailed =>
      'Delete failed: the host did not confirm, so the session was not deleted.';

  @override
  String get chat_deleteAllSessions => 'Delete All Sessions';

  @override
  String get chat_deleteAllSessionsContent =>
      'This will delete ALL sessions and their messages. Only the default session will remain. This action cannot be undone.';

  @override
  String get chat_deleteAllGroupSessionsContent =>
      'This will delete ALL sessions in this group and their messages. Only the default session will remain. This action cannot be undone.';

  @override
  String chat_newSessionFailed(String error) {
    return 'Failed to create new session: $error';
  }

  @override
  String chat_newGroupSessionFailed(String error) {
    return 'Failed to create new group session: $error';
  }

  @override
  String chat_loadSessionsFailed(String error) {
    return 'Failed to load sessions: $error';
  }

  @override
  String chat_loadGroupSessionsFailed(String error) {
    return 'Failed to load group sessions: $error';
  }

  @override
  String chat_groupRoleTitle(String name) {
    return '$name - Group Role';
  }

  @override
  String get chat_groupCapabilityLabel => 'Group Capability Description';

  @override
  String get chat_groupCapabilityHint =>
      'Leave empty to use the agent\'s default description';

  @override
  String get chat_resetButton => 'Reset';

  @override
  String get chat_stopped => 'Stopped';

  @override
  String chat_groupChatError(String error) {
    return 'Group chat error: $error';
  }

  @override
  String chat_fileMessageFailed(String error) {
    return 'File message failed: $error';
  }

  @override
  String get status_online => 'Online';

  @override
  String get status_offline => 'Offline';

  @override
  String get status_connecting => 'Connecting...';

  @override
  String get status_error => 'Error';

  @override
  String get status_protocolAcp => 'ACP';

  @override
  String get status_protocolCustom => 'Custom';

  @override
  String get widget_typing => 'Typing...';

  @override
  String get widget_collapseMessage => 'Collapse message';

  @override
  String get widget_expandMessage => 'Expand message';

  @override
  String widget_expandFullMessage(int count) {
    return 'Show full message ($count chars)';
  }

  @override
  String get widget_stop => 'Stop';

  @override
  String widget_cannotOpenLink(String url) {
    return 'Cannot open link: $url';
  }

  @override
  String get widget_originalMessageUnavailable =>
      'Original message unavailable';

  @override
  String get widget_retry => 'Retry';

  @override
  String get widget_formSubmitted => 'Form submitted';

  @override
  String get widget_formDecline => 'Don\'t answer';

  @override
  String get widget_formDeferredHint =>
      'This turn has ended. Submitting starts a new turn.';

  @override
  String get widget_interactionExpired =>
      'Closed — no answer in time, the host carried on with a default';

  @override
  String get widget_interactionCancelled => 'Closed — the turn was stopped';

  @override
  String get widget_interactionClosed =>
      'Closed — the turn ended, this card is no longer valid';

  @override
  String get widget_interactionAnsweredElsewhere =>
      'Closed — this was already answered elsewhere';

  @override
  String get widget_submit => 'Submit';

  @override
  String get widget_confirm => 'Confirm';

  @override
  String get widget_changeFiles => 'Change files';

  @override
  String get widget_details => 'Details';

  @override
  String get progress_steps_thinking => 'Thinking…';

  @override
  String get progress_steps_working => 'Working…';

  @override
  String get progress_steps_thought => 'Thought';

  @override
  String progress_steps_thought_for(String duration) {
    return 'Thought for $duration';
  }

  @override
  String progress_steps_tool_calls(int count) {
    return '$count tool calls';
  }

  @override
  String progress_steps_failed(int count) {
    return '$count failed';
  }

  @override
  String progress_steps_earlier(int count) {
    return '$count earlier steps';
  }

  @override
  String get privacy_title => 'Privacy Policy';

  @override
  String get privacy_content =>
      'Privacy Policy\n\nLast updated: 2026-08-28\n\nShePaw (\"we\", \"our\", or \"us\") is committed to protecting your privacy. The app is local-first: we do not operate a cloud backend that collects your personal data, we do not include ads or tracking analytics, and we do not upload your data unless you configure a destination. App data stays on your device by default and remains under your control.\n\n1. Data Stored on Your Device\n\nShePaw does not require a cloud account or our own user-data servers. Data created while you use the app is stored on your device by default and may include:\n- Local identity, device pairing, and trust relationships\n- Agent / model configuration and skill packages\n- Chat messages, attachments, and conversation history\n- User profile, She memory, and agent memories\n- Files, workspaces, and artifacts in Store\n- Inference logs and other diagnostic logs\n- App-lock password hashes and biometric preferences\n\nWe cannot and will not access this local data, and we do not sell your personal data.\n\n2. When Data Leaves Your Device\n\nData leaves your device only when you use related features:\n- LLM, agent, or Hub endpoints you configure: messages, attachments, and authorized context are sent directly to that endpoint\n- Device pairing and groups: messages sync according to your pairing and authorization; Store content that is shared by trust relationship or explicit share can be read by paired devices\n- Update checks: the app may send platform, current version, and build number to the update server (default release.shepaw.com, which you can customize). This does not include chat content or identity data\n- Importing a skill package from a URL: the app downloads from the address you provide\n\nWe are not responsible for third-party data practices. Connect only to endpoints you trust.\n\n3. Device Permissions and Local Capabilities\n\nDepending on features you use, the app may request:\n- Camera / photos: capture, pick, or save images in conversations\n- Microphone: record voice messages\n- Notifications: agent messages and review reminders\n- Biometrics: unlock the app\n- Local network and background: LAN ACP, device pairing, and local services (enabled in Settings)\n- Location: requested only when an agent queries the current position; not tracked in the background\n\nOS Tools access local files, processes, or system information only when you authorize them.\n\n4. Data Security (aligned with the implementation)\n\n- Sensitive credentials such as API keys and Noise identity private keys: the master key is preferentially kept in platform secure storage (Keychain / Keystore)\n- Chat history, Store, and general app data: stored locally (SQLite / files) without full-database encryption at rest by default; device backups, jailbreak/root, or filesystem access may expose this content\n- Optional app lock (password / biometrics) can restrict opening the app\n- When talking to remote agents / LLMs, use endpoints you trust; production paths require valid TLS certificates\n\n5. Your Rights\n\nBecause core data stays on-device by default, you can at any time:\n- View and manage profile, memories, Store, and chat data in the app\n- Export data using in-app backup features\n- Delete local data by clearing app data or uninstalling\n- Unpair devices to stop sync and Store sharing with those peers\n\n6. Children\'s Privacy\n\nThis app is not directed to children under 13, and we do not knowingly collect personal information from children.\n\n7. Changes to This Policy\n\nWe may update this Privacy Policy from time to time and will reflect changes by updating the \"Last updated\" date. Questions can be raised via the open-source repository at https://github.com/shepaw/shepaw.';

  @override
  String get terms_title => 'Terms of Service';

  @override
  String get terms_content =>
      'Terms of Service\n\nLast updated: 2026-08-15\n\nPlease read these Terms of Service carefully before using ShePaw (the \"app\", \"we\", \"our\", or \"us\"). By accessing or using the app, you agree to these Terms and the accompanying Privacy Policy. If you do not agree, do not use the app.\n\n1. Description of Service\n\nShePaw is an instant messaging app designed for AI agents that lets you:\n- Chat with on-device or remotely configured AI agents / models\n- Manage agents, skill packages, and system tools\n- Orchestrate multi-agent collaboration in groups\n- Sync messages with paired devices, and read Store content according to trust relationships or explicit shares\n- Keep chats, memories, profile data, and files on your device\n\nThe app does not require a cloud account and does not operate a hosted chat backend. Available features depend on your platform, configuration, and the third-party endpoints you connect.\n\n2. Open Source License and Intellectual Property\n\nThe app is released under the MIT License, copyright ShePaw Contributors. You may use, copy, modify, and distribute the software under the terms of the LICENSE. Third-party libraries, models, and services remain subject to their own licenses and terms.\n\nContent you create or import in the app (including chats, attachments, memories, profile data, and Store files) belongs to you. You grant the app only the limited permission needed to process that content locally, and within pairing, export, or third-party endpoints you enable.\n\nShePaw and related marks identify the app. Do not use them in a misleading way.\n\n3. User Responsibilities\n\nYou agree to:\n- Use the app in compliance with all applicable laws\n- Not use the app for any illegal, infringing, or unauthorized purpose\n- Not attempt to disrupt, interfere with, or gain unauthorized access to the app or other users\' devices\n- Keep your app lock, API keys, pairing information, and device security under your control\n- Be responsible for content you send, store, share, or authorize agents to process\n- Be responsible for third-party endpoints you configure, skill-package sources, and actions you authorize OS Tools to perform\n- Pair only with devices you trust; confirm the peer and network are trusted before sharing Store content or enabling local services\n\nOS Tools may read or write local files, run commands, or read system information after you authorize them. You assume those risks.\n\n4. Third-Party Services and Endpoints\n\nThe app lets you connect to third-party LLMs, agents, hubs, skill-package URLs, or an update server. Those services are operated by their providers. We do not control their content, availability, fees, or data practices, and we are not responsible for their terms or damages. You must also follow their terms and policies.\n\n5. Disclaimer of Warranties\n\nThe app is provided \"as is\" and \"as available\", without warranties of any kind, express or implied, including merchantability, fitness for a particular purpose, and non-infringement. We do not warrant that the app will be uninterrupted, timely, secure, or error-free, or that AI-generated content will be accurate, complete, or suitable for your use.\n\n6. Limitation of Liability\n\nTo the maximum extent permitted by law, we are not liable for any indirect, incidental, special, consequential, or punitive damages arising from your use of or inability to use the app, including data loss, business interruption, or losses caused by third-party services, paired devices, OS Tools, or endpoints you configure.\n\n7. Children\'s Use\n\nThis app is not directed to children under 13. If you are under that age, do not use the app.\n\n8. Changes to Terms\n\nWe may update these Terms from time to time and will reflect changes by updating the \"Last updated\" date. Your continued use of the app after changes constitutes acceptance of the updated Terms.\n\n9. Contact\n\nQuestions can be raised via the open-source repository at https://github.com/shepaw/shepaw.';

  @override
  String get notif_enableAll => 'Enable Notifications';

  @override
  String get notif_enableAllSub => 'Receive notifications for agent messages';

  @override
  String get notif_sound => 'Sound';

  @override
  String get notif_soundSub => 'Play sound with notifications';

  @override
  String get notif_showPreview => 'Show Preview';

  @override
  String get notif_showPreviewSub => 'Show message content in notifications';

  @override
  String get notif_permissionDenied =>
      'Notification permission denied. Please enable it in system settings.';

  @override
  String get notif_osPermissionOffTitle => 'System notifications are off';

  @override
  String get notif_osPermissionOffBody =>
      'Allow notifications for this app in system settings, or you won\'t be alerted when an agent needs review while you\'re away.';

  @override
  String get notif_openSystemSettings => 'Open system settings';

  @override
  String get notif_newMessage => 'New message';

  @override
  String notif_newMessageFrom(String name) {
    return 'New message from $name';
  }

  @override
  String get osTool_configTitle => 'CLI Management';

  @override
  String get osTool_configHint =>
      'Enable OS-level tools for this agent to interact with your local machine (files, commands, clipboard, etc.).';

  @override
  String get osTool_selectAll => 'Select All';

  @override
  String get osTool_deselectAll => 'Deselect All';

  @override
  String get osTool_catCommand => 'Command & System';

  @override
  String get osTool_catFile => 'File Operations';

  @override
  String get osTool_catApp => 'App & Browser';

  @override
  String get osTool_catClipboard => 'Clipboard';

  @override
  String get osTool_catLocation => 'Location';

  @override
  String get osTool_catMacos => 'macOS Only';

  @override
  String get osTool_catProcess => 'Process Management';

  @override
  String osTool_notSupported(String platform) {
    return 'Not supported on $platform';
  }

  @override
  String get osTool_confirmTitle => 'Confirm Operation';

  @override
  String get osTool_confirmDescription =>
      'This operation will be executed on your device. Do you want to proceed?';

  @override
  String get osTool_highRisk => 'HIGH RISK';

  @override
  String get osTool_tool => 'Tool';

  @override
  String get osTool_approve => 'Approve';

  @override
  String get osTool_deny => 'Deny';

  @override
  String get osTool_rememberSession => 'Allow this command for this session';

  @override
  String get osTool_expired => 'Expired';

  @override
  String get osTool_approvalExpired =>
      'This approval expired; the command was not executed';

  @override
  String osTool_auditFolded(int count) {
    return 'Reviewed $count tools';
  }

  @override
  String get skill_configTitle => 'Skills';

  @override
  String get skill_configHint =>
      'Enable markdown-based skills to guide the agent through complex multi-step tasks.';

  @override
  String get skill_selectAll => 'Select All';

  @override
  String get skill_deselectAll => 'Deselect All';

  @override
  String get skill_rescan => 'Rescan';

  @override
  String get skill_noSkillsFound =>
      'No skills found. Import a skill ZIP or add subdirectories to the skills folder.';

  @override
  String get settings_agentConfig => 'Agent Configuration';

  @override
  String get settings_skillDirectory => 'Skill Management';

  @override
  String get skillMgmt_title => 'Skill Management';

  @override
  String get skillMgmt_importZip => 'Import Skill (ZIP)';

  @override
  String get skillMgmt_importing => 'Importing skill...';

  @override
  String skillMgmt_importSuccess(String name) {
    return 'Skill \"$name\" imported successfully';
  }

  @override
  String skillMgmt_importFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get skillMgmt_deleteTitle => 'Delete Skill';

  @override
  String skillMgmt_deleteContent(String name) {
    return 'Are you sure you want to delete the skill \"$name\"? This will remove all files in the skill directory and cannot be undone.';
  }

  @override
  String skillMgmt_deleted(String name) {
    return 'Skill \"$name\" deleted';
  }

  @override
  String skillMgmt_deleteFailed(String error) {
    return 'Delete failed: $error';
  }

  @override
  String get skillMgmt_noSkills => 'No skills found';

  @override
  String get skillMgmt_noSkillsHint =>
      'Import a skill ZIP package or add skill subdirectories to the configured directory.';

  @override
  String skillMgmt_fileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String skillMgmt_skillCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skills',
      one: '1 skill',
    );
    return '$_temp0';
  }

  @override
  String get skillMgmt_conflictTitle => 'Skill Already Exists';

  @override
  String skillMgmt_conflictContent(String name) {
    return 'A skill named \"$name\" already exists. Do you want to replace it?';
  }

  @override
  String get skillMgmt_replace => 'Replace';

  @override
  String get skillMgmt_rescan => 'Rescan';

  @override
  String get skillMgmt_openDirectory => 'Open Skills Directory';

  @override
  String get skillMgmt_importUrl => 'Import from URL';

  @override
  String get skillMgmt_importUrlTitle => 'Import Skill from URL';

  @override
  String get skillMgmt_importUrlHint =>
      'Enter a direct URL to a .zip or .md file';

  @override
  String skillMgmt_downloading(int percent) {
    return 'Downloading... $percent%';
  }

  @override
  String get skillMgmt_downloadingIndeterminate => 'Downloading...';

  @override
  String get skillMgmt_invalidUrl =>
      'Invalid URL. Please enter a direct http/https link to a .zip or .md file';

  @override
  String get settings_developerTools => 'Developer Tools';

  @override
  String get settings_inferenceLog => 'Inference Logs';

  @override
  String get settings_inferenceLogSub =>
      'Inspect requests, tool calls, and errors to diagnose chat issues';

  @override
  String get settings_systemLog => 'System Logs';

  @override
  String get settings_systemLogSub =>
      'Inspect errors, warnings, and runtime logs to diagnose app issues';

  @override
  String get inferenceLog_title => 'Inference Logs';

  @override
  String get inferenceLog_empty => 'No inference logs yet';

  @override
  String get inferenceLog_emptyHint =>
      'Inference sessions appear here after you chat with an agent (local, remote, or group)';

  @override
  String get inferenceLog_searchHint =>
      'Search agent, model, user message, or error';

  @override
  String get inferenceLog_problemsOnly => 'Problems only';

  @override
  String get inferenceLog_noMatch => 'No matching inference logs';

  @override
  String get inferenceLog_noMatchHint =>
      'Clear the search or turn off the problems filter';

  @override
  String get inferenceLog_filterCancelled => 'Cancelled';

  @override
  String get inferenceLog_persistedTraces => 'Persisted traces';

  @override
  String get inferenceLog_filterAll => 'All';

  @override
  String get inferenceLog_filterCompleted => 'Completed';

  @override
  String get inferenceLog_filterError => 'Error';

  @override
  String get inferenceLog_filterInProgress => 'In Progress';

  @override
  String get inferenceLog_total => 'Total';

  @override
  String get inferenceLog_completed => 'Completed';

  @override
  String get inferenceLog_errors => 'Errors';

  @override
  String get inferenceLog_inProgress => 'Active';

  @override
  String inferenceLog_rounds(int count) {
    return '$count rounds';
  }

  @override
  String inferenceLog_toolCalls(int count) {
    return '$count tool calls';
  }

  @override
  String get inferenceLog_clearTitle => 'Clear Inference Logs';

  @override
  String get inferenceLog_clearContent =>
      'Are you sure you want to clear all inference logs? This action cannot be undone.';

  @override
  String get inferenceLog_clearButton => 'Clear';

  @override
  String get inferenceLog_cleared => 'Inference logs cleared';

  @override
  String get inferenceLog_exported => 'Inference logs exported';

  @override
  String inferenceLog_exportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get inferenceLog_loggingEnabled => 'Inference logging enabled';

  @override
  String get inferenceLog_loggingDisabled => 'Inference logging disabled';

  @override
  String get inferenceLog_userMessage => 'User Message';

  @override
  String get inferenceLog_systemPrompt => 'System Prompt';

  @override
  String inferenceLog_roundLabel(int number) {
    return 'Round $number';
  }

  @override
  String get inferenceLog_response => 'Response';

  @override
  String inferenceLog_toolCall(String name) {
    return 'Tool Call: $name';
  }

  @override
  String inferenceLog_toolResult(String name) {
    return 'Tool Result: $name';
  }

  @override
  String get inferenceLog_stopReason => 'Stop Reason';

  @override
  String get inferenceLog_error => 'Error';

  @override
  String get inferenceLog_detailTitle => 'Inference Detail';

  @override
  String get inferenceLog_timeline => 'Timeline';

  @override
  String get inferenceLog_noText => '(no text)';

  @override
  String get chat_selectSessions => 'Select Sessions';

  @override
  String chat_selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get chat_invertSelection => 'Invert';

  @override
  String chat_deleteSelected(int count) {
    return 'Delete ($count)';
  }

  @override
  String chat_batchDeleteContent(int count) {
    return 'Delete $count session(s) and all their messages? This cannot be undone.';
  }

  @override
  String chat_batchDeleteSuccess(int count) {
    return 'Deleted $count sessions';
  }

  @override
  String chat_maxAttachments(int count) {
    return 'Maximum $count attachments allowed';
  }

  @override
  String get chat_connectionInterrupted =>
      'Connection lost while in background';

  @override
  String get chat_connectionInterruptedRetry => 'Retry';

  @override
  String get chat_answerAfterReply =>
      'The reply is still running. Submit once it finishes — your answers are kept.';

  @override
  String get chat_peerTurnStillRunning =>
      'The previous reply is still running. Please wait before sending.';

  @override
  String chat_loopRoundLimitReached(int count) {
    return 'Orchestration loop reached the maximum of $count rounds and has been stopped.';
  }

  @override
  String get scenarioModels_title => 'Scenario Models';

  @override
  String get scenarioModels_hint =>
      'Assign models for image/audio/video understanding and image generation, TTS, video generation. Input scenarios inherit the main model when unset.';

  @override
  String get scenarioModels_inheritMain => 'Inherit main model';

  @override
  String get scenarioModels_inheritMainCovered =>
      'Inherit main model (supported)';

  @override
  String get scenarioModels_notConfigured => 'Not configured';

  @override
  String get scenarioModels_coveredByMain =>
      'Main model supports all input scenarios — no extra setup needed';

  @override
  String get scenarioModels_expandToOverride =>
      'Expand to assign a model per attachment type';

  @override
  String scenarioModels_needsConfig(String modalities) {
    return 'Main model missing: $modalities';
  }

  @override
  String get scenarioModels_selectMainFirst => 'Select a main model first';

  @override
  String scenarioModels_configuredCount(int count) {
    return '$count configured';
  }

  @override
  String get modelRouting_title => 'Multi-modal Model Routing';

  @override
  String get modelRouting_hint =>
      'Configure different models for different content types. Unconfigured items use the default model above.';

  @override
  String get modelRouting_text => 'Text Chat';

  @override
  String get modelRouting_image => 'Image Understanding';

  @override
  String get modelRouting_audio => 'Audio Understanding';

  @override
  String get modelRouting_video => 'Video Understanding';

  @override
  String get modelRouting_modelHint => 'Model name (inherit default if empty)';

  @override
  String get modelRouting_providerHint => 'Provider (inherit default if empty)';

  @override
  String get modelRouting_apiBaseHint => 'API Base (inherit default if empty)';

  @override
  String get modelRouting_apiKeyHint => 'API Key (inherit default if empty)';

  @override
  String get modelRouting_advanced => 'Advanced';

  @override
  String get modelRouting_selectFromRegistry => 'Select from model list';

  @override
  String get modelRouting_usingDefault => 'Using default model';

  @override
  String get modelRouting_configured => 'Configured';

  @override
  String get modelRouting_enableStreaming => 'Enable Streaming (SSE)';

  @override
  String get modelRouting_apiPath => 'API Path';

  @override
  String get modelRouting_apiPathHint =>
      'Override endpoint (e.g. /images/generations)';

  @override
  String get modelRouting_requestBodyTemplate => 'Request Body Template';

  @override
  String get modelRouting_requestBodyTemplateHint =>
      'JSON template with \$model, \$prompt variables';

  @override
  String get modelRouting_responseBodyPath => 'Response Path';

  @override
  String get modelRouting_responseBodyPathHint =>
      'JSON path to extract content (e.g. data[0].url)';

  @override
  String get modelRouting_customModalities => 'Custom Modalities';

  @override
  String get modelRouting_customModalitiesHint =>
      'Define custom task types with intent-based routing';

  @override
  String get modelRouting_addCustomModality => 'Add Custom Modality';

  @override
  String get modelRouting_modalityKey => 'Key';

  @override
  String get modelRouting_modalityKeyHint => 'e.g. image_gen, tts';

  @override
  String get modelRouting_modalityLabel => 'Display Name';

  @override
  String get modelRouting_modalityLabelHint => 'e.g. Image Generation';

  @override
  String get modelRouting_modalityDescription => 'Intent Description';

  @override
  String get modelRouting_modalityDescriptionHint =>
      'Describe when to use this modality (for classifier)';

  @override
  String get modelRouting_deleteModality => 'Delete';

  @override
  String addAgent_osToolsCount(int count) {
    return '$count tools enabled';
  }

  @override
  String get addAgent_noOsTools => 'No tools selected';

  @override
  String addAgent_skillsCount(int count) {
    return '$count skills enabled';
  }

  @override
  String get addAgent_noSkills => 'No skills selected';

  @override
  String addAgent_modelRoutingCount(int count) {
    return '$count modalities configured';
  }

  @override
  String get addAgent_noModelRouting => 'Not configured';

  @override
  String get addAgent_configureTools => 'Configure Tools';

  @override
  String get addAgent_configureSkills => 'Configure Skills';

  @override
  String get addAgent_configureModelRouting => 'Configure Model Routing';

  @override
  String get contacts_title => 'Contacts';

  @override
  String get contacts_agents => 'Built-in';

  @override
  String get contacts_groups => 'Group Chats';

  @override
  String get contacts_devices => 'Devices';

  @override
  String get contacts_host => 'Host';

  @override
  String get contacts_workerNodes => 'Worker nodes';

  @override
  String get contacts_clients => 'Clients';

  @override
  String get contacts_nodeOffline => 'Node offline';

  @override
  String get contacts_thisDevice => 'This device';

  @override
  String get contacts_thisComputer => 'This computer';

  @override
  String get contacts_listFailed => 'Couldn\'t read the device list · Retry';

  @override
  String get contacts_noHost => 'No host connected · Set up';

  @override
  String get contacts_offlineReconnect => 'Offline · Reconnect';

  @override
  String get contacts_other => 'Other';

  @override
  String get hostOffline_banner =>
      'Host offline · you\'ll be signed in when it\'s back';

  @override
  String get hostAttach_unresponsive => 'The host isn\'t responding';

  @override
  String get hostAttach_restart => 'Restart host';

  @override
  String get contacts_startPairing => 'Start Pairing';

  @override
  String get contacts_addPairingDevice => 'Add Paired Device';

  @override
  String get contacts_noAgents => 'No agents yet';

  @override
  String get contacts_noGroups => 'No group chats yet';

  @override
  String contacts_agentCount(int count) {
    return '$count agents';
  }

  @override
  String contacts_groupCount(int count) {
    return '$count group chats';
  }

  @override
  String contacts_memberCount(int count) {
    return '$count members';
  }

  @override
  String get groupDetail_title => 'Group Details';

  @override
  String get groupDetail_editTitle => 'Edit Group';

  @override
  String get groupDetail_editGroup => 'Edit';

  @override
  String get groupDetail_members => 'Members';

  @override
  String get groupDetail_admin => 'Admin';

  @override
  String get groupDetail_member => 'Member';

  @override
  String get groupDetail_systemPrompt => 'System Prompt';

  @override
  String get groupDetail_maxLoopRounds => 'Max Orchestration Rounds';

  @override
  String get groupDetail_avatar => 'Group Avatar';

  @override
  String get groupDetail_changeAvatar => 'Change Avatar';

  @override
  String get groupDetail_removeAvatar => 'Remove Avatar';

  @override
  String get groupDetail_bagEmpty =>
      'Not initialized (created on first group message)';

  @override
  String groupDetail_bagReady(int count) {
    return 'Ready · $count members';
  }

  @override
  String get groupDetail_sessions => 'Group sessions';

  @override
  String get groupDetail_sessionsSub =>
      'Create, switch, rename or archive this group conversation';

  @override
  String get groupDetail_bindWorkspace => 'Bind workspaces';

  @override
  String get groupDetail_bindWorkspaceSub =>
      'Write runtime/workspace.md for ContextBundle refs';

  @override
  String get groupDetail_shareRuntime => 'Share runtime context';

  @override
  String get groupDetail_startChat => 'Start Chat';

  @override
  String get groupDetail_deleteGroup => 'Delete Group';

  @override
  String get groupDetail_confirmDelete => 'Delete Group?';

  @override
  String groupDetail_deleteContent(String name) {
    return 'Are you sure you want to delete the group \"$name\"? This will delete all messages.';
  }

  @override
  String groupDetail_deleted(String name) {
    return 'Group \"$name\" deleted';
  }

  @override
  String groupDetail_deleteFailed(String error) {
    return 'Failed to delete group: $error';
  }

  @override
  String get groupMemberDetail_title => 'Member Details';

  @override
  String get groupMemberDetail_groupRole => 'Role in This Group';

  @override
  String get groupMemberDetail_groupRoleHint =>
      'Describe this member\'s role in the group; leave empty to use the agent\'s default description';

  @override
  String get groupMemberDetail_groupRoleEmpty => 'Not set';

  @override
  String get groupMemberDetail_resume => 'Agent Resume';

  @override
  String get groupMemberDetail_bioEmpty => 'No description set';

  @override
  String get groupMemberDetail_role => 'Group Role';

  @override
  String get groupMemberDetail_mention => 'Mention in group';

  @override
  String get groupMemberDetail_viewSoul => 'View Soul';

  @override
  String get groupMemberDetail_saved => 'Saved';

  @override
  String get groupMemberDetail_keepAdmin => 'At least one admin is required';

  @override
  String get drawer_contacts => 'Contacts';

  @override
  String get toolModel_managementTitle => 'Model Management';

  @override
  String get toolModel_configTitle => 'Generation';

  @override
  String get toolModel_configHint =>
      'Capabilities the AI can invoke during chat, such as image generation or TTS. Configure user attachments in Model Configuration above.';

  @override
  String get toolModel_configureTitle => 'Select Generation Capabilities';

  @override
  String get toolModel_addTitle => 'Add Model';

  @override
  String get toolModel_editTitle => 'Edit Model';

  @override
  String get toolModel_displayName => 'Display Name';

  @override
  String get toolModel_displayNameHint => 'e.g., Image Generation, GPT-4o';

  @override
  String get toolModel_displayNameRequired => 'Display name is required';

  @override
  String get toolModel_description => 'Description';

  @override
  String get toolModel_descriptionHint =>
      'When used as a tool model, this helps the LLM decide when to call it (optional)';

  @override
  String get toolModel_descriptionRequired => 'Description is required';

  @override
  String get toolModel_model => 'Model';

  @override
  String get toolModel_modelHint => 'e.g., dall-e-3, gpt-4o';

  @override
  String get toolModel_modelRequired => 'Model name is required';

  @override
  String get toolModel_apiBase => 'API Base';

  @override
  String get toolModel_apiBaseHint => 'e.g., https://api.openai.com/v1';

  @override
  String get toolModel_apiBaseRequired => 'API Base URL is required';

  @override
  String get toolModel_apiKey => 'API Key';

  @override
  String get toolModel_apiKeyHint => 'Enter API Key (optional)';

  @override
  String get toolModel_apiKeyKeptOnHost =>
      'Already saved on the host. Leave blank to keep it.';

  @override
  String get toolModel_hostCatalogNote =>
      'These models are shared by She on the host — chat on desktop and phone uses the same list.';

  @override
  String get toolModel_hostSaveFailed =>
      'Save failed. Check the host connection and try again.';

  @override
  String get toolModel_hostDeleteFailed =>
      'Delete failed. Check the host connection and try again.';

  @override
  String get toolModel_hostOffline =>
      'Can\'t reach the host, so the model list is unavailable right now.';

  @override
  String get toolModel_provider => 'Provider';

  @override
  String get toolModel_providerHint => 'e.g., openai';

  @override
  String get toolModel_selectProvider => 'Select provider (auto-fill API base)';

  @override
  String get toolModel_customProvider => 'Custom';

  @override
  String get toolModel_noModels => 'No models';

  @override
  String get toolModel_noModelsHint =>
      'Tap + to add a model configuration that can be reused across agents.';

  @override
  String get toolModel_noModelsAvailable =>
      'No models configured. Add them in Settings > Model Management.';

  @override
  String toolModel_count(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count models',
      one: '1 model',
    );
    return '$_temp0';
  }

  @override
  String get toolModel_deleteTitle => 'Delete Model';

  @override
  String toolModel_deleteContent(String name) {
    return 'Are you sure you want to delete the model \"$name\"?';
  }

  @override
  String get toolModel_deleteReferencedTitle => 'Model Still In Use';

  @override
  String toolModel_deleteReferencedContent(String name, String agents) {
    return 'Model \"$name\" is still referenced by these agents:\n$agents\n\nAfter deletion those agents must pick another model (the rest of their config is kept), and will show a warning until they do. Delete anyway?';
  }

  @override
  String agentModelConfig_danglingModel(String name) {
    return 'The previous main model ($name) no longer exists. Please pick another.';
  }

  @override
  String toolModel_deleted(String name) {
    return 'Model \"$name\" deleted';
  }

  @override
  String get toolModel_selectAll => 'Select All';

  @override
  String get toolModel_deselectAll => 'Deselect All';

  @override
  String get toolModel_scenarioLabel => 'Usage scenario';

  @override
  String get toolModel_scenarioHint =>
      'Describe when the agent should call this model (overrides global description)';

  @override
  String get toolModel_scenarioPlaceholder =>
      'e.g., Use for image generation tasks';

  @override
  String get toolModel_noGenerationModels =>
      'No generation models available. Add image generation, TTS, etc. in Settings > Model Management.';

  @override
  String get addAgent_noToolModels => 'No generation capabilities enabled';

  @override
  String addAgent_toolModelsCount(int count) {
    return '$count generation capabilities enabled';
  }

  @override
  String get chat_mentionMode => 'Mention Mode';

  @override
  String get chat_mentionModeAdminOnly => 'Admin Only';

  @override
  String get chat_mentionModeAllMembers => 'All Members';

  @override
  String get chat_mentionModeAdminOnlyDesc =>
      'Only admin can @mention and activate other members';

  @override
  String get chat_mentionModeAllMembersDesc =>
      'Any member can @mention and activate other members';

  @override
  String get createGroup_mentionMode => 'Mention Mode';

  @override
  String get chat_flowMode => 'Flow Mode';

  @override
  String get chat_flowModeDesc =>
      'Admin generates a staged FlowPlan; executor drives stages serially, steps in parallel';

  @override
  String get chat_enableStageGate => 'Stage Gate';

  @override
  String get chat_enableStageGateDesc =>
      'Pause at each stage for the admin to approve / redirect before the next stage starts';

  @override
  String get chat_viewTrace => 'View Trace';

  @override
  String get chat_traces => 'Traces';

  @override
  String get chat_emojiPanel => 'Emoji';

  @override
  String get chat_attachments => 'Attachments';

  @override
  String get groupMembers_editRole => 'Edit group role';

  @override
  String get scheduledTask_notifyTitle => 'Scheduled task';

  @override
  String scheduledTask_notifyFired(String desc) {
    return 'Scheduled task fired: $desc';
  }

  @override
  String get scheduledTask_notifyNoDesc =>
      'A scheduled task fired in a group chat';

  @override
  String get chat_viewSession => 'View Session';

  @override
  String get chat_copySessionInfo => 'Copy session info';

  @override
  String chat_copySessionInfoPayload(
    String title,
    String sessionId,
    String channelId,
  ) {
    return 'Title: $title\nSession ID: $sessionId\nchannel ID: $channelId';
  }

  @override
  String get chat_listeningEventsTitle => 'Listening events';

  @override
  String get chat_eventListenKindSubscribe => 'Subscribe';

  @override
  String get chat_eventListenKindWait => 'Wait';

  @override
  String get event_family_peer => 'Device pairing';

  @override
  String get event_family_chatGroup => 'Group orchestration';

  @override
  String get event_family_chatMessage => 'Chat messages';

  @override
  String get event_family_workflow => 'Workflow';

  @override
  String get event_family_store => 'Storage';

  @override
  String get event_family_system => 'System';

  @override
  String get event_family_test => 'Test';

  @override
  String get event_family_agent => 'Agent custom';

  @override
  String get event_deliveryPollOnly => 'Poll only';

  @override
  String get event_deliveryPassive => 'Passive';

  @override
  String get event_deliveryActive => 'Active';

  @override
  String get event_type_peerPairingInbound => 'Device pairing request';

  @override
  String get event_type_peerPairingCompleted => 'Pairing completed';

  @override
  String get event_type_peerPairingRejected => 'Pairing rejected';

  @override
  String get event_type_peerConnectionChanged => 'Device connection changed';

  @override
  String get event_type_chatGroupMemberJoined => 'Member joined group';

  @override
  String get event_type_chatGroupMemberLeft => 'Member left group';

  @override
  String get event_type_chatGroupStageStarted => 'Orchestration stage started';

  @override
  String get event_type_chatGroupStepCompleted =>
      'Orchestration step completed';

  @override
  String get event_type_chatGroupStepFailed => 'Orchestration step failed';

  @override
  String get event_type_chatGroupStepSkipped => 'Orchestration step skipped';

  @override
  String get event_type_chatGroupWorkflowCompleted => 'Orchestration completed';

  @override
  String get event_type_chatGroupWorkflowFailed => 'Orchestration failed';

  @override
  String get event_type_chatGroupLoopRoundCompleted => 'Loop round completed';

  @override
  String get event_type_chatGroupMemberPending => 'Member pending';

  @override
  String get event_type_chatGroupMemberStalled => 'Member stalled';

  @override
  String get event_type_chatMessageMention => 'Mentioned in chat';

  @override
  String get event_type_workflowApprovalPending => 'Workflow awaiting approval';

  @override
  String get event_type_workflowApprovalResolved =>
      'Workflow approval resolved';

  @override
  String get event_type_storeFileChanged => 'Stored file changed';

  @override
  String get event_type_storeBackupCompleted => 'Backup completed';

  @override
  String get event_type_storeBackupFailed => 'Backup failed';

  @override
  String get event_type_systemAppLifecycle => 'App lifecycle changed';

  @override
  String get event_type_testEventPing => 'Test event ping';

  @override
  String get event_type_testEventPong => 'Test event pong';

  @override
  String get eventMgmt_title => 'Event management';

  @override
  String get eventMgmt_subtitle =>
      'Inbox, subscriptions, types and live event stream';

  @override
  String get eventMgmt_tabInbox => 'Inbox';

  @override
  String get eventMgmt_tabListen => 'Listen';

  @override
  String get eventMgmt_tabTypes => 'Types';

  @override
  String get eventMgmt_tabEmit => 'Emit';

  @override
  String get eventMgmt_tabRecent => 'Recent';

  @override
  String get eventMgmt_agentLabel => 'Agent';

  @override
  String get eventMgmt_agentPick => 'Select agent';

  @override
  String get eventMgmt_unknownAgent => 'Unknown agent';

  @override
  String get eventMgmt_memoryOnly =>
      'Events live in memory only and are cleared on restart';

  @override
  String eventMgmt_error(String error) {
    return 'Error: $error';
  }

  @override
  String get eventMgmt_copied => 'Copied to clipboard';

  @override
  String get eventMgmt_inboxUnreadOnly => 'Unread only';

  @override
  String get eventMgmt_inboxEmpty => 'Inbox is empty';

  @override
  String get eventMgmt_inboxNoUnread => 'No unacknowledged events';

  @override
  String get eventMgmt_inboxAck => 'Ack';

  @override
  String get eventMgmt_inboxAcked => 'Acked';

  @override
  String get eventMgmt_inboxLoadMore => 'Load more';

  @override
  String get eventMgmt_inboxNoMore => 'No more events';

  @override
  String eventMgmt_inboxAckedCount(int count) {
    return 'Acked $count event(s)';
  }

  @override
  String eventMgmt_inboxCount(int count) {
    return '$count event(s)';
  }

  @override
  String eventMgmt_inboxAckFailed(String error) {
    return 'Ack failed: $error';
  }

  @override
  String get eventMgmt_listenSubscriptions => 'Subscriptions';

  @override
  String get eventMgmt_listenLeases => 'Wait leases';

  @override
  String get eventMgmt_listenNoSubscriptions => 'No subscriptions';

  @override
  String get eventMgmt_listenNoLeases => 'No wait leases';

  @override
  String get eventMgmt_listenCreate => 'New subscription';

  @override
  String get eventMgmt_listenUnsubscribe => 'Unsubscribe';

  @override
  String get eventMgmt_listenUnsubscribeConfirm => 'Remove this subscription?';

  @override
  String get eventMgmt_listenCancelLease => 'Cancel wait';

  @override
  String get eventMgmt_listenCancelLeaseConfirm =>
      'Cancel this wait lease? The waiting party will receive a cancellation error.';

  @override
  String get eventMgmt_listenLeaseCancelled => 'Wait lease cancelled';

  @override
  String eventMgmt_listenExpiresAt(String time) {
    return 'expires $time';
  }

  @override
  String get eventMgmt_listenPersistent => 'Persistent';

  @override
  String get eventMgmt_listenUntilRestart => 'This run only';

  @override
  String get eventMgmt_pattern => 'Event pattern';

  @override
  String get eventMgmt_patternHint => 'chat.group.* or peer.pairing.inbound';

  @override
  String get eventMgmt_patternRequired => 'Event pattern is required';

  @override
  String get eventMgmt_deliveryLabel => 'Delivery';

  @override
  String get eventMgmt_deliveryPollOnlyHint =>
      'Inbox only; the agent polls explicitly';

  @override
  String get eventMgmt_deliveryPassiveHint =>
      'Written to the inbox and merged into the next turn context';

  @override
  String get eventMgmt_deliveryActiveHint =>
      'Written to the inbox and wakes one perception turn';

  @override
  String get eventMgmt_persist => 'Persistent subscription';

  @override
  String get eventMgmt_persistHint => 'Restored automatically after restart';

  @override
  String get eventMgmt_scopeOptional => 'Scope filter (optional)';

  @override
  String get eventMgmt_scopeChannel => 'Channel ID';

  @override
  String get eventMgmt_scopeOwner => 'Owner ID';

  @override
  String get eventMgmt_scopePeer => 'Peer ID';

  @override
  String eventMgmt_subscribeFailed(String error) {
    return 'Subscribe failed: $error';
  }

  @override
  String eventMgmt_unsubscribeFailed(String error) {
    return 'Unsubscribe failed: $error';
  }

  @override
  String get eventMgmt_subscribeCreated => 'Subscription created';

  @override
  String get eventMgmt_typesSearch => 'Search event types';

  @override
  String get eventMgmt_typesEmpty => 'No matching event types';

  @override
  String eventMgmt_typesCount(int count) {
    return '$count type(s)';
  }

  @override
  String get eventMgmt_typesDefaultDelivery => 'Default delivery';

  @override
  String get eventMgmt_typesScopeKeys => 'Required scope keys';

  @override
  String get eventMgmt_typesEnvelopeKeys => 'Required envelope keys';

  @override
  String get eventMgmt_typesRequiredNone => 'none';

  @override
  String get eventMgmt_emitType => 'Event type';

  @override
  String get eventMgmt_emitTypeHint => 'agent.<agentId>.custom.<name>';

  @override
  String get eventMgmt_emitTypeRequired => 'Event type is required';

  @override
  String get eventMgmt_emitRegistered => 'Registered types';

  @override
  String get eventMgmt_emitPayload => 'Payload JSON';

  @override
  String get eventMgmt_emitPayloadMustBeObject =>
      'the top level must be a JSON object';

  @override
  String get eventMgmt_emitCorrelation => 'Correlation ID (optional)';

  @override
  String get eventMgmt_emitChannel => 'Channel ID (optional)';

  @override
  String get eventMgmt_emitSend => 'Emit event';

  @override
  String eventMgmt_emitSuccess(int seq) {
    return 'Emitted · seq $seq';
  }

  @override
  String eventMgmt_emitDeduplicated(String id) {
    return 'Deduplicated; reused event $id';
  }

  @override
  String eventMgmt_emitFailed(String error) {
    return 'Emit failed: $error';
  }

  @override
  String eventMgmt_emitInvalidJson(String error) {
    return 'Payload is not a valid JSON object: $error';
  }

  @override
  String eventMgmt_emitTypePrefix(String agentId) {
    return 'Type must start with agent.$agentId.';
  }

  @override
  String get eventMgmt_recentEmpty => 'No events yet this run';

  @override
  String eventMgmt_recentCount(int count) {
    return 'Latest $count';
  }

  @override
  String get eventMgmt_recentSource => 'Source';

  @override
  String get eventMgmt_payloadExpand => 'Expand';

  @override
  String get eventMgmt_payloadCollapse => 'Collapse';

  @override
  String get chat_forkSession => 'Fork';

  @override
  String get chat_forkingSession => 'Forking session…';

  @override
  String chat_forkSessionFailed(String error) {
    return 'Fork session failed: $error';
  }

  @override
  String get chat_copySessionTo => 'Copy to';

  @override
  String get chat_copySessionToTitle => 'Copy to Agent';

  @override
  String get chat_copyingSession => 'Copying session…';

  @override
  String chat_copySessionFailed(String error) {
    return 'Copy session failed: $error';
  }

  @override
  String get modelType_sectionLabel => 'Model Types';

  @override
  String get modelType_sectionHint =>
      'Select the capability types this model supports (multi-select)';

  @override
  String get modelType_text => 'Text';

  @override
  String get modelType_imageUnderstanding => 'Image Understanding';

  @override
  String get modelType_audioUnderstanding => 'Audio Understanding';

  @override
  String get modelType_videoUnderstanding => 'Video Understanding';

  @override
  String get modelType_imageGeneration => 'Image Generation';

  @override
  String get modelType_tts => 'Text-to-Speech';

  @override
  String get modelType_videoGeneration => 'Video Generation';

  @override
  String get common_required => 'Required';

  @override
  String get addAgent_modelRequired => 'Please select a model';

  @override
  String get addAgent_noModels =>
      'No models configured. Please add models in Settings first.';

  @override
  String get toolModel_goToManagement => 'Go to Model Management';

  @override
  String get ollama_testConnection => 'Test Connection';

  @override
  String get ollama_testConnectionSuccess => 'Ollama connection successful';

  @override
  String ollama_testConnectionFailed(String error) {
    return 'Ollama connection failed: $error';
  }

  @override
  String get agent_allowExternalAccess => 'Share with Paired Devices';

  @override
  String get agent_allowExternalAccessDesc =>
      'When enabled, paired devices can see and chat with this agent in their conversation list';

  @override
  String get agent_allowPeerSoulEdit => 'Allow Paired Devices to Edit Soul';

  @override
  String get agent_allowPeerSoulEditDesc =>
      'When enabled, paired devices that have access to this agent can read and update its Soul remotely';

  @override
  String get agent_allowPeerMemoryEdit => 'Allow Paired Devices to Edit Memory';

  @override
  String get agent_allowPeerMemoryEditDesc =>
      'When enabled, paired devices can view and add/remove this agent\'s structured memories remotely';

  @override
  String get agent_memoryReadOnlyPeer =>
      'Paired devices can view memory only (editing not allowed)';

  @override
  String get agent_externalAccessPeerEnabled =>
      'Enabled: paired devices can see and chat with this agent in their conversation list';

  @override
  String get agent_externalAccessDisabled => 'Not shared with paired devices';

  @override
  String get she_pinned_label => 'Pinned';

  @override
  String get she_name => 'She';

  @override
  String get she_bio => 'Your master\'s devoted spirit pet';

  @override
  String get settings_userProfile => 'Personal Profile';

  @override
  String get settings_userProfileSub => 'Manage your personal information';

  @override
  String get settings_agentMemories => 'Agent Memories';

  @override
  String get settings_agentMemoriesSub =>
      'View and manage memories for each agent';

  @override
  String get memory_title => 'Memories';

  @override
  String get memory_add => 'Add Note';

  @override
  String get memory_structured => 'Structured';

  @override
  String get memory_timeline => 'Timeline';

  @override
  String get memory_export => 'Export';

  @override
  String get memory_json => 'JSON';

  @override
  String get memory_markdown => 'Markdown';

  @override
  String get memory_clearAll => 'Clear All';

  @override
  String get memory_delete => 'Delete';

  @override
  String get memory_noMemories => 'No Memories Yet';

  @override
  String get memory_addNoteHint => 'Add notes to store memories';

  @override
  String get memory_view => 'View';

  @override
  String get memory_noAgents => 'No Agents Available';

  @override
  String get memory_addAgents => 'Add agents to manage their memories';

  @override
  String get memory_created => 'Created';

  @override
  String get memory_updated => 'Updated';

  @override
  String get profile_personalTitle => 'Personal Profile';

  @override
  String get profile_coreInfo => 'Core Information';

  @override
  String get profile_extendedInfo => 'Additional Information';

  @override
  String get profile_customAttrs => 'Custom Attributes';

  @override
  String get profile_add => 'Add';

  @override
  String get profile_reset => 'Reset All';

  @override
  String get profile_nameField => 'Name';

  @override
  String get profile_ageField => 'Age';

  @override
  String get profile_genderField => 'Gender';

  @override
  String get profile_occupationField => 'Occupation';

  @override
  String get profile_cityField => 'City';

  @override
  String get profile_interestsField => 'Interests';

  @override
  String get profile_interestsHint => 'Comma separated';

  @override
  String get profile_valuesField => 'Values';

  @override
  String get profile_valuesHint => 'What matters most to you';

  @override
  String get profile_goalsField => 'Goals & Needs';

  @override
  String get profile_goalsHint => 'Your aspirations';

  @override
  String get profile_communicationStyleField => 'Communication Style';

  @override
  String get profile_communicationStyleHint => 'How you prefer to communicate';

  @override
  String get profile_workStyleField => 'Work Style';

  @override
  String get profile_workStyleHint => 'Your work preferences';

  @override
  String get profile_lifeStageField => 'Life Stage';

  @override
  String get profile_lifeStageHint =>
      'e.g., student, working professional, retired';

  @override
  String get profile_importantPeopleField => 'Important People';

  @override
  String get profile_importantPeopleHint => 'Family, friends, mentors';

  @override
  String get profile_healthField => 'Health';

  @override
  String get profile_healthHint => 'Health conditions, allergies';

  @override
  String get profile_languageField => 'Language Preference';

  @override
  String get profile_languageHint => 'e.g., English, Chinese, Spanish';

  @override
  String get profile_timezoneField => 'Timezone';

  @override
  String get profile_timezoneHint => 'e.g., EST, PST, UTC+8';

  @override
  String get profile_notesField => 'Other Notes';

  @override
  String get profile_notesHint => 'Any additional information';

  @override
  String get profile_addCustomTitle => 'Add Custom Attribute';

  @override
  String get profile_attributeName => 'Attribute Name';

  @override
  String get profile_attributeNameHint => 'e.g., pet_name, favorite_food';

  @override
  String get profile_attributeValue => 'Value';

  @override
  String get profile_attributeValueHint => 'Enter the value';

  @override
  String get profile_removeAttrTitle => 'Remove Attribute';

  @override
  String profile_removeAttrContent(String name) {
    return 'Remove \"$name\"?';
  }

  @override
  String get profile_customLabel => 'Custom';

  @override
  String get profile_noCustomAttrs =>
      'No custom attributes yet. Tap \"Add\" to create one.';

  @override
  String get profile_resetTitle => 'Reset Profile';

  @override
  String get profile_resetContent =>
      'This will clear all personal information. This cannot be undone.';

  @override
  String get profile_saved => 'Profile saved';

  @override
  String profile_saveFailed(String error) {
    return 'Error: $error';
  }

  @override
  String get profile_loadFailed => 'Failed to load profile';

  @override
  String get profile_resetSuccess => 'Profile reset';

  @override
  String get profile_resetFailed => 'Failed to reset profile';

  @override
  String get profile_nameEmpty => 'Name cannot be empty';

  @override
  String profile_nameReserved(String name) {
    return '\"$name\" is a reserved field name';
  }

  @override
  String profile_nameDuplicate(String name) {
    return '\"$name\" already exists';
  }

  @override
  String get profile_nameStartWithUnderscore =>
      'Name cannot start with underscore';

  @override
  String get profile_nameInvalidChars =>
      'Only letters, numbers and underscore allowed';

  @override
  String get profile_nameTooLong => 'Name too long (max 50 chars)';

  @override
  String get profile_loadingProfile => 'Loading profile...';

  @override
  String get scheduledTasks_title => 'Scheduled Tasks';

  @override
  String get scheduledTasks_description =>
      'Manage automated tasks that run on a schedule';

  @override
  String get scheduledTasks_noTasks => 'No scheduled tasks yet';

  @override
  String get scheduledTasks_noTasksHint => 'Create a new task to get started';

  @override
  String get scheduledTasks_createTask => 'Create Task';

  @override
  String get scheduledTasks_editTask => 'Edit Task';

  @override
  String get scheduledTasks_deleteTask => 'Delete Task';

  @override
  String get scheduledTasks_activateTask => 'Activate';

  @override
  String get scheduledTasks_pauseTask => 'Pause';

  @override
  String get scheduledTasks_executeNow => 'Execute Now';

  @override
  String get scheduledTasks_form_title => 'Task Details';

  @override
  String get scheduledTasks_form_description => 'Description';

  @override
  String get scheduledTasks_form_descriptionHint => 'What does this task do?';

  @override
  String get scheduledTasks_form_instruction => 'Instruction';

  @override
  String get scheduledTasks_form_instructionHint =>
      'Enter the task instruction or prompt';

  @override
  String get scheduledTasks_form_selectAgent => 'Select Agent';

  @override
  String get scheduledTasks_form_scheduleType => 'Schedule Type';

  @override
  String get scheduledTasks_form_schedulePattern => 'Schedule Pattern';

  @override
  String get scheduledTasks_form_schedulePatternHint =>
      'Cron: 0 9 * * * or Duration: PT5M';

  @override
  String get scheduledTasks_form_optional => 'Optional';

  @override
  String get scheduledTasks_form_selectChannel => 'Select Channel (Optional)';

  @override
  String get scheduledTasks_scheduleType_cron => 'Cron Expression';

  @override
  String get scheduledTasks_scheduleType_interval => 'Interval Duration';

  @override
  String get scheduledTasks_scheduleType_once => 'One-Time';

  @override
  String get scheduledTasks_cronExamples => 'Cron Examples';

  @override
  String get scheduledTasks_cronExample_daily => 'Daily at 9:00 AM: 0 9 * * *';

  @override
  String get scheduledTasks_cronExample_hourly => 'Every hour: 0 * * * *';

  @override
  String get scheduledTasks_cronExample_weekdays =>
      'Weekdays at 9:00 AM: 0 9 * * 1-5';

  @override
  String get scheduledTasks_cronExample_everyMinute =>
      'Every minute: * * * * *';

  @override
  String get scheduledTasks_intervalExamples => 'Duration Examples';

  @override
  String get scheduledTasks_intervalExample_5min => 'Every 5 minutes: PT5M';

  @override
  String get scheduledTasks_intervalExample_1hour => 'Every 1 hour: PT1H';

  @override
  String get scheduledTasks_intervalExample_30min => 'Every 30 minutes: PT30M';

  @override
  String get scheduledTasks_status_pending => 'Pending';

  @override
  String get scheduledTasks_status_active => 'Active';

  @override
  String get scheduledTasks_status_paused => 'Paused';

  @override
  String get scheduledTasks_status_completed => 'Completed';

  @override
  String get scheduledTasks_status_failed => 'Failed';

  @override
  String scheduledTasks_nextRun(String time) {
    return 'Next Run: $time';
  }

  @override
  String scheduledTasks_lastRun(String time) {
    return 'Last Run: $time';
  }

  @override
  String scheduledTasks_executionCount(String count) {
    return 'Executions: $count';
  }

  @override
  String scheduledTasks_failureCount(String count) {
    return 'Failures: $count';
  }

  @override
  String get scheduledTasks_noLastError => 'No errors';

  @override
  String scheduledTasks_lastError(String error) {
    return 'Last Error: $error';
  }

  @override
  String get scheduledTasks_confirmDelete => 'Delete Task?';

  @override
  String scheduledTasks_confirmDeleteMsg(String name) {
    return 'Delete \"$name\"? This cannot be undone.';
  }

  @override
  String get scheduledTasks_confirmPause => 'Pause Task?';

  @override
  String get scheduledTasks_confirmPauseMsg =>
      'The task will stop executing. You can resume it later.';

  @override
  String get scheduledTasks_invalidSchedule => 'Invalid schedule pattern';

  @override
  String get scheduledTasks_invalidScheduleMsg =>
      'Please check your cron expression or duration format';

  @override
  String get scheduledTasks_missingInstruction => 'Instruction is required';

  @override
  String get scheduledTasks_missingAgent => 'Please select an agent';

  @override
  String get scheduledTasks_createSuccess => 'Task created successfully';

  @override
  String get scheduledTasks_updateSuccess => 'Task updated successfully';

  @override
  String get scheduledTasks_deleteSuccess => 'Task deleted successfully';

  @override
  String get scheduledTasks_activateSuccess => 'Task activated';

  @override
  String get scheduledTasks_pauseSuccess => 'Task paused';

  @override
  String get scheduledTasks_executeNowSuccess => 'Task execution started';

  @override
  String get scheduledTasks_filterByAgent => 'FILTER BY AGENT';

  @override
  String get scheduledTasks_filterAll => 'All';

  @override
  String scheduledTasks_createError(String error) {
    return 'Failed to create task: $error';
  }

  @override
  String scheduledTasks_updateError(String error) {
    return 'Failed to update task: $error';
  }

  @override
  String scheduledTasks_deleteError(String error) {
    return 'Failed to delete task: $error';
  }

  @override
  String scheduledTasks_activateError(String error) {
    return 'Failed to activate task: $error';
  }

  @override
  String get scheduledTasks_targetAgent => 'Agent Task';

  @override
  String get scheduledTasks_targetGroup => 'Group Task';

  @override
  String get scheduledTasks_form_optionalChannel =>
      'Override channel (optional)';

  @override
  String get scheduledTasks_form_selectGroupChannel => 'Select group channel';

  @override
  String get scheduledTasks_form_selectGroup => 'Select group';

  @override
  String get scheduledTasks_form_selectGroupAgents => 'Agents in group';

  @override
  String get scheduledTasks_form_selectMentions =>
      'Agents to mention (optional)';

  @override
  String get scheduledTasks_missingChannel => 'Please select a channel';

  @override
  String get scheduledTasks_missingGroupAgents =>
      'Please select at least one agent';

  @override
  String get scheduledTasks_form_scheduleTypeLabel => 'Schedule Type';

  @override
  String get scheduledTasks_form_scheduleType_interval => 'Repeat Interval';

  @override
  String get scheduledTasks_form_scheduleType_cron => 'Cron Schedule';

  @override
  String get scheduledTasks_form_scheduleType_once => 'One-Time';

  @override
  String get scheduledTasks_form_interval_value => 'Interval Value';

  @override
  String get scheduledTasks_form_interval_unit_minutes => 'minutes';

  @override
  String get scheduledTasks_form_interval_unit_hours => 'hours';

  @override
  String get scheduledTasks_form_interval_unit_days => 'days';

  @override
  String scheduledTasks_form_interval_preview(String value, String unit) {
    return 'Runs every $value $unit';
  }

  @override
  String get scheduledTasks_form_preset_label => 'Quick Presets';

  @override
  String get scheduledTasks_form_preset_5min => '5 min';

  @override
  String get scheduledTasks_form_preset_30min => '30 min';

  @override
  String get scheduledTasks_form_preset_1h => '1 hour';

  @override
  String get scheduledTasks_form_preset_6h => '6 hours';

  @override
  String get scheduledTasks_form_preset_1d => 'Daily';

  @override
  String get scheduledTasks_form_cron_frequency => 'Frequency';

  @override
  String get scheduledTasks_form_cron_freq_daily => 'Daily';

  @override
  String get scheduledTasks_form_cron_freq_weekly => 'Weekly';

  @override
  String get scheduledTasks_form_cron_freq_monthly => 'Monthly';

  @override
  String get scheduledTasks_form_cron_freq_custom => 'Custom';

  @override
  String get scheduledTasks_form_cron_time => 'Time';

  @override
  String get scheduledTasks_form_cron_weekdays => 'Day(s) of Week';

  @override
  String get scheduledTasks_form_cron_monthdays => 'Day(s) of Month';

  @override
  String get scheduledTasks_form_cron_advanced => 'View Cron Expression';

  @override
  String get scheduledTasks_form_cron_preview => 'Upcoming runs';

  @override
  String get scheduledTasks_form_cron_custom_hint =>
      'min hour day month weekday (e.g. 0 9 * * 1-5)';

  @override
  String get scheduledTasks_form_cron_weekday_mon => 'Mon';

  @override
  String get scheduledTasks_form_cron_weekday_tue => 'Tue';

  @override
  String get scheduledTasks_form_cron_weekday_wed => 'Wed';

  @override
  String get scheduledTasks_form_cron_weekday_thu => 'Thu';

  @override
  String get scheduledTasks_form_cron_weekday_fri => 'Fri';

  @override
  String get scheduledTasks_form_cron_weekday_sat => 'Sat';

  @override
  String get scheduledTasks_form_cron_weekday_sun => 'Sun';

  @override
  String get scheduledTasks_form_once_datetime => 'Run At';

  @override
  String get scheduledTasks_form_once_pickDate => 'Pick Date';

  @override
  String get scheduledTasks_form_once_pickTime => 'Pick Time';

  @override
  String get scheduledTasks_form_saveAndActivate => 'Save & Activate';

  @override
  String get scheduledTasks_form_scheduleSection => 'Schedule';

  @override
  String get scheduledTasks_form_targetSection => 'Execution Target';

  @override
  String get scheduledTasks_form_contentSection => 'Task Content';

  @override
  String get scheduledTasks_form_invalidInterval =>
      'Please enter a valid interval (minimum 1)';

  @override
  String get scheduledTasks_form_invalidCron =>
      'Please complete the cron configuration';

  @override
  String get scheduledTasks_form_invalidOnce =>
      'Please select a future run time';

  @override
  String get scheduledTasks_form_oncePastError =>
      'Run time must be in the future';

  @override
  String get scheduledTasks_form_agentConversation => 'Conversation';

  @override
  String get scheduledTasks_form_agentConversationHint =>
      'Select a conversation for this agent (defaults to the active session)';

  @override
  String get scheduledTasks_form_agentNoConversation =>
      'No conversations found for this agent';

  @override
  String get peerPairing_title => 'Pair Device';

  @override
  String get peerPairing_tabConnect => 'Connect out';

  @override
  String get peerPairing_tabBeConnected => 'Connect in';

  @override
  String get peerPairing_copyLink => 'Copy pairing link';

  @override
  String get peerPairing_linkCopied => 'Pairing link copied';

  @override
  String get peerConnect_scanTitle => 'Scan to connect';

  @override
  String get peerConnect_scanSubtitle =>
      'Scan the pairing QR code on the other device';

  @override
  String get peerConnect_scanDesktopHint =>
      'Desktop has no camera. Scan with a phone, or use one of the options below';

  @override
  String get peerConnect_pasteTitle => 'Paste a link or Hub address';

  @override
  String get peerConnect_pasteSubtitle =>
      'A pairing link from the other app or from shepaw pair, or a Hub address';

  @override
  String get peerConnect_guideTitle =>
      'No Shepaw Hub on the other computer yet?';

  @override
  String get peerConnect_guideAction => 'See how to start it';

  @override
  String get peerManual_title => 'Enter pairing details';

  @override
  String get peerManual_desc =>
      'Paste the pairing link from the other device\'s \"My QR Code\" page or from shepaw pair, or enter a Hub address.';

  @override
  String get peerManual_inputHint => 'shepaw://peer?... or 192.168.1.5:4000';

  @override
  String get peerManual_paste => 'Paste';

  @override
  String get peerManual_submit => 'Start pairing';

  @override
  String get peerManual_guideHint =>
      'Run these commands on the other computer, then scan the QR in the terminal or paste the pairing link it prints.';

  @override
  String get peerManual_recognizedLink => 'Pairing link';

  @override
  String get peerManual_recognizedHub => 'Hub address';

  @override
  String get peerManual_emptyError =>
      'Paste a pairing link or enter a Hub address';

  @override
  String get peerManual_invalidError =>
      'Couldn\'t recognize that. Paste a full pairing link (shepaw://peer?...) or a Hub address (for example 192.168.1.5:4000)';

  @override
  String get peerManual_connecting => 'Connecting...';

  @override
  String get peerManual_waitingConfirm => 'Waiting for confirmation...';

  @override
  String get peerManual_success => 'Paired successfully!';

  @override
  String get peerManual_rejected =>
      'The other device rejected the pairing request';

  @override
  String get peerManual_timeout => 'Pairing timed out, please retry';

  @override
  String peerManual_failed(String error) {
    return 'Pairing failed: $error';
  }

  @override
  String get peerManual_confirmTitle =>
      'Confirm the device you are pairing with';

  @override
  String peerManual_targetName(String name) {
    return 'Device name: $name';
  }

  @override
  String get peerManual_targetNameUnknown =>
      'This device did not provide a name';

  @override
  String get peerManual_targetNameUnverified =>
      'The name is self-declared and unverified — trust the fingerprint instead';

  @override
  String peerManual_fingerprint(String fingerprint) {
    return 'Fingerprint: $fingerprint';
  }

  @override
  String peerManual_viaLocal(String endpoint) {
    return 'Direct over LAN: $endpoint';
  }

  @override
  String peerManual_viaChannel(String endpoint) {
    return 'Relayed over the internet: $endpoint';
  }

  @override
  String get peerManual_confirmConnect => 'Confirm and pair';

  @override
  String get peerManual_cancel => 'Cancel';

  @override
  String get peerRole_initiatorShort => 'Initiated by me';

  @override
  String get peerRole_responderShort => 'Initiated by peer';

  @override
  String get peerRole_initiatorDesc => 'Paired by scanning on this device';

  @override
  String get peerRole_responderDesc => 'Paired when peer scanned';

  @override
  String get peerChat_emptyMessages =>
      'No messages yet\nSend the first message to start chatting';

  @override
  String peerChat_searchInConversation(String peerName) {
    return 'Search messages with $peerName';
  }

  @override
  String get peerChat_hintOnline => 'Type a message...';

  @override
  String get peerChat_hintOffline =>
      'Offline · Messages will send when connected';

  @override
  String get peerChat_statusOnlinePrefix => 'Online · ';

  @override
  String get peerChat_e2eEncryption => 'End-to-end encrypted';

  @override
  String get peerChat_statusOnline => 'Online · End-to-end encrypted';

  @override
  String get peerChat_statusConnecting => 'Connecting...';

  @override
  String get peerChat_statusOffline => 'Offline';

  @override
  String get peerChat_agentList => 'Shared Agents';

  @override
  String peerChat_tabFromPeerCount(int count) {
    return 'From Peer ($count)';
  }

  @override
  String peerChat_tabSharedByMeCount(int count) {
    return 'Shared by Me ($count)';
  }

  @override
  String peerChat_yesterday(String time) {
    return 'Yesterday $time';
  }

  @override
  String get peerSettings_title => 'Device Settings';

  @override
  String get peerSettings_online => 'Online';

  @override
  String get peerSettings_offline => 'Offline';

  @override
  String get peerSettings_sectionBasic => 'Basic Info';

  @override
  String get peerSettings_aliasName => 'Display Name';

  @override
  String get peerSettings_fingerprint => 'Device Fingerprint';

  @override
  String get peerSettings_pairedAt => 'Paired At';

  @override
  String get peerSettings_connectionInitiator => 'Connection Initiator';

  @override
  String get peerSettings_sectionConnection => 'Connection Info';

  @override
  String get peerSettings_localAddress => 'Local Address';

  @override
  String get peerSettings_relayAddress => 'Relay Endpoint';

  @override
  String get peerSettings_encryption => 'Encryption';

  @override
  String get peerSettings_encryptionValue =>
      'Noise IK (X25519 + ChaCha20-Poly1305)';

  @override
  String get peerSettings_startChat => 'Start Chat';

  @override
  String get peerSettings_deletePairing => 'Remove Pairing';

  @override
  String get peerSettings_editAliasTitle => 'Edit Display Name';

  @override
  String get peerSettings_editAliasHint => 'Enter display name';

  @override
  String peerSettings_deleteFailed(String error) {
    return 'Couldn\'t remove pairing: $error';
  }

  @override
  String peerSettings_deleteConfirm(String name) {
    return 'Are you sure you want to remove pairing with $name?\nAll message history will also be deleted.';
  }

  @override
  String peerSettings_deleteHostConfirm(String name) {
    return 'Remove pairing with host $name?\nAgents, group chats and files on this host become unavailable until you pair again.';
  }

  @override
  String peerSettings_deleteSelfConfirm(String name) {
    return 'Remove this device ($name) from the host roster?\nThis app can no longer work through this host until you pair again.';
  }

  @override
  String get peerDevice_renameUnsupported =>
      'This host does not support renaming this device';

  @override
  String get peerDevice_renameFailed =>
      'Could not rename: no local pairing record for this device';

  @override
  String get peerSettings_noShareableAgents => 'No agents available to share';

  @override
  String get peerSettings_enableExternalAccessHint =>
      'Enable \"Allow External Access\" in agent settings to share agents with this device';

  @override
  String get peerSettings_shareAgentsTitle => 'Agents Shared with This Device';

  @override
  String peerSettings_shareAgentsTitleCount(int shared, int total) {
    return 'Agents Shared with This Device ($shared/$total)';
  }

  @override
  String get peerSettings_noPeerAgentsConnected => 'This Hub has no agents yet';

  @override
  String get peerSettings_noPeerAgentsOffline =>
      'Device offline, no agents available';

  @override
  String get peerSettings_peerEnableExternalHint =>
      'Agents added on the Hub show up here over this connection';

  @override
  String get peerSettings_syncAgentsOnConnect =>
      'This Hub\'s agents sync after it connects';

  @override
  String get peerSettings_connectableAgentsTitle => 'Connectable Agents';

  @override
  String peerSettings_connectableAgentsTitleCount(int count) {
    return 'Connectable Agents ($count)';
  }

  @override
  String get peerSettings_sectionAgents => 'Agent Management';

  @override
  String get peerSettings_sectionAbout => 'About this device';

  @override
  String peerSettings_hiddenAgentCount(int count) {
    return '$count hidden from this app';
  }

  @override
  String get peerSettings_showHiddenAgents => 'Show';

  @override
  String get peerSettings_agentCacheOffline =>
      'Device offline: showing local cache';

  @override
  String get peerSettings_engineOfflineHint =>
      'Device offline: engine management unavailable';

  @override
  String get peerSettings_copied => 'Copied';

  @override
  String get peerSettings_reconnect => 'Reconnect';

  @override
  String get peerSettings_agentVisibilityHint =>
      'This only controls whether the agent appears in this app. It does not stop or disable the agent on the remote hub.';

  @override
  String get peerSettings_agentShowOnApp => 'Show on this app';

  @override
  String get peerSettings_agentHiddenOnApp => 'Hidden here';

  @override
  String get peerSettings_agentEnabled => 'Enabled';

  @override
  String get peerSettings_agentDisabled => 'Disabled';

  @override
  String get peerSettings_agentStart => 'Start';

  @override
  String get peerSettings_agentStop => 'Stop';

  @override
  String get peerSettings_agentRunning => 'Running';

  @override
  String get peerSettings_agentStopped => 'Stopped';

  @override
  String get peerSettings_agentManageOffline =>
      'Device is offline. No synced agents yet.';

  @override
  String get peerSettings_agentManageUnsupported =>
      'This device does not support agent management';

  @override
  String get peerSettings_agentOpTimeout =>
      'Timed out. The device may be offline.';

  @override
  String get peerSettings_newAgent => 'New agent';

  @override
  String get peerSettings_newAgentTitle => 'New agent on this device';

  @override
  String get peerSettings_engineLabel => 'Engine';

  @override
  String get peerSettings_engineUnavailable => 'Not installed';

  @override
  String get peerSettings_noEnginesAvailable =>
      'No engine is installed on this device. Install one first (for example Cursor\'s agent, Claude Code, or Codex).';

  @override
  String get peerSettings_agentNameLabel => 'Name';

  @override
  String get peerSettings_agentNameHint => 'Leave empty to use the engine name';

  @override
  String get peerSettings_workspaceLabel => 'Working directory';

  @override
  String get peerSettings_chooseWorkspace => 'Choose a directory on the device';

  @override
  String get peerSettings_create => 'Create';

  @override
  String get peerSettings_removeAgent => 'Remove agent';

  @override
  String peerSettings_removeAgentConfirm(String name) {
    return 'Remove \"$name\" from this device? The engine\'s own session history is kept.';
  }

  @override
  String get peerSettings_noManagedAgents => 'This device has no agents yet';

  @override
  String peerSettings_agentOpFailed(String error) {
    return 'Operation failed: $error';
  }

  @override
  String get engineManagement_title => 'Engine management';

  @override
  String get engineManagement_entryHint => 'See engine installation and usage';

  @override
  String get engineManagement_offline =>
      'Device is offline; engine status is unavailable';

  @override
  String get engineManagement_nodeOffline => 'The worker node is offline';

  @override
  String get engineManagement_unsupported =>
      'This host version does not support engine management';

  @override
  String get engineManagement_empty => 'No engines on this device yet';

  @override
  String get engineManagement_availableEngines => 'Available engines';

  @override
  String get engineManagement_connections => 'Connections';

  @override
  String get engineManagement_activeConversations => 'Active conversations';

  @override
  String get engineManagement_queued => 'Queued';

  @override
  String get engineManagement_queuedConversations => 'Queued conversations';

  @override
  String engineManagement_perEngine(
    int instances,
    int connections,
    int active,
    int queued,
  ) {
    return '$instances instances · $connections connections · $active active conversations · $queued queued';
  }

  @override
  String get engineManagement_instances => 'Instances';

  @override
  String engineManagement_instanceUsage(
    int connections,
    int active,
    int queued,
  ) {
    return '$connections connections · $active active conversations · $queued queued';
  }

  @override
  String get engineManagement_sessions => 'Sessions';

  @override
  String get engineManagement_noSessions => 'No sessions yet';

  @override
  String get engineManagement_running => 'Running';

  @override
  String get engineManagement_idle => 'Idle';

  @override
  String get engineManagement_killInstance => 'Kill process';

  @override
  String engineManagement_killInstanceConfirm(String name) {
    return 'Kill every engine process for \"$name\"? Running conversations will end immediately.';
  }

  @override
  String get engineManagement_killSession => 'End conversation';

  @override
  String get engineManagement_killSessionConfirm =>
      'End this conversation? The running turn stops immediately and queued messages are dropped.';

  @override
  String engineManagement_killFailed(String error) {
    return 'Operation failed: $error';
  }

  @override
  String get engineManagement_configure => 'Configure engine';

  @override
  String engineManagement_updatedAt(String time) {
    return 'Scanned at $time';
  }

  @override
  String get engineManagement_loadFailed => 'Could not load engine status';

  @override
  String get engineManagement_refresh => 'Refresh';

  @override
  String get peerList_connected => 'Connected';

  @override
  String get peerList_connectedE2e => 'Connected (End-to-end encrypted)';

  @override
  String get peerList_disconnected => 'Not connected';

  @override
  String get common_done => 'Done';

  @override
  String get common_more => 'More';

  @override
  String get common_back => 'Back';

  @override
  String get common_connect => 'Connect';

  @override
  String get common_submit => 'Submit';

  @override
  String get common_next => 'Next';

  @override
  String get common_allow => 'Allow';

  @override
  String get common_processing => 'Processing...';

  @override
  String get common_fetching => 'Fetching...';

  @override
  String get common_selectAll => 'Select All';

  @override
  String get common_openSettings => 'Open Settings';

  @override
  String get common_sync => 'Sync';

  @override
  String get common_busy => 'Busy';

  @override
  String get common_enter => 'Enter';

  @override
  String common_daysAgo(int count) {
    return '${count}d ago';
  }

  @override
  String common_minutesAgo(int count) {
    return '${count}m ago';
  }

  @override
  String common_hoursAgo(int count) {
    return '${count}h ago';
  }

  @override
  String get toolModel_needOpenRouterKey =>
      'Please enter OpenRouter API Key first';

  @override
  String get toolModel_selectOpenRouter => 'Select OpenRouter Model';

  @override
  String get toolModel_fetchOpenRouterFailed =>
      'Failed to fetch OpenRouter models';

  @override
  String get toolModel_needOllamaBase =>
      'Please enter Ollama API Base URL first';

  @override
  String get toolModel_ollamaNoModels =>
      'No models installed in Ollama. Run ollama pull <model> first';

  @override
  String get toolModel_selectOllama => 'Select Ollama Local Model';

  @override
  String get toolModel_fetchOllamaFailed => 'Failed to fetch Ollama models';

  @override
  String get toolModel_fetchOllamaList => 'Fetch Ollama local model list';

  @override
  String get toolModel_fetchOpenRouterList => 'Fetch OpenRouter model list';

  @override
  String get toolModel_needProviderBase =>
      'Please enter the API Base URL first';

  @override
  String toolModel_needProviderKey(String provider) {
    return 'Please enter the $provider API Key first';
  }

  @override
  String toolModel_selectProviderModel(String provider) {
    return 'Select $provider Model';
  }

  @override
  String toolModel_fetchProviderList(String provider) {
    return 'Fetch $provider model list';
  }

  @override
  String toolModel_providerNoModels(String provider) {
    return '$provider returned no models';
  }

  @override
  String toolModel_catalogAvailable(int count) {
    return '$count models available';
  }

  @override
  String get toolModel_catalogEmpty => 'The official model catalog is empty';

  @override
  String get toolModel_catalogImportSuccess => 'Imported from official catalog';

  @override
  String get toolModel_catalogTitle => 'Official Model Catalog';

  @override
  String get toolModel_enterApiKey => 'Please enter your API Key';

  @override
  String get toolModel_importFromCatalog => 'Import from official catalog';

  @override
  String get toolModel_noApiKeyTag => 'No Key';

  @override
  String get toolModel_selectCatalogModel => 'Select a model from the catalog';

  @override
  String get toolModel_searchHint => 'Search model name or ID...';

  @override
  String get toolModel_noMatch => 'No matching models';

  @override
  String toolModel_fetchFailed(String error) {
    return 'Failed to fetch models: $error';
  }

  @override
  String toolModel_filteredCount(int filtered, int total) {
    return '$filtered / $total models';
  }

  @override
  String get remoteAgent_title => 'Remote Assistants';

  @override
  String get remoteAgent_checkingHealth => 'Checking agent health...';

  @override
  String remoteAgent_healthDone(int online, int total) {
    return 'Health check done, online: $online/$total';
  }

  @override
  String remoteAgent_healthFailed(String error) {
    return 'Health check failed: $error';
  }

  @override
  String remoteAgent_deleteConfirm(String name) {
    return 'Delete assistant $name?\n\nThe remote assistant will no longer be able to connect with this token.';
  }

  @override
  String get remoteAgent_checkHealth => 'Check Health';

  @override
  String get remoteAgent_add => 'Add Assistant';

  @override
  String get remoteAgent_empty => 'No remote assistants yet';

  @override
  String get remoteAgent_emptyHint => 'Tap below to add your first assistant';

  @override
  String get remoteAgent_viewToken => 'View Token';

  @override
  String remoteAgent_loadFailed(String error) {
    return 'Load failed: $error';
  }

  @override
  String remoteAgent_deleted(String name) {
    return 'Deleted $name';
  }

  @override
  String remoteAgent_deleteFailed(String error) {
    return 'Delete failed: $error';
  }

  @override
  String remoteAgent_lastActive(String time) {
    return 'Last active: $time';
  }

  @override
  String get workflow_detailTitle => 'Workflow Details';

  @override
  String get workflow_notFound => 'Workflow not found';

  @override
  String get workflow_approvalSubmitted =>
      'Approval submitted. Return to group chat to continue the workflow';

  @override
  String workflow_approvalFailed(String error) {
    return 'Failed to submit approval: $error';
  }

  @override
  String get workflow_triggerMessage => 'Trigger Message';

  @override
  String get workflow_returnToChatForApproval =>
      'Please return to the group chat message to complete approval';

  @override
  String get workflow_lowRiskOp => 'Low-risk operation';

  @override
  String get workflow_execSummary => 'Execution Summary';

  @override
  String get workflow_noSteps => 'No step information';

  @override
  String get workflow_execStages => 'Execution Stages';

  @override
  String get workflow_timeInfo => 'Timing';

  @override
  String get workflow_startTime => 'Start Time';

  @override
  String get workflow_endTime => 'End Time';

  @override
  String get workflow_totalDuration => 'Total Duration';

  @override
  String workflow_stepsCompleted(int done, int total) {
    return '$done/$total steps completed';
  }

  @override
  String workflow_stepsCompletedSlash(int done, int total) {
    return '$done / $total steps completed';
  }

  @override
  String workflow_runningFor(String duration) {
    return 'Running for $duration';
  }

  @override
  String workflow_totalDurationValue(String duration) {
    return 'Total duration $duration';
  }

  @override
  String workflow_waitingToolApproval(String agentName) {
    return 'Waiting for @$agentName tool approval';
  }

  @override
  String workflow_stageN(int n) {
    return 'Stage $n';
  }

  @override
  String get workflow_inProgressBanner =>
      'Workflow in progress — tap to view progress and approvals';

  @override
  String workflow_waitingApprovalSteps(int total) {
    return 'Awaiting approval · $total steps';
  }

  @override
  String get workflow_allDone => 'All completed';

  @override
  String get workflow_execFailed => 'Execution failed';

  @override
  String get workflow_needToolConfirm => 'Tool action confirmation needed';

  @override
  String get workflow_waitingToolApprovalShort => 'Awaiting tool approval';

  @override
  String get workflow_viewRelatedMessage => 'View related message';

  @override
  String get workflow_goReview => 'Go review';

  @override
  String get approval_goReview => 'Go review';

  @override
  String get approval_waitingReview => 'Awaiting review';

  @override
  String get approval_needsReviewTitle => 'Needs your review';

  @override
  String get approval_needsPlanReview => 'Workflow plan awaiting your approval';

  @override
  String get approval_needsActionReview => 'Action awaiting your confirmation';

  @override
  String get approval_kindPlan => 'plan';

  @override
  String get approval_kindAction => 'action';

  @override
  String approval_bannerTitle(String agentName, String kind) {
    return '$agentName needs review ($kind)';
  }

  @override
  String approval_morePending(int count) {
    return '$count more pending';
  }

  @override
  String get approval_dismissReminder => 'Dismiss';

  @override
  String get workflow_approveExec => 'Approve';

  @override
  String get workflow_revisionComment => 'Revision comments';

  @override
  String get workflow_revisionHint => 'Describe your revision comments...';

  @override
  String get workflow_waitingToolTap => 'Awaiting tool approval · tap to view';

  @override
  String workflow_stagesSteps(int stages, int steps) {
    return '$stages stages · $steps steps';
  }

  @override
  String workflow_completedOf(int done, int total) {
    return '$done/$total done';
  }

  @override
  String workflow_groupTitle(String name) {
    return '$name - Workflows';
  }

  @override
  String get workflow_empty => 'No workflow records';

  @override
  String get workflow_emptyHint =>
      'Approved and executed workflows will appear here';

  @override
  String group_task_listTitle(String name) {
    return '$name - Tasks';
  }

  @override
  String get group_task_empty => 'No tasks yet';

  @override
  String get group_task_emptyHint =>
      'Tasks appear here after you set a goal in the group';

  @override
  String get group_task_detailTitle => 'Task details';

  @override
  String get group_task_notFound => 'Task not found';

  @override
  String get group_task_requirement => 'Requirement';

  @override
  String get group_task_plan => 'Plan';

  @override
  String get group_task_results => 'Member results';

  @override
  String get group_task_archive => 'Archive';

  @override
  String get group_task_workflows => 'Workflows';

  @override
  String get group_task_noWorkflows => 'This task has not used a workflow';

  @override
  String get group_task_orphanWorkflows => 'Workflows not linked to a task';

  @override
  String group_task_workflowCount(int count) {
    return '$count workflows';
  }

  @override
  String get group_task_artifacts => 'Artifacts';

  @override
  String get group_task_acceptance => 'Acceptance criteria';

  @override
  String get group_task_constraints => 'Constraints';

  @override
  String get group_task_archiveHint =>
      'The archive is a derived snapshot after finish, not the task source of truth';

  @override
  String group_task_planStep(int step) {
    return 'Step $step';
  }

  @override
  String group_task_memberRound(int round) {
    return 'Round $round';
  }

  @override
  String get group_task_planConcurrent => 'Concurrent';

  @override
  String get group_task_planSequential => 'Sequential';

  @override
  String get group_task_memberFailed => 'Failed';

  @override
  String get group_task_memberStalled => 'Stalled';

  @override
  String get group_taskStateClarifying => 'Clarifying';

  @override
  String get group_taskStatePlanned => 'Planned';

  @override
  String get group_taskStateExecuting => 'Executing';

  @override
  String get group_taskStateSummarizing => 'Summarizing';

  @override
  String get group_taskStateDone => 'Done';

  @override
  String get group_taskStatePaused => 'Paused';

  @override
  String get group_taskStateFailed => 'Failed';

  @override
  String get workflow_statusPendingApproval => 'Pending approval';

  @override
  String get workflow_statusRunning => 'Running';

  @override
  String get workflow_statusCompleted => 'Completed';

  @override
  String get workflow_statusFailed => 'Failed';

  @override
  String get workflow_statusCancelled => 'Cancelled';

  @override
  String get workflow_stepPending => 'Pending';

  @override
  String get workflow_stepRunning => 'Running';

  @override
  String get workflow_stepCompleted => 'Completed';

  @override
  String get workflow_stepFailed => 'Failed';

  @override
  String get workflow_stepSkipped => 'Skipped';

  @override
  String chat_syncedRemoteSessions(int count) {
    return 'Synced $count remote sessions';
  }

  @override
  String get chat_syncRemoteSessionsTitle => 'Sync Remote Sessions';

  @override
  String chat_syncRemoteSessionsBody(String agentName, int count) {
    return 'Found $count unsynced remote sessions on $agentName.\n\nSync them locally? You can then view and continue these sessions in the chat list; local sessions will stay in sync with the remote.\n\nThis choice will be remembered and can be changed in Agent settings.';
  }

  @override
  String get chat_doNotSync => 'Don\'t sync';

  @override
  String get chat_sheNoModel => 'She has no AI model configured yet';

  @override
  String get chat_sheNoModelTapSettings =>
      'Tap here to go to settings and choose an LLM model for She';

  @override
  String get chat_sheTagline =>
      'Your personal spirit pet that learns you over time';

  @override
  String get chat_sheConfigModelCta =>
      'Configure an AI model to start chatting';

  @override
  String get chat_sheNeedModelHint =>
      'She runs on a local LLM. Please choose an AI model\nin Settings first';

  @override
  String get chat_syncingRemote => 'Syncing remote…';

  @override
  String get chat_toolPendingInPanel =>
      'Tool action pending: approve or reject in the workflow panel below';

  @override
  String get agentToken_createdSuccess => 'Assistant created';

  @override
  String get agentToken_nextSteps => 'Next steps';

  @override
  String get agentToken_step1 => 'Copy the token above';

  @override
  String get agentToken_step2 =>
      'Paste the token in the remote assistant config';

  @override
  String get agentToken_step3 =>
      'Start the remote assistant and wait for connection';

  @override
  String get agentToken_step4 =>
      'Once connected, the assistant will show as online';

  @override
  String get agentToken_keepSafe => 'Keep the token safe and do not share it';

  @override
  String get channel_loadFailed => 'Failed to load channels';

  @override
  String get channel_management => 'Channel Management';

  @override
  String get channel_create => 'Create Channel';

  @override
  String get channel_empty => 'No channels yet';

  @override
  String get channel_emptyHint => 'Tap below to create your first channel';

  @override
  String get channel_knotBridge => 'Knot Bridge';

  @override
  String get channel_open => 'Open Channel';

  @override
  String get channel_knotRemoved =>
      'Knot bridge has been removed. Please use remote assistants instead';

  @override
  String get channel_name => 'Channel Name';

  @override
  String get channel_nameHint => 'Enter channel name';

  @override
  String get channel_descOptional => 'Channel description (optional)';

  @override
  String get channel_descHint => 'Enter channel description';

  @override
  String get channel_nameRequired => 'Please enter a channel name';

  @override
  String channel_createdSuccess(String name) {
    return 'Channel $name created';
  }

  @override
  String get channel_createFailed => 'Failed to create channel';

  @override
  String channel_loaded(int count) {
    return 'Loaded $count channels';
  }

  @override
  String channel_opening(String name) {
    return 'Opening channel: $name';
  }

  @override
  String channel_createdLog(String name) {
    return 'Successfully created channel: $name';
  }

  @override
  String get login_backingUp => 'Securely backing up data...';

  @override
  String get agentList_loadFailed => 'Failed to load agents';

  @override
  String agentList_deleteConfirm(String name) {
    return 'Delete agent $name?';
  }

  @override
  String get agentList_deleteFailed => 'Failed to delete agent';

  @override
  String get agentList_title => 'Agent Management';

  @override
  String get agentList_emptyHint => 'Tap below to add your first agent';

  @override
  String get agentList_selectType => 'Select Agent Type';

  @override
  String get agentList_typeOpenClaw => 'Connect to OpenClaw Gateway via ACP';

  @override
  String get agentList_typeA2a => 'Generic agent supporting A2A protocol';

  @override
  String get agentList_typeCustom => 'Custom Agent';

  @override
  String get agentList_typeCustomDesc =>
      'Manually configured agent of other types';

  @override
  String get agentList_createConversationFailed =>
      'Failed to create conversation';

  @override
  String agentList_createConversationFailedDetail(String error) {
    return 'Failed to create conversation: $error';
  }

  @override
  String agentList_loaded(int count) {
    return 'Loaded $count agents';
  }

  @override
  String agentList_typeLabel(String type) {
    return 'Type: $type';
  }

  @override
  String agentList_conversationWith(String name) {
    return 'Conversation with $name';
  }

  @override
  String agentList_dmCreated(String name, String id) {
    return 'Created DM channel with $name: $id';
  }

  @override
  String agentList_conversationCreated(String name) {
    return 'Created conversation with $name';
  }

  @override
  String agentList_deleted(String name) {
    return 'Deleted $name';
  }

  @override
  String get agentDetail_peerOffline => 'Paired device not connected';

  @override
  String get agentDetail_soulChangedElsewhere => 'Changed on another device';

  @override
  String get agentDetail_modelSwitchFailed => 'Failed to switch model';

  @override
  String get agentDetail_sessionSync => 'Sync Client Sessions';

  @override
  String get agentDetail_sessionSyncHint =>
      'Stored on the host, so every signed-in client shows the same switch. When on, this agent\'s own official terminal and IDE sessions appear in the session list. ShePaw sessions always sync';

  @override
  String get agentDetail_sessionSyncFailed =>
      'Couldn\'t update the sync setting on the host';

  @override
  String get session_originIde => 'IDE';

  @override
  String get session_originCli => 'CLI';

  @override
  String get session_originExternal => 'External';

  @override
  String get agentDetail_refreshModels => 'Refresh model list';

  @override
  String get agentDetail_switchModelHint =>
      'Switch the LLM model used by the remote agent (applies to future chats)';

  @override
  String get agentDetail_noModels => 'No models available';

  @override
  String get agentDetail_modeSwitchFailed => 'Failed to switch mode';

  @override
  String get agentDetail_noModes => 'No modes available';

  @override
  String agentDetail_fromSource(String name) {
    return 'From $name';
  }

  @override
  String get agentPair_unsupportedPlatform =>
      'This platform does not support scanning. Paste the URL and pairing code manually, or scan with a phone.';

  @override
  String get agentPair_scanTitle => 'Scan Pairing QR Code';

  @override
  String get agentPair_torch => 'Flashlight';

  @override
  String get agentPair_scanHint =>
      'Point at the QR code printed by `shepaw pair` on the host';

  @override
  String get agentPair_cameraDeniedTitle => 'Camera access denied';

  @override
  String get agentPair_cameraDeniedBody =>
      'Scanning requires camera permission. Allow Shepaw camera access in system settings, or go back and enter the pairing code manually.';

  @override
  String get agentPair_unsupportedShort =>
      'Scanning is not supported on this platform';

  @override
  String agentPair_scanFailed(String error) {
    return 'Scan failed: $error';
  }

  @override
  String agentPair_cameraInitFailed(String error) {
    return 'Camera init failed: $error';
  }

  @override
  String get addAgent_scannedHintPrefix =>
      'Scanned: URL and pairing code filled in. Tap';

  @override
  String get addAgent_scannedHintSuffix => 'to finish pairing.';

  @override
  String get addAgent_missingFingerprint =>
      'URL is missing fingerprint (`#fp=…`). Use the full URL printed when the agent starts.';

  @override
  String get addAgent_devicePubkeyTitle =>
      'This device public key (v2.1 auth credential)';

  @override
  String get addAgent_loadingDeviceIdentity => 'Loading device identity…';

  @override
  String get addAgent_fingerprintLabel => 'Fingerprint: ';

  @override
  String get addAgent_copyPubkey => 'Copy public key';

  @override
  String get addAgent_pubkeyCopied => 'Public key copied to clipboard';

  @override
  String get addAgent_runOnHost => 'Run on the agent host:';

  @override
  String get addAgent_myPhone => 'My Phone';

  @override
  String get addAgent_agentFingerprintLabel => 'Agent fingerprint: ';

  @override
  String get addAgent_verifyFingerprint =>
      'Verify this matches the Fingerprint printed when the agent starts';

  @override
  String get addAgent_missingFpWarning =>
      '⚠ URL is missing #fp=… fingerprint segment; pairing will fail. Use the full URL printed at agent startup.';

  @override
  String get addAgent_pairingCodeOptional =>
      'Pairing code (optional, for one-tap pairing)';

  @override
  String get dispatch_timeout => 'Timed out';

  @override
  String get dispatch_failed => 'Failed';

  @override
  String get dispatch_waitingConfirm => 'Awaiting confirmation';

  @override
  String get dispatch_running => 'Running';

  @override
  String get dispatch_goConfirm => 'Go handle confirmation';

  @override
  String get dispatch_viewDetails => 'View execution details';

  @override
  String get dispatch_awaitingConfirm => 'Awaiting confirmation';

  @override
  String get dispatch_confirmed => 'Confirmed';

  @override
  String get dispatch_cancelled => 'Cancelled';

  @override
  String get dispatch_confirmDispatch => 'Confirm dispatch';

  @override
  String group_approvalBridgeTitle(String groupName) {
    return 'Group review · $groupName';
  }

  @override
  String get group_approvalBridgePending => 'Needs review';

  @override
  String group_approvalBridgeBody(String agentName, String kind) {
    return '$agentName needs your $kind in the bound group session.';
  }

  @override
  String get group_approvalBridgeOpen => 'Open group session';

  @override
  String get group_sessionSwitchTitle => 'New session ready';

  @override
  String get group_sessionSwitchBody =>
      'A new session was created with a handoff summary. Open it to continue; send a message there to pick up.';

  @override
  String get group_sessionSwitchOpen => 'Open new session';

  @override
  String group_sessionSwitchReason(String reason) {
    return 'Reason: $reason';
  }

  @override
  String get group_approvalKindPlan => 'workflow plan approval';

  @override
  String get group_approvalKindAction => 'action confirmation';

  @override
  String get group_approvalKindForm => 'form input';

  @override
  String get group_approvalKindSelect => 'selection';

  @override
  String get group_approvalKindUpload => 'file upload';

  @override
  String get group_taskStatusDone => 'Done';

  @override
  String get group_taskStatusPending => 'Pending';

  @override
  String get group_taskStatusUnmarked => 'Unmarked';

  @override
  String dispatch_title(String agentName) {
    return 'Dispatch · $agentName';
  }

  @override
  String dispatch_pendingConfirm(String title) {
    return 'Pending: $title';
  }

  @override
  String dispatch_confirmTitle(String agentName) {
    return 'Dispatch confirm · $agentName';
  }

  @override
  String get dispatch_completed => 'Completed';

  @override
  String get relay_waiting => 'Awaiting approval';

  @override
  String get relay_processed => 'Processed';

  @override
  String get relay_expired => 'Expired';

  @override
  String get relay_failed => 'Failed';

  @override
  String get relay_goReview => 'Review in agent chat';

  @override
  String relay_title(String agentName) {
    return 'Action confirm · $agentName';
  }

  @override
  String relay_yourChoice(String label) {
    return 'Your choice: $label';
  }

  @override
  String get plan_title => 'Execution Plan';

  @override
  String get plan_approved => 'Approved';

  @override
  String get plan_feedbackGiven => 'Feedback sent';

  @override
  String get plan_revisionHint =>
      'Describe your revision comments on the plan...';

  @override
  String get plan_submitFeedback => 'Submit feedback';

  @override
  String get plan_requestRevision => 'Request changes';

  @override
  String get plan_approveAndRun => 'Approve and run';

  @override
  String plan_dependencies(String deps) {
    return 'Depends on: $deps';
  }

  @override
  String get update_emptyDownloadUrl =>
      'Download URL is empty. Please ask the admin to check the API response';

  @override
  String update_cannotOpenUrl(String url) {
    return 'Cannot open download URL: $url';
  }

  @override
  String update_downloadComplete(String fileName) {
    return '$fileName download complete';
  }

  @override
  String get peerPairing_requestTitle => 'Pairing Request';

  @override
  String get peerPairing_requestBody =>
      'The following device wants to pair with you:';

  @override
  String get peerPairing_selectAgents =>
      'Select agents to share with this device';

  @override
  String get peerPairing_selectAgentsHint =>
      'The peer can use selected agents over the pairing (requires \"Allow External Access\")';

  @override
  String get peerPairing_confirmHint =>
      'After confirming, both sides can communicate directly';

  @override
  String get peerPairing_confirm => 'Confirm pairing';

  @override
  String peerPairing_confirmWithCount(int count) {
    return 'Confirm pairing ($count)';
  }

  @override
  String peerPairing_failed(String error) {
    return 'Pairing failed: $error';
  }

  @override
  String get peerPairing_trustLevel => 'Trust level';

  @override
  String get peerPairing_trustLevelHint =>
      'Choose Owner for your own devices (broader default Nexus Pouch access). Choose Friend for others (nothing shared by default).';

  @override
  String get peerPairing_trustOwner => 'Owner';

  @override
  String get peerPairing_trustFriend => 'Friend';

  @override
  String get peerPairing_selectStoreSpaces =>
      'Select Nexus Pouch spaces to share';

  @override
  String get peerPairing_selectStoreSpacesHint =>
      'Only checked spaces/folders are readable by the peer. attachments and backups cannot be shared here.';

  @override
  String get peerStoreShare_wholeSpace => 'Entire space';

  @override
  String get peerStoreShare_wholeSpaceToggle => 'Share entire space';

  @override
  String get peerStoreShare_notShared => 'Not shared';

  @override
  String get peerStoreShare_noFolders =>
      'No top-level folders in this space yet';

  @override
  String peerStoreShare_foldersCount(int count) {
    return '$count folders selected';
  }

  @override
  String get peerStoreShare_panelTitle => 'Nexus Pouch sharing';

  @override
  String get peerStoreShare_panelHint =>
      'Control which local Nexus Pouch spaces this device can read. Sharing is read-only; they cannot delete your files.';

  @override
  String get peerSettings_trustLevel => 'Trust level';

  @override
  String get peerSettings_trustOwnerHint =>
      'Apply default files+artifacts whole-space sharing after switching to Owner?';

  @override
  String get peerSettings_applyOwnerDefaults => 'Apply defaults';

  @override
  String get peerSettings_keepShares => 'Keep current shares';

  @override
  String get peerSettings_trustFriendHint =>
      'As Friend, unshared spaces stay inaccessible. Existing shares are kept unless you change them.';

  @override
  String get peerScan_desktopUnsupported =>
      'Camera scanning is not supported on desktop';

  @override
  String get peerScan_useMobile => 'Please use scanning on a mobile device';

  @override
  String get peerScan_frameHint => 'Place the peer QR code inside the frame';

  @override
  String get peerScan_notPairingQr => 'That isn\'t a pairing QR code';

  @override
  String get peerHub_tokenLabel => 'Access token';

  @override
  String get peerHub_tokenHint => 'SHEPAW_HUB_TOKEN';

  @override
  String get peerHub_tokenHelp =>
      'Only needed if the other Hub was started with SHEPAW_HUB_TOKEN. The token is used for this request only and is never stored.';

  @override
  String get peerHub_probing => 'Asking the Hub for a pairing code…';

  @override
  String get peerHub_invalidError =>
      'That address doesn\'t look right. Example: 192.168.1.5:4000';

  @override
  String get peerHub_unreachableError =>
      'Couldn\'t reach that address. Check that the other Hub is running and that both devices can see each other.';

  @override
  String get peerHub_notHubError =>
      'Something answered at that address, but it isn\'t a Shepaw Agent Hub dashboard.';

  @override
  String get peerHub_tokenRequired =>
      'That Hub requires an access token. Enter one and try again.';

  @override
  String get peerHub_tokenInvalid => 'The access token is incorrect.';

  @override
  String peerHub_startFailed(String error) {
    return 'The other Hub couldn\'t start its peer service: $error';
  }

  @override
  String peerHub_ticketFailed(String error) {
    return 'The other Hub\'s response was incomplete: $error';
  }

  @override
  String get peerHub_ticketMismatch =>
      'Pairing code check failed (the response doesn\'t match the QR code). Aborted.';

  @override
  String peerHub_confirmHub(String url) {
    return 'Hub address: $url';
  }

  @override
  String get peerHub_confirmWarning =>
      'The other Hub will accept any device holding this pairing code without asking again. Check the Hub address and fingerprint first.';

  @override
  String get peerHub_insecureWarning =>
      'This is a public address over plain http — the access token will be sent in the clear.';

  @override
  String get peerHub_guideTitle => 'No Shepaw Hub on the other computer yet?';

  @override
  String get peerHub_guideBody =>
      '# Run this on the other computer\nshepaw start\nshepaw pair';

  @override
  String get peerHub_guideCopy => 'Copy commands';

  @override
  String get peerHub_guideCopied => 'Commands copied';

  @override
  String peerList_pairedSuccess(String name) {
    return 'Successfully paired with $name';
  }

  @override
  String get peerList_editAlias => 'Edit alias';

  @override
  String get peerQr_fillAllFields => 'Please fill in all fields';

  @override
  String get peerQr_cannotStart => 'Cannot start pairing';

  @override
  String get peerQr_scanHint =>
      'Have the other party scan this QR code to pair';

  @override
  String get peerQr_codeLabel => 'Pairing code';

  @override
  String get peerQr_codeCopied => 'Pairing code copied';

  @override
  String get peerQr_waitingScan => 'Waiting for scan...';

  @override
  String get peerQr_validFiveMin => 'QR code is valid for 5 minutes';

  @override
  String get peerQr_wanConnect => 'WAN connection';

  @override
  String get peerQr_wanConnectHint =>
      'When enabled, pairing works over WAN, not limited to LAN';

  @override
  String get peerQr_channelConnected => 'Channel connected';

  @override
  String get peerQr_channelConnecting => 'Connecting to Channel...';

  @override
  String get peerQr_channelReconnecting => 'Disconnected, reconnecting...';

  @override
  String get peerQr_editConfig => 'Edit config';

  @override
  String get peerQr_connectFailed => 'Connection failed';

  @override
  String get peerQr_starting => 'Starting...';

  @override
  String get peerQr_configureChannel =>
      'Configure Channel service to enable WAN connection';

  @override
  String get peerQr_channelIdHint => 'Enter Channel ID';

  @override
  String get peerQr_signingKeyHint => 'Enter signing key';

  @override
  String peerChat_cannotConnect(String name) {
    return 'Cannot connect to $name. Make sure they are online and try again';
  }

  @override
  String get memory_typeConversation => 'Conversation';

  @override
  String get memory_typeKnowledge => 'Knowledge';

  @override
  String get memory_typeBehavior => 'Behavior';

  @override
  String get memory_typeEvent => 'Event';

  @override
  String get memory_typeEmotion => 'Emotion';

  @override
  String get peerApproval_superseded => 'Superseded by a later approval';

  @override
  String get peerApproval_allow => 'Allow';

  @override
  String get peerApproval_deny => 'Deny';

  @override
  String get status_protocolPeer => 'Paired device';

  @override
  String get status_custom => 'Custom';

  @override
  String get home_statusError => 'Error';

  @override
  String get addAgent_pairingCodeHelper =>
      'Run `<gateway> enroll` on the agent host to get a short code like XXX-XXX-XXX, paste it here to auto-authorize this device. Leave empty to use the \"Copy public key → peers add\" manual flow above.';

  @override
  String get storage_title => 'Nexus Pouch';

  @override
  String get storage_subtitle =>
      'Manage local snapshots, attachments, and artifact space';

  @override
  String get instructionSet_title => 'Instruction Set';

  @override
  String get instructionSet_subtitle =>
      'Reusable task instructions — run anytime';

  @override
  String get instructionSet_empty =>
      'No instructions yet. Ask an agent to summarize a task and save it as an instruction.';

  @override
  String get instructionSet_create => 'New instruction';

  @override
  String get chat_instructionAdd => 'Add instruction';

  @override
  String get chat_instructionCurrentAgent => 'This agent\'s instructions';

  @override
  String get chat_instructionOthers => 'Other instructions';

  @override
  String get chat_instructionPublic => 'Public instructions';

  @override
  String get chat_instructionLoadFailed =>
      'Could not load the instruction. Please try again.';

  @override
  String get chat_instructionBodyNotCached =>
      'Instruction body is not cached yet. Reconnect and try again.';

  @override
  String get instructionSet_permissionDenied =>
      'Read only: this device cannot manage instruction sets.';

  @override
  String instructionSet_syncFailed(String error) {
    return 'Offline edits are not uploaded yet: $error';
  }

  @override
  String get chat_instructionManage => 'Manage instructions';

  @override
  String get chat_instructionGroup => 'Instructions';

  @override
  String get chat_instructionPillHint => 'Add a note…';

  @override
  String get chat_instructionVariablesRequired =>
      'Fill in the instruction variables first';

  @override
  String get instructionSet_builtin => 'Built-in';

  @override
  String get instructionSet_history => 'Version history';

  @override
  String get instructionSet_historyEmpty => 'No versions yet';

  @override
  String get instructionSet_restore => 'Restore this version';

  @override
  String get instructionSet_restored => 'Version restored';

  @override
  String get instructionSet_saveNewVersion => 'Save new version';

  @override
  String get instructionSet_copyContent => 'Copy body';

  @override
  String get instructionSet_editOriginal => 'Edit instruction';

  @override
  String get instructionSet_distill => 'Save as instruction';

  @override
  String get instructionSet_expandInstruction => 'Show instruction body';

  @override
  String get instructionSet_collapseInstruction => 'Hide instruction body';

  @override
  String get storage_settingsEntrySub =>
      'Usage, recycle bin, snapshots and restore';

  @override
  String get instructionSet_nameLabel => 'Name';

  @override
  String get instructionSet_descLabel => 'Description (optional)';

  @override
  String get instructionSet_contentLabel => 'Instruction content';

  @override
  String get instructionSet_ownerLabel => 'Assign to agent (optional)';

  @override
  String get instructionSet_ownerHint =>
      'Leave empty to make it public — every agent can see and run it. Assign an agent to make it private to that agent.';

  @override
  String get instructionSet_public => 'Public (all agents)';

  @override
  String get instructionSet_publicShort => 'Public';

  @override
  String get instructionSet_updatedLabel => 'Updated';

  @override
  String get instructionSet_run => 'Run';

  @override
  String get instructionSet_runHint =>
      'Opens a chat with the assigned agent and pre-fills the instruction. Public instructions run in the current chat or under She.';

  @override
  String get instructionSet_createHint =>
      'Leave the agent empty to share it with every agent; assign one to make it private.';

  @override
  String get instructionSet_deleteTitle => 'Delete instruction';

  @override
  String instructionSet_deleteBody(String name) {
    return 'Delete \"$name\"? This cannot be undone.';
  }

  @override
  String get instructionSet_nameRequired => 'Please enter an instruction name';

  @override
  String get instructionSet_contentRequired =>
      'Please enter instruction content';

  @override
  String instructionSet_saved(String name) {
    return 'Saved instruction \"$name\"';
  }

  @override
  String instructionSet_deleted(String name) {
    return 'Deleted instruction \"$name\"';
  }

  @override
  String get instructionSet_pickHint => 'Select an instruction, or create one';

  @override
  String get instructionSet_noMatch => 'No matching instructions';

  @override
  String get instructionSet_fillCurrent => 'Insert into this chat';

  @override
  String instructionSet_fillCurrentHint(String owner) {
    return 'This instruction belongs to $owner. Using it here sends it to the current chat.';
  }

  @override
  String get instructionSet_fillCurrentPublicHint =>
      'This public instruction works in any chat; using it here sends it to the current chat.';

  @override
  String instructionSet_saveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get jadeSlip_title => 'Jade Slips';

  @override
  String get jadeSlip_entryHint => 'Capture to-dos and hand them to an agent';

  @override
  String get jadeSlip_empty =>
      'No jade slips yet. Write what you need done, then open it and hand it to an agent.';

  @override
  String get jadeSlip_create => 'New slip';

  @override
  String get jadeSlip_untitled => 'Untitled slip';

  @override
  String get jadeSlip_captureHint => 'Capture a to-do…';

  @override
  String get jadeSlip_pickHint =>
      'Pick a slip on the left, or tap + to create one';

  @override
  String get jadeSlip_filterOpen => 'Not done';

  @override
  String get jadeSlip_filterDoing => 'In progress';

  @override
  String get jadeSlip_filterDone => 'Done';

  @override
  String get jadeSlip_filterAll => 'All';

  @override
  String get jadeSlip_filter => 'Filter';

  @override
  String jadeSlip_progress(int done, int total) {
    return '$done/$total done';
  }

  @override
  String get jadeSlip_run => 'Run';

  @override
  String get jadeSlip_copyInfo => 'Copy jade slip info';

  @override
  String get jadeSlip_copyFullInfo => 'Copy full info (debug / execute)';

  @override
  String get jadeSlip_copyRawJson => 'Copy JSON (current screen)';

  @override
  String get jadeSlip_copied => 'Jade slip info copied to clipboard';

  @override
  String jadeSlip_copyFailed(String error) {
    return 'Copy failed: $error';
  }

  @override
  String get jadeSlip_runHint =>
      'Sent to the agent — it is working the checklist in the chat.';

  @override
  String get jadeSlip_sendFailed =>
      'That agent could not be found. The content is pre-filled in the composer so you can send it manually.';

  @override
  String get jadeSlip_pickAgent => 'Choose an agent';

  @override
  String get jadeSlip_searchAgent => 'Search agents';

  @override
  String get jadeSlip_deviceLocal => 'This device';

  @override
  String jadeSlip_noAgentMatch(String query) {
    return 'No agent matches \"$query\"';
  }

  @override
  String get jadeSlip_comments => 'Comments';

  @override
  String get jadeSlip_commentHint => 'Write a comment…';

  @override
  String get jadeSlip_commentEmpty => 'No comments yet';

  @override
  String get jadeSlip_commentMine => 'Me';

  @override
  String get jadeSlip_titleHint => 'Title';

  @override
  String jadeSlip_createdAt(String time) {
    return 'Created $time';
  }

  @override
  String jadeSlip_updatedAt(String time) {
    return 'Updated $time';
  }

  @override
  String get jadeSlip_titleRequired => 'Please enter a title';

  @override
  String get jadeSlip_checklist => 'Checklist';

  @override
  String get jadeSlip_itemHint => 'Add an item…';

  @override
  String get jadeSlip_itemAdd => 'Add checklist item';

  @override
  String get jadeSlip_noOpenItems =>
      'Everything is done — nothing pending to hand off';

  @override
  String get jadeSlip_handOffTitle => 'Run';

  @override
  String get jadeSlip_handOffAgent => 'Agent';

  @override
  String get jadeSlip_handOffScope => 'What it gets';

  @override
  String jadeSlip_handOffScopeItem(String text) {
    return 'Checklist item \"$text\"';
  }

  @override
  String get jadeSlip_handOffScopeNoItems => 'The whole slip (no checklist)';

  @override
  String jadeSlip_handOffScopeAll(int total) {
    return 'All $total items';
  }

  @override
  String jadeSlip_handOffScopeOpen(int open, int total) {
    return '$open pending of $total';
  }

  @override
  String get jadeSlip_handOffSession => 'Session';

  @override
  String get jadeSlip_sessionCurrent => 'Current session';

  @override
  String get jadeSlip_sessionCurrentHint =>
      'The agent\'s most recently active session';

  @override
  String get jadeSlip_sessionFresh => 'New session';

  @override
  String get jadeSlip_sessionFreshHint => 'Start with an empty session';

  @override
  String get jadeSlip_sessionPick => 'Pick a session';

  @override
  String get jadeSlip_sessionPickHint =>
      'Choose from this agent\'s past sessions';

  @override
  String get jadeSlip_sessionEmpty => 'This agent has no past sessions yet';

  @override
  String get jadeSlip_sessionNoMessage => 'Empty';

  @override
  String get jadeSlip_sessionCurrentTag => 'current';

  @override
  String get jadeSlip_notes => 'Notes';

  @override
  String get jadeSlip_contract => 'Note for the agent';

  @override
  String get jadeSlip_contractHint =>
      'Optional. Open this to add a goal, constraints, or done-when';

  @override
  String get jadeSlip_goal => 'Goal';

  @override
  String get jadeSlip_goalHint => 'What the agent should achieve';

  @override
  String get jadeSlip_constraints => 'Constraints';

  @override
  String get jadeSlip_constraintsHint =>
      'What must not be done, and what must be kept';

  @override
  String get jadeSlip_doneWhen => 'Done when';

  @override
  String get jadeSlip_doneWhenHint => 'How you will know it is finished';

  @override
  String get jadeSlip_acceptItem => 'Accept';

  @override
  String get jadeSlip_addEvidence => 'Add evidence';

  @override
  String get jadeSlip_evidenceHint => 'pouch:// or a result address';

  @override
  String get jadeSlip_activity => 'Activity';

  @override
  String get jadeSlip_sourceSession => 'Open the source session';

  @override
  String jadeSlip_sourceInstruction(String id) {
    return 'From instruction $id';
  }

  @override
  String get jadeSlip_returnItem => 'Send back';

  @override
  String get jadeSlip_blockItem => 'Mark blocked';

  @override
  String get jadeSlip_itemSubmitted => 'Waiting for acceptance';

  @override
  String get jadeSlip_itemSession => 'Open the working session';

  @override
  String jadeSlip_itemBlocked(String reason) {
    return 'Blocked: $reason';
  }

  @override
  String get jadeSlip_parent => 'Parent slip';

  @override
  String get jadeSlip_child => 'Child slip';

  @override
  String get jadeSlip_assignItem => 'Assign to another agent';

  @override
  String get jadeSlip_splitItem => 'Split into a child slip';

  @override
  String get jadeSlip_openChild => 'Open child slip';

  @override
  String get jadeSlip_unassignItem => 'Clear this assignment';

  @override
  String jadeSlip_itemAssignee(String name) {
    return 'With: $name';
  }

  @override
  String get jadeSlip_notesHint => 'Details, links, acceptance criteria…';

  @override
  String get jadeSlip_attachments => 'Attachments';

  @override
  String get jadeSlip_addAttachment => 'Add attachment…';

  @override
  String get jadeSlip_attachLocal => 'From this device';

  @override
  String get jadeSlip_attachStore => 'From Nexus Pouch';

  @override
  String jadeSlip_attachmentCount(int count) {
    return '$count attachments';
  }

  @override
  String jadeSlip_attachmentFailed(String error) {
    return 'Couldn’t add attachment: $error';
  }

  @override
  String get jadeSlip_dueNone => 'Due date';

  @override
  String get jadeSlip_assigneeNone => 'Assign agent';

  @override
  String get jadeSlip_priorityNone => 'No priority';

  @override
  String get jadeSlip_priorityLow => 'Low';

  @override
  String get jadeSlip_priorityMedium => 'Medium';

  @override
  String get jadeSlip_priorityHigh => 'High';

  @override
  String get jadeSlip_deleteTitle => 'Delete jade slip';

  @override
  String jadeSlip_deleteBody(String name) {
    return 'Delete \"$name\"? You can restore it from the pouch recycle bin.';
  }

  @override
  String jadeSlip_deleteManyBody(int count) {
    return 'Delete $count selected jade slips? You can restore them from the pouch recycle bin.';
  }

  @override
  String jadeSlip_saveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get storage_snapshotSection => 'Local snapshots';

  @override
  String get storage_snapshotDesc =>
      'Encrypted snapshots of the database and device identity. Restore replaces all current data.';

  @override
  String get storage_snapshotNow => 'Snapshot now';

  @override
  String get storage_noSnapshots => 'No snapshots yet';

  @override
  String get storage_restore => 'Restore';

  @override
  String get storage_export => 'Export';

  @override
  String get storage_dangerZone => 'Danger zone';

  @override
  String get storage_exportTree => 'Export local store tree';

  @override
  String get storage_exportTreeTitle => 'Export local store tree';

  @override
  String get storage_exportTreeDesc =>
      'Copy this device\'s four partitions (committed files only) to a folder. Different from single-snapshot export.';

  @override
  String get storage_exportTreeHint =>
      'Exports the full local store tree (artifacts / files / attachments / backups). Pick a destination folder.';

  @override
  String storage_exportTreeDone(String path, int count, String size) {
    return 'Exported to $path ($count files, $size)';
  }

  @override
  String storage_exportTreeFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get storage_exportWebdav => 'Export to WebDAV';

  @override
  String get storage_exportWebdavTitle => 'Export to WebDAV';

  @override
  String get storage_exportWebdavDesc =>
      'Upload this device\'s four partitions (committed files) to WebDAV. Manual fallback only.';

  @override
  String get storage_exportWebdavHint =>
      'Enter the WebDAV base URL and credentials. Files go under prefix/device_id/…. Credentials are used once and not saved.';

  @override
  String get storage_exportWebdavUrl => 'Server URL';

  @override
  String get storage_exportWebdavUser => 'Username';

  @override
  String get storage_exportWebdavPassword => 'Password';

  @override
  String get storage_exportWebdavPrefix => 'Remote folder prefix';

  @override
  String storage_exportWebdavDone(String path, int count, String size) {
    return 'Uploaded to $path ($count files, $size)';
  }

  @override
  String storage_exportWebdavFailed(String error) {
    return 'WebDAV export failed: $error';
  }

  @override
  String get storage_wipeSelf => 'Wipe local store data';

  @override
  String get storage_wipeSelfTitle => 'Wipe local store data';

  @override
  String get storage_wipeSelfDesc =>
      'Clears this device\'s four partitions and staging (keeps recycle, DB, and device identity). Export first if needed.';

  @override
  String get storage_wipeSelfConfirm =>
      'This cannot be restored from recycle. Type DELETE to confirm.';

  @override
  String get storage_wipeSelfTypeHint => 'Type DELETE';

  @override
  String storage_wipeSelfDone(String size) {
    return 'Local store wiped (freed $size)';
  }

  @override
  String storage_wipeSelfFailed(String error) {
    return 'Wipe failed: $error';
  }

  @override
  String get storage_clearAllData => 'Clear all app data';

  @override
  String get storage_clearAllDataSub =>
      'Deletes chats, agents, memories, and pouch files. Create and export a snapshot first.';

  @override
  String get storage_clearAllDataContent =>
      'This will delete:\n\n• All agent configurations and chat history\n• Your profile and agent memories\n• Local pouch files and snapshots\n\nApp lock password and device identity are kept.\n\nThis cannot be undone. Type DELETE to confirm.';

  @override
  String get storage_clearAllDataSuccess => 'All app data has been cleared';

  @override
  String storage_clearAllDataFailed(String error) {
    return 'Failed to clear data: $error';
  }

  @override
  String get storage_browseFiles => 'Browse files';

  @override
  String get storage_browserTitle => 'Store files';

  @override
  String get storage_browserHint =>
      'Browse committed store files on this device (deleted files go to recycle). Multi-device mirrors are managed on the sync node.';

  @override
  String get storage_browserDevice => 'Device';

  @override
  String get storage_browserPrefix => 'Path prefix';

  @override
  String get storage_browserPrefixHint => 'e.g. docs/ or task/';

  @override
  String get storage_browserEmpty => 'No files in this space';

  @override
  String get storage_browserHome => 'home';

  @override
  String get storage_browserTabFlat => 'All';

  @override
  String get storage_browserTabSpace => 'Space';

  @override
  String get storage_browserTabRecent => 'Recent';

  @override
  String get storage_browserTabMine => 'Mine';

  @override
  String get storage_spaceRecent => 'Recent';

  @override
  String get storage_recentTitle => 'Recent files';

  @override
  String get storage_recentViewAll => 'View all';

  @override
  String get storage_recentEmpty => 'No recent files yet';

  @override
  String get storage_filesAllFiles => 'All files';

  @override
  String get storage_filesFolders => 'Folders';

  @override
  String storage_filesSummary(int folders, int files) {
    return '$folders folders · $files files';
  }

  @override
  String get storage_sortBy => 'Sort';

  @override
  String get storage_sortName => 'Name';

  @override
  String get storage_sortModified => 'Modified';

  @override
  String get storage_sortSize => 'Size';

  @override
  String get storage_folderChat => 'Chat attachments';

  @override
  String get storage_folderGeneral => 'General';

  @override
  String get storage_folderImported => 'Imported';

  @override
  String get storage_folderImportedArtifacts => 'Imported artifacts';

  @override
  String get storage_folderImportedAttachments => 'Imported attachments';

  @override
  String get storage_folderUploads => 'My uploads';

  @override
  String get storage_continueTitle => 'Continue';

  @override
  String get storage_spaceWorkspaces => 'Workspace';

  @override
  String get storage_categoryMine => 'Mine';

  @override
  String get storage_categoryAgents => 'Agents';

  @override
  String get storage_categoryManage => 'Manage';

  @override
  String get storage_spaceRuntime => 'Runtime';

  @override
  String get storage_runtimeAttachments => 'Attachments';

  @override
  String get storage_runtimeSessions => 'Sessions';

  @override
  String get storage_runtimeEmptyArtifacts => 'No artifacts yet';

  @override
  String get storage_runtimeEmptyAttachments => 'No attachments yet';

  @override
  String get storage_spaceFiles => 'Files';

  @override
  String get storage_spacePublic => 'Public';

  @override
  String get storage_spaceCognition => 'Cognition';

  @override
  String get storage_spaceArtifacts => 'Artifacts';

  @override
  String get storage_spaceAdvanced => 'Advanced';

  @override
  String get storage_spaceTools => 'Tools';

  @override
  String get storage_spaceToolsHint =>
      'MCP, rules, and skills for the app and each agent';

  @override
  String get agentBag_runtimeHint => 'Artifacts, attachments, and sessions';

  @override
  String agentBag_title(String name) {
    return '$name\'s Pouch';
  }

  @override
  String get agentBag_cognitionHint => 'Soul and structured memory';

  @override
  String get agentBag_toolsHint => 'This agent\'s own MCP, rules, and skills';

  @override
  String get agentBag_workspaceEmpty => 'None mounted';

  @override
  String get agentBag_legacyMemory => 'Legacy cognition';

  @override
  String get agentBag_legacyMemoryHint =>
      'Memories from before migration. Read only.';

  @override
  String get storage_toolsFolderMcp => 'MCP';

  @override
  String get storage_toolsFolderRules => 'Rules';

  @override
  String get storage_toolsFolderSkills => 'Skills';

  @override
  String get storage_toolsFolderAgents => 'Agents';

  @override
  String storage_browserLastAccessed(String time) {
    return 'Last accessed $time';
  }

  @override
  String storage_browserLastModified(String time) {
    return 'Last modified $time';
  }

  @override
  String get storage_browserFolderEmpty => 'No files here yet';

  @override
  String get storage_browserNewFolder => 'New folder';

  @override
  String get storage_browserCreate => 'New';

  @override
  String get storage_browserUploadLocal => 'Upload local file';

  @override
  String get storage_browserNewDocument => 'New document';

  @override
  String get storage_browserNewSpreadsheet => 'New spreadsheet';

  @override
  String get storage_browserNewFolderHint => 'Folder name';

  @override
  String storage_browserNewFolderFailed(Object error) {
    return 'Failed to create folder: $error';
  }

  @override
  String storage_browserUploadFailed(Object error) {
    return 'Upload failed: $error';
  }

  @override
  String storage_browserUploadDone(String name) {
    return 'Uploaded $name';
  }

  @override
  String storage_browserNewFileFailed(Object error) {
    return 'Failed to create: $error';
  }

  @override
  String storage_browserCount(int count) {
    return 'Showing $count files';
  }

  @override
  String get storage_browserLoadMore => 'Load more';

  @override
  String get storage_browserRefresh => 'Refresh';

  @override
  String get storage_browserPreview => 'Preview';

  @override
  String get storage_browserEdit => 'Edit content';

  @override
  String get storage_browserSaved => 'Saved';

  @override
  String storage_browserSaveFailed(String error) {
    return 'Save failed: $error';
  }

  @override
  String get storage_browserNotText => 'This file is not an editable text file';

  @override
  String get storage_browserTooLarge =>
      'Files over 1 MB cannot be edited here yet';

  @override
  String get storage_browserRename => 'Rename';

  @override
  String get storage_browserRenameTitle => 'Rename file';

  @override
  String get storage_browserFileNameHint => 'File name';

  @override
  String storage_browserRenamed(String name) {
    return 'Renamed to $name';
  }

  @override
  String storage_browserRenameFailed(String error) {
    return 'Rename failed: $error';
  }

  @override
  String get storage_browserCopyPath => 'Copy path';

  @override
  String get storage_browserShareLink => 'Share link';

  @override
  String get storage_browserPathCopied => 'Path copied';

  @override
  String get storage_browserLinkCopied => 'Share link copied';

  @override
  String get storage_browserReveal => 'Show in storage bag';

  @override
  String get storage_browserMembersFolder => 'Member bags';

  @override
  String storage_browserGroupMemberBag(String name) {
    return '$name\'s group bag';
  }

  @override
  String get storage_browserExport => 'Export to…';

  @override
  String storage_browserExportDone(String path) {
    return 'Exported to $path';
  }

  @override
  String storage_browserExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String storage_browserExportConfirmLarge(String name, String size) {
    return '“$name” is about $size. Export will copy it to the chosen folder. Continue?';
  }

  @override
  String get storage_browserDelete => 'Delete';

  @override
  String get storage_browserDeleteTitle => 'Delete file';

  @override
  String storage_browserDeleteConfirm(String path) {
    return 'Delete $path and move it to recycle?';
  }

  @override
  String storage_browserDeleted(String path) {
    return 'Deleted $path';
  }

  @override
  String storage_browserDeleteFailed(String error) {
    return 'Delete failed: $error';
  }

  @override
  String get storage_browserDeleteDenied =>
      'Cannot delete other devices\' files (master only)';

  @override
  String get storage_browserVersions => 'Versions';

  @override
  String get storage_browserManifest => 'Lineage';

  @override
  String get storage_browserVersionsTitle => 'Version history';

  @override
  String get storage_browserVersionsEmpty =>
      'No versions yet (created when a file is overwritten)';

  @override
  String storage_browserVersionsFailed(String error) {
    return 'Failed to load versions: $error';
  }

  @override
  String get storage_browserManifestTitle => 'Task lineage';

  @override
  String get storage_browserManifestEmpty => 'No lineage';

  @override
  String storage_browserManifestFailed(String error) {
    return 'Failed to load lineage: $error';
  }

  @override
  String get storage_browserSearchTitle => 'Search artifacts';

  @override
  String get storage_browserSearchHint => 'Keyword';

  @override
  String get storage_browserSearchEmpty => 'No matches';

  @override
  String storage_browserSearchFailed(String error) {
    return 'Search failed: $error';
  }

  @override
  String get storage_browserSearchSemantic => 'Semantic';

  @override
  String get storage_browserSearchKeyword => 'Keyword';

  @override
  String get storage_browserSearchDegraded => 'Degraded to keyword search';

  @override
  String get storage_browserNeedMaster => 'Connect a NAS/node as master first';

  @override
  String get storage_deviceOffline =>
      'Device is not connected and cannot be viewed';

  @override
  String get storage_fileKindImage => 'Image';

  @override
  String get storage_fileKindAudio => 'Audio';

  @override
  String get storage_fileKindVideo => 'Video';

  @override
  String get storage_fileKindPdf => 'PDF';

  @override
  String get storage_fileKindDocument => 'Document';

  @override
  String get storage_fileKindSpreadsheet => 'Spreadsheet';

  @override
  String get storage_fileKindPresentation => 'Presentation';

  @override
  String get storage_fileKindText => 'Text';

  @override
  String get storage_fileKindArchive => 'Archive';

  @override
  String get storage_fileKindFile => 'File';

  @override
  String storage_chatAttachmentLabel(String kind, String hash) {
    return 'Chat $kind · $hash';
  }

  @override
  String get storage_fileSoul => 'Soul';

  @override
  String get storage_fileMemory => 'Memory';

  @override
  String get storage_fileWorkspace => 'Workspace';

  @override
  String get storage_fileContextManifest => 'Context manifest';

  @override
  String get storage_fileGroupWorkspace => 'Group workspace';

  @override
  String get storage_fileSessionRecord => 'Session record';

  @override
  String get storage_fileSessionArchive => 'Session archive';

  @override
  String get storage_fileDispatch => 'Dispatch';

  @override
  String get storage_fileOrchestrationState => 'Orchestration state';

  @override
  String get storage_recentHideInternal => 'Hide internal files';

  @override
  String get storage_recentAllHidden =>
      'Recent files are all internal and hidden. Turn off the switch above to view.';

  @override
  String storage_alertHandoffs(int count) {
    return '$count handoff notifications';
  }

  @override
  String get storage_handoffTitle => 'Handoffs';

  @override
  String get storage_handoffEmpty => 'No handoff notifications';

  @override
  String get storage_handoffClear => 'Clear';

  @override
  String get storage_agentsAdmin => 'Node Admin (Agents)';

  @override
  String get storage_agentsAdminHint =>
      'Manage agent identity and quotas in the browser';

  @override
  String get storage_agentsAdminMissing => 'No node address available';

  @override
  String get storage_mirroredDevices => 'Mirrored device directories';

  @override
  String get storage_purgeDevice => 'Delete';

  @override
  String get storage_purgeDeviceTitle => 'Delete device mirror';

  @override
  String storage_purgeDeviceConfirm(String deviceId, String size) {
    return 'Permanently delete the mirror for device $deviceId on this master (~$size). It cannot be restored from recycle. Continue?';
  }

  @override
  String storage_purgeDeviceDone(String deviceId, String size) {
    return 'Deleted $deviceId (freed $size)';
  }

  @override
  String storage_purgeDeviceFailed(String error) {
    return 'Delete failed: $error';
  }

  @override
  String get storage_purgeDeviceMasterOnly =>
      'Only the master device can delete other mirrors';

  @override
  String get storage_passwordTitle => 'Master password';

  @override
  String get storage_passwordHint =>
      'Snapshots are encrypted with a key derived from your master password.';

  @override
  String get storage_passwordWrong => 'Wrong password';

  @override
  String get storage_snapshotDone => 'Snapshot created';

  @override
  String storage_snapshotFailed(String error) {
    return 'Snapshot failed: $error';
  }

  @override
  String get storage_restoreTitle => 'Restore snapshot';

  @override
  String get storage_restoreWarning =>
      'Restore is a full replace, not a merge. A safety snapshot of current data is taken first, then all current data is replaced by the selected snapshot. The app must be restarted afterwards.';

  @override
  String get storage_restoreConfirm => 'Replace & restore';

  @override
  String get storage_restoreDone => 'Restore complete. Please restart the app.';

  @override
  String storage_restoreFailed(String error) {
    return 'Restore failed: $error';
  }

  @override
  String storage_exportDone(String path) {
    return 'Exported to $path';
  }

  @override
  String storage_exportDoneWithAttachments(String path, int count) {
    return 'Exported to $path ($count attachments)';
  }

  @override
  String storage_exportDonePartial(String path, int packed, int missing) {
    return 'Exported to $path (packed $packed, missing $missing)';
  }

  @override
  String get storage_verifyOk => 'Verified';

  @override
  String get storage_verifyFileTampered => 'Files tampered';

  @override
  String get storage_verifyManifestTampered => 'Manifest tampered';

  @override
  String get storage_verifyUnreadable => 'Unreadable';

  @override
  String get storage_verifyUnknown => 'Not verified';

  @override
  String get storage_spaceSection => 'Storage space';

  @override
  String get storage_masterNode => 'Master node';

  @override
  String get storage_thisDevice => 'this device';

  @override
  String get storage_migrateMaster => 'Migrate master';

  @override
  String get storage_becomeMaster => 'Make this device master';

  @override
  String get storage_migratePick => 'Pick the new master device';

  @override
  String storage_migrateConfirm(String device) {
    return 'Migrate master to $device? Peers will delta-replay by cursor.';
  }

  @override
  String get storage_migrateGapWarning =>
      'Current master is offline: promotion only seeds cursors and does not copy other devices\' historical blobs; the mirror may be incomplete. Prefer migrating while the old master is online.';

  @override
  String storage_migrateDone(int epoch) {
    return 'Master switched (epoch $epoch)';
  }

  @override
  String storage_migrateDoneGap(int epoch) {
    return 'Master switched (epoch $epoch). Old master was unreachable; the mirror may be incomplete — confirm peers sync later.';
  }

  @override
  String storage_migrateDoneHashMismatch(int epoch, int count) {
    return 'Master switched (epoch $epoch). Content check found $count mismatches; the mirror may be incomplete.';
  }

  @override
  String storage_migrateFailed(String error) {
    return 'Migration failed: $error';
  }

  @override
  String get storage_reprotectNow => 'Reprotect mirror tree now';

  @override
  String storage_reprotectDone(String id) {
    return 'Mirror reprotect done: $id';
  }

  @override
  String get storage_reprotectSkipped =>
      'Reprotect skipped (must be master with cached password)';

  @override
  String get storage_usageTitle => 'Usage';

  @override
  String get storage_usageSystemTotal => 'System total';

  @override
  String get storage_usageSystemUsed => 'Used space';

  @override
  String get storage_usageBagUsed => 'Pouch used';

  @override
  String get storage_usageRuntimeBreakdown => 'Runtime breakdown';

  @override
  String get storage_usageRuntimeMirrors => 'Mirrors';

  @override
  String get storage_usageRuntimeVersions => 'Version history';

  @override
  String storage_agentQuotaWarning(int percent) {
    return 'Runtime is about $percent% of its quota. Artifacts are not deleted automatically; remove files you no longer need.';
  }

  @override
  String storage_volumeFree(String free, String total) {
    return 'Volume free $free / $total';
  }

  @override
  String storage_volumeWarning(int percent) {
    return 'Storage volume is about $percent% full (≥80%). Free space or empty the recycle bin to avoid sync/snapshot failures.';
  }

  @override
  String get storage_recycleSection => 'Recycle bin';

  @override
  String get storage_recycleEmptyHint => 'Recycle bin is empty';

  @override
  String get storage_recycleRestore => 'Restore';

  @override
  String get storage_recycleRestored => 'Restored to original path';

  @override
  String storage_recycleRestoreFailed(String error) {
    return 'Restore failed: $error';
  }

  @override
  String get storage_recyclePurgeAll => 'Empty recycle bin';

  @override
  String get storage_recyclePurgeConfirm =>
      'This permanently deletes everything in the recycle bin. Continue?';

  @override
  String storage_recyclePurged(String size) {
    return 'Purged $size';
  }

  @override
  String get storage_recyclePurgeMasterOnly =>
      'Emptying the recycle bin is only allowed on the current master device';

  @override
  String storage_recyclePurgeFailed(String error) {
    return 'Empty failed: $error';
  }

  @override
  String storage_recycleShowMore(int count) {
    return 'Show all ($count)';
  }

  @override
  String get storage_recycleShowLess => 'Show less';

  @override
  String storage_deletedAt(String time) {
    return 'deleted $time';
  }

  @override
  String get storage_entrySnapshots => 'Backup & Restore';

  @override
  String get storage_entrySnapshotsSub =>
      'Encrypted snapshots, restore, and clear data';

  @override
  String get storage_createBackup => 'Back up this device';

  @override
  String get storage_noSnapshotsHint =>
      'Create your first encrypted snapshot so you can restore this device anytime.';

  @override
  String get storage_entrySpace => 'Local Space';

  @override
  String get storage_moreSettings => 'More settings';

  @override
  String get storage_browseByScope => 'Browse by scope';

  @override
  String get storage_scopeTitle => 'Pouch scopes';

  @override
  String get storage_pickScopeHint => 'Pick a space on the left';

  @override
  String get storage_scopeNameUnknown => 'Name not synced';

  @override
  String get storage_searchFiles => 'Search files';

  @override
  String get storage_deleteFileTitle => 'Delete file';

  @override
  String storage_deleteFileConfirm(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get storage_upload => 'Upload file';

  @override
  String get storage_batchActions => 'Batch actions';

  @override
  String get storage_entryOpen => 'Open';

  @override
  String storage_deleteManyConfirm(int count) {
    return 'Delete these $count items?';
  }

  @override
  String storage_selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get storage_legacyData => 'Legacy data (space directory)';

  @override
  String get storage_legacyDataSub =>
      'The v2 space/device view — only for pre-migration content';

  @override
  String get storage_notPaired => 'Not signed in to a pouch yet';

  @override
  String get chat_notificationPreviewOff => 'New message';

  @override
  String get storage_manageTitle => 'Pouch management';

  @override
  String storage_usedBadge(String size) {
    return '$size used';
  }

  @override
  String get storage_bindingsSection => 'Folder bindings';

  @override
  String get storage_entryAdvanced => 'Advanced & Danger Zone';

  @override
  String get storage_entryNas => 'Shared Nexus Pouch';

  @override
  String get storage_nasEntryHint =>
      'Browse paired devices\' Nexus Pouches; set a master for backup';

  @override
  String get storage_nasHint =>
      'After pairing, browse each other\'s files/artifacts. Set a PC as master to mirror this device\'s Nexus Pouch for backup. LAN Nexus Pouch discovery remains below.';

  @override
  String get storage_nasScanning => 'Scanning LAN…';

  @override
  String get storage_nasEmpty =>
      'No Nexus Pouch nodes found. You can still pair phones/PCs to browse shared Nexus Pouches.';

  @override
  String get storage_nasConnect => 'Connect & set master';

  @override
  String storage_nasConnectConfirm(String name) {
    return 'Connect to $name and set it as the backup target? This device will start mirroring to it.';
  }

  @override
  String storage_nasConnected(String name) {
    return 'Connected to $name and set as master';
  }

  @override
  String storage_nasConnectFailed(String error) {
    return 'Connect failed: $error';
  }

  @override
  String get storage_nasMissingFingerprint =>
      'Discovery result has no fingerprint; pair via QR instead.';

  @override
  String get storage_nasNotPairedTitle => 'Not paired yet';

  @override
  String storage_nasNotPairedBody(String name) {
    return '$name is on the LAN but not paired with this app. Scan the node QR to pair first.';
  }

  @override
  String get storage_nasOpenPairing => 'Open pairing';

  @override
  String get storage_nasAddDevice => 'Add device';

  @override
  String get storage_nasPaired => 'Paired';

  @override
  String get storage_pairedSection => 'Paired devices';

  @override
  String get storage_pairedEmpty =>
      'No paired devices yet. Pair to read each other\'s Nexus Pouches.';

  @override
  String get storage_discoveredSection => 'LAN discovery';

  @override
  String get storage_sharedDevicesSection => 'Shared devices';

  @override
  String get storage_sharedThisDevice => 'This device';

  @override
  String get storage_sharedBrowse => 'Browse Nexus Pouch';

  @override
  String get storage_sharedBrowseHint =>
      'Read-only shared spaces (files / artifacts). Prefer live owner; fall back to master mirror when offline.';

  @override
  String get storage_sharedSetMaster => 'Set as master (backup target)';

  @override
  String storage_sharedSetMasterConfirm(String name) {
    return 'Set $name as the backup target? This device will start mirroring to it.';
  }

  @override
  String get storage_sharedSetMasterFailed =>
      'Couldn\'t set the backup target. Try again.';

  @override
  String get storage_nasConnectFailedRetry => 'Couldn\'t connect. Try again.';

  @override
  String get storage_setMasterExplainBody =>
      'When a device is set as the master storage node, changes to this device\'s files/artifacts in the Nexus Pouch are mirrored to it on a schedule. When a device is offline, reads may fall back to the master mirror.';

  @override
  String get storage_browseLocalSpace => 'Browse local Nexus Pouch';

  @override
  String get storage_peerSpaceEntry => 'Device Nexus Pouch';

  @override
  String storage_sharedMasterSet(String name) {
    return 'Set $name as master; this device will start mirroring';
  }

  @override
  String storage_sharedSyncPending(int count, String bytes) {
    return 'Pending sync to master: $count items (~$bytes)';
  }

  @override
  String get storage_sharedSyncPendingHint =>
      'Mobile Nexus Pouches can back up to a PC master';

  @override
  String get storage_sharedSyncNow => 'Sync now';

  @override
  String get storage_pendingToMaster => 'Pending sync to master';

  @override
  String get storage_pendingWaitingMaster =>
      'Waiting for master to come online';

  @override
  String get storage_pendingUploading => 'Uploading';

  @override
  String storage_syncFailed(String error) {
    return 'Sync failed: $error';
  }

  @override
  String storage_syncStillPending(int count) {
    return 'Sync finished, $count files still pending';
  }

  @override
  String get storage_pendingKindCommit => 'Upload';

  @override
  String get storage_pendingKindDelete => 'Delete';

  @override
  String storage_pendingMore(int count) {
    return '$count more items';
  }

  @override
  String get storage_pendingSeeAll => 'See all';

  @override
  String get storage_pendingEmpty => 'Synced with master';

  @override
  String get storage_mirroredDevicesHint =>
      'After a paired device sets this one as master, its Nexus Pouch is mirrored here.';

  @override
  String get storage_mirroredDevicesNote =>
      'Deleting a mirror only frees space on this device; the source may push the files again if it is still online.';

  @override
  String get storage_mirroredBrowse => 'Browse';

  @override
  String get storage_mirroredEmpty => 'No mirrored devices yet';

  @override
  String storage_mirrorCount(int count) {
    return '$count mirrored devices';
  }

  @override
  String get storage_masterBadge => 'master';

  @override
  String get storage_importEntryHint =>
      'Migrate snapshots and data from an old device';

  @override
  String get storage_advancedEntryHint => 'Folder export · WebDAV · Wipe';

  @override
  String storage_snapshotCount(int count) {
    return '$count snapshots';
  }

  @override
  String storage_alertPendingImports(int count) {
    return '$count import requests pending approval';
  }

  @override
  String storage_ownerPeerCount(int count) {
    return '$count owner devices';
  }

  @override
  String get storage_synced => 'Synced';

  @override
  String get storage_masterIsSelf => 'This device is the master';

  @override
  String get storage_autoShortOn => 'Auto on';

  @override
  String get storage_autoShortOff => 'Auto off';

  @override
  String get storage_autoSnapshot => 'Auto daily snapshot';

  @override
  String get storage_autoSnapshotOff => 'Off';

  @override
  String get storage_autoSnapshotRetention =>
      'Storage is capped: GFS keeps the latest 7 daily, 4 weekly, and 12 monthly snapshots; older ones are pruned automatically.';

  @override
  String storage_lastSuccess(String time) {
    return 'Last success $time';
  }

  @override
  String get storage_noKeyHint =>
      'Create one manual snapshot to enable auto snapshots';

  @override
  String get storage_enableSnapshotPasswordTitle =>
      'Verify master password to enable auto snapshots';

  @override
  String get storage_decryptCheck => 'Decrypt check';

  @override
  String get storage_decryptCheckTitle =>
      'Verify master password can decrypt snapshots';

  @override
  String get storage_decryptCheckOk =>
      'Password OK; latest snapshot decrypts. Auto-snapshot key cached.';

  @override
  String get storage_decryptCheckOkNoSnapshot =>
      'Password OK; no snapshot to decrypt yet. Key cached.';

  @override
  String storage_decryptCheckFailed(String error) {
    return 'Decrypt check failed: $error';
  }

  @override
  String get storage_snapshotWarning =>
      'Auto snapshot failing for 3+ days. Check storage space or create a snapshot manually.';

  @override
  String get storage_needsOldPassword => 'requires old password';

  @override
  String get storage_importSection => 'Device migration import';

  @override
  String get storage_importRequestHint =>
      'Scan or enter the old device ID and send an import request. Confirm it on the old device (or master). Unpaired devices will pair first.';

  @override
  String get storage_oldDeviceId => 'Old device ID (16 hex)';

  @override
  String get storage_importSend => 'Send import request';

  @override
  String get storage_importScan => 'Scan';

  @override
  String get storage_importPaste => 'Paste link';

  @override
  String get storage_importPasteHint =>
      'On desktop, paste the pairing link from the old device\'s QR (shepaw://peer?...).';

  @override
  String get storage_importScanTitle => 'Scan old device QR';

  @override
  String get storage_importScanHint =>
      'Point at the pairing QR on the old device';

  @override
  String get storage_importShowQr => 'Show my QR';

  @override
  String get storage_importPairing => 'Pairing with old device…';

  @override
  String get storage_importSent =>
      'Request sent. Confirm it on the old device (or master).';

  @override
  String get storage_importMyGrants => 'My import authorizations';

  @override
  String get storage_importBrowse => 'Browse snapshots';

  @override
  String get storage_importPending => 'Pending import requests';

  @override
  String get storage_importRequestNotifyTitle => 'Device import request';

  @override
  String storage_importRequestNotifyBody(String device) {
    return 'Device $device wants to read backups and attachments. Open Storage to approve.';
  }

  @override
  String get storage_importGrantNotifyTitle => 'Import authorized';

  @override
  String storage_importGrantNotifyBody(String device) {
    return 'Device $device authorized you to read backups and attachments. Open Storage to import.';
  }

  @override
  String get storage_importApprove => 'Approve';

  @override
  String get storage_importReject => 'Reject';

  @override
  String storage_importFrom(String device) {
    return 'from $device';
  }

  @override
  String get storage_importPickSnapshot => 'Pick a snapshot to import';

  @override
  String get storage_importDownloading => 'Downloading snapshot…';

  @override
  String get storage_importDone =>
      'Snapshot imported. Restoring will replace all current data (keeping this device\'s identity).';

  @override
  String get storage_importRestore => 'Import & restore';

  @override
  String storage_importFailed(String error) {
    return 'Import failed: $error';
  }

  @override
  String get storage_noRemoteSnapshots => 'No snapshots on the old device';

  @override
  String storage_importExpires(String time) {
    return 'Expires $time';
  }

  @override
  String storage_unsynced(int count, String size) {
    return 'Unsynced $count · $size';
  }

  @override
  String storage_syncCursor(int ack, int change) {
    return 'Sync cursor $ack/$change';
  }

  @override
  String get storage_unsyncedWarning =>
      'A large pending upload queue is using local disk. Free local files or wait for the sync node to accept them.';

  @override
  String get storage_sheCircleSection => 'Her circle';

  @override
  String get storage_sheCircleHint =>
      'Digest exchange is owner-only. Disabled kinds never leave this device.';

  @override
  String get storage_exchangeEnabled => 'Enable memory exchange';

  @override
  String get storage_exchangeKinds => 'Exchange kinds';

  @override
  String get storage_kindPreference => 'Preference';

  @override
  String get storage_kindOngoing => 'Ongoing';

  @override
  String get storage_kindFact => 'Fact';

  @override
  String get storage_exchangeNow => 'Exchange now';

  @override
  String get storage_exchangeDone => 'Digest offered';

  @override
  String get storage_exchangeSkipped =>
      'Skipped (disabled, empty, or no owner peers)';

  @override
  String get storage_renameShe => 'Name this device\'s She';

  @override
  String get storage_renameSheHint =>
      'Give each device\'s She a scene name when you have several.';

  @override
  String get storage_sheNameSaved => 'Local She name updated';

  @override
  String storage_peerTrust(String level) {
    return 'Trust: $level';
  }

  @override
  String storage_externalMemories(int count) {
    return '$count digests received';
  }

  @override
  String get storage_presenceOffline => 'No online presence yet';

  @override
  String get storage_noOwnerPeers => 'No owner-paired devices';

  @override
  String get storage_sharePresenceRoster => 'Share agent roster with circle';

  @override
  String get storage_sharePresenceRosterHint =>
      'When off, only categories and counts are broadcast. When on, owners see local agent names and can route by name.';

  @override
  String storage_presenceAgents(String names) {
    return 'Agents: $names';
  }

  @override
  String get storage_pickDelegateAgent => 'Pick an agent to delegate';

  @override
  String get chat_sessionMode => 'Session mode';

  @override
  String get chat_planModeOn => 'Planning';

  @override
  String get chat_planModeHint =>
      'Describe what you want — the agent will plan first';

  @override
  String get chat_planModeUnsupported => 'This agent has no native plan mode';

  @override
  String get chat_sessionModeSwitchFailed => 'Failed to switch session mode';

  @override
  String get chat_mainModelUnset => 'No model set';

  @override
  String get chat_mainModelSwitchFailed => 'Failed to switch main model';

  @override
  String get chat_peerDeviceOffline =>
      'Device is offline, so the model can\'t be switched right now';

  @override
  String get chat_modelConfiguredOnComputer =>
      'This agent\'s model is configured on the computer';

  @override
  String get chat_peerFastMode => 'Fast mode';

  @override
  String get chat_peerFastModeHint => 'Faster responses, higher cost';

  @override
  String get chat_peerFastSwitchFailed => 'Failed to switch Fast mode';

  @override
  String get chat_peerOptionSwitchFailed => 'Couldn\'t change this setting';

  @override
  String get common_discardUnsaved => 'You have unsaved changes. Discard them?';

  @override
  String get chat_resetDmConfirm =>
      'This sends a reset command and clears the remote context.';

  @override
  String get chat_resetGroupConfirm =>
      'This deletes every message in the current group session. This cannot be undone.';

  @override
  String get chat_currentSessionCannotDelete => 'Open now, can\'t delete';

  @override
  String get chat_queueClearConfirm =>
      'Clear every message waiting to be sent?';

  @override
  String get chat_voiceSwipeToCancel => 'Swipe up to cancel';

  @override
  String get chat_voiceReleaseToCancel => 'Release to cancel';

  @override
  String get chat_voiceHoldToTalk => 'Hold to talk';

  @override
  String get jadeSlip_deleteItemTitle => 'Delete item';

  @override
  String get jadeSlip_deleteItemBody => 'Delete this checklist item?';

  @override
  String get jadeSlip_deleteAttachmentTitle => 'Delete attachment';

  @override
  String get jadeSlip_deleteAttachmentBody =>
      'Delete this attachment? The file will be removed from the pouch.';

  @override
  String get storage_browserDeleteFolderTitle => 'Delete folder';

  @override
  String storage_browserDeleteFolderConfirm(String path) {
    return 'Delete folder $path and its contents, and move them to the recycle bin?';
  }

  @override
  String get storage_browserDeletePermanentTitle => 'Delete permanently';

  @override
  String storage_browserDeletePermanentConfirm(String path) {
    return 'Permanently delete $path? It will not go to the recycle bin.';
  }

  @override
  String get createGroup_invalidMaxRounds =>
      'Enter a positive whole number for max rounds';

  @override
  String get createGroup_failed => 'Couldn\'t create the group. Try again.';

  @override
  String get groupDetail_saveFailed => 'Couldn\'t save. Try again.';

  @override
  String get scheduledTasks_saveFailed => 'Couldn\'t save. Try again.';

  @override
  String get scheduledTasks_executeFailed =>
      'Couldn\'t run the task. Try again.';

  @override
  String get chat_emptyStart => 'Send a message to start chatting';

  @override
  String get chat_emptyTitle => 'No messages yet';

  @override
  String get chat_emptyGroupTitle => 'Start a group conversation';

  @override
  String chat_emptyWithAgent(String name) {
    return 'Send a message to start chatting with $name';
  }

  @override
  String get chat_agentFallbackName => 'Agent';

  @override
  String get chat_groupBoundSession => 'Group-bound session';

  @override
  String login_retryIn(int seconds) {
    return 'Try again in ${seconds}s';
  }

  @override
  String get contacts_loadFailed => 'Couldn\'t load contacts';

  @override
  String get contacts_noSearchResults => 'No matches';

  @override
  String get contacts_tabPeople => 'People';

  @override
  String get contacts_tabDevices => 'Devices';

  @override
  String get contacts_unassigned => 'Unassigned';

  @override
  String contacts_deviceCount(int count) {
    return '$count devices';
  }

  @override
  String get contacts_reconnect => 'Reconnect';

  @override
  String get contacts_reconnectFailed =>
      'Could not reach the host. Check that it is running.';

  @override
  String get contacts_noSessionTitle => 'No host connected';

  @override
  String get contacts_noSessionBody =>
      'Connect a host to see its agents, group chats and devices';

  @override
  String get contacts_connectHost => 'Connect host';

  @override
  String get contacts_rosterRetry => 'Retry';

  @override
  String get contacts_actionSendMessage => 'Send message';

  @override
  String get contacts_actionViewDetail => 'View details';

  @override
  String get contacts_actionHideOnApp => 'Hide from contacts';

  @override
  String get contacts_actionShowOnApp => 'Show in contacts';

  @override
  String get contacts_actionEnterGroup => 'Open group chat';

  @override
  String get contacts_actionGroupDetail => 'Group details';

  @override
  String get contacts_actionAddAgentHere => 'Add agent on this node';

  @override
  String get contacts_searchAgents => 'Agents';

  @override
  String get contacts_searchDevices => 'Devices';

  @override
  String get chat_attachImageFailed => 'Couldn\'t send the image. Try again.';

  @override
  String get chat_attachFileFailed => 'Couldn\'t send the file. Try again.';

  @override
  String get chat_attachFilesPartialFailed =>
      'Some files couldn\'t be added. Try again.';

  @override
  String get chat_sessionsLoadFailed => 'Couldn\'t load sessions. Try again.';

  @override
  String get chat_groupSessionsLoadFailed =>
      'Couldn\'t load group sessions. Try again.';

  @override
  String get chat_downloadFailed => 'Download failed. Try again.';

  @override
  String get chat_openFileFailed => 'Couldn\'t open this file';

  @override
  String get chat_fileNotFound => 'File not found';

  @override
  String get chat_fileTooLargeToOpen => 'This file is too large to open here';

  @override
  String get chat_storeFileMissing => 'Couldn\'t find this file in the pouch';

  @override
  String get chat_storeLocationFailed =>
      'Couldn\'t locate this file in the pouch';

  @override
  String get peer_pairingFailedRetry => 'Pairing failed. Try again.';

  @override
  String get peerSettings_trustUpdateFailed =>
      'Couldn\'t change the trust level. Try again.';

  @override
  String get groupMemberDetail_adminFailed =>
      'Couldn\'t change the admin. Try again.';

  @override
  String get scheduledTasks_actionFailed =>
      'Couldn\'t complete that. Try again.';

  @override
  String get pouch_title => 'Choose a pouch';

  @override
  String get pouch_intro =>
      'Pick a pouch to sign in. The session stays on this device, and later frames are sealed with it.';

  @override
  String get pouch_hostSection => 'Host';

  @override
  String get pouch_pouchSection => 'Pouches on this host';

  @override
  String get pouch_thisComputer => 'This computer';

  @override
  String get pouch_startCli => 'Start shepaw';

  @override
  String get pouch_redetect => 'Detect again';

  @override
  String get pouch_noPouches => 'No pouches yet';

  @override
  String get pouch_newName => 'Name for the new pouch';

  @override
  String get pouch_createAndEnter => 'Create and enter';

  @override
  String get pouch_current => 'Current';

  @override
  String get pouch_busy => 'Please wait';

  @override
  String get pouch_loginFailed => 'Couldn\'t sign in';

  @override
  String get pouch_createFailed => 'Couldn\'t create the pouch';

  @override
  String get pouch_nameRequired => 'A pouch needs a name';

  @override
  String get pouch_hostOffline => 'Can\'t reach this host';

  @override
  String get pouch_startFailed => 'Couldn\'t start shepaw';

  @override
  String get pouch_pairFirst => 'Pair with a computer running shepaw first';

  @override
  String get pouch_pair => 'Pair';

  @override
  String get pouch_addHost => 'Add a host';

  @override
  String get pouch_reloginTitle => 'Host needs you to sign in again';

  @override
  String get pouch_reloginBody =>
      'Enter the host password; everything resumes on its own';

  @override
  String get pouch_reloginAction => 'Sign in';

  @override
  String get settings_switchPouch => 'Switch pouch';

  @override
  String settings_switchPouchCurrent(String pouch, String host) {
    return 'Current: $pouch · $host';
  }

  @override
  String get settings_renamePouch => 'Pouch name';

  @override
  String settings_renamePouchFailed(String reason) {
    return 'Couldn\'t rename: $reason';
  }

  @override
  String get settings_switchPouchConfirmTitle => 'Switch pouch';

  @override
  String get settings_switchPouchConfirm =>
      'This disconnects the current host and clears the login credential on this device. The current session ends, and unsent drafts and pending approvals leave this screen. You will need to sign in again.';

  @override
  String get addAgent_title => 'Add agent instance';

  @override
  String get addAgent_device => 'Device';

  @override
  String get addAgent_engine => 'Engine';

  @override
  String get addAgent_sessionMode => 'Session mode';

  @override
  String get addAgent_name => 'Name';

  @override
  String get addAgent_cwd => 'Working directory';

  @override
  String get addAgent_browse => 'Browse';

  @override
  String get addAgent_additional => 'Additional directories';

  @override
  String get addAgent_addDirectory => 'Add directory';

  @override
  String get addAgent_submit => 'Create and open';

  @override
  String get addAgent_noEngines => 'This device has no engine ready to use';

  @override
  String get addAgent_syncing => 'Created. The list is still syncing';

  @override
  String get addAgent_searchEngines => 'Search engines';

  @override
  String get addAgent_online => 'Online';

  @override
  String get addAgent_offline => 'Offline';

  @override
  String get addAgent_available => 'Available';

  @override
  String get addAgent_unavailable => 'Unavailable';

  @override
  String get addAgent_configure => 'Set up';

  @override
  String addAgent_setupTitle(String name) {
    return 'Set up $name';
  }

  @override
  String get addAgent_setupIntro =>
      'This host cannot start the engine yet. Install and sign in using the docs, then come back and choose it again.';

  @override
  String get addAgent_node => 'Node';

  @override
  String addAgent_nodeOffline(String name) {
    return '$name is offline. You can add instances on it once it reconnects.';
  }

  @override
  String addAgent_setupIntroOnNode(String node) {
    return '$node can\'t start this engine yet. Install it on that node and sign in by following the docs, then come back and pick it again.';
  }

  @override
  String get addAgent_setupCommand => 'Launch command';

  @override
  String get addAgent_openDocs => 'Open docs';

  @override
  String get addAgent_redetect => 'Detect again';

  @override
  String get pouchGate_initTitle => 'Create a pouch';

  @override
  String get pouchGate_initBody =>
      'This computer becomes the host. The name is only a label. The pouch ID is the identity.';

  @override
  String get pouchGate_unlockTitle => 'Open a pouch';

  @override
  String get pouchGate_unlockBody => 'Choose a pouch, then enter the password.';

  @override
  String get pouchGate_name => 'Pouch name';

  @override
  String get pouchGate_nameHint => 'For example: My pouch';

  @override
  String get pouchGate_create => 'Create and open';

  @override
  String get pouchGate_enter => 'Open';

  @override
  String get pouchGate_missing => 'No pouch with that name';

  @override
  String get pouchGate_ambiguous =>
      'More than one pouch has this name. The name is not the identity. Use the one you opened last time.';

  @override
  String get pouchGate_remote => 'The host is on another computer';

  @override
  String get hostConfig_title => 'Host settings';

  @override
  String get hostConfig_subtitle =>
      'Channel, so a phone on another network can reach this host';

  @override
  String get hostConfig_enabled => 'Allow connections from the internet';

  @override
  String get hostConfig_server => 'Channel server';

  @override
  String get hostConfig_serverHint => 'https://channel.example.com';

  @override
  String get hostConfig_id => 'Channel ID';

  @override
  String get hostConfig_secret => 'Secret';

  @override
  String get hostConfig_alias => 'Alias';

  @override
  String get hostConfig_aliasHint =>
      'Optional. With an alias the public address uses /c/alias';

  @override
  String get hostConfig_publicUrl => 'Public address';

  @override
  String get hostConfig_hint =>
      'After saving, the host connects to the Channel. Phones on the same network still use the local address. Phones elsewhere pair with the public address.';

  @override
  String get hostConfig_saved => 'Saved';

  @override
  String get hostConfig_needCli => 'The host program is not on this computer';

  @override
  String hostConfig_failed(String error) {
    return 'Couldn\'t save: $error';
  }

  @override
  String get hostSetup_title => 'Where should the host live?';

  @override
  String get hostSetup_intro =>
      'The host keeps your pouch, She, and agents, and needs to stay on.';

  @override
  String get hostSetup_thisComputer => 'Use this computer as the host';

  @override
  String get hostSetup_thisComputerDesc =>
      'Install the bundled Shepaw host and start it';

  @override
  String get hostSetup_recommended => 'Recommended';

  @override
  String get hostSetup_installAndStart => 'Install and start';

  @override
  String get hostSetup_remote => 'Connect to a host on another computer';

  @override
  String get hostSetup_remoteDesc =>
      'The host is already running at home or at work';

  @override
  String get hostSetup_goConnect => 'Connect';

  @override
  String get hostSetup_redetect => 'I already installed shepaw · Detect again';

  @override
  String get hostSetup_afterCopy => 'After it is installed, detect again';

  @override
  String get hostSetup_switchRemote =>
      'Not this computer? Connect to a host on another computer';

  @override
  String get hostInstall_copyCommand => 'Copy install command';

  @override
  String get hostStart_starting => 'Starting the host…';

  @override
  String get onboarding_agentCardTitle => 'Give She a helper';

  @override
  String get onboarding_agentCardBody =>
      'Add a coding agent on the host, such as Claude Code or Codex.';

  @override
  String get onboarding_agentCardLater => 'Later';

  @override
  String get remoteHost_intro =>
      'On the host computer, open a terminal and run:';

  @override
  String get remoteHost_pasteHint =>
      'Paste the shepaw://peer?... link printed in the terminal:';

  @override
  String get remoteHost_connect => 'Connect';

  @override
  String get remoteHost_scan => 'Scan QR code';

  @override
  String get remoteHost_offline =>
      'The host is saved, but it is not reachable. Make sure that computer is on and on the same network, or that a tunnel is open.';

  @override
  String get remoteHost_enterAnyway => 'Enter anyway';

  @override
  String get pouch_notInstalled => 'Not installed · Install';

  @override
  String get pouch_defaultName => 'My pouch';

  @override
  String get phoneAuth_setTitle => 'Create the pouch on a computer first';

  @override
  String get phoneAuth_setBody =>
      'This host is not set up yet. Open Shepaw on the computer, create a pouch and set a password, then come back here.';

  @override
  String get phoneAuth_confirmTitle => 'Confirm the login password';

  @override
  String get phoneAuth_confirmBody =>
      'This pouch already has a password. Confirm it after pairing.';

  @override
  String get phoneAuth_loginBody =>
      'Enter the pouch name and password. The name is only a label. The pouch ID is the identity.';

  @override
  String get phoneAuth_forgotBody =>
      'A phone cannot reset this password. On the host computer, run shepaw password set, or open Shepaw there and use Forgot password.';

  @override
  String get phoneAuth_repair => 'Pair again';

  @override
  String get phoneAuth_setAndEnter => 'I already created it';

  @override
  String get phoneAuth_hostResetTitle => 'Reset the host password';

  @override
  String get phoneAuth_hostResetBody =>
      'This replaces the login password on the host. Every phone and computer will use the new one. You can also run shepaw password set in a terminal.';

  @override
  String get phoneAuth_newPassword => 'New password';

  @override
  String get phoneAuth_confirmPassword => 'Enter it again';

  @override
  String pouch_namedBag(String name) {
    return '$name\'s pouch';
  }

  @override
  String flow_kindSeq(String id) {
    return 'Sequence · $id';
  }

  @override
  String flow_kindPar(int count) {
    return 'Parallel · $count';
  }

  @override
  String flow_kindLoop(String id) {
    return 'Loop · $id';
  }

  @override
  String flow_kindLoopRound(int round) {
    return 'Loop · round $round';
  }

  @override
  String flow_kindIf(String id) {
    return 'If · $id';
  }

  @override
  String flow_kindMap(String id) {
    return 'Each · $id';
  }

  @override
  String flow_kindPlan(String id) {
    return 'Planned at run time · $id';
  }

  @override
  String flow_kindCall(String id) {
    return 'Subflow · $id';
  }

  @override
  String flow_kindGate(String id) {
    return 'Waiting for you · $id';
  }

  @override
  String flow_kindSet(String id) {
    return 'Set · $id';
  }

  @override
  String flow_kindOther(String kind, String id) {
    return '$kind · $id';
  }

  @override
  String get flow_nodePending => 'Pending';

  @override
  String get flow_nodeRunning => 'Running';

  @override
  String get flow_nodeDone => 'Done';

  @override
  String get flow_nodeHalted => 'Halted';

  @override
  String get flow_nodeFailed => 'Failed';

  @override
  String get flow_nodeSkipped => 'Skipped';

  @override
  String get flow_nodeCancelled => 'Cancelled';

  @override
  String get flow_runRunning => 'Running';

  @override
  String get flow_runSucceeded => 'Completed';

  @override
  String get flow_runFailed => 'Failed';

  @override
  String get flow_runCancelled => 'Cancelled';

  @override
  String get flow_runTitle => 'Workflow run';

  @override
  String get flow_cancelRun => 'Cancel run';

  @override
  String get flow_cancelRunTitle => 'Cancel this run?';

  @override
  String get flow_cancelRunBody =>
      'Steps in progress will be stopped; finished ones are kept.';

  @override
  String get flow_keepWaiting => 'Keep waiting';

  @override
  String get flow_refresh => 'Refresh';

  @override
  String get flow_runLoadFailed =>
      'Cannot read this run (host offline or run not found)';

  @override
  String get flow_noData => 'No data';

  @override
  String get flow_answerFailed => 'Could not submit the answer';

  @override
  String get flow_cancelFailed => 'Could not cancel';

  @override
  String get flow_hostNoReply => 'The host did not respond';

  @override
  String flow_statusLine(String status) {
    return 'Status: $status';
  }

  @override
  String flow_attemptSuffix(int n) {
    return ' · attempt $n';
  }

  @override
  String get flow_viewSession => 'View session';

  @override
  String get flow_sessionPreparing =>
      'Preparing the session, please try again shortly';

  @override
  String flow_tasksUsed(int count) {
    return '$count tasks dispatched';
  }

  @override
  String get folder_group => 'Group chats';

  @override
  String get folder_delegated => 'Started by other agents';

  @override
  String get folder_flow => 'Workflows';

  @override
  String get folder_ide => 'Engine clients';

  @override
  String get folder_terminal => 'Engine terminals';

  @override
  String folder_tileTitle(String label, int count) {
    return '$label · $count';
  }

  @override
  String get folder_retry => 'Failed to load. Tap to retry';

  @override
  String get folder_empty => 'No sessions here yet';

  @override
  String get folder_loadMore => 'Load more';

  @override
  String get folder_fork => 'Fork to private chat';

  @override
  String get folder_more => 'More';

  @override
  String get folder_forked => 'Forked to a private chat';

  @override
  String get folder_forkFailed => 'Fork failed';

  @override
  String folder_runHeader(String run) {
    return 'Run $run';
  }

  @override
  String folder_node(String node) {
    return 'Node $node';
  }

  @override
  String folder_from(String agent) {
    return 'From $agent';
  }

  @override
  String folder_messageCount(int count) {
    return '$count messages';
  }

  @override
  String get folder_groupViewTitle => 'Replies in the group';

  @override
  String get folder_groupViewEmpty =>
      'This agent has not spoken in this group session';

  @override
  String get folder_historyEmpty =>
      'The host has no record to show for this session';

  @override
  String get folder_chipPrivate => 'Private';

  @override
  String get folder_chipGroup => 'Groups';

  @override
  String get folder_chipDelegated => 'Agent started';

  @override
  String get folder_chipFlow => 'Workflows';

  @override
  String get folder_chipIde => 'IDE';

  @override
  String get folder_chipTerminal => 'Terminal';

  @override
  String get folder_readOnlyHintDesktop =>
      'Read-only · hover and tap ⋮ to fork into a private chat';

  @override
  String get folder_readOnlyHintMobile =>
      'Read-only · long-press to fork into a private chat';

  @override
  String get folder_unknownAgent => 'Other agent';

  @override
  String get folder_unknownSession => 'Session record';

  @override
  String flow_designTitle(String name) {
    return 'Design: $name';
  }

  @override
  String flow_revisionLabel(int n) {
    return 'Revision $n';
  }

  @override
  String get flow_rehearse => 'Rehearse';

  @override
  String get flow_rehearseStop => 'End rehearsal';

  @override
  String get flow_rehearsing => 'Rehearsing: no agent is called';

  @override
  String flow_rehearseFailed(String error) {
    return 'Rehearsal failed: $error';
  }

  @override
  String get flow_diffToggle => 'Compare with previous revision';

  @override
  String flow_diffSummary(int count) {
    return '$count changes';
  }

  @override
  String get flow_diffNone => 'No changes';

  @override
  String get flow_diffAdded => 'Added';

  @override
  String flow_diffRemoved(String ids) {
    return 'Removed: $ids';
  }

  @override
  String get flow_diffChanged => 'Changed';

  @override
  String get flow_save => 'Save';

  @override
  String flow_saved(int n) {
    return 'Saved as revision $n';
  }

  @override
  String get flow_saveFailed => 'Could not save';

  @override
  String flow_conflictOverwrite(int revision) {
    return 'Save as a new revision after $revision';
  }

  @override
  String get flow_conflictSaveAs => 'Save as…';

  @override
  String flow_hasProblems(int count) {
    return '$count problems to fix before saving';
  }

  @override
  String get flow_inspectorApply => 'Apply';

  @override
  String get flow_inspectorDelete => 'Delete this step';

  @override
  String get flow_wrapPar => 'Wrap in parallel';

  @override
  String get flow_wrapLoop => 'Wrap in loop';

  @override
  String get flow_unwrap => 'Unwrap';

  @override
  String get flow_addAfter => 'Add a step after';

  @override
  String get flow_newStepPrompt => 'New step';

  @override
  String get flow_editFailed => 'That change could not be made';

  @override
  String get flow_designLoadFailed => 'Cannot read this flow';

  @override
  String get flow_libraryTitle => 'Flow library';

  @override
  String get flow_outlineMoveUp => 'Move up';

  @override
  String get flow_outlineMoveDown => 'Move down';

  @override
  String get flow_outlineCollapse => 'Expand / collapse';

  @override
  String get flow_outlineThen => 'then';

  @override
  String get flow_outlineElse => 'else';

  @override
  String get flow_new => 'New';

  @override
  String get flow_newTitle => 'New flow';

  @override
  String get flow_newName => 'Flow name';

  @override
  String get flow_newNameHint => 'letters, digits, underscore, dot, dash';

  @override
  String get flow_newNameInvalid =>
      'Only letters, digits, underscore, dot and dash';

  @override
  String get flow_newNameReserved => 'That name is reserved, pick another';

  @override
  String get flow_newNameTaken => 'A flow with that name already exists';

  @override
  String get flow_newBlank => 'Blank flow';

  @override
  String get flow_newBlankHint =>
      'Start from an empty flow and add steps yourself';

  @override
  String get flow_executorLabel => 'Who runs this';

  @override
  String get flow_executorRole => 'Role';

  @override
  String get flow_executorAgent => 'Agent';

  @override
  String get flow_executorPickAgent => 'Pick an agent';

  @override
  String get flow_executorShe => 'She';

  @override
  String get flow_draftRestoreTitle => 'Unsaved changes';

  @override
  String get flow_draftRestoreBody =>
      'You had edits that were never saved. Pick up where you left off?';

  @override
  String get flow_draftRestore => 'Continue editing';

  @override
  String get flow_draftDiscard => 'Not now';

  @override
  String get flow_draftSwitchBody =>
      'This flow has unsaved changes; switching away will drop them.';

  @override
  String get flow_draftSwitchGo => 'Switch anyway';

  @override
  String get flow_undo => 'Undo';

  @override
  String get flow_redo => 'Redo';

  @override
  String flow_diagnosticsTitle(int count) {
    return '$count diagnostics';
  }

  @override
  String get flow_diagnosticsNone => 'No diagnostics: this definition is clean';

  @override
  String get flow_diagnosticsCopy => 'Copy';

  @override
  String get flow_diagnosticsCopied => 'Copied';

  @override
  String get flow_newSource => 'Start from';

  @override
  String get flow_newSourceBlank => 'Blank';

  @override
  String get flow_newSourceTemplate => 'Built-in template';

  @override
  String get flow_templateModified => 'Modified';

  @override
  String get flow_newSourceCopy => 'Copy an existing';

  @override
  String get flow_headerTitle => 'Flow settings';

  @override
  String get flow_renameTitle => 'Rename flow';

  @override
  String get flow_renameAction => 'Rename';

  @override
  String get flow_renameLeftover =>
      'The new name is saved, but the old copy could not be deleted';

  @override
  String get flow_headerBasics => 'Basics';

  @override
  String get flow_headerDescription => 'Description';

  @override
  String get flow_headerMaxTasks => 'Max tasks (0 = unlimited)';

  @override
  String get flow_headerTimeout => 'Overall timeout';

  @override
  String get flow_headerInputs => 'Inputs';

  @override
  String get flow_headerInputName => 'Input name';

  @override
  String get flow_headerInputType => 'Type';

  @override
  String get flow_headerInputRequired => 'Required';

  @override
  String get flow_headerInputDefault => 'Default';

  @override
  String get flow_headerAddInput => 'Add an input';

  @override
  String get flow_headerRoles => 'Roles';

  @override
  String get flow_headerRoleName => 'Role name';

  @override
  String get flow_headerRoleDesc => 'Description';

  @override
  String get flow_headerAddRole => 'Add a role';

  @override
  String get flow_headerOutputs => 'Outputs';

  @override
  String get flow_headerOutputName => 'Output name';

  @override
  String get flow_headerOutputTemplate => 'Template';

  @override
  String get flow_headerAddOutput => 'Add an output';

  @override
  String get flow_headerOpen => 'Flow settings';

  @override
  String get flow_refInsert => 'Insert reference';

  @override
  String get flow_historyTitle => 'Version history';

  @override
  String get flow_historyCurrent => 'Current';

  @override
  String get flow_historyNoDiff => 'No difference from the current revision';

  @override
  String get flow_historyUseAsDraft => 'Use this revision as draft';

  @override
  String get flow_historyOpen => 'Version history';

  @override
  String get flow_runsTitle => 'Recent runs';

  @override
  String get flow_runsTab => 'Runs';

  @override
  String get flow_runPickHint => 'Pick a run on the left';

  @override
  String get flow_runsEmpty => 'No runs yet';

  @override
  String get flow_runsUnknownTime => 'time unknown';

  @override
  String get flow_runsJustNow => 'just now';

  @override
  String flow_runsMinutesAgo(int count) {
    return '$count min ago';
  }

  @override
  String flow_runsHoursAgo(int count) {
    return '$count h ago';
  }

  @override
  String flow_runsDaysAgo(int count) {
    return '$count d ago';
  }

  @override
  String get flow_fieldRequired => 'This field is required';

  @override
  String get flow_fieldPickInput => 'Reference an int input';

  @override
  String get flow_fieldPickFlow => 'Pick a subflow from the library';

  @override
  String get flow_fieldCondExpr => 'Expression';

  @override
  String get flow_fieldCondJudge => 'Ask a person';

  @override
  String get flow_fieldCondWho => 'Who (e.g. owner)';

  @override
  String get flow_fieldCondAsk => 'Question';

  @override
  String get flow_fieldAddRow => 'Add a row';

  @override
  String get flow_fieldKey => 'Name';

  @override
  String get flow_fieldValue => 'Value';

  @override
  String get flow_fieldType => 'Type';

  @override
  String get flow_fieldEnum => 'Enum';

  @override
  String get flow_fieldEnumValues => 'Options (comma separated)';

  @override
  String get flow_outlineMenu => 'More actions';

  @override
  String get flow_outlineAddChild => 'Add a child step';

  @override
  String get flow_outlineRetype => 'Change kind';

  @override
  String get flow_outlineIndent => 'Indent';

  @override
  String flow_outlineMoveInto(String id) {
    return 'Move into \"$id\"';
  }

  @override
  String get flow_outlineWrapWith => 'Wrap with the previous step';

  @override
  String get flow_outlineMoveToBranch => 'Move to the other branch';

  @override
  String flow_startTitle(String name) {
    return 'Run $name';
  }

  @override
  String get flow_startRun => 'Run';

  @override
  String flow_startRunsSaved(int revision) {
    return 'Running uses revision $revision from the library, not your unsaved draft';
  }

  @override
  String get flow_startSaveFirst => 'Save as a new revision first';

  @override
  String flow_startInputRequired(String name) {
    return '`$name` is required';
  }

  @override
  String flow_startRoleUnbound(String role) {
    return 'Role `$role` has no agent bound yet';
  }

  @override
  String get flow_startRolesAutoBound =>
      'Bound automatically from group members';

  @override
  String flow_outlineDeleteBody(String id) {
    return 'Delete `$id` and everything under it.';
  }

  @override
  String get flow_libraryEmpty => 'No flows yet';

  @override
  String get flow_workspaceNoHost => 'No host connected';

  @override
  String get flow_workspaceSubtitle => 'Author, rehearse and run workflows';

  @override
  String get flow_startFailed => 'Could not start the run';

  @override
  String get flow_talkHint => 'Say how to change these nodes';

  @override
  String get flow_talkHintNoSelection =>
      'Long-press a node to select it, then say what to change';

  @override
  String get flow_talkSend => 'Send to the group owner';

  @override
  String get flow_talkSelectHint =>
      'Long-press a node to select it (multiple allowed)';

  @override
  String get flow_rehearseChoose => 'It stops here for you to choose';

  @override
  String get flow_deleteRun => 'Delete run';

  @override
  String get flow_deleteRunTitle => 'Delete this run?';

  @override
  String get flow_deleteRunBody =>
      'The run record, node outputs and node sessions are removed. This cannot be undone.';

  @override
  String get flow_deleteRunFailed => 'Could not delete the run';

  @override
  String get sessionSearchFoldedSection =>
      'Groups / workflows / engine sessions';

  @override
  String get flow_validate => 'Check';

  @override
  String get flow_source => 'Source';

  @override
  String get flow_sourceCommentHint =>
      'Applying rewrites the whole definition; comments are not kept';

  @override
  String get flow_readOnlyHostHint =>
      'This host does not support all edit operations; read-only until upgraded';

  @override
  String get flow_sourceApply => 'Use this';

  @override
  String get flow_patchNode => 'Rewrite what has not started';

  @override
  String get flow_patchApply => 'Send the rewrite';

  @override
  String get flow_patchNotFound =>
      'Cannot rewrite this (no enclosing block found)';

  @override
  String get flow_patchNotAList => 'Write it as a list of steps (JSON array)';

  @override
  String get flow_patchFailed => 'Could not rewrite';

  @override
  String get sessionSearchTitle => 'Search sessions';

  @override
  String get sessionSearchHint =>
      'Private chats, groups, workflows and terminals';

  @override
  String get sessionSearchEmpty => 'No matching sessions';

  @override
  String unlock_welcomeBack(String name) {
    return 'Welcome back, $name';
  }

  @override
  String get unlock_welcomeBackPlain => 'Welcome back';

  @override
  String unlock_hostLine(String host) {
    return 'Host $host';
  }

  @override
  String get unlock_hostThisComputer => 'This computer';

  @override
  String get unlock_hostLocal => 'This computer';

  @override
  String get unlock_hostRemote => 'Remote';

  @override
  String get unlock_enter => 'Sign in';

  @override
  String get unlock_entering => 'Signing in…';

  @override
  String get unlock_whyCredential =>
      'The host password changed or this device was removed. Please sign in again';

  @override
  String get unlock_whyRestarted =>
      'The host restarted. Sign in to pick up where you left off';

  @override
  String get unlock_whyInvite =>
      'That join code expired. Enter the host password, or get a new code from a signed-in device';

  @override
  String unlock_lockedCountdown(String seconds) {
    return 'Try again in ${seconds}s';
  }

  @override
  String get unlock_wrongPassword => 'Wrong password';

  @override
  String get unlock_tooManyAttempts => 'Too many attempts';

  @override
  String get unlock_forgot => 'Forgot password?';

  @override
  String get unlock_switchHost => 'Use another host';

  @override
  String get unlock_chooseHost => 'Choose a host';

  @override
  String get unlock_needPassword => 'Host password needed';

  @override
  String get password_label => 'Host password';

  @override
  String get password_minLength => 'At least 6 characters';

  @override
  String get password_capsLock => 'Caps Lock is on';

  @override
  String get password_show => 'Show password';

  @override
  String get password_hide => 'Hide password';

  @override
  String get hostStatus_online => 'Online';

  @override
  String get hostStatus_connecting => 'Connecting…';

  @override
  String get hostStatus_offline => 'Unreachable';

  @override
  String get hostOffline_local => 'The host on this computer isn\'t responding';

  @override
  String hostOffline_remote(String host) {
    return 'Can\'t reach $host. Make sure it\'s on, on the same network, or has a tunnel enabled';
  }

  @override
  String get gate_errorGeneric => 'Couldn\'t sign in. Please try again';

  @override
  String get gate_errorUnreachable => 'Can\'t reach the host';

  @override
  String get gate_errorInvite =>
      'That join code expired. Enter the host password';

  @override
  String get gate_errorPouchMissing =>
      'Your pouch isn\'t on this host. It may have been rebuilt';

  @override
  String get gate_errorPasswordFile => 'The host\'s password file is broken';

  @override
  String get gate_errorHostOutdated =>
      'The host is outdated. Run shepaw update on it';

  @override
  String get gate_details => 'Details';

  @override
  String get gate_retry => 'Retry';

  @override
  String get gate_camera => 'Camera access is needed to scan';

  @override
  String get forgot_localTitle => 'Reset host password';

  @override
  String get forgot_localBody =>
      'Reset the host password on this computer. Other devices stay signed in until their session expires, then need the new password or a join code.';

  @override
  String get forgot_remoteBody =>
      'The password can only be reset on the host. Open Shepaw there and choose \"Forgot password\", or run shepaw password set in its terminal';

  @override
  String get forgot_remoteTitle => 'Reset it on the host';

  @override
  String get forgot_remoteLead =>
      'The password can only be reset on the computer running the host.';

  @override
  String get forgot_remoteApp =>
      'Open Shepaw there and choose Forgot password.';

  @override
  String get forgot_remoteTerminal =>
      'Or run this in that computer\'s terminal';

  @override
  String get gate_cameraSettings => 'Open Settings';

  @override
  String get gate_usePaste => 'Paste instead';

  @override
  String get gate_splashStarting => 'Starting…';

  @override
  String get gate_splashStartingHost => 'Starting the host…';

  @override
  String gate_splashConnecting(String host) {
    return 'Connecting to $host…';
  }

  @override
  String get gate_splashRestoring => 'Restoring your session…';

  @override
  String get gate_skipOffline => 'Skip and continue offline';

  @override
  String get welcome_title => 'Welcome to Shepaw';

  @override
  String get welcome_desktopIntro =>
      'Your data, She and agents live on a host computer that stays on. Pick one first.';

  @override
  String get welcome_thisComputer => 'This computer';

  @override
  String get welcome_thisComputerDesc =>
      'Best for a desktop or a laptop that stays open';

  @override
  String get welcome_useThisComputer => 'Use this computer';

  @override
  String get welcome_recommended => 'Recommended';

  @override
  String get welcome_otherComputer => 'Another computer';

  @override
  String get welcome_otherComputerDesc =>
      'The host already runs on a computer at home or work';

  @override
  String get welcome_goConnect => 'Connect';

  @override
  String get welcome_changeLater =>
      'You can change this later in Settings → Host';

  @override
  String get connect_title => 'Connect to a host on another computer';

  @override
  String get connect_step1 =>
      'On the host computer, open Shepaw: Settings → Host → Add device';

  @override
  String get connect_step1Terminal => 'No Shepaw app there? Run in a terminal:';

  @override
  String get connect_step2 => 'Paste the join link here';

  @override
  String get connect_clipboardDetected => 'Pasted from clipboard';

  @override
  String get connect_invalidLink => 'That isn\'t a valid join link';

  @override
  String get connect_button => 'Connect';

  @override
  String connect_connecting(String host) {
    return 'Joining $host…';
  }

  @override
  String connect_savedButOffline(String host) {
    return '$host is saved but unreachable right now';
  }

  @override
  String get connect_offlineHint =>
      'Make sure it\'s on, on the same network, or has a tunnel enabled';

  @override
  String get connect_tryAgain => 'Try again';

  @override
  String get connect_stillOffline => 'Still unreachable';

  @override
  String get connect_enterOffline => 'Continue offline';

  @override
  String connect_joined(String pouch) {
    return 'Joined $pouch';
  }

  @override
  String get hostInstall_title => 'Preparing the host on this computer';

  @override
  String get hostInstall_stepInstall => 'Install host';

  @override
  String get hostInstall_stepStart => 'Start host';

  @override
  String get hostInstall_stepConnect => 'Connect to host';

  @override
  String hostInstall_bundled(String version) {
    return 'Bundled $version';
  }

  @override
  String get hostInstall_installFailed => 'Couldn\'t install the host program';

  @override
  String get hostInstall_installedIt => 'I\'ve installed it';

  @override
  String get hostInstall_startFailed => 'The host didn\'t start';

  @override
  String get hostInstall_unresponsive =>
      'The host started but isn\'t responding';

  @override
  String get hostInstall_restart => 'Restart host';

  @override
  String get hostInstall_openLog => 'Open log';

  @override
  String get hostInstall_useOther =>
      'Prefer another computer? Connect to its host';

  @override
  String get createPassword_title => 'Set a host password';

  @override
  String get createPassword_body =>
      'Other devices can join by scanning a code or entering this password. This computer stays signed in.';

  @override
  String get createPassword_nickname => 'Your name';

  @override
  String createPassword_nicknameHint(String name) {
    return 'Shown as \"$name\"';
  }

  @override
  String get createPassword_submit => 'Finish';

  @override
  String get done_title => 'All set';

  @override
  String get done_phonePrompt => 'Use Shepaw on your phone too?';

  @override
  String get done_phoneSteps =>
      '1. Install and open Shepaw on your phone\n2. Tap \"Scan to join\"\n3. Scan this code — you\'re in';

  @override
  String get done_enter => 'Open Shepaw';

  @override
  String get done_later => 'Later';

  @override
  String get welcome_phoneTitle => 'Join your host';

  @override
  String get welcome_phoneIntro =>
      'Shepaw keeps your data on your computer. Scan its join code to start.';

  @override
  String get welcome_scan => 'Scan to join';

  @override
  String get welcome_paste => 'Paste join link';

  @override
  String get welcome_whereCode => 'Where\'s the join code?';

  @override
  String get welcome_whereCodeBody =>
      'On your computer, open Shepaw: Settings → Host → Add device';

  @override
  String get welcome_noDesktop =>
      'No Shepaw on your computer yet? Get it at shepaw.com';

  @override
  String get welcome_joinFailed =>
      'Couldn\'t reach that host. You can try again';

  @override
  String get waitHost_title => 'This host isn\'t set up yet';

  @override
  String get waitHost_body =>
      'Open Shepaw on the computer and set a host password. We\'ll continue automatically.';

  @override
  String get waitHost_checkNow => 'Check now';

  @override
  String get waitHost_stale => 'Still waiting? Tap below once it\'s set up';

  @override
  String get joinCode_title => 'Add a device';

  @override
  String get joinCode_body =>
      'Scan this code on another device to sign in without a password';

  @override
  String joinCode_expiresIn(String time) {
    return 'Expires in $time';
  }

  @override
  String get joinCode_refresh => 'New code';

  @override
  String get joinCode_replaced => 'This code was replaced by a newer one';

  @override
  String get joinCode_expired => 'This join code has expired';

  @override
  String joinCode_joined(String device) {
    return '$device joined';
  }

  @override
  String get joinCode_notYou => 'Not you? Remove';

  @override
  String get joinCode_loopback =>
      'The host only accepts connections from this computer right now';

  @override
  String get joinCode_unsupported => 'The host is too old for join codes';

  @override
  String get joinCode_copyLink => 'Copy link';

  @override
  String get appLock_title => 'Shepaw is locked';

  @override
  String appLock_unlock(String method) {
    return 'Unlock with $method';
  }

  @override
  String get appLock_reason => 'Verify it\'s you to open Shepaw';

  @override
  String get settings_privacy => 'Privacy & security';

  @override
  String get settings_appLock => 'Require verification to open Shepaw';

  @override
  String get settings_appLockSub => 'On by default on phones, off on computers';

  @override
  String get settings_appLockNotSupported =>
      'This device has no screen lock set up';

  @override
  String settings_biometricUnlock(String method) {
    return 'Unlock host with $method';
  }

  @override
  String get settings_biometricUnlockSub =>
      'You\'ll still need the host password if the credential expires';

  @override
  String get gate_enterOffline => 'Continue offline';

  @override
  String get agentDetail_runtimeSection => 'Runtime';

  @override
  String get agentDetail_workspaceSection => 'Workspace';

  @override
  String get agentDetail_primaryWorkspace => 'Primary workspace';

  @override
  String agentDetail_additionalWorkspace(int index) {
    return 'Additional workspace $index';
  }

  @override
  String get agentDetail_noWorkspace => 'No mounted workspace';

  @override
  String get agentDetail_workspaceEditHint => 'Set it from the edit page';

  @override
  String get agentDetail_setPrimaryWorkspace => 'Set primary workspace';

  @override
  String get agentDetail_addWorkspace => 'Add additional workspace';

  @override
  String get agentDetail_removeWorkspace => 'Remove additional workspace';

  @override
  String agentDetail_removeWorkspaceConfirm(String path) {
    return 'Remove:\n$path';
  }

  @override
  String get agentDetail_workspaceRestartHint =>
      'A running instance restarts after this change';

  @override
  String get agentDetail_workspaceUpdated => 'Workspace updated';

  @override
  String agentDetail_workspaceUpdateFailed(String error) {
    return 'Update failed: $error';
  }

  @override
  String get agentDetail_workspaceUnresolved =>
      'Cannot resolve this workspace path';

  @override
  String get agentDetail_workspaceDuplicate =>
      'That directory is already added';

  @override
  String get agentDetail_noWorkspaceToOpen =>
      'This agent has no mounted workspace';

  @override
  String agentDetail_openWorkspaceFailed(String error) {
    return 'Cannot open workspace: $error';
  }

  @override
  String get agentDetail_browseUnsupported =>
      'Hub did not answer directory browse. Upgrade and restart the peer service, then retry.';

  @override
  String get agentDetail_techInfo => 'Technical info';

  @override
  String get agentDetail_agentId => 'Agent ID';

  @override
  String get agentDetail_hostAgentId => 'ID on host';

  @override
  String get agentDetail_node => 'Node';

  @override
  String get agentDetail_nodeOffline => 'Node offline';

  @override
  String get agentDetail_hostOffline => 'Host offline';

  @override
  String get agentDetail_nameFromHost => 'Name comes from the host';

  @override
  String get agentDetail_dangerSection => 'Danger zone';

  @override
  String get agentDetail_removeFromHost => 'Remove from host';

  @override
  String get agentDetail_removeFromHostConfirm =>
      'This deletes the instance on the host and cannot be undone. Chats on this device are kept.';

  @override
  String get agentDetail_hideOnApp => 'Hide on this device';

  @override
  String get agentDetail_hideOnAppHint =>
      'Hidden agents disappear from contacts and the session list here. Restore them in Settings › Host › Agent management.';

  @override
  String get agentDetail_addSheModel => 'Add model';

  @override
  String get agentDetail_modeHint =>
      'Same setting as the mode chip in the chat composer';

  @override
  String get agentDetail_syncOn => 'On';

  @override
  String get agentDetail_syncOff => 'Off';

  @override
  String get flow_dragHandle => 'Drag to reorder';

  @override
  String get flow_outlineOutdent => 'Outdent one level';

  @override
  String get flow_dropRefWarning => 'This move may break references';

  @override
  String flow_modelFollowDefault(String current) {
    return 'Follow agent default (current: $current)';
  }

  @override
  String get flow_modelCurrentNone => 'not set';

  @override
  String get flow_modelNotSwitchable =>
      'This agent does not support switching models';

  @override
  String get flow_modelUnavailable => ' (unavailable)';

  @override
  String get flow_modelManual => 'Enter manually';

  @override
  String get flow_modelPick => 'Choose from list';

  @override
  String get flow_modelRuntimeBound => 'Bound at run time; cannot preselect';

  @override
  String get flow_modelCleared =>
      'Agent changed - model selection was cleared, pick again';

  @override
  String get flow_modelLoading => 'Loading models...';

  @override
  String get flow_viewRun => 'View run';

  @override
  String flow_sessionBanner(String node) {
    return 'Workflow · node $node';
  }

  @override
  String get flow_runSession => 'Run session';

  @override
  String get flow_runInputsTitle => 'Initial input';

  @override
  String get flow_runInputsExpand => 'Show all';

  @override
  String get flow_runInputsCollapse => 'Show less';

  @override
  String get flow_nodeProgressTitle => 'Thinking & tool calls';

  @override
  String get flow_nodeProgressLoading => 'Loading thinking and tool calls…';

  @override
  String get flow_nodeProgressThought => 'Thinking';

  @override
  String get flow_nodeProgressTool => 'Tool call';

  @override
  String flow_nodeProgressSummary(int thoughts, int tools) {
    return '$thoughts thoughts · $tools tool calls';
  }

  @override
  String flow_nodeProgressOmitted(int count) {
    return '$count earlier steps were not kept';
  }

  @override
  String get flow_nodeProgressUnavailable =>
      'Couldn\'t load thinking and tool calls';

  @override
  String get flow_nodeProgressEmpty =>
      'No thinking or tool calls were recorded';

  @override
  String flow_runsCancelReason(String reason) {
    return 'Cancelled: $reason';
  }

  @override
  String flow_runsFailureReason(String reason) {
    return 'Failed: $reason';
  }

  @override
  String get flow_gotoAnswer => 'Go answer';

  @override
  String get flow_nodeWaitingUser => 'Waiting for you';

  @override
  String get flow_tabOverview => 'Overview';

  @override
  String get flow_tabEdit => 'Edit';

  @override
  String get flow_tabRuns => 'Runs';

  @override
  String get flow_overviewStart => 'Start run';

  @override
  String get flow_overviewRehearse => 'Rehearse (no real calls)';

  @override
  String get flow_overviewRecentRuns => 'Recent runs';

  @override
  String get flow_overviewNoDescription => 'No description yet';

  @override
  String get flow_startConfirmTitle => 'Confirm start';

  @override
  String get flow_startRealCallHint =>
      'This really calls agents and sends messages. A rehearsal makes no real calls.';

  @override
  String get flow_startRoleSection => 'Roles to bind for this run';

  @override
  String get flow_startNoRoles => 'No roles need manual binding';

  @override
  String get flow_startGo => 'Confirm and run';

  @override
  String get flow_listDraft => 'Unsaved draft';

  @override
  String get flow_listStatusRunning => 'Running';

  @override
  String get flow_listStatusFailed => 'Recently failed';

  @override
  String get flow_listStatusNeedsApproval => 'Needs approval';

  @override
  String get flow_listStart => 'Start run';

  @override
  String get flow_listCopy => 'Duplicate';

  @override
  String get flow_listHistory => 'Version history';

  @override
  String get flow_listExecutions => 'Execution history';

  @override
  String get flow_executionsUntitled => 'Untitled';

  @override
  String get flow_executionsSearchHint => 'Search title or status';

  @override
  String get flow_executionsFilterAll => 'All';

  @override
  String get flow_executionsNoMatch => 'No matching runs';

  @override
  String get flow_loopRounds => 'Each round';

  @override
  String flow_loopRound(int n) {
    return 'Round $n';
  }

  @override
  String flow_loopRoundCount(int count) {
    return '$count rounds';
  }

  @override
  String get flow_listDelete => 'Delete flow';

  @override
  String get flow_deleteFailed => 'Could not delete the flow';

  @override
  String get flow_deleteConfirmTitle => 'Delete this flow?';

  @override
  String flow_deleteConfirmBody(String name) {
    return 'The definition of \"$name\" will be removed from this host. This cannot be undone.';
  }

  @override
  String get flow_libraryEmptyHint => 'No flows in this library yet';

  @override
  String get flow_libraryFromTemplate => 'Start from a template';

  @override
  String get flow_toolbarUnsaved => '● Unsaved changes';

  @override
  String get flow_toolbarSaving => 'Saving…';

  @override
  String get flow_toolbarMore => 'More actions';

  @override
  String get flow_drawerProblems => 'Problems';

  @override
  String get flow_drawerDiff => 'Compare';

  @override
  String get flow_drawerRehearsal => 'Rehearsal';

  @override
  String get flow_drawerSource => 'Source';

  @override
  String get flow_drawerClose => 'Close panel';

  @override
  String get flow_drawerOpen => 'Open panel';

  @override
  String get flow_rehearsalBanner => 'Rehearsing · no real calls are made';

  @override
  String get flow_rehearseHint =>
      'A rehearsal only walks the flow structure; no agent is called';

  @override
  String get flow_rehearseStart => 'Start rehearsal';

  @override
  String get flow_sourceSyncHint =>
      'Source and the visual view stay in sync; invalid source cannot be applied';

  @override
  String get flow_draftBannerTitle => 'Unsaved edits from last time';

  @override
  String get flow_draftBannerRestore => 'Restore';

  @override
  String get flow_draftBannerDiscard => 'Discard';

  @override
  String get flow_draftBannerReadOnly => 'Restore on desktop';

  @override
  String get flow_runsGroupAttention => 'Needs your action';

  @override
  String get flow_runsGroupRunning => 'Running';

  @override
  String get flow_runsGroupFinished => 'Finished';

  @override
  String get flow_runMore => 'More';

  @override
  String flow_toolbarSaved(int n) {
    return 'Saved rev $n';
  }

  @override
  String flow_toolbarProblems(int count) {
    return '$count problems';
  }

  @override
  String flow_drawerProblemsCount(int count) {
    return 'Problems $count';
  }

  @override
  String flow_conflictBody(int revision) {
    return 'Someone else has saved revision $revision';
  }

  @override
  String flow_overviewUpdated(String when) {
    return 'Last edited $when';
  }

  @override
  String flow_runElapsed(String duration) {
    return 'Elapsed $duration';
  }

  @override
  String get flow_panelProperties => 'Properties';

  @override
  String get flow_idLocked => 'Cannot be changed after creation';

  @override
  String get flow_copied => 'Copied';

  @override
  String get flow_descPlaceholder => 'Add a description…';

  @override
  String flow_nodeProblem(int count, String message) {
    return '$count problems: $message';
  }

  @override
  String get flow_locate => 'Locate';

  @override
  String get flow_rehearsalReadOnly => 'Rehearsing. You can edit when it ends';

  @override
  String flow_invalidPending(int count) {
    return '$count invalid entries were not applied';
  }

  @override
  String get flow_ifBranchHint =>
      'When it matches, take the Yes branch. Otherwise take No';

  @override
  String get flow_seqHint => 'Runs the inner steps in order';

  @override
  String get flow_groupWhat => 'What to do';

  @override
  String get flow_groupWho => 'Who does it';

  @override
  String get flow_groupWhen => 'When to run';

  @override
  String get flow_groupOutput => 'Output';

  @override
  String get flow_groupJoin => 'How to join';

  @override
  String get flow_groupUntil => 'When the loop stops';

  @override
  String get flow_groupCond => 'Condition';

  @override
  String get flow_groupOver => 'Which data';

  @override
  String get flow_groupAsk => 'Who to ask';

  @override
  String get flow_groupShow => 'What to show';

  @override
  String get flow_groupOptions => 'Allowed answers';

  @override
  String get flow_groupVars => 'Set variables';

  @override
  String get flow_groupFlow => 'Which flow';

  @override
  String get flow_groupWhere => 'Where it runs';

  @override
  String get flow_groupPlanWho => 'Who plans';

  @override
  String get flow_groupBrief => 'Planning brief';

  @override
  String get flow_groupAdvanced => 'Advanced';

  @override
  String get flow_kindNameTask => 'Task';

  @override
  String get flow_kindNameSeq => 'Sequence';

  @override
  String get flow_kindNamePar => 'Parallel';

  @override
  String get flow_kindNameLoop => 'Loop';

  @override
  String get flow_kindNameIf => 'Condition';

  @override
  String get flow_kindNameMap => 'Each item';

  @override
  String get flow_kindNameGate => 'Approval';

  @override
  String get flow_kindNameSet => 'Assign';

  @override
  String get flow_kindNameCall => 'Subflow';

  @override
  String get flow_kindNamePlan => 'Plan';

  @override
  String get flow_pickExecutorFirst => 'Choose an executor first';

  @override
  String get flow_durationSeconds => 'sec';

  @override
  String get flow_durationMinutes => 'min';

  @override
  String get flow_durationHours => 'hr';

  @override
  String get flow_listEmpty => 'Nothing here yet';

  @override
  String get flow_alwaysRun => 'Always run';

  @override
  String get flow_menuAddThen => 'Add to the Yes branch';

  @override
  String get flow_menuAddElse => 'Add to the No branch';

  @override
  String get flow_menuAddInside => 'Add inside';

  @override
  String get flow_menuUnwrap => 'Unwrap';

  @override
  String flow_menuRetypeKind(String kind) {
    return 'Change to $kind';
  }

  @override
  String flow_multiSelectTitle(int count) {
    return '$count steps selected';
  }

  @override
  String get flow_multiSelectClear => 'Clear';

  @override
  String get flow_multiSelectHint =>
      'Describe the change below. The owner will edit these steps';

  @override
  String get flow_tabSteps => 'Steps';

  @override
  String get flow_stepsReadOnly =>
      'This host does not support editing; view only';

  @override
  String flow_stepsSelected(int count) {
    return '$count selected · Done';
  }

  @override
  String get flow_stepsSelect => 'Select';

  @override
  String get flow_stepsDone => 'Done';

  @override
  String get flow_stepsHint =>
      'Long-press or tap Select to pick steps, then tell the owner what to change';

  @override
  String get flow_phoneEditHint =>
      'Tap a step to edit, or pick steps to tell the owner';

  @override
  String flow_phoneSelected(int count) {
    return '$count selected';
  }

  @override
  String get flow_phoneAddFirstStep => 'Add the first step';

  @override
  String get flow_talkAboutStep => 'Talk to the owner about this step…';

  @override
  String get flow_runtimeInputs => 'Filled in when you run';

  @override
  String get flow_noRuntimeInputs => 'Nothing to fill in when you run';

  @override
  String get flow_runtimeOutputs => 'Outputs';

  @override
  String get flow_inputRequiredShort => 'Required';

  @override
  String get flow_headerNamesBlocked =>
      'A name is empty or duplicated, so this group is not saved yet';

  @override
  String get flow_headerLimitsBlocked =>
      'Max tasks or timeout is not a valid value, so the limit is not saved yet';

  @override
  String get flow_headerInputsHint => 'You fill these in when the flow starts';

  @override
  String get flow_headerTypeString => 'Text';

  @override
  String get flow_headerTypeInt => 'Integer';

  @override
  String get flow_headerTypeBool => 'Yes / no';

  @override
  String get flow_headerTypeList => 'List';

  @override
  String flow_headerUsedBy(int count, String names) {
    return 'Used by $count steps: $names';
  }

  @override
  String flow_headerRoleUsedBy(int count, String names) {
    return 'Used by $count steps: $names';
  }

  @override
  String flow_headerDeleteRefs(String names) {
    return 'These steps will keep a broken reference: $names';
  }

  @override
  String get flow_headerPreviewStart => 'Preview the start form';

  @override
  String get flow_headerRoleDefault => 'Default executor';

  @override
  String get flow_headerClearDefault => 'Clear';

  @override
  String get flow_headerLimitsTitle => 'Run limits';

  @override
  String get flow_headerNoLimit => 'No limit';

  @override
  String get flow_startPreviewBanner =>
      'Preview only. This will not start a run';

  @override
  String get jadeSlip_executorKind => 'Executor';

  @override
  String get jadeSlip_executorAgent => 'Agent';

  @override
  String get jadeSlip_executorFlow => 'Workflow';

  @override
  String get jadeSlip_flowNone => 'No workflow selected';

  @override
  String get jadeSlip_flowPick => 'Choose a workflow template';

  @override
  String jadeSlip_flowVersion(int revision) {
    return 'Revision $revision';
  }

  @override
  String get jadeSlip_flowRevisionLatest => 'Latest';

  @override
  String get jadeSlip_flowPresetInputs => 'Preset inputs';

  @override
  String get jadeSlip_flowRoleBindings => 'Role bindings';

  @override
  String get jadeSlip_flowMissing =>
      'The template or pinned revision no longer exists. Pick another one';

  @override
  String jadeSlip_flowDispatchTitle(String name) {
    return 'Start workflow · $name';
  }

  @override
  String get jadeSlip_flowDispatchHint =>
      'Inputs and roles are ready. Confirm to start';

  @override
  String get jadeSlip_flowGo => 'Start';

  @override
  String get jadeSlip_flowOldHost =>
      'Host is older; run results will not be written back to this slip';

  @override
  String jadeSlip_flowRunStatus(String status) {
    return 'Run: $status';
  }

  @override
  String get jadeSlip_flowViewRun => 'View run';

  @override
  String jadeSlip_flowFromSlip(String title) {
    return 'From slip \"$title\"';
  }

  @override
  String get jadeSlip_flowBackToSlip => 'Back to slip';

  @override
  String get jadeSlip_flowLibraryPublic => 'Public library';

  @override
  String get jadeSlip_flowLibraryGroup => 'Group library';

  @override
  String get jadeSlip_flowBadge => 'Workflow';

  @override
  String get jadeSlip_flowNoTemplates => 'No workflow templates available';

  @override
  String get jadeSlip_flowOffline => 'Host is offline; cannot start a run';

  @override
  String jadeSlip_flowStartFailed(String error) {
    return 'Could not start the run: $error';
  }

  @override
  String get jadeSlip_flowRunAgain =>
      'A workflow is already running. Start another one?';

  @override
  String get jadeSlip_flowRole => 'Role';

  @override
  String get jadeSlip_flowInput => 'Input';

  @override
  String get jadeSlip_flowEventDone => 'Workflow finished, awaiting review';

  @override
  String get jadeSlip_flowEventFailed => 'Workflow run failed';

  @override
  String get jadeSlip_flowEventCancelled => 'Workflow run cancelled';

  @override
  String get tasks_title => 'Delegated Work';

  @override
  String get tasks_empty => 'Nothing delegated yet';

  @override
  String get tasks_loadFailed => 'The host did not answer. Try again.';

  @override
  String get tasks_noHost => 'Not connected to a host';

  @override
  String get tasks_statusRunning => 'Running';

  @override
  String get tasks_statusWaiting => 'Waiting for you';

  @override
  String get tasks_statusDone => 'Done';

  @override
  String get tasks_statusFailed => 'Failed';

  @override
  String get tasks_statusCancelled => 'Cancelled';

  @override
  String get tasks_executorAgent => 'Agent';

  @override
  String get tasks_executorGroup => 'Group';

  @override
  String get tasks_executorFlow => 'Flow';

  @override
  String get tasks_cancel => 'Cancel';

  @override
  String get tasks_cancelConfirm => 'Cancel this delegated task?';

  @override
  String get tasks_cancelFailed => 'Cancel failed. Try again.';

  @override
  String get tasks_detailTitle => 'Task detail';

  @override
  String get tasks_detailBrief => 'Brief';

  @override
  String get tasks_detailResult => 'Result';

  @override
  String get tasks_detailNoResult => 'No result yet';

  @override
  String get tasks_parent => 'Previous step';

  @override
  String get tasks_from => 'Started from';

  @override
  String get tasks_retry => 'Retry';

  @override
  String get flow_authorBuiltin => 'Built-in';

  @override
  String get flow_authorMe => 'Mine';

  @override
  String flow_authorAgent(String name) {
    return 'By $name';
  }

  @override
  String get flow_archived => 'Archived';

  @override
  String get flow_archive => 'Archive';

  @override
  String get flow_unarchive => 'Restore';

  @override
  String get flow_showArchived => 'Show archived';

  @override
  String get agentProfile_title => 'Profile';

  @override
  String get agentProfile_empty => 'No profile yet';

  @override
  String get agentProfile_add => 'Add';

  @override
  String get agentProfile_edit => 'Edit';

  @override
  String get agentProfile_delete => 'Delete';

  @override
  String get agentProfile_lock => 'Lock';

  @override
  String get agentProfile_unlock => 'Unlock';

  @override
  String get agentProfile_tag => 'Tag';

  @override
  String get agentProfile_text => 'Description';

  @override
  String get agentProfile_save => 'Save';

  @override
  String get agentProfile_deleteConfirm => 'Delete this profile entry?';

  @override
  String get agentProfile_failed => 'Save failed. Try again.';

  @override
  String get agentProfile_evidence => 'Evidence';

  @override
  String get agentProfile_sourceUser => 'User';

  @override
  String get agentProfile_sourceSelf => 'Self';

  @override
  String get agentProfile_sourceShe => 'She observed';

  @override
  String get flow_startRoleNoPicker =>
      'Bind the executor in the flow designer first';

  @override
  String flow_startRoleBindInDesigner(String role) {
    return 'Role \"$role\" is not bound. Choose an executor in the flow designer first.';
  }

  @override
  String get chat_groupFallback => 'Group';

  @override
  String chat_groupMemberCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count agents',
      one: '$count agent',
      zero: 'No agents',
    );
    return '$_temp0';
  }

  @override
  String chat_groupMembersMention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count agents · @mention mode',
      one: '$count agent · @mention mode',
    );
    return '$_temp0';
  }

  @override
  String chat_groupMembersAll(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count agents · all-mention mode',
      one: '$count agent · all-mention mode',
    );
    return '$_temp0';
  }

  @override
  String chat_typingNamed(String names) {
    return '$names typing…';
  }

  @override
  String get search_prompt => 'Search agents, groups, and messages';

  @override
  String get search_noResults => 'No results found';

  @override
  String get search_sectionAgents => 'Agents';

  @override
  String get search_sectionGroups => 'Groups';

  @override
  String get search_sectionMessages => 'Chat messages';

  @override
  String get search_sectionPeerMessages => 'Device messages';

  @override
  String get image_loadFailed => 'Failed to load image';

  @override
  String get group_rolePlaceholder => 'Set group role…';

  @override
  String get audit_unknownAgent => 'Unknown agent';

  @override
  String get audit_title => 'Permission audit';

  @override
  String get audit_approved => 'Approved';

  @override
  String get audit_rejected => 'Rejected';

  @override
  String get audit_unknownAction => 'Unknown action';

  @override
  String get audit_requester => 'Requester';

  @override
  String get audit_action => 'Action';

  @override
  String get audit_session => 'Session';

  @override
  String get audit_time => 'Time';

  @override
  String get file_unknown => 'Unknown file';

  @override
  String get file_tapSelect => 'Tap to select files';

  @override
  String get file_tapAdd => 'Tap to add more files';

  @override
  String get file_maxReached => 'Maximum files reached';

  @override
  String file_accepted(String types) {
    return 'Accepted: $types';
  }

  @override
  String file_limits(int count, int size) {
    return 'Up to $count files, ${size}MB each';
  }

  @override
  String file_tooLarge(String name, int size) {
    return '$name exceeds the ${size}MB limit';
  }

  @override
  String get file_upload => 'Upload';

  @override
  String file_uploadCount(int count) {
    return 'Upload ($count)';
  }

  @override
  String get file_genericName => 'File';

  @override
  String get multi_submit => 'Submit';

  @override
  String multi_submitCount(int count) {
    return 'Submit ($count selected)';
  }

  @override
  String get action_offlineHint => 'Agent offline — tap will reconnect first';

  @override
  String get peerQr_serverUrl => 'Server URL';

  @override
  String get peerQr_channelId => 'Channel ID';

  @override
  String get peerQr_secret => 'Secret';

  @override
  String get addAgent_noHost => 'No host is available yet';

  @override
  String get addAgent_noHostHint =>
      'Connect or pair a host before you can add an agent on it.';

  @override
  String addAgent_hostOfflineNamed(String name) {
    return 'Paired host \"$name\" is offline';
  }

  @override
  String get addAgent_hostOfflineHint =>
      'The list refreshes automatically once the host is back.';

  @override
  String get addAgent_connectHost => 'Connect host';

  @override
  String get addAgent_goPair => 'Pair a device';

  @override
  String get addAgent_hostRestored =>
      'Host is back. The list has been refreshed.';

  @override
  String get sheMemory_title => 'She\'s long-term memory';

  @override
  String get sheMemory_label => 'Long-term memory';

  @override
  String get sheMemory_loadFailed =>
      'Couldn\'t read long-term memory from the host';

  @override
  String get sheMemory_saved => 'Saved on the host';

  @override
  String get sheMemory_saveFailed => 'Couldn\'t save';

  @override
  String get groupSession_hostDown => 'Not connected to the host';

  @override
  String get groupSession_hostSilent => 'The host didn\'t respond';

  @override
  String get groupSession_createFailed => 'Couldn\'t create the session';

  @override
  String get groupSession_renameTitle => 'Rename';

  @override
  String get groupSession_renameFailed => 'Couldn\'t rename';

  @override
  String get groupSession_archiveFailed => 'Couldn\'t archive';

  @override
  String get groupSession_nameHint => 'Session name';

  @override
  String get groupSession_title => 'Group sessions';

  @override
  String get groupSession_subtitle =>
      'Switching only affects later turns on this device';

  @override
  String get groupSession_designFlow => 'Design flows';

  @override
  String get groupSession_empty => 'No sessions yet';

  @override
  String get groupSession_archivedReadonly => 'Archived (read-only)';

  @override
  String get groupSession_files => 'Session files';

  @override
  String get flowArtifact_title => 'Workflow artifacts';

  @override
  String get flowArtifact_thisRun => 'This run';

  @override
  String get flowArtifact_thisInstance => 'This instance';

  @override
  String get flowArtifact_loadFailed => 'Couldn\'t load artifacts';

  @override
  String get flowArtifact_empty => 'No artifacts yet';

  @override
  String get flowArtifact_unnamed => 'Untitled file';

  @override
  String get flowArtifact_collapse => 'Collapse';

  @override
  String get flowArtifact_expand => 'Expand';

  @override
  String flowArtifact_versionLine(String version, String size, String created) {
    return 'Version: v$version · Size: $size · Created: $created';
  }

  @override
  String flowArtifact_filename(String name) {
    return 'Filename: $name';
  }

  @override
  String flowArtifact_note(String note) {
    return 'Note: $note';
  }

  @override
  String flowArtifact_uri(String uri) {
    return 'Address: $uri';
  }

  @override
  String flowArtifact_sha(String hash) {
    return 'SHA256: $hash';
  }

  @override
  String get flowArtifact_timeUnknown => 'Unknown time';

  @override
  String flowArtifact_latest(String version) {
    return 'Latest v$version';
  }

  @override
  String get flowArtifact_deleteWarning =>
      'Artifacts stored under this run or instance, including every version, will be deleted too. This cannot be undone.';

  @override
  String get workspace_saved => 'Workspace bindings saved';

  @override
  String get workspace_saveFailed => 'Couldn\'t save';

  @override
  String workspace_title(String name) {
    return '$name · Workspaces';
  }

  @override
  String get workspace_hint =>
      'Choose the workspaces to bind to this agent or group.';

  @override
  String get workspace_advanced => 'Advanced';

  @override
  String get workspace_advancedBody =>
      'Bindings are stored in runtime/workspace.md and update ContextBundle. Addresses look like pouch://workspaces/…';

  @override
  String get workspace_empty =>
      'This device has no workspaces yet. Create one in the pouch, then come back to bind it.';

  @override
  String workspace_path(String id) {
    return 'workspaces/$id';
  }

  @override
  String group_defaultBio(String bio) {
    return 'Default: $bio';
  }

  @override
  String get group_adminBadge => 'Admin';

  @override
  String get image_previous => 'Previous';

  @override
  String get image_next => 'Next';

  @override
  String file_uploadedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files uploaded',
      one: '$count file uploaded',
    );
    return '$_temp0';
  }

  @override
  String get search_groupFallback => 'Group';

  @override
  String get search_chatFallback => 'Chat';

  @override
  String get search_unknown => 'Unknown';

  @override
  String get miniapp_myApps => 'My Apps';

  @override
  String get miniapp_installToDevice => 'Install on this device';

  @override
  String get miniapp_installConfirm => 'Confirm install';

  @override
  String get miniapp_installUpgrade => 'Upgrade';

  @override
  String get miniapp_installPermissions => 'Permissions';

  @override
  String get miniapp_installTrust => 'Local install · trust_tier = self';

  @override
  String get miniapp_installNoShare =>
      'Local installs cannot be shared or submitted to channel';

  @override
  String get miniapp_installFailed => 'Install failed';

  @override
  String get miniapp_installDone => 'Installed on this host';

  @override
  String get miniapp_myAppsSub => 'AI apps installed on this host';

  @override
  String get miniapp_empty => 'No installed apps';

  @override
  String get miniapp_open => 'Open';

  @override
  String get miniapp_cancel => 'Cancel';

  @override
  String get miniapp_resident => 'Resident capability';

  @override
  String get miniapp_version => 'Version';

  @override
  String get miniapp_installing => 'Installing…';

  @override
  String get miniapp_permissionDenied => 'Denied';

  @override
  String jadeSlip_contractSummary(
    int version,
    int decisions,
    int handoffs,
    int deliverables,
  ) {
    return 'Contract v$version · $decisions decisions · $handoffs handoffs · $deliverables deliverables';
  }

  @override
  String get jadeSlip_contractDetails => 'Contract & audit';

  @override
  String get jadeSlip_decisions => 'Decisions';

  @override
  String get jadeSlip_addDecision => '+ Add decision';

  @override
  String get jadeSlip_decisionTitle => 'Add decision';

  @override
  String get jadeSlip_decisionHint => 'Describe this decision…';

  @override
  String get jadeSlip_noDecisions => 'No decisions yet';

  @override
  String jadeSlip_decisionItems(int count) {
    return '$count items';
  }

  @override
  String get jadeSlip_inputs => 'Inputs';

  @override
  String get jadeSlip_noInputs => 'No inputs';

  @override
  String jadeSlip_inputVersion(int version) {
    return 'v$version';
  }

  @override
  String jadeSlip_inputFrom(String id) {
    return 'From $id';
  }

  @override
  String get jadeSlip_deliverables => 'Deliverables';

  @override
  String get jadeSlip_noDeliverables => 'No deliverables';

  @override
  String get jadeSlip_deliverableDoc => 'Doc';

  @override
  String get jadeSlip_deliverableCode => 'Code';

  @override
  String get jadeSlip_deliverableArtifact => 'Artifact';

  @override
  String get jadeSlip_deliverableOther => 'Other';

  @override
  String get jadeSlip_deliverableRequired => 'Required';

  @override
  String get jadeSlip_handoffs => 'Handoffs';

  @override
  String jadeSlip_handoffCount(int count) {
    return '$count handoffs';
  }

  @override
  String get jadeSlip_noHandoffs => 'No handoffs';

  @override
  String get jadeSlip_wakePending => 'Wake pending';

  @override
  String get jadeSlip_wakeSent => 'Wake sent';

  @override
  String get jadeSlip_wakeFailed => 'Wake failed';

  @override
  String get jadeSlip_wakeSkipped => 'Wake skipped';

  @override
  String get jadeSlip_wakeNone => 'No wake record';

  @override
  String get jadeSlip_unknownActor => 'Unknown actor';

  @override
  String jadeSlip_handoffNote(String note) {
    return 'Note: $note';
  }

  @override
  String jadeSlip_handoffItem(String item) {
    return 'Item: $item';
  }

  @override
  String get jadeSlip_openHandoffSession => 'Open handoff session';

  @override
  String jadeSlip_eventEvidence(String name) {
    return 'Attached evidence $name';
  }

  @override
  String get jadeSlip_noEvents => 'No activity';

  @override
  String jadeSlip_rev(int rev) {
    return 'r$rev';
  }

  @override
  String jadeSlip_contractVersion(int version) {
    return 'Contract v$version';
  }

  @override
  String get jadeSlip_submissionContractUnknown =>
      'Contract version not recorded';

  @override
  String get jadeSlip_sheProxyPending => 'She proxy (needs confirmation)';

  @override
  String get jadeSlip_reviewSection => 'Review';

  @override
  String jadeSlip_reviewCount(int count) {
    return '$count awaiting review';
  }

  @override
  String get jadeSlip_reviewAccept => 'Accept';

  @override
  String get jadeSlip_reviewReturn => 'Return for changes';

  @override
  String jadeSlip_reviewPendingAcceptance(String text) {
    return 'Acceptance pending: $text';
  }

  @override
  String jadeSlip_reviewSheProxy(String text) {
    return 'She-proxy item: $text';
  }

  @override
  String get jadeSlip_confirmAcceptance => 'Confirm acceptance criteria';

  @override
  String get jadeSlip_acceptancePending =>
      'Acceptance criteria needs confirmation';

  @override
  String get jadeSlip_currentConclusion => 'Current conclusion';

  @override
  String get jadeSlip_addConclusion => '+ Add current conclusion';

  @override
  String get jadeSlip_conclusionTitle => 'Edit current conclusion';

  @override
  String get jadeSlip_conclusionHint => 'Describe the current conclusion…';

  @override
  String jadeSlip_conclusionMeta(String by, String stamp) {
    return '$by · $stamp';
  }

  @override
  String jadeSlip_conclusionEvidence(int count) {
    return '$count evidence refs';
  }

  @override
  String jadeSlip_expiredContract(int oldVersion, int currentVersion) {
    return 'Submitted against contract v$oldVersion; current contract v$currentVersion';
  }

  @override
  String get jadeSlip_acceptanceCriteria => 'Acceptance criteria';

  @override
  String get jadeSlip_submissionSummary => 'Submission';

  @override
  String jadeSlip_submissionLine(int rev, String summary) {
    return 'r$rev: $summary';
  }

  @override
  String jadeSlip_verifyLine(String value) {
    return 'Verify: $value';
  }

  @override
  String jadeSlip_changedLine(String value) {
    return 'Changed: $value';
  }

  @override
  String jadeSlip_codeLine(String value) {
    return 'Code: $value';
  }

  @override
  String jadeSlip_gapsLine(String value) {
    return 'Gaps: $value';
  }

  @override
  String jadeSlip_acceptanceCriteriaLine(String value) {
    return 'Acceptance: $value';
  }

  @override
  String get jadeSlip_acceptanceUnconfirmed => ' (unconfirmed)';

  @override
  String jadeSlip_cancelledReason(String reason) {
    return 'Cancelled: $reason';
  }

  @override
  String jadeSlip_gapLine(String gap) {
    return 'Gap: $gap';
  }

  @override
  String get jadeSlip_childShort => 'Child';

  @override
  String get jadeSlip_gapToChild => 'Create child slip';

  @override
  String get jadeSlip_submissionEvidence => 'Evidence';

  @override
  String get jadeSlip_noSubmission => 'No submission snapshot';

  @override
  String get jadeSlip_revTabs => 'Submission history';

  @override
  String get jadeSlip_cancelItem => 'Cancel item (with reason)';

  @override
  String get jadeSlip_cancelItemTitle => 'Cancel item';

  @override
  String get jadeSlip_cancelItemHint => 'Reason for cancelling…';

  @override
  String jadeSlip_commentItems(int count) {
    return '$count items';
  }

  @override
  String jadeSlip_returnReason(String reason) {
    return 'Returned: $reason';
  }

  @override
  String get quickCreateIntentStep => 'Describe intent';

  @override
  String get quickCreateConfirmStep => 'Confirm & launch';

  @override
  String get quickCreateIntentHint =>
      'What do you want to do, and any requirements…';

  @override
  String get quickCreateAiDraft => 'Draft with AI';

  @override
  String get quickCreateBlankSlip => 'Create blank slip';

  @override
  String get quickCreateBlankForm => 'Open blank form';

  @override
  String get quickCreatePickFromPouch => 'Pick from pouch';

  @override
  String get quickCreateAttachmentCount => 'Attachments';

  @override
  String get quickCreateSkipDraft => 'Skip drafting';

  @override
  String get quickCreateDegradedNotice =>
      'Host returned no draft; used local rules';

  @override
  String get quickCreateEmptyIntent => 'Write what you want to do first';

  @override
  String get quickCreateCreateAndDispatch => 'Create & dispatch';

  @override
  String get quickCreateSaveDraftOnly => 'Save draft only';

  @override
  String get quickCreateTitleLabel => 'Title';

  @override
  String get quickCreateGoalLabel => 'Goal';

  @override
  String get quickCreateConstraintsLabel => 'Constraints';

  @override
  String get quickCreateDoneWhenLabel => 'Done when';

  @override
  String get quickCreateChecklistLabel => 'Checklist';

  @override
  String get quickCreateDeliverablesLabel => 'Deliverables';

  @override
  String get quickCreateExecutorLabel => 'Suggested executor';

  @override
  String get quickCreateNone => 'Not specified';

  @override
  String get quickCreateEditDialogTitle => 'Quick edit';

  @override
  String get quickCreateEditDialogHint => 'Edit and save';

  @override
  String get quickCreateSave => 'Save';

  @override
  String get quickCreateCancel => 'Cancel';

  @override
  String get quickCreateBack => 'Back';

  @override
  String get quickCreateErrorPrefix => 'Create failed';

  @override
  String get quickCreateConvertToSlip => 'Convert to slip';

  @override
  String get quickCreateConvertDiscussion => 'Convert discussion to slip';

  @override
  String get chat_saveAsInstruction => 'Save message as instruction';

  @override
  String get quickCreateReviewFilter => 'Needs review';

  @override
  String get quickCreateAgentFilter => 'Assignee';

  @override
  String get quickCreateAgentFilterAll => 'All agents';

  @override
  String get quickCreateAgentFilterUnassigned => 'Unassigned';

  @override
  String get quickCreateBadgeReview => 'Needs review';

  @override
  String get quickCreateBadgeBlocked => 'Blocked';

  @override
  String get quickCreateBadgeGaps => 'Has gaps';

  @override
  String get quickCreateChangeSession => 'Change session';

  @override
  String get quickCreateSessionReuse => 'Session: reuse existing';

  @override
  String get quickCreateSessionFresh => 'Session: new task session';

  @override
  String get quickCreateDraftSaved => 'Draft saved';

  @override
  String get quickCreateNewSlipTitle => 'New slip';

  @override
  String get quickCreateDiscussionPrefix => 'Discussion: ';

  @override
  String get quickCreateAttachmentsPrefix => 'Attachments: ';

  @override
  String get quickCreateDegradedSuffix => ' (offline)';

  @override
  String get chat_minimapMe => 'Me';

  @override
  String get chat_minimapImage => '[Image]';

  @override
  String chat_minimapImageCount(String count) {
    return '[Images ×$count]';
  }

  @override
  String chat_minimapFile(String fileName) {
    return '[File] $fileName';
  }

  @override
  String get chat_minimapVoice => '[Voice]';

  @override
  String get chat_minimapPermissionRecord => '[Permission record]';

  @override
  String get chat_minimapSystemMessage => '[System message]';

  @override
  String get chat_minimapWaitingAnswer => '[Waiting for answer]';

  @override
  String get chat_minimapWaitingConfirmation => '[Waiting for confirmation]';

  @override
  String get chat_minimapLoadOlder => 'Click to load older messages';

  @override
  String get chat_minimapLoadingOlder => 'Loading older messages…';

  @override
  String chat_minimapRepliesCount(String count) {
    return '$count replies';
  }

  @override
  String chat_minimapCharCount(String count) {
    return '${count}k chars';
  }
}
