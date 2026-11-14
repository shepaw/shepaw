import 'package:flutter_test/flutter_test.dart';

import 'package:shepaw/onboarding/welcome_screen.dart';

/// R5#7：一键安装命令必须与 website README / Caddyfile 的托管路径一致。
void main() {
  test('非 Windows 命令指向 shepaw.com/install，且用 bash 而不是 sh', () {
    final command = installCommandFor(isWindows: false);
    expect(command, 'curl -fsSL https://shepaw.com/install | bash');
    expect(command, isNot(contains('| sh'))); // install 用了 BASH_REMATCH/pipefail
    expect(command, isNot(contains('release.shepaw.com')));
    expect(command, isNot(contains('install.sh')));
  });

  test('PowerShell 命令指向 shepaw.com/install.ps1', () {
    final command = installCommandFor(isWindows: true);
    expect(command, 'irm https://shepaw.com/install.ps1 | iex');
    expect(command, isNot(contains('release.shepaw.com')));
  });

  test('cliInstallCommand 走当前平台分支', () {
    expect(cliInstallCommand(), isNotEmpty);
    expect(cliInstallCommand(), contains('https://shepaw.com/install'));
  });
}
