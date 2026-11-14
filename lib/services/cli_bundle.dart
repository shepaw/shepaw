import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import 'cli_host.dart';
import 'cli_language.dart';
import 'logger_service.dart';

/// 包里的 CLI 相对已安装的那份，该怎么处理。
///
/// [failed] 用于「决定要装/替换，但替换失败并已回滚」或「二进制已换但 Hub 未
/// 启动」：不能再用 `upgrade`/`install` 谎报成功（评审 R4 #14、F9）。
enum BundledCliAction { absent, install, upgrade, keep, failed }

class CliBundleResult {
  const CliBundleResult({
    required this.action,
    this.binary,
    this.warning,
  });

  final BundledCliAction action;

  /// 同步之后 `~/.shepaw/bin`（Windows 为 `%LOCALAPPDATA%\Shepaw\bin`）里的文件。
  /// [isFailed] 为真时调用方不应把它当成可用二进制继续 detect / start（评审 F5）。
  final String? binary;

  final String? warning;

  bool get isFailed => action == BundledCliAction.failed;
}

/// [planBundledCliDetailed] 的结果：动作 + 给用户的告警。
class BundledCliPlan {
  const BundledCliPlan(this.action, {this.warning});

  final BundledCliAction action;
  final String? warning;
}

const cliPathMarker = '# shepaw-cli';

/// 跨进程更新锁：与 Rust 侧同路径 `~/.shepaw/bin/.update.lock`。
///
/// 两端都用 OS advisory 独占锁（Rust `std::fs::File::lock()`，Dart
/// `RandomAccessFile.lock(FileLock.exclusive)` + 有界退避）。锁文件创建后
/// **不删除**，文件内容只写 owner/pid/时间戳用于诊断；互斥完全由 OS 锁保证，
/// 不存在「按 mtime 判定陈旧并删掉仍被持有的锁」（评审 R4 #5、F2）。
const String cliUpdateLockName = '.update.lock';
const String cliArchMarkerName = '.cli_arch.json';

/// OS 锁获取的有界等待上限：Rust 慢网下载持锁时 App 启动不会永久卡 splash（F2）。
const Duration cliUpdateLockMaxWait = Duration(seconds: 3);
const Duration cliUpdateLockRetryInterval = Duration(milliseconds: 100);

/// 单次版本探测命令超时：缩短持锁期（评审 F2）。`version --json` 成功时会
/// 短路掉 `--version` 探测，通常每个二进制只跑一条命令。
const Duration cliVersionProbeTimeout = Duration(seconds: 3);

/// 双方统一的替换临时/备份文件名：**固定前缀 `shepaw.`**，即
/// `shepaw.<pid>.<rand>.{tmp,prev,failed}`。
///
/// 不能取 `p.basename(dest.path)`：Windows 上那会是 `shepaw.exe`，而 Rust 侧
/// `backup_file_name()` 固定用 `shepaw.`（评审第三轮新发现 1）。两端前缀不同会导致
/// 互相认不出对方的崩溃残留，进而 target 缺失时 `plan=install` 用内置旧包降级。
String cliBackupName(int processId, int random, String extension) =>
    'shepaw.$processId.${random.toRadixString(16)}.$extension';

/// 严格匹配 Rust `is_update_backup`：`shepaw.<digits>.<hex>.{tmp,prev,failed}`。
/// 不接受前导点（Rust 明确不碰旧版隐藏 `.shepaw.*`），不接受 `shepaw.exe.` 前缀。
bool isCliBackupName(String name) => RegExp(
      r'^shepaw\.\d+\.[0-9a-fA-F]+\.(tmp|prev|failed)$',
    ).hasMatch(name);

/// 包内 CLI 与已安装 CLI 的处置计划。
///
/// 目标：App 内置 CLI **绝不覆盖用户 `shepaw update` 手动装上的更新版二进制**。
/// - 常规路径：版本为主序（不降级、不被不透明 build_id 盖过），构建摘要只在
///   「同版本」时区分不同 build（评审 R4 #12、契约 C4）；读不到/无法比较一律 keep。
/// - universal 恢复路径（评审 R4 #4/#13、F1）：架构损坏的证据是「已安装单架构 +
///   内置 universal」。版本可读时先比较，仅内置 ≥ 已安装才恢复；版本读不到时
///   绝不一律当成「二进制坏」，只有 `bundledVersion` 已知且 `previouslyUniversal`
///   为真才允许恢复，否则保守 keep（避免降级用户手动装的新版 CLI）。
BundledCliPlan planBundledCliDetailed({
  required bool bundleExists,
  required String? bundledVersion,
  required bool installedExists,
  required String? installedVersion,
  String? installedBuildId,
  String? bundledBuildId,
  bool installedArchIsSingle = false,
  bool bundledIsUniversal = false,
  bool previouslyUniversal = false,
}) {
  if (!bundleExists) return const BundledCliPlan(BundledCliAction.absent);
  if (!installedExists) return const BundledCliPlan(BundledCliAction.install);

  // 架构恢复分支必须在「installedVersion == null 早退」之前（评审 R4 #13）。
  if (installedArchIsSingle && bundledIsUniversal) {
    return _planUniversalRecovery(
      bundledVersion: bundledVersion,
      installedVersion: installedVersion,
      installedBuildId: installedBuildId,
      bundledBuildId: bundledBuildId,
      previouslyUniversal: previouslyUniversal,
    );
  }

  // 常规路径：版本为主序；绝不降级，绝不让不可排序的身份串盖过版本结论。
  if (installedVersion == null) {
    return const BundledCliPlan(
      BundledCliAction.keep,
      warning: '读不到已安装 CLI 的版本，无法判断新旧，保守 keep 以免降级',
    );
  }
  if (bundledVersion == null) {
    return const BundledCliPlan(
      BundledCliAction.keep,
      warning: '读不到内置 CLI 的版本，无法判断新旧，保守 keep',
    );
  }
  final versionsParsed = _parseCliVersion(bundledVersion) != null &&
      _parseCliVersion(installedVersion) != null;
  if (!versionsParsed) {
    return const BundledCliPlan(
      BundledCliAction.keep,
      warning: 'CLI 版本无法解析，无法判断新旧，保守 keep',
    );
  }
  final versionCmp = compareCliVersions(bundledVersion, installedVersion);
  if (versionCmp > 0) {
    // 新版本：压过任何 build_id（含不可排序的 sha），确定性升级。
    return const BundledCliPlan(BundledCliAction.upgrade);
  }
  if (versionCmp < 0) {
    // 旧版本：绝不降级用户手动更新装上的更新版 CLI。
    return const BundledCliPlan(BundledCliAction.keep);
  }

  // 版本相同：靠构建摘要区分不同 build（契约 C4 三态）。
  final buildCmp = (bundledBuildId == null || installedBuildId == null)
      ? null
      : compareBuildIds(bundledBuildId, installedBuildId);
  if (buildCmp == null) {
    return const BundledCliPlan(
      BundledCliAction.keep,
      warning: '构建摘要不可得或为不可比身份串，无法判断新旧，保守 keep',
    );
  }
  return buildCmp > 0
      ? const BundledCliPlan(BundledCliAction.upgrade)
      : const BundledCliPlan(BundledCliAction.keep);
}

