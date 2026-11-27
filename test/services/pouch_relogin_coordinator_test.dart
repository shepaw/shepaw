import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shepaw/services/pouch_relogin_coordinator.dart';

void main() {
  late bool passwordRequired;
  late bool onGate;
  late bool offlineEntry;
  late int opens;
  Completer<void>? inflight;
  final pendingFrames = <void Function()>[];

  PouchReloginCoordinator build({Future<void> Function()? openGate}) {
    return PouchReloginCoordinator(
      passwordRequired: () => passwordRequired,
      onGate: () => onGate,
      offlineEntry: () => offlineEntry,
      openGate: openGate ??
          () {
            opens += 1;
            inflight = Completer<void>();
            return inflight!.future;
          },
      schedule: pendingFrames.add,
    );
  }

  void flushFrames() {
    while (pendingFrames.isNotEmpty) {
      final batch = List<void Function()>.of(pendingFrames);
      pendingFrames.clear();
      for (final task in batch) {
        task();
      }
    }
  }

  setUp(() {
    passwordRequired = false;
    onGate = true;
    offlineEntry = false;
    opens = 0;
    inflight = null;
    pendingFrames.clear();
  });

  test('主机已要密码、冷启动却进了主页：离开门页后立刻退回登录页', () async {
    final c = build();
    passwordRequired = true;
    onGate = true;
    c.check();
    flushFrames();
    expect(opens, 0);

    // 模拟 Splash 竞态把用户送进 /home。
    onGate = false;
    c.check();
    expect(opens, 0, reason: '延到下一帧再操作 Navigator，避免 didPush 重入');
    flushFrames();
    await pumpEventQueue();
    expect(opens, 1);
  });

  test('已在主页上时主机要求重新登录：立刻切去登录页', () async {
    final c = build();
    onGate = false;
    passwordRequired = true;
    c.check();
    flushFrames();
    await pumpEventQueue();
    expect(opens, 1);
  });

  test('用户主动离线进入主页时不被踢回登录页', () async {
    final c = build();
    onGate = false;
    passwordRequired = true;
    offlineEntry = true;
    c.check();
    flushFrames();
    await pumpEventQueue();
    expect(opens, 0);
  });

  test('同一帧内多次触发或导航在途时，不会重复发起进门跳转', () async {
    final c = build();
    onGate = false;
    passwordRequired = true;

    c.check();
    c.check();
    c.check();
    expect(pendingFrames.length, 1);

    flushFrames();
    await pumpEventQueue();
    expect(opens, 1);

    // 导航尚未完成时再次触发也忽略。
    c.check();
    flushFrames();
    await pumpEventQueue();
    expect(opens, 1);

    // 完成后已经落在门页，不再重复触发。
    onGate = true;
    inflight!.complete();
    await pumpEventQueue();
    c.check();
    flushFrames();
    expect(opens, 1);
  });

  test('排到下一帧前已经恢复登录态，不再跳走', () async {
    final c = build();
    onGate = false;
    passwordRequired = true;
    c.check();
    expect(pendingFrames.length, 1);

    passwordRequired = false;
    flushFrames();
    await pumpEventQueue();
    expect(opens, 0);
  });

  test('导航过程抛异常不会永久锁死守卫', () async {
    var shouldThrow = true;
    final c = build(
      openGate: () async {
        opens += 1;
        if (shouldThrow) throw StateError('nav failed');
      },
    );
    onGate = false;
    passwordRequired = true;

    c.check();
    flushFrames();
    await pumpEventQueue();
    expect(opens, 1);

    shouldThrow = false;
    c.check();
    flushFrames();
    await pumpEventQueue();
    expect(opens, 2);
  });
}
