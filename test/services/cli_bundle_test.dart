import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shepaw/services/cli_bundle.dart';
import 'package:shepaw/services/cli_host.dart';

/// Rust `version_json()` 的真实单行输出夹具（serde_json 按字母序输出键，评审 F8）。
const String kRealVersionJson =
    '{"arch":"universal","build_id":"3f9a1c7e5b2d4086aa1f3c9e7b5d2a4086c1e9b7d3a5f2086c4e1b9d7a3f5","universal":true,"version":"0.1.22"}';

/// 一份临时同步沙盒：内置包 + 已安装二进制分处两个目录。
class _Sandbox {
  _Sandbox(this.dir, this.bundledPath, this.installedPath);

  final Directory dir;
  final String bundledPath;
  final String installedPath;
}

Future<_Sandbox> _makeSandbox({
  String bundledBytes = 'BUNDLED-0.2.0',
  String? installedBytes = 'USER-0.1.0',
}) async {
  final dir = await Directory.systemTemp.createTemp('cli_bundle_sync');
  final bundled = File(p.join(dir.path, 'bundle', 'shepaw'));
  await bundled.parent.create(recursive: true);
  await bundled.writeAsString(bundledBytes);
  final installed = File(p.join(dir.path, 'bin', 'shepaw'));
  await installed.parent.create(recursive: true);
  if (installedBytes != null) await installed.writeAsString(installedBytes);
  return _Sandbox(dir, bundled.path, installed.path);
}

/// 成功的替换替身：把 dest 挪到 .prev，再把 source 复制成 dest。
Future<void> fakeSuccessfulReplace(
  File source,
  File dest,
  void Function(ReplacedPaths) onCreated,
) async {
  await dest.parent.create(recursive: true);
  final name = p.basename(dest.path);
  final paths = ReplacedPaths(
    tmp: File(p.join(dest.parent.path, cliBackupName(1, 1, 'tmp'))),
    previous:
        File(p.join(dest.parent.path, cliBackupName(1, 1, 'prev'))),
  );
  onCreated(paths);
  if (dest.existsSync()) {
    await dest.rename(paths.previous.path);
    paths.movedPrevious = true;
  }
  await source.copy(dest.path);
}

ReplacedPaths makeReplacedPaths(File dest, {int nonce = 9}) {
  final name = p.basename(dest.path);
  return ReplacedPaths(
    tmp: File(
        p.join(dest.parent.path, cliBackupName(nonce, nonce, 'tmp'))),
    previous: File(
        p.join(dest.parent.path, cliBackupName(nonce, nonce, 'prev'))),
  );
}

/// 构造 [CliBundle.syncWith] 的注入端口；默认「内置 0.2.0 universal /
/// 已安装 0.1.0 单架构」，可按用例覆盖任意一项。
CliBundlePorts makePorts({
  required String bundledPath,
  required String installedPath,
  String? bundledVersion = '0.2.0',
  String? installedVersion = '0.1.0',
  bool? bundledUniversal = true,
  bool? installedUniversal = false,
  Future<CliBuildInfo?> Function(String)? readBuildInfo,
  Future<String?> Function(String)? readVersion,
  Future<bool> Function(String)? repairInstalled,
  Future<CliHostEndpoint?> Function()? detect,
  Future<void> Function(String)? stop,
  Future<void> Function()? waitStopped,
  Future<void> Function(String)? start,
  Future<void> Function(File, File, void Function(ReplacedPaths))? replace,
  Future<String?> Function(String)? ensureOnPath,
  Future<CliUpdateLock?> Function(Directory)? acquireLock,
}) {
  return CliBundlePorts(
    readBuildInfo: readBuildInfo ?? (_) async => null,
    readVersion: readVersion ??
        (binary) async =>
            binary == bundledPath ? bundledVersion : installedVersion,
    isUniversalBinary: (path) async =>
        path == bundledPath ? bundledUniversal : installedUniversal,
    repairInstalled: repairInstalled ?? (_) async => false,
    detect: detect ?? () async => null,
    stop: stop ?? (_) async {},
    waitStopped: waitStopped ?? () async {},
    start: start ?? (_) async {},
    replace: replace ?? fakeSuccessfulReplace,
    ensureOnPath: ensureOnPath ?? (_) async => null,
    acquireLock: acquireLock ?? (dir) => CliUpdateLock.acquire(dir),
  );
}