/// universal 架构恢复：先比较、再决定是否恢复，绝不降级用户手动更新的 CLI。
BundledCliPlan _planUniversalRecovery({
  required String? bundledVersion,
  required String? installedVersion,
  required String? installedBuildId,
  required String? bundledBuildId,
  required bool previouslyUniversal,
}) {
  if (installedVersion == null) {
    // 评审 F1：读不到版本 ≠ 二进制坏。chmod 644 / quarantine / 探测超时 /
    // 权限拒绝都可能让用户手动装的新版单架构 CLI 读不到版本；只有「内置版本
    // 已知」+「历史记录过 universal」才允许恢复，否则一律保守 keep，绝不降级。
    if (bundledVersion != null && previouslyUniversal) {
      return const BundledCliPlan(
        BundledCliAction.upgrade,
        warning: '已安装 CLI 版本读不到，但有历史 universal 记录且内置版本已知，恢复内置 universal 二进制',
      );
    }
    return const BundledCliPlan(
      BundledCliAction.keep,
      warning: '读不到已安装 CLI 版本且无充分证据，无法判断新旧，保守 keep 以免降级用户手动更新的二进制',
    );
  }
  if (bundledVersion == null) {
    return const BundledCliPlan(
      BundledCliAction.keep,
      warning: '读不到内置 CLI 的版本，无法判断新旧，保守 keep',
    );
  }
  final freshness = compareBundledFreshness(
    bundledVersion: bundledVersion,
    installedVersion: installedVersion,
    bundledBuildId: bundledBuildId,
    installedBuildId: installedBuildId,
  );
  if (freshness == null || freshness < 0) {
    // 契约 C4：不同 sha / 单侧缺摘要返回 null，绝不谎报「内置更旧」。
    return const BundledCliPlan(
      BundledCliAction.keep,
      warning: '无法判断内置 CLI 新于已安装版本，保守 keep，跳过 universal 恢复以免降级',
    );
  }
  // freshness >= 0：内置不旧于已安装，恢复 universal 不会降级。
  return const BundledCliPlan(
    BundledCliAction.upgrade,
    warning: '检测到单架构 CLI 覆盖了 universal 二进制，内置包不旧于已安装版本，恢复内置 universal 包',
  );
}

/// 内置包相对已安装 CLI 的新旧：>0 更新、0 持平、<0 更旧、null 无法判断。
///
/// 版本是唯一可靠主序：版本不同直接按版本比（确定性，绝不被不透明 build_id
/// 盖过）。版本相同才用构建摘要区分「同版本不同 build」；摘要为 sha / 单侧
/// 缺失时返回 null（契约 C4），调用方据此「无法判断新旧，保守 keep」。
int? compareBundledFreshness({
  required String? bundledVersion,
  required String? installedVersion,
  String? bundledBuildId,
  String? installedBuildId,
}) {
  if (bundledVersion == null || installedVersion == null) return null;
  if (_parseCliVersion(bundledVersion) == null ||
      _parseCliVersion(installedVersion) == null) {
    return null;
  }
  final versionCmp = compareCliVersions(bundledVersion, installedVersion);
  if (versionCmp != 0) return versionCmp;
  if (bundledBuildId == null || installedBuildId == null) return null;
  return compareBuildIds(bundledBuildId, installedBuildId);
}

/// 把「计划动作 + 实际替换结果」折算成对外返回的动作。
///
/// 替换失败（已回滚/未装成）或替换成功但 Hub 未启动时绝不返回
/// `upgrade`/`install` 谎报成功，而是返回结构化的 [BundledCliAction.failed]
/// （评审 R4 #14、F9）。
BundledCliAction resolveSyncAction({
  required BundledCliAction planned,
  required bool replacementAttempted,
  required bool replacementSucceeded,
  bool restartFailed = false,
}) {
  if (!replacementAttempted) return planned;
  if (!replacementSucceeded || restartFailed) return BundledCliAction.failed;
  return planned;
}

/// 是否把「已安装单架构 + 内置 universal」判定为需要恢复的覆盖/损坏。
/// 只依据架构证据；版本比较留给 [planBundledCliDetailed]（负责「不降级」）。
/// 跑不起来（读不到版本）的单架构二进制无论历史标记如何都要尝试修复，
/// 否则首次修复失败留下的 `single/unknown` 标记会让它永远修不回来（R4 #13/F6）。
bool isSingleArchOverride({
  required bool? installedUniversal,
  required bool bundledUniversal,
  required bool previouslyUniversal,
  required bool hasArchMarker,
  required bool installedVersionReadable,
}) {
  if (installedUniversal != false || !bundledUniversal) return false;
  if (!installedVersionReadable) return true;
  return previouslyUniversal || !hasArchMarker;
}

/// 兼容旧调用点 / 旧测试的便捷入口。
BundledCliAction planBundledCli({
  required bool bundleExists,
  required String? bundledVersion,
  required bool installedExists,
  required String? installedVersion,
  String? installedBuildId,
  String? bundledBuildId,
  bool installedArchIsSingle = false,
  bool bundledIsUniversal = false,
}) =>
    planBundledCliDetailed(
      bundleExists: bundleExists,
      bundledVersion: bundledVersion,
      installedExists: installedExists,
      installedVersion: installedVersion,
      installedBuildId: installedBuildId,
      bundledBuildId: bundledBuildId,
      installedArchIsSingle: installedArchIsSingle,
      bundledIsUniversal: bundledIsUniversal,
    ).action;

/// 不透明构建身份串比较（契约 C4），三态：
/// - 相等 → 0（同一构建）；
/// - 双方都是纯十进制数字串 → 按整数比较（支持将来 CI 注入单调
///   `SHEPAW_BUILD_ID`）；
/// - 其余（sha、单侧为 null）→ **null = 无法判断**，绝不返回 -1 把不同 sha
///   谎报成「内置更旧」。
int? compareBuildIds(String a, String b) {
  final left = a.trim();
  final right = b.trim();
  if (left == right) return 0;
  if (!_isPlainDecimal(left) || !_isPlainDecimal(right)) return null;
  final ln = _stripLeadingZeros(left);
  final rn = _stripLeadingZeros(right);
  if (ln.length != rn.length) return ln.length > rn.length ? 1 : -1;
  final cmp = ln.compareTo(rn);
  return cmp == 0 ? 0 : (cmp > 0 ? 1 : -1);
}

bool _isPlainDecimal(String s) =>
    s.isNotEmpty && RegExp(r'^\d+$').hasMatch(s);

String _stripLeadingZeros(String s) {
  final stripped = s.replaceFirst(RegExp(r'^0+'), '');
  return stripped.isEmpty ? '0' : stripped;
}

/// `shepaw version` 的第一行，例如 `shepaw 0.1.0`。
String? parseCliVersion(String stdout) {
  final match =
      RegExp(r'shepaw\s+v?(\d+\S*)', caseSensitive: false).firstMatch(stdout);
  if (match != null) return match.group(1);
  for (final line in stdout.split(RegExp(r'\r?\n'))) {
    final token = line.trim();
    if (RegExp(r'^v?\d').hasMatch(token)) {
      return token.startsWith('v') || token.startsWith('V')
          ? token.substring(1)
          : token;
    }
  }
  return null;
}

/// 负数表示 [a] 比 [b] 旧。解析不了的版本比解析得了的旧。
int compareCliVersions(String a, String b) {
  final pa = _parseCliVersion(a);
  final pb = _parseCliVersion(b);
  if (pa == null && pb == null) return 0;
  if (pa == null) return -1;
  if (pb == null) return 1;
  for (var i = 0; i < 3; i++) {
    final diff = pa.parts[i].compareTo(pb.parts[i]);
    if (diff != 0) return diff;
  }
  if (pa.pre == null && pb.pre == null) return 0;
  if (pa.pre == null) return 1;
  if (pb.pre == null) return -1;
  return pa.pre!.compareTo(pb.pre!);
}

class _ParsedCliVersion {
  const _ParsedCliVersion(this.parts, this.pre);

  final List<int> parts;
  final String? pre;
}

_ParsedCliVersion? _parseCliVersion(String raw) {
  var text = raw.trim();
  if (text.startsWith('v') || text.startsWith('V')) text = text.substring(1);
  final match = RegExp(
    r'^(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?$',
  ).firstMatch(text);
  if (match == null) return null;
  return _ParsedCliVersion(
    [
      int.parse(match.group(1)!),
      int.parse(match.group(2) ?? '0'),
      int.parse(match.group(3) ?? '0'),
    ],
    match.group(4),
  );
}

/// macOS：`ShePaw.app/Contents/Resources/shepaw`。
/// Windows / Linux：可执行文件旁边的 `cli/shepaw`（Windows 加 `.exe`）。
String? bundledCliCandidate(
  String executable, {
  required String operatingSystem,
}) {
  final windows = operatingSystem == 'windows';
  final ctx = p.Context(style: windows ? p.Style.windows : p.Style.posix);
  if (operatingSystem == 'macos') {
    final contents = ctx.dirname(ctx.dirname(executable));
    return ctx.join(contents, 'Resources', 'shepaw');
  }
  if (operatingSystem == 'windows') {
    return ctx.join(ctx.dirname(executable), 'cli', 'shepaw.exe');
  }
  if (operatingSystem == 'linux') {
    return ctx.join(ctx.dirname(executable), 'cli', 'shepaw');
  }
  return null;
}

String shellRcPath({
  required String home,
  required String shell,
  bool macos = true,
}) {
  final base = p.basename(shell);
  switch (base) {
    case 'fish':
      return p.join(home, '.config', 'fish', 'config.fish');
    case 'bash':
      return p.join(home, '.bashrc');
    case 'zsh':
      return p.join(home, '.zshrc');
    default:
      return p.join(home, macos ? '.zshrc' : '.bashrc');
  }
}

String shellPathBlock(String shell) {
  if (p.basename(shell) == 'fish') {
    return '$cliPathMarker\nfish_add_path --prepend \$HOME/.shepaw/bin\n';
  }
  return '$cliPathMarker\nexport PATH="\$HOME/.shepaw/bin:\$PATH"\n';
}

/// 已经有 [cliPathMarker] 就原样返回。
String ensureShellRc(String contents, String block) {
  if (contents.contains(cliPathMarker)) return contents;
  final trimmed = contents.trimRight();
  if (trimmed.isEmpty) return block;
  return '$trimmed\n\n$block';
}

bool windowsUserPathContains(String? userPath, String binDir) {
  if (userPath == null || userPath.isEmpty) return false;
  final needle = binDir.replaceAll('/', '\\').toLowerCase();
  return userPath.split(';').any(
        (part) => part.trim().toLowerCase() == needle,
      );
}