void main() {
  test('版本只按数字和预发布比较', () {
    expect(compareCliVersions('0.1.0', '0.2.0'), lessThan(0));
    expect(compareCliVersions('0.1.10', '0.1.9'), greaterThan(0));
    expect(compareCliVersions('0.1.0', '0.1.0'), 0);
    expect(compareCliVersions('0.1', '0.1.0'), 0);
    expect(compareCliVersions('0.2.0-dev', '0.2.0'), lessThan(0));
    expect(compareCliVersions('0.2.0', '0.2.0-rc.1'), greaterThan(0));
    expect(compareCliVersions('nope', '0.1.0'), lessThan(0));
  });

  test('从 shepaw version 的输出里取出版本', () {
    expect(parseCliVersion('shepaw 0.1.0\n'), '0.1.0');
    expect(parseCliVersion('shepaw v1.2.3-rc.1'), '1.2.3-rc.1');
    expect(parseCliVersion(''), isNull);
  });

  test('包内版本不比已安装的新时保持原样', () {
    expect(
      planBundledCli(
        bundleExists: false,
        bundledVersion: '1.0.0',
        installedExists: false,
        installedVersion: null,
      ),
      BundledCliAction.absent,
    );
    expect(
      planBundledCli(
        bundleExists: true,
        bundledVersion: '0.1.0',
        installedExists: false,
        installedVersion: null,
      ),
      BundledCliAction.install,
    );
    expect(
      planBundledCli(
        bundleExists: true,
        bundledVersion: '0.2.0',
        installedExists: true,
        installedVersion: '0.1.0',
      ),
      BundledCliAction.upgrade,
    );
    expect(
      planBundledCli(
        bundleExists: true,
        bundledVersion: '0.1.0',
        installedExists: true,
        installedVersion: '0.2.0',
      ),
      BundledCliAction.keep,
    );
    expect(
      planBundledCli(
        bundleExists: true,
        bundledVersion: null,
        installedExists: true,
        installedVersion: '0.2.0',
      ),
      BundledCliAction.keep,
    );
  });

  test('读不到已安装版本时保留原二进制并告警，不再无条件升级', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.2.0',
      installedExists: true,
      installedVersion: null,
    );
    expect(plan.action, BundledCliAction.keep);
    expect(plan.warning, isNotNull);
    expect(
      planBundledCli(
        bundleExists: true,
        bundledVersion: '0.2.0',
        installedExists: true,
        installedVersion: null,
      ),
      BundledCliAction.keep,
    );
  });

  // ---- 契约 C4：build_id 是不透明身份串，三态比较 ----
  test('C4 compareBuildIds 三态：相等 0 / 纯数字比较 / 其余 null', () {
    expect(compareBuildIds('12', '11'), greaterThan(0));
    expect(compareBuildIds('11', '11'), 0);
    expect(compareBuildIds('10', '11'), lessThan(0));
    // 不同 sha 绝不返回 -1 谎报「更旧」。
    expect(compareBuildIds('abcdef', '123456'), isNull);
    expect(compareBuildIds('deadbeef', 'cafebabe'), isNull);
    expect(compareBuildIds('00012', '12'), 0); // 前导零归一
    expect(compareBuildIds('100000000000000000000', '99'), greaterThan(0));
    expect(compareBuildIds('42', ''), isNull);
  });

  test('构建摘要在常规路径的同版本决策；不可判断时保守 keep', () {
    Map<String, Object?> args({
      String? bundledBuildId,
      String? installedBuildId,
    }) =>
        {
          'bundleExists': true,
          'bundledVersion': '0.1.0',
          'installedExists': true,
          'installedVersion': '0.1.0',
          'bundledBuildId': bundledBuildId,
          'installedBuildId': installedBuildId,
        };

    BundledCliPlan plan(Map<String, Object?> a) => planBundledCliDetailed(
          bundleExists: a['bundleExists']! as bool,
          bundledVersion: a['bundledVersion']! as String,
          installedExists: a['installedExists']! as bool,
          installedVersion: a['installedVersion']! as String,
          bundledBuildId: a['bundledBuildId'] as String?,
          installedBuildId: a['installedBuildId'] as String?,
        );

    expect(plan(args(bundledBuildId: '12', installedBuildId: '11')).action,
        BundledCliAction.upgrade);
    expect(plan(args(bundledBuildId: '10', installedBuildId: '11')).action,
        BundledCliAction.keep);
    expect(plan(args(bundledBuildId: '11', installedBuildId: '11')).action,
        BundledCliAction.keep);
    final partial = plan(args(bundledBuildId: '12'));
    expect(partial.action, BundledCliAction.keep);
    expect(partial.warning, contains('无法判断新旧'));
    final sha = plan(args(bundledBuildId: 'abc', installedBuildId: 'def'));
    expect(sha.action, BundledCliAction.keep);
    expect(sha.warning, contains('无法判断新旧'));
  });

  test('单架构覆盖 universal 且内置包更新时恢复并提示', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.2.0',
      installedExists: true,
      installedVersion: '0.1.0',
      installedArchIsSingle: true,
      bundledIsUniversal: true,
    );
    expect(plan.action, BundledCliAction.upgrade);
    expect(plan.warning, contains('universal'));
  });

  test('macOS 从 .app 里找 CLI，Windows 放在 cli 子目录', () {
    expect(
      bundledCliCandidate(
        '/Applications/ShePaw.app/Contents/MacOS/ShePaw',
        operatingSystem: 'macos',
      ),
      '/Applications/ShePaw.app/Contents/Resources/shepaw',
    );
    expect(
      bundledCliCandidate(
        r'C:\Program Files\ShePaw\shepaw.exe',
        operatingSystem: 'windows',
      ),
      r'C:\Program Files\ShePaw\cli\shepaw.exe',
    );
    expect(
      bundledCliCandidate('/opt/shepaw/shepaw', operatingSystem: 'linux'),
      '/opt/shepaw/cli/shepaw',
    );
  });

  test('shell 配置只写一次 PATH', () {
    expect(
      shellRcPath(home: '/Users/eden', shell: '/bin/zsh'),
      '/Users/eden/.zshrc',
    );
    expect(
      shellRcPath(home: '/Users/eden', shell: '/usr/local/bin/fish'),
      '/Users/eden/.config/fish/config.fish',
    );
    final block = shellPathBlock('/bin/zsh');
    final once = ensureShellRc('export EDITOR=vim\n', block);
    expect(once, contains(cliPathMarker));
    expect(once, contains(r'export PATH="$HOME/.shepaw/bin:$PATH"'));
    expect(ensureShellRc(once, once), once);
    expect(
      shellPathBlock('/opt/homebrew/bin/fish'),
      contains('fish_add_path --prepend'),
    );
  });

  test('Windows 用户 PATH 已有安装目录就不再追加', () {
    const bin = r'C:\Users\张三\AppData\Local\Shepaw\bin';
    expect(windowsUserPathContains(null, bin), isFalse);
    expect(
      windowsUserPathWithBin(r'C:\Windows', bin),
      '$bin;C:\\Windows',
    );
    final withBin = windowsUserPathWithBin(r'C:\Windows', bin);
    expect(windowsUserPathContains(withBin.toLowerCase(), bin), isTrue);
    expect(windowsUserPathWithBin(withBin, bin), withBin);
  });

  // ---- 评审 R4 #4：universal 恢复绝不降级用户手动更新的更新版 CLI ----
  test('#4 内置 universal 比已安装版本旧时跳过恢复、不降级', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.1.0',
      installedExists: true,
      installedVersion: '0.2.0', // 用户 shepaw update 装上的更新版
      installedArchIsSingle: true,
      bundledIsUniversal: true,
    );
    expect(plan.action, BundledCliAction.keep);
    expect(plan.warning, contains('保守'));
    expect(plan.warning, contains('降级'));
  });

  test('#4 同版本但内置 build 更旧时也跳过恢复（数字摘要生效）', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.1.0',
      installedExists: true,
      installedVersion: '0.1.0',
      bundledBuildId: '10',
      installedBuildId: '11',
      installedArchIsSingle: true,
      bundledIsUniversal: true,
    );
    expect(plan.action, BundledCliAction.keep);
    expect(plan.warning, contains('降级'));
  });

  test('#4 内置 universal 更新可恢复；同版本无法判断时保守 keep', () {
    BundledCliPlan call(
      String bundled,
      String installed, {
      String? b,
      String? i,
    }) =>
        planBundledCliDetailed(
          bundleExists: true,
          bundledVersion: bundled,
          installedExists: true,
          installedVersion: installed,
          bundledBuildId: b,
          installedBuildId: i,
          installedArchIsSingle: true,
          bundledIsUniversal: true,
        );
    expect(call('0.3.0', '0.2.0').action, BundledCliAction.upgrade);
    // 同版本、无摘要 → 无法判断新旧 → 保守 keep（契约 C4）。
    expect(call('0.2.0', '0.2.0').action, BundledCliAction.keep);
    // 同版本、同一构建（摘要相等）→ 恢复 universal 安全。
    expect(call('0.2.0', '0.2.0', b: '7', i: '7').action,
        BundledCliAction.upgrade);
  });

  // ---- 评审 F1 / R4 #13：读不到版本绝不等于二进制坏 ----
  test('F1 读不到版本但无历史 universal 证据 → keep，不降级用户新版', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.2.0', // 内置旧包
      installedExists: true,
      installedVersion: null, // 用户 0.3.0 单架构，chmod 644 / quarantine
      installedArchIsSingle: true,
      bundledIsUniversal: true,
      previouslyUniversal: false,
    );
    expect(plan.action, BundledCliAction.keep);
    expect(plan.warning, contains('保守 keep'));
  });

  test('F1 读不到版本且缺内置版本 → keep（不盲目升级）', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: null,
      installedExists: true,
      installedVersion: null,
      installedArchIsSingle: true,
      bundledIsUniversal: true,
      previouslyUniversal: true,
    );
    expect(plan.action, BundledCliAction.keep);
  });

  test('F1 读不到版本但有历史 universal 记录 + 内置版本已知才允许恢复', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.2.0',
      installedExists: true,
      installedVersion: null,
      installedArchIsSingle: true,
      bundledIsUniversal: true,
      previouslyUniversal: true,
    );
    expect(plan.action, BundledCliAction.upgrade);
    expect(plan.warning, contains('universal'));
  });

  test('F1 复现：chmod/quarantine 修复后读到 0.3.0，禁止被 0.2.0 内置包降级',
      () async {
    final sb = await _makeSandbox(installedBytes: 'USER-0.3.0-single');
    try {
      // 历史记录过 universal（App 曾成功装过）。
      await File(p.join(sb.dir.path, 'bin', '.cli_arch.json'))
          .writeAsString('{"arch":"universal","source":"bundle"}');
      var repaired = false;
      final result = await CliBundle.syncWith(
        bundledPath: sb.bundledPath,
        installedPath: sb.installedPath,
        ports: makePorts(
          bundledPath: sb.bundledPath,
          installedPath: sb.installedPath,
          readVersion: (binary) async {
            if (binary == sb.bundledPath) return '0.2.0';
            return repaired ? '0.3.0' : null; // 修复前读不到版本
          },
          repairInstalled: (_) async {
            repaired = true;
            return true;
          },
        ),
      );
      expect(result.action, BundledCliAction.keep,
          reason: '用户 0.3.0 单架构 CLI 绝不能被 0.2.0 内置包覆盖');
      expect(repaired, isTrue);
      expect(await File(sb.installedPath).readAsString(), 'USER-0.3.0-single');
      expect(result.warning, contains('修复'));
    } finally {
      await sb.dir.delete(recursive: true);
    }
  });

  test('F1 复现：版本始终读不到且无历史标记 → keep，绝不降级', () async {
    final sb = await _makeSandbox(installedBytes: 'USER-0.3.0-timeout');
    try {
      final result = await CliBundle.syncWith(
        bundledPath: sb.bundledPath,
        installedPath: sb.installedPath,
        ports: makePorts(
          bundledPath: sb.bundledPath,
          installedPath: sb.installedPath,
          installedVersion: null, // 超时 / 权限拒绝，读不到
          repairInstalled: (_) async => false,
        ),
      );
      expect(result.action, BundledCliAction.keep);
      expect(await File(sb.installedPath).readAsString(), 'USER-0.3.0-timeout');
    } finally {
      await sb.dir.delete(recursive: true);
    }
  });

  test('#13 读不到版本但无架构证据时仍保留，不盲目升级', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.2.0',
      installedExists: true,
      installedVersion: null,
      installedArchIsSingle: false,
      bundledIsUniversal: false,
    );
    expect(plan.action, BundledCliAction.keep);
    expect(plan.warning, isNotNull);
  });

  test('#13 坏掉的单架构 CLI 即使已有 single/unknown 标记仍判定需恢复', () {
    bool override({
      required bool previouslyUniversal,
      required bool hasArchMarker,
      required bool installedVersionReadable,
    }) =>
        isSingleArchOverride(
          installedUniversal: false,
          bundledUniversal: true,
          previouslyUniversal: previouslyUniversal,
          hasArchMarker: hasArchMarker,
          installedVersionReadable: installedVersionReadable,
        );
    expect(
      override(
        previouslyUniversal: false,
        hasArchMarker: true,
        installedVersionReadable: false,
      ),
      isTrue,
    );
    expect(
      override(
        previouslyUniversal: false,
        hasArchMarker: true,
        installedVersionReadable: true,
      ),
      isFalse,
    );
    expect(
      isSingleArchOverride(
        installedUniversal: true,
        bundledUniversal: true,
        previouslyUniversal: true,
        hasArchMarker: false,
        installedVersionReadable: false,
      ),
      isFalse,
    );
  });

  // ---- 评审 R4 #14 / F9：替换失败或 Hub 未启动返回结构化 failed ----
  test('#14/F9 resolveSyncAction：失败、Hub 未启动都返回 failed', () {
    expect(
      resolveSyncAction(
        planned: BundledCliAction.upgrade,
        replacementAttempted: true,
        replacementSucceeded: false,
      ),
      BundledCliAction.failed,
    );
    expect(
      resolveSyncAction(
        planned: BundledCliAction.install,
        replacementAttempted: true,
        replacementSucceeded: false,
      ),
      BundledCliAction.failed,
    );
    expect(
      resolveSyncAction(
        planned: BundledCliAction.upgrade,
        replacementAttempted: true,
        replacementSucceeded: true,
        restartFailed: true,
      ),
      BundledCliAction.failed,
    );
    expect(
      resolveSyncAction(
        planned: BundledCliAction.upgrade,
        replacementAttempted: true,
        replacementSucceeded: true,
      ),
      BundledCliAction.upgrade,
    );
    expect(
      resolveSyncAction(
        planned: BundledCliAction.keep,
        replacementAttempted: false,
        replacementSucceeded: false,
      ),
      BundledCliAction.keep,
    );
  });

  // ---- 评审 R4 #12 / F8：契约 `version --json` 四字段严格校验 ----
  test('F8 解析真实 version --json 输出夹具', () {
    final info = parseCliBuildInfo(kRealVersionJson);
    expect(info, isNotNull);
    expect(info!.version, '0.1.22');
    expect(info.buildId, isNotNull);
    expect(info.arch, 'universal');
    expect(info.universal, isTrue);
    // version 归一化：兼容 `shepaw x.y.z` 形式（四字段必须齐全）。
    final normalized = parseCliBuildInfo(
      '{"version":"shepaw 0.1.2","build_id":"7","arch":"arm64","universal":false}',
    );
    expect(normalized!.version, '0.1.2');
  });

  test('F8 四字段缺一/类型错/空串一律拒绝（不再接受只有 version）', () {
    expect(parseCliBuildInfo(''), isNull);
    expect(parseCliBuildInfo('not json'), isNull);
    expect(parseCliBuildInfo('{}'), isNull);
    expect(parseCliBuildInfo('{"version":"0.1.1"}'), isNull);
    expect(parseCliBuildInfo('{"version":123}'), isNull);
    expect(
      parseCliBuildInfo(
        '{"version":"0.1.1","build_id":"7","arch":"arm64","universal":"yes"}',
      ),
      isNull,
    );
    expect(
      parseCliBuildInfo(
        '{"version":"0.1.1","build_id":7,"arch":"arm64","universal":true}',
      ),
      isNull,
    );
    expect(
      parseCliBuildInfo(
        '{"version":"0.1.1","build_id":"","arch":"arm64","universal":true}',
      ),
      isNull,
    );
    expect(
      parseCliBuildInfo(
        '{"version":"0.1.1","build_id":"7","arch":"arm64"}',
      ),
      isNull,
    );
  });

  test('#12 同版本不同 build（数字摘要）也能据摘要升级', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.1.1',
      installedExists: true,
      installedVersion: '0.1.1',
      bundledBuildId: '43',
      installedBuildId: '42',
    );
    expect(plan.action, BundledCliAction.upgrade);
  });

  test('#12 新版内置 CLI 即使 build_id 是不可排序 sha 也升级（版本为主序）', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.2.0',
      installedExists: true,
      installedVersion: '0.1.0',
      bundledBuildId: 'deadbeef',
      installedBuildId: 'cafebabe',
    );
    expect(plan.action, BundledCliAction.upgrade);
  });

  test('#12 旧版内置 CLI 即使 build_id 更大也不降级', () {
    final plan = planBundledCliDetailed(
      bundleExists: true,
      bundledVersion: '0.1.0',
      installedExists: true,
      installedVersion: '0.2.0',
      bundledBuildId: '99',
      installedBuildId: '10',
    );
    expect(plan.action, BundledCliAction.keep);
  });

  test('C4 compareBundledFreshness 版本为主序、不可判断返回 null', () {
    expect(
      compareBundledFreshness(
        bundledVersion: '0.1.0',
        installedVersion: '0.2.0',
        bundledBuildId: '99',
        installedBuildId: '10',
      ),
      lessThan(0),
    );
    expect(
      compareBundledFreshness(
        bundledVersion: '0.2.0',
        installedVersion: '0.1.0',
        bundledBuildId: 'aaa',
        installedBuildId: 'bbb',
      ),
      greaterThan(0),
    );
    expect(
      compareBundledFreshness(
        bundledVersion: '0.1.1',
        installedVersion: '0.1.1',
        bundledBuildId: '43',
        installedBuildId: '42',
      ),
      greaterThan(0),
    );
    // 同版本 + 不同 sha → null（绝不谎报「内置更旧」）。
    expect(
      compareBundledFreshness(
        bundledVersion: '0.1.1',
        installedVersion: '0.1.1',
        bundledBuildId: 'aaa',
        installedBuildId: 'bbb',
      ),
      isNull,
    );
    // 同版本 + 缺摘要 → null。
    expect(
      compareBundledFreshness(
        bundledVersion: '0.1.1',
        installedVersion: '0.1.1',
      ),
      isNull,
    );
    expect(
      compareBundledFreshness(bundledVersion: null, installedVersion: null),
      isNull,
    );
    expect(
      compareBundledFreshness(
        bundledVersion: 'nope',
        installedVersion: '0.1.0',
      ),
      isNull,
    );
  });

  // ---- 评审 F7 / F3 / C2：严格备份命名 + 崩溃残留恢复 ----
  test('F7 备份命名严格匹配，两端固定 shepaw. 前缀（含 Windows）', () {
    final name = cliBackupName(1234, 0xabc, 'prev');
    expect(name, 'shepaw.1234.abc.prev');
    expect(isCliBackupName(name), isTrue);
    expect(
      isCliBackupName(cliBackupName(1234, 0xabc, 'tmp')),
      isTrue,
    );
    expect(isCliBackupName('.shepaw.1234.abc.prev'), isFalse); // 隐藏点前缀两端都不认
    // 过宽匹配的三个反例都必须拒绝。
    expect(isCliBackupName('shepaw.foo.tmp'), isFalse);
    expect(isCliBackupName('.shepaw.123-abc.prev'), isFalse);
    expect(isCliBackupName('shepaw.tar.gz.prev'), isFalse);
    expect(isCliBackupName('shepaw'), isFalse);
    expect(isCliBackupName('shepaw.prev'), isFalse);
    expect(isCliBackupName('.update.lock'), isFalse);
    expect(isCliBackupName('.cli_arch.json'), isFalse);
    // Windows 前缀。
    expect(
      isCliBackupName('shepaw.exe.1234.abc.tmp'),
      isFalse, // Windows 也用固定 shepaw. 前缀
    );
    expect(
      isCliBackupName('shepaw.1234.abc.tmp'),
      isTrue,
    );
    expect(
      cliBackupName(7, 0xff, 'prev'),
      'shepaw.7.ff.prev',
    );
    // Rust 新增 .failed（Windows 运行中 exe 的让位文件）：两端识别口径一致。
    expect(isCliBackupName('shepaw.1234.abc.failed'), isTrue);
    expect(isCliBackupName('shepaw.exe.1234.abc.failed'), isFalse);
    expect(isCliBackupName('shepaw.1234.abc.bak'), isFalse);
  });

  test('F3/C3 target 存在时删掉全部残留 .prev（不留 10 分钟差异）+ 显式告警',
      () async {
    final dir = await Directory.systemTemp.createTemp('cli_bundle_test');
    try {
      final target = File(p.join(dir.path, 'shepaw'));
      await target.writeAsString('binary');
      final lock = File(p.join(dir.path, '.update.lock'));
      await lock.writeAsString('owner');
      final marker = File(p.join(dir.path, '.cli_arch.json'));
      await marker.writeAsString('{}');
      final tmp = File(p.join(dir.path, 'shepaw.1.a.tmp'));
      await tmp.writeAsString('tmp');
      final oldPrev = File(p.join(dir.path, 'shepaw.2.b.prev'));
      await oldPrev.writeAsString('old');
      final freshPrev = File(p.join(dir.path, 'shepaw.3.c.prev'));
      await freshPrev.writeAsString('fresh');
      await oldPrev.setLastModified(
        DateTime.now().subtract(const Duration(minutes: 30)),
      );

      final cleanup = await cleanupStaleCliBackups(dir, target: target);
      expect(cleanup.recovered, isFalse);
      expect(cleanup.removed, 3); // tmp + 两个 .prev，全部清掉
      expect(await tmp.exists(), isFalse);
      expect(await oldPrev.exists(), isFalse);
      expect(await freshPrev.exists(), isFalse);
      expect(await target.exists(), isTrue);
      expect(await lock.exists(), isTrue);
      expect(await marker.exists(), isTrue);
      expect(cleanup.warnings.join('；'), contains('.tmp'));
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('F3 复现：target 缺失时按 mtime 从最新 .prev 恢复（取回用户 0.3.0）',
      () async {
    final dir = await Directory.systemTemp.createTemp('cli_bundle_test');
    try {
      final target = File(p.join(dir.path, 'shepaw')); // 故意不创建
      final oldPrev = File(p.join(dir.path, 'shepaw.2.b.prev'));
      await oldPrev.writeAsString('OLD-0.1.0');
      await oldPrev.setLastModified(
        DateTime.now().subtract(const Duration(minutes: 30)),
      );
      final newPrev = File(p.join(dir.path, 'shepaw.3.c.prev'));
      await newPrev.writeAsString('USER-0.3.0');
      final tmp = File(p.join(dir.path, 'shepaw.1.a.tmp'));
      await tmp.writeAsString('BUNDLED-0.2.0'); // 内置旧包，绝不选它

      final cleanup = await cleanupStaleCliBackups(dir, target: target);
      expect(cleanup.recovered, isTrue);
      expect(await target.exists(), isTrue);
      expect(await target.readAsString(), 'USER-0.3.0');
      expect(await oldPrev.exists(), isFalse);
      expect(await newPrev.exists(), isFalse); // 已被 rename 成 target
      expect(await tmp.exists(), isFalse);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('F3 复现：syncWith 从 .prev 恢复后不 install 旧内置包（不降级 0.3.0）',
      () async {
    final sb = await _makeSandbox(installedBytes: null);
    try {
      final binDir = p.dirname(sb.installedPath);
      final newestPrev = File(p.join(binDir, 'shepaw.9.f.prev'));
      await newestPrev.writeAsString('USER-0.3.0');
      final tmp = File(p.join(binDir, 'shepaw.8.e.tmp'));
      await tmp.writeAsString('BUNDLED-0.2.0');
      await tmp.setLastModified(
        DateTime.now().add(const Duration(seconds: 2)),
      ); // .tmp 比 .prev 新，仍必须优先 .prev

      final result = await CliBundle.syncWith(
        bundledPath: sb.bundledPath,
        installedPath: sb.installedPath,
        ports: makePorts(
          bundledPath: sb.bundledPath,
          installedPath: sb.installedPath,
          installedVersion: '0.3.0', // 恢复出来的用户版本
        ),
      );
      expect(result.action, BundledCliAction.keep,
          reason: '恢复出 0.3.0 后不能 plan=install 用 0.2.0 内置包覆盖');
      expect(await File(sb.installedPath).readAsString(), 'USER-0.3.0');
    } finally {
      await sb.dir.delete(recursive: true);
    }
  });

  test('F3 无 .prev 时绝不从半成品 .tmp 恢复（对齐 Rust）', () async {
    final dir = await Directory.systemTemp.createTemp('cli_bundle_test');
    try {
      final target = File(p.join(dir.path, 'shepaw'));
      final tmp = File(p.join(dir.path, 'shepaw.1.a.tmp'));
      await tmp.writeAsString('PARTIAL-DOWNLOAD');
      final cleanup = await cleanupStaleCliBackups(dir, target: target);
      expect(cleanup.recovered, isFalse);
      expect(await target.exists(), isFalse);
      expect(await tmp.exists(), isFalse); // 残留被清理
      expect(cleanup.warnings.join('；'), contains('.prev'));
    } finally {
      await dir.delete(recursive: true);
    }
  });

  // ---- 评审 F2：非阻塞锁 + 有界退避 ----
  test('F2 CliUpdateLock 非阻塞有界退避：持续被占返回 null，正常可获取且不删文件',
      () async {
    final dir = await Directory.systemTemp.createTemp('cli_bundle_lock');
    try {
      final sw = Stopwatch()..start();
      final held = await CliUpdateLock.acquire(
        dir,
        maxWait: const Duration(milliseconds: 300),
        testLock: (_) async => throw const FileSystemException('held by Rust'),
      );
      sw.stop();
      expect(held, isNull);
      expect(sw.elapsedMilliseconds, lessThan(2000));

      final lock = await CliUpdateLock.acquire(dir);
      expect(lock, isNotNull);
      await lock!.release();
      expect(await File(p.join(dir.path, cliUpdateLockName)).exists(), isTrue);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('F2 复现：Rust 持锁慢网时 syncWith 有界超时返回 keep + 告警，不卡死',
      () async {
    final sb = await _makeSandbox();
    try {
      final sw = Stopwatch()..start();
      final result = await CliBundle.syncWith(
        bundledPath: sb.bundledPath,
        installedPath: sb.installedPath,
        ports: makePorts(
          bundledPath: sb.bundledPath,
          installedPath: sb.installedPath,
          acquireLock: (dir) => CliUpdateLock.acquire(
            dir,
            maxWait: const Duration(milliseconds: 350),
            testLock: (_) async => throw const FileSystemException('held by Rust'),
          ),
        ),
      );
      sw.stop();
      expect(result.action, BundledCliAction.keep);
      expect(result.warning, contains('超时'));
      expect(sw.elapsedMilliseconds, lessThan(3000));
    } finally {
      await sb.dir.delete(recursive: true);
    }
  });

  // ---- 评审 F4 / F5：真实驱动 syncWith 失败的回滚链路 ----
  test('F4/F5 复现：替换抛异常 → action=failed、告警写「已回滚」、原二进制完好',
      () async {
    final sb = await _makeSandbox(installedBytes: 'USER-0.1.0');
    try {
      final result = await CliBundle.syncWith(
        bundledPath: sb.bundledPath,
        installedPath: sb.installedPath,
        ports: makePorts(
          bundledPath: sb.bundledPath,
          installedPath: sb.installedPath,
          replace: (source, dest, onCreated) async {
            final paths = makeReplacedPaths(dest);
            onCreated(paths);
            await dest.rename(paths.previous.path); // 模拟已把原二进制挪走
            paths.movedPrevious = true;
            throw StateError('replace boom');
          },
        ),
      );
      expect(result.action, BundledCliAction.failed,
          reason: '真实替换失败不能谎报 upgrade');
      expect(result.isFailed, isTrue);
      expect(result.warning, contains('已回滚'));
      expect(await File(sb.installedPath).readAsString(), 'USER-0.1.0');
    } finally {
      await sb.dir.delete(recursive: true);
    }
  });

  test('F4 复现：回滚失败时保留残留文件、不谎报「已回滚」', () async {
    final sb = await _makeSandbox(installedBytes: 'USER-0.1.0');
    try {
      // 目标与备份都消失 → 回滚无法恢复，finally 绝不能再删残留。
      final result = await CliBundle.syncWith(
        bundledPath: sb.bundledPath,
        installedPath: sb.installedPath,
        ports: makePorts(
          bundledPath: sb.bundledPath,
          installedPath: sb.installedPath,
          replace: (source, dest, onCreated) async {
            final paths = makeReplacedPaths(dest, nonce: 5);
            paths.movedPrevious = true; // 声称已挪走，但 previous 不存在
            onCreated(paths);
            await paths.tmp.writeAsString('partial');
            await dest.delete();
            throw StateError('replace boom');
          },
        ),
      );
      expect(result.action, BundledCliAction.failed);
      expect(result.warning, contains('回滚失败'));
      expect(result.warning, isNot(contains('已回滚')));
      final leftover = File(p.join(
        p.dirname(sb.installedPath),
        cliBackupName(5, 5, 'tmp'),
      ));
      expect(await leftover.exists(), isTrue,
          reason: '回滚失败时唯一残留必须被保留');
    } finally {
      await sb.dir.delete(recursive: true);
    }
  });

  // ---- 评审 F6：失败不写 marker，第二次仍能恢复 ----
  test('F6 复现：首次恢复失败不写 marker，第二次仍判覆盖并成功恢复', () async {
    final sb = await _makeSandbox();
    try {
      final marker = File(p.join(p.dirname(sb.installedPath), '.cli_arch.json'));
      final first = await CliBundle.syncWith(
        bundledPath: sb.bundledPath,
        installedPath: sb.installedPath,
        ports: makePorts(
          bundledPath: sb.bundledPath,
          installedPath: sb.installedPath,
          replace: (source, dest, onCreated) async {
            onCreated(makeReplacedPaths(dest, nonce: 3));
            throw StateError('first attempt failed');
          },
        ),
      );
      expect(first.action, BundledCliAction.failed);
      expect(await marker.exists(), isFalse,
          reason: '替换失败绝不能写最终 marker');

      final second = await CliBundle.syncWith(
        bundledPath: sb.bundledPath,
        installedPath: sb.installedPath,
        ports: makePorts(
          bundledPath: sb.bundledPath,
          installedPath: sb.installedPath,
          replace: fakeSuccessfulReplace,
        ),
      );
      expect(second.action, BundledCliAction.upgrade);
      expect(await marker.exists(), isTrue);
      expect(await marker.readAsString(), contains('bundle'));
    } finally {
      await sb.dir.delete(recursive: true);
    }
  });

  // ---- 评审 F9：替换成功但 Hub 未启动 ----
  test('F9 复现：二进制已换但 Hub 启动失败 → failed + 明确告警', () async {
    final sb = await _makeSandbox();
    try {
      final result = await CliBundle.syncWith(
        bundledPath: sb.bundledPath,
        installedPath: sb.installedPath,
        ports: makePorts(
          bundledPath: sb.bundledPath,
          installedPath: sb.installedPath,
          detect: () async => CliHostEndpoint(
            port: 1,
            binary: sb.installedPath,
            fingerprint: 'x',
            pid: 1,
          ),
          start: (_) async => throw StateError('hub start failed'),
          replace: fakeSuccessfulReplace,
        ),
      );
      expect(result.action, BundledCliAction.failed);
      expect(result.warning, contains('二进制已替换成功但 Hub 未能启动'));
    } finally {
      await sb.dir.delete(recursive: true);
    }
  });
}