String windowsUserPathWithBin(String? userPath, String binDir) {
  if (windowsUserPathContains(userPath, binDir)) {
    return userPath ?? binDir;
  }
  if (userPath == null || userPath.trim().isEmpty) return binDir;
  return '$binDir;${userPath.trim()}';
}

/// `shepaw version --json` 得到的构建摘要 / 架构信息；读不到就是 null。
class CliBuildInfo {
  const CliBuildInfo({this.buildId, this.version, this.arch, this.universal});

  final String? buildId;
  final String? version;
  final String? arch;
  final bool? universal;
}

/// 解析 `shepaw version --json` 的单行 JSON（跨端契约固定四字段：
/// `version` / `build_id` / `arch` 均为非空 string，`universal` 为 bool）。
/// 任一字段缺失 / 类型不符 / 空串 → 返回 null，调用方降级到原有 `--version`
/// 路径，绝不把「读不到版本」当成可盲目升级（评审 R4 #12、F8）。
CliBuildInfo? parseCliBuildInfo(String stdout) {
  try {
    final text = stdout.trim();
    if (text.isEmpty) return null;
    final decoded = jsonDecode(text);
    if (decoded is! Map) return null;
    final version = decoded['version'];
    final buildId = decoded['build_id'];
    final arch = decoded['arch'];
    final universal = decoded['universal'];
    if (version is! String || version.trim().isEmpty) return null;
    if (buildId is! String || buildId.trim().isEmpty) return null;
    if (arch is! String || arch.trim().isEmpty) return null;
    if (universal is! bool) return null;
    return CliBuildInfo(
      version: parseCliVersion(version) ?? version.trim(),
      buildId: buildId.trim(),
      arch: arch.trim(),
      universal: universal,
    );
  } catch (_) {
    return null;
  }
}

/// 一次替换产生的临时文件 / 备份文件。
class ReplacedPaths {
  ReplacedPaths({required this.tmp, required this.previous});

  final File tmp;
  final File previous;
  bool movedPrevious = false;
}

/// [CliBundle.syncWith] 的全部外部交互端口。生产由 [CliBundle.sync] 组装；
/// 单测注入替身以真实驱动失败 / 回滚 / 重启 / 锁超时路径（评审 F5）。
class CliBundlePorts {
  const CliBundlePorts({
    required this.readBuildInfo,
    required this.readVersion,
    required this.isUniversalBinary,
    required this.repairInstalled,
    required this.detect,
    required this.stop,
    required this.waitStopped,
    required this.start,
    required this.replace,
    required this.ensureOnPath,
    required this.acquireLock,
  });

  final Future<CliBuildInfo?> Function(String binary) readBuildInfo;
  final Future<String?> Function(String binary) readVersion;
  final Future<bool?> Function(String path) isUniversalBinary;
  final Future<bool> Function(String path) repairInstalled;
  final Future<CliHostEndpoint?> Function() detect;
  final Future<void> Function(String binary) stop;
  final Future<void> Function() waitStopped;
  final Future<void> Function(String binary) start;
  final Future<void> Function(
    File source,
    File dest,
    void Function(ReplacedPaths paths) onCreated,
  ) replace;
  final Future<String?> Function(String binDir) ensureOnPath;
  final Future<CliUpdateLock?> Function(Directory binDir) acquireLock;
}

/// 桌面端把安装包里的 `shepaw` 同步到固定目录，并保证终端能找到它。
///
/// 没选过主机位置时只放下二进制，不在这里启动 Hub。已在跑的 Hub 只有被升级时才重启。
/// 与 Rust 自更新共用 `~/.shepaw/bin/.update.lock`；stop 之后无论成功失败都重启或回滚。
class CliBundle {
  /// 进程内互斥队列。Dart `RandomAccessFile.lock` 在 macOS/Linux 底层是 fcntl
  /// 记录锁（进程级），**同一进程的两个 fd 不互相排斥**；跨进程靠
  /// `.update.lock` 的 OS 锁，同一 isolate 内并发的 sync() 必须在这里串行，
  /// 否则两次替换/恢复会交错读同一份残留并互相覆盖。
  static Future<void> _syncGate = Future.value();
  static bool _syncRunning = false;

  static Future<CliBundleResult> _runSerialized(
    Future<CliBundleResult> Function() body,
  ) {
    // 重入（例如某个 CliHost 端口回调里再次调 sync()）会让外层 body 等内层、
    // 内层等外层的 gate，直接死锁。生产端口目前无回环，但必须显式拒绝。
    if (_syncRunning) {
      return Future.error(StateError(
          'CliBundle.sync 不可重入（同一次同步过程中再次触发）'));
    }
    final previous = _syncGate;
    final next = Completer<void>();
    _syncGate = next.future;
    return previous.then((_) async {
      _syncRunning = true;
      try {
        return await body();
      } finally {
        _syncRunning = false;
        if (!next.isCompleted) next.complete();
      }
    });
  }

  static Future<CliBundleResult> sync() async {
    if (!CliHost.localCliSupported) {
      return const CliBundleResult(action: BundledCliAction.absent);
    }
    final bundledPath = bundledCliCandidate(
      Platform.resolvedExecutable,
      operatingSystem: Platform.operatingSystem,
    );
    if (bundledPath == null || !File(bundledPath).existsSync()) {
      return const CliBundleResult(action: BundledCliAction.absent);
    }
    final installedPath = CliHost.installedBinaryFromEnv(
      Platform.environment,
      windows: Platform.isWindows,
    );
    if (installedPath == null) {
      throw StateError('没有找到 CLI 安装目录');
    }
    return syncWith(
      bundledPath: bundledPath,
      installedPath: installedPath,
      ports: CliBundlePorts(
        readBuildInfo: _readBuildInfo,
        readVersion: _readVersion,
        isUniversalBinary: _isUniversalBinary,
        repairInstalled: _repairInstalledRunnable,
        detect: CliHost.detect,
        stop: _stop,
        waitStopped: _waitStopped,
        start: CliHost.start,
        replace: _replaceExecutable,
        ensureOnPath: _ensureOnPath,
        acquireLock: (dir) => CliUpdateLock.acquire(dir),
      ),
    );
  }

  /// 用显式路径 + 端口运行完整同步：获取锁 → 清理/恢复 → 探测 → 决策 →
  /// 替换/回滚/重启 → 结果。供单测注入端口驱动真实失败路径（评审 F5）。
  /// 全程在 [_runSerialized] 队列里串行，避免同 isolate 内两次 sync 交错。
  static Future<CliBundleResult> syncWith({
    required String bundledPath,
    required String installedPath,
    required CliBundlePorts ports,
  }) =>
      _runSerialized(() => _syncWithBody(
            bundledPath: bundledPath,
            installedPath: installedPath,
            ports: ports,
          ));

  static Future<CliBundleResult> _syncWithBody({
    required String bundledPath,
    required String installedPath,
    required CliBundlePorts ports,
  }) async {
    final bundledFile = File(bundledPath);
    if (!bundledFile.existsSync()) {
      return const CliBundleResult(action: BundledCliAction.absent);
    }
    final binDir = Directory(p.dirname(installedPath));
    final installedFile = File(installedPath);

    // 评审 F2：内置包在 App bundle 内不可变，探测移出持锁区（无 TOCTOU 风险）。
    final bundledBuild = await ports.readBuildInfo(bundledPath);
    String? bundledVersion = bundledBuild?.version;
    bundledVersion ??= await ports.readVersion(bundledPath);
    bool? bundledUniversalProbe = bundledBuild?.universal;
    bundledUniversalProbe ??= await ports.isUniversalBinary(bundledPath);
    final bundledUniversal = bundledUniversalProbe ?? false;

    // 评审 F2：非阻塞 OS 独占锁 + 有界退避，Rust 慢网下载持锁时启动不卡死。
    final lock = await ports.acquireLock(binDir);
    if (lock == null) {
      return CliBundleResult(
        action: BundledCliAction.keep,
        binary: installedPath,
        warning: '另一个进程持有 $cliUpdateLockName（等待超时），跳过本次 CLI 同步',
      );
    }

    final warnings = <String>[];
    var effectiveAction = BundledCliAction.keep;
    String? installedVersion;
    try {
      // 评审 F3/C3（对齐 Rust cleanup_stale_backups）：持锁 ⇒ 无其它存活更新者，
      // target 缺失时按 mtime 取最新 .prev rename 回 target 并 chmod 755，
      // 再继续决策，避免 target 缺失 → plan=install → 用旧内置包把用户降级。
      final cleanup = await cleanupStaleCliBackups(binDir, target: installedFile);
      warnings.addAll(cleanup.warnings);

      // 已安装二进制可能被另一端替换，必须在持锁状态下探测（避免 TOCTOU）。
      CliBuildInfo? installedBuild;
      if (installedFile.existsSync()) {
        installedBuild = await ports.readBuildInfo(installedPath);
        installedVersion = installedBuild?.version;
        installedVersion ??= await ports.readVersion(installedPath);
      }

      // 评审 F1：读不到版本先尝试修复可运行性再复测，绝不把用户手动装的新版
      // 单架构 CLI 直接判成坏二进制（否则会被内置旧包降级覆盖）。
      if (installedFile.existsSync() && installedVersion == null) {
        final repaired = await ports.repairInstalled(installedPath);
        if (repaired) {
          installedBuild = await ports.readBuildInfo(installedPath);
          installedVersion = installedBuild?.version;
          installedVersion ??= await ports.readVersion(installedPath);
          if (installedVersion != null) {
            warnings.add('已修复已安装 CLI 的可运行性（chmod / 清 quarantine）并读到版本');
          }
        }
      }

      bool? installedUniversal;
      if (installedFile.existsSync()) {
        installedUniversal = installedBuild?.universal;
        installedUniversal ??= await ports.isUniversalBinary(installedPath);
      }
      final archMarker = await _readArchMarker(binDir);
      final previouslyUniversal = archMarker?['arch'] == 'universal';

      // 评审 F6：绝不在替换之前写 marker；只有替换成功才落最终 marker，否则
      // 首次恢复失败留下的标记会让 universal 再也修不回来。
      final singleArchOverride = isSingleArchOverride(
        installedUniversal: installedUniversal,
        bundledUniversal: bundledUniversal,
        previouslyUniversal: previouslyUniversal,
        hasArchMarker: archMarker != null,
        installedVersionReadable: installedVersion != null,
      );
      if (installedUniversal == false && bundledUniversal) {
        warnings.add('检测到已安装 CLI 为单架构、内置 CLI 为 universal');
      }

      final plan = planBundledCliDetailed(
        bundleExists: true,
        bundledVersion: bundledVersion,
        installedExists: installedFile.existsSync(),
        installedVersion: installedVersion,
        installedBuildId: installedBuild?.buildId,
        bundledBuildId: bundledBuild?.buildId,
        installedArchIsSingle: singleArchOverride,
        bundledIsUniversal: bundledUniversal,
        previouslyUniversal: previouslyUniversal,
      );
      if (plan.warning != null) warnings.add(plan.warning!);

      var replacementAttempted = false;
      var replaceSucceeded = false;
      var restartFailed = false;
      if (plan.action == BundledCliAction.install ||
          plan.action == BundledCliAction.upgrade) {
        replacementAttempted = true;
        final running = await ports.detect();
        final replacingRunning = plan.action == BundledCliAction.upgrade &&
            running != null &&
            _sameBinary(running.binary, installedPath);
        var stopped = false;
        var keepBackup = false;
        ReplacedPaths? replaced;
        try {
          if (replacingRunning) {
            await ports.stop(installedPath);
            stopped = true;
            await ports.waitStopped();
          }
          // 替换顺序（跨端契约）：停服务 → 写临时 → 校验 → 原子 rename → 重启。
          await ports.replace(
            bundledFile,
            installedFile,
            (paths) => replaced = paths,
          );
          replaceSucceeded = true;
        } catch (error) {
          // 评审 F4：rollback 返回 bool，只有成功才写「已回滚」；失败时保留
          // previous/tmp，finally 不再删掉唯一备份（避免新旧二进制全丢）。
          final rolledBack = await _rollback(replaced, installedFile);
          keepBackup = !rolledBack;
          warnings.add(rolledBack
              ? '替换 CLI 失败，已回滚（原二进制仍可用）: $error'
              : '替换 CLI 失败且回滚失败，已保留残留文件供人工恢复: $error');
          LoggerService().warning('CLI bundle replace failed: $error',
              tag: 'CliBundle');
        } finally {
          if (stopped) {
            try {
              await ports.start(installedPath);
            } catch (error) {
              restartFailed = true;
              warnings.add('替换后重启 Hub 失败: $error');
            }
          }
          // 评审 F4：回滚失败时保留 previous/tmp，绝不删掉唯一备份。
          await _cleanupReplaced(replaced, keepAll: keepBackup);
        }
        if (replaceSucceeded) {
          // 评审 F6：只有替换成功才写最终 marker。
          await _writeArchMarker(
            binDir,
            arch: bundledUniversal ? 'universal' : 'single',
            source: 'bundle',
          );
        }
      }

      // 评审 R4 #14 / F9：替换失败或「二进制已换但 Hub 未启动」都返回 failed。
      effectiveAction = resolveSyncAction(
        planned: plan.action,
        replacementAttempted: replacementAttempted,
        replacementSucceeded: replaceSucceeded,
        restartFailed: restartFailed,
      );
      if (effectiveAction == BundledCliAction.failed && replaceSucceeded) {
        warnings.add('二进制已替换成功但 Hub 未能启动，标记 failed');
      }

      LoggerService().info(
        'cli bundle ${effectiveAction.name}'
        '${bundledVersion == null ? '' : ' bundled=$bundledVersion'}'
        '${installedVersion == null ? '' : ' installed=$installedVersion'}'
        '${bundledBuild?.buildId == null ? '' : ' build=${bundledBuild!.buildId}'}'
        ' → $installedPath',
        tag: 'CliBundle',
      );
    } finally {
      await lock.release();
    }

    // 评审 F2：PATH 写入与锁无关，放到锁外，避免拉长持锁期。
    final pathWarning = await ports.ensureOnPath(binDir.path);
    if (pathWarning != null) warnings.add(pathWarning);

    return CliBundleResult(
      action: effectiveAction,
      binary: installedPath,
      warning: warnings.isEmpty ? null : warnings.join('；'),
    );
  }

  static bool _sameBinary(String a, String b) {
    try {
      return File(a).resolveSymbolicLinksSync() ==
          File(b).resolveSymbolicLinksSync();
    } catch (_) {
      return p.normalize(a) == p.normalize(b);
    }
  }

  static Future<void> _stop(String binary) async {
    final result = await Process.run(binary, shepawArgs(const ['stop']));
    if (result.exitCode != 0) {
      final detail = result.stderr.toString().trim();
      throw StateError(detail.isEmpty ? 'shepaw stop 失败' : detail);
    }
  }

  static Future<void> _waitStopped() async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (DateTime.now().isBefore(deadline)) {
      if (await CliHost.detect() == null) return;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw StateError('shepaw 还在运行，没有替换');
  }

  /// 替换顺序：写临时文件 → 校验 → 原子 rename → 由调用方重启。
  /// 临时/备份文件用双方统一命名（评审 F7/C2）：固定 `shepaw.` 前缀，
  /// 不随可执行文件名变化（Windows 上 exe 是 `shepaw.exe` 也仍用 `shepaw.`）。
  static Future<void> _replaceExecutable(
    File source,
    File dest,
    void Function(ReplacedPaths paths) onCreated,
  ) async {
    await dest.parent.create(recursive: true);
    final rand = Random().nextInt(1 << 32);
    final tmp = File(p.join(
      dest.parent.path,
      cliBackupName(pid, rand, 'tmp'),
    ));
    final previous = File(p.join(
      dest.parent.path,
      cliBackupName(pid, rand, 'prev'),
    ));
    final paths = ReplacedPaths(tmp: tmp, previous: previous);
    onCreated(paths);

    // 写临时文件 + 校验：源非空、临时文件字节数一致，校验通过才允许原子 rename。
    final bytes = await source.readAsBytes();
    if (bytes.isEmpty) {
      throw StateError('内置 CLI 为空，拒绝替换');
    }
    await tmp.writeAsBytes(bytes, flush: true);
    if (await tmp.length() != bytes.length) {
      throw StateError('临时 CLI 写入不完整，拒绝替换');
    }
    if (!Platform.isWindows) {
      final chmod = await Process.run('chmod', ['755', tmp.path]);
      if (chmod.exitCode != 0) {
        throw StateError('chmod ${tmp.path} 失败');
      }
    }
    if (dest.existsSync()) {
      Object? lastError;
      for (var attempt = 0; attempt < 10; attempt++) {
        try {
          await dest.rename(previous.path);
          lastError = null;
          break;
        } catch (error) {
          lastError = error;
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
      if (lastError != null) {
        throw StateError('替换 CLI 失败: $lastError');
      }
      paths.movedPrevious = true;
    }
    await tmp.rename(dest.path);
    if (Platform.isMacOS) {
      await Process.run('xattr', ['-d', 'com.apple.quarantine', dest.path]);
    }
  }

  /// 评审 F1：读不到版本时先尝试让二进制可运行。合法 Mach-O/ELF 但缺 x 位
  /// → chmod 755；macOS 带 com.apple.quarantine → 清除。返回是否做了修复
  /// （调用方据此重新探测版本）。`file` 不认得的内容（真正文件损坏）不动。
  static Future<bool> _repairInstalledRunnable(String path) async {
    if (Platform.isWindows) return false;
    var changed = false;
    try {
      final probe = await Process.run('file', ['-b', path]);
      final text =
          probe.exitCode == 0 ? (probe.stdout as String).toLowerCase() : '';
      final validImage = text.contains('mach-o') || text.contains('elf');
      if (!validImage) return false;
      if (Platform.isMacOS) {
        final xattr =
            await Process.run('xattr', ['-d', 'com.apple.quarantine', path]);
        if (xattr.exitCode == 0) changed = true;
      }
      final stat = await File(path).stat();
      const execBits = 0x49; // 0o111：owner/group/other 的执行位
      if ((stat.mode & execBits) == 0) {
        final chmod = await Process.run('chmod', ['755', path]);
        if (chmod.exitCode == 0) changed = true;
      }
    } catch (_) {}
    return changed;
  }

  /// 评审 F4：返回「原二进制是否仍可用」。失败返回 false，调用方据此保留备份、
  /// 不谎报「已回滚」。
  static Future<bool> _rollback(ReplacedPaths? replaced, File dest) async {
    try {
      if (replaced == null || !replaced.movedPrevious) {
        return await dest.exists(); // 没把原二进制挪走，原样保留
      }
      if (!await replaced.previous.exists()) {
        return await dest.exists(); // 无备份可恢复
      }
      // 原二进制已在 previous：无论 dest 当前是旧还是刚写入的新二进制，
      // 都恢复成原二进制，避免「留下新包却把旧备份删掉」把原件弄丢。
      if (await dest.exists()) {
        await dest.delete();
      }
      await replaced.previous.rename(dest.path);
      if (!Platform.isWindows) {
        await Process.run('chmod', ['755', dest.path]);
      }
      return await dest.exists();
    } catch (error) {
      LoggerService().warning('CLI rollback failed: $error', tag: 'CliBundle');
      return false;
    }
  }

  static Future<void> _cleanupReplaced(
    ReplacedPaths? paths, {
    bool keepAll = false,
  }) async {
    if (paths == null || keepAll) return;
    for (final file in [paths.tmp, paths.previous]) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  static Future<bool?> _isUniversalBinary(String path) async {
    if (!Platform.isMacOS) return null;
    try {
      final result = await Process.run('file', [path]);
      if (result.exitCode != 0) return null;
      final text = (result.stdout as String).toLowerCase();
      if (text.contains('universal binary')) return true;
      if (text.contains('mach-o')) return false;
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>?> _readArchMarker(Directory binDir) async {
    try {
      final file = File(p.join(binDir.path, cliArchMarkerName));
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeArchMarker(
    Directory binDir, {
    required String arch,
    required String source,
  }) async {
    try {
      await binDir.create(recursive: true);
      final file = File(p.join(binDir.path, cliArchMarkerName));
      await file.writeAsString(jsonEncode({
        'arch': arch,
        'source': source,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      }));
    } catch (_) {}
  }

  static Future<String?> _ensureOnPath(String binDir) async {
    try {
      if (Platform.isWindows) {
        await _ensureWindowsPath(binDir);
      } else {
        await _ensurePosixPath();
      }
      return null;
    } catch (error) {
      return '$error';
    }
  }

  static Future<void> _ensurePosixPath() async {
    final home = CliHost.homeDirFromEnv(Platform.environment);
    if (home.isEmpty || home == '.') return;
    final shell = Platform.environment['SHELL'] ?? '';
    final rc = File(shellRcPath(
      home: home,
      shell: shell,
      macos: Platform.isMacOS,
    ));
    final current = rc.existsSync() ? await rc.readAsString() : '';
    final next = ensureShellRc(current, shellPathBlock(shell));
    if (next == current) return;
    await rc.parent.create(recursive: true);
    await rc.writeAsString(next);
  }

  static Future<void> _ensureWindowsPath(String binDir) async {
    final current = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "[Environment]::GetEnvironmentVariable('Path','User')",
      ],
    );
    if (current.exitCode != 0) {
      throw StateError('读不到用户 PATH');
    }
    final existing = current.stdout.toString().trim();
    final next = windowsUserPathWithBin(existing, binDir);
    if (next == existing) return;
    final updated = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "[Environment]::SetEnvironmentVariable('Path', \$env:SHEPAW_USER_PATH, 'User')",
      ],
      environment: {
        ...Platform.environment,
        'SHEPAW_USER_PATH': next,
      },
    );
    if (updated.exitCode != 0) {
      throw StateError('写用户 PATH 失败');
    }
  }

  static Future<String?> _readVersion(String binary) async {
    final stdout = await _runForStdout(binary, shepawArgs(const ['version']));
    return stdout == null ? null : parseCliVersion(stdout);
  }

  /// 构建摘要 / 架构从契约 `shepaw version --json`（四字段）读。
  /// 命令不存在 / 输出解析失败 → 返回 null，调用方降级到原有 `--version` 路径。
  static Future<CliBuildInfo?> _readBuildInfo(String binary) async {
    final stdout =
        await _runForStdout(binary, shepawArgs(const ['version', '--json']));
    if (stdout == null || stdout.trim().isEmpty) return null;
    return parseCliBuildInfo(stdout);
  }

  static Future<String?> _runForStdout(String binary, List<String> args) async {
    try {
      final process = await Process.start(binary, args);
      unawaited(process.stderr.drain<void>());
      final stdout = process.stdout.transform(utf8.decoder).join();
      final code = await process.exitCode.timeout(
        cliVersionProbeTimeout,
        onTimeout: () {
          process.kill();
          return -1;
        },
      );
      final text = await stdout.timeout(
        const Duration(seconds: 1),
        onTimeout: () => '',
      );
      if (code != 0) return null;
      return text;
    } catch (_) {
      return null;
    }
  }
}

/// 持锁清理残留的结果（评审 F3/C3）。
class CliBackupCleanup {
  const CliBackupCleanup({
    this.recovered = false,
    this.removed = 0,
    this.warnings = const <String>[],
  });

  /// 是否把崩溃残留恢复成了 target（调用方据此继续按「已安装」决策）。
  final bool recovered;
  final int removed;
  final List<String> warnings;
}

class _BackupEntry {
  _BackupEntry(this.modified, this.file);

  final DateTime modified;
  final File file;
}

/// 在持有 OS 独占锁期间清理 / 恢复上一次崩溃留下的临时/备份文件，对齐 Rust
/// `update.rs:cleanup_stale_backups`（评审 F3/C2/C3）：
/// - 只认 `isCliBackupName` 严格命名（固定 `shepaw.` 前缀，与 Rust 一致）；
/// - target 缺失时按 mtime 取**最新** `.prev` rename 回 target 并 chmod 755，
///   绝不从半成品 `.tmp` 恢复，避免 `plan=install` 用旧内置包降级；
/// - 其余 `.prev` 一律删（不留 10 分钟差异），`.tmp` 显式告警、不静默删；
/// - 不再声称「保留 .prev 供下次恢复」却无恢复代码：要么现在恢复，要么删除。
Future<CliBackupCleanup> cleanupStaleCliBackups(
  Directory binDir, {
  required File target,
}) async {
  final warnings = <String>[];
  var removed = 0;
  var recovered = false;
  try {
    if (!await binDir.exists()) return const CliBackupCleanup();
    final prevs = <_BackupEntry>[];
    final tmps = <_BackupEntry>[];
    await for (final entity in binDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!isCliBackupName(name)) continue;
      final stat = await entity.stat();
      if (name.endsWith('.prev')) {
        prevs.add(_BackupEntry(stat.modified, entity));
      } else if (name.endsWith('.failed')) {
        // Rust `cleanup_stale_backups` 把 .failed（Windows 上运行中 exe 的让位文件）
        // 与 .tmp 一样立即删除；它绝不能被当成恢复源。
        try {
          await entity.delete();
          removed++;
        } catch (_) {
          warnings.add('无法清理残留 ${p.basename(entity.path)}');
        }
      } else {
        tmps.add(_BackupEntry(stat.modified, entity));
      }
    }
    if (!await target.exists()) {
      // 只从 `.prev`（替换前搬走的完整旧二进制）恢复，与 Rust
      // `cleanup_stale_backups` 逐字一致。绝不从 `.tmp` 恢复：回滚失败时
      // F4 会刻意保留半成品 `.tmp` 供人工排查，若把它当成已安装 CLI，
      // 版本探测与修复都无效，App 会永久 keep 一个跑不起来的二进制。
      prevs.sort((a, b) => a.modified.compareTo(b.modified));
      if (prevs.isNotEmpty) {
        await prevs.last.file.rename(target.path);
        if (!Platform.isWindows) {
          await Process.run('chmod', ['755', target.path]);
        }
        recovered = true;
        warnings.add('已从崩溃残留的 .prev 恢复 CLI 二进制，继续按已安装版本决策');
      } else {
        warnings.add('CLI 二进制缺失且无 .prev 备份可恢复，将按安装流程处理');
      }
    }
    // 其余残留一律删除（对齐 Rust，不留 10 分钟差异）。
    for (final entry in [...prevs, ...tmps]) {
      if (!await entry.file.exists()) continue;
      try {
        await entry.file.delete();
        removed++;
      } catch (_) {}
    }
    // 评审 F3：.tmp 不静默删，显式告警。
    if (tmps.isNotEmpty) {
      warnings.add('已清理 ${tmps.length} 个残留临时文件（.tmp）');
    }
  } catch (error) {
    warnings.add('清理 CLI 残留失败: $error');
  }
  return CliBackupCleanup(
    recovered: recovered,
    removed: removed,
    warnings: warnings,
  );
}

/// `~/.shepaw/bin/.update.lock`：与 Rust 侧共用同一把 **OS advisory 独占锁**。
///
/// - open 用 `FileMode.append`（不截断、文件不存在则创建）；互斥由
///   `RandomAccessFile.lock(FileLock.exclusive)` + 有界退避保证，与 Rust
///   `std::fs::File::lock()` 是同一把 flock，两端互不截断（评审 R4 #5、F2）。
/// - 锁文件创建后**永不删除**：进程崩溃/退出时 OS 自动释放锁，因此无需按
///   mtime 判定「陈旧锁」再去删除，从根上杜绝「删掉仍被持有的锁」。
/// - 抢到锁之后才把 owner/pid/时间戳写进内容；内容只做诊断，不参与互斥判定。
class CliUpdateLock {
  CliUpdateLock(this._raf);

  final RandomAccessFile _raf;

  /// 有界退避地获取非阻塞 OS 独占锁；超时返回 null，调用方跳过本次同步。
  /// [maxWait] / [testLock] 仅供测试：注入「加锁总是失败」验证超时路径（F2）。
  static Future<CliUpdateLock?> acquire(
    Directory binDir, {
    Duration? maxWait,
    Future<void> Function(RandomAccessFile raf)? testLock,
  }) async {
    final deadline = DateTime.now().add(maxWait ?? cliUpdateLockMaxWait);
    try {
      await binDir.create(recursive: true);
      final lockFile = File(p.join(binDir.path, cliUpdateLockName));
      while (true) {
        RandomAccessFile? raf;
        try {
          raf = await lockFile.open(mode: FileMode.append);
          if (testLock != null) {
            await testLock(raf);
          } else {
            // 非阻塞：Rust 慢网下载持锁时立即失败，退避重试直到有界超时。
            await raf.lock(FileLock.exclusive);
          }
          final bytes = utf8.encode('owner=shepaw-app pid=$pid '
              'ts=${DateTime.now().toUtc().toIso8601String()}\n');
          await raf.setPosition(0);
          await raf.truncate(0);
          await raf.writeFrom(bytes);
          await raf.truncate(bytes.length);
          await raf.flush();
          return CliUpdateLock(raf);
        } on FileSystemException {
          // 锁被另一端持有或 I/O 失败：关掉句柄，退避重试。
          try {
            await raf?.unlock();
          } catch (_) {}
          try {
            await raf?.close();
          } catch (_) {}
        }
        if (DateTime.now().isAfter(deadline)) return null;
        await Future<void>.delayed(cliUpdateLockRetryInterval);
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> release() async {
    try {
      await _raf.unlock();
    } catch (_) {}
    try {
      await _raf.close();
    } catch (_) {}
    // 故意不删除锁文件，避免与 Rust 侧抢建的竞态。
  }
}
