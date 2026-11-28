import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shepaw/onboarding/known_host_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('空的和坏的名单都是空', () {
    expect(KnownHostStore.decode(null), isEmpty);
    expect(KnownHostStore.decode(''), isEmpty);
    expect(KnownHostStore.decode('not-json'), isEmpty);
    expect(KnownHostStore.decode('{"id":"x"}'), isEmpty);
  });

  test('最近用过的排在前面，空名字不覆盖', () async {
    final first = await KnownHostStore.remember(
      peerId: 'a',
      name: 'Alpha',
      local: true,
      usedAtMs: 1,
    );
    expect(first.single.local, isTrue);

    final second = await KnownHostStore.remember(
      peerId: 'b',
      name: 'Beta',
      local: false,
      usedAtMs: 2,
    );
    expect(second.map((host) => host.peerId), ['b', 'a']);

    final kept = await KnownHostStore.remember(
      peerId: 'a',
      name: '',
      local: false,
      usedAtMs: 3,
    );
    expect(kept.first.peerId, 'a');
    expect(kept.first.name, 'Alpha');
    expect(kept.first.local, isFalse);
    expect(await KnownHostStore.lastSelectedId(), 'a');
  });

  test('没带本机标记时保留原来的', () async {
    await KnownHostStore.remember(
      peerId: 'b',
      name: 'Beta',
      local: true,
      select: false,
    );
    final untouched = await KnownHostStore.remember(
      peerId: 'b',
      name: 'Beta',
      select: false,
    );
    expect(untouched.single.local, isTrue);
  });

  test('下拉在主机后面加去连接，有设备后不再单列这台电脑', () {
    const remote = KnownHost(
      peerId: 'b',
      name: 'Beta',
      local: false,
      usedAtMs: 1,
    );
    final withLocal = hostMenuEntries(
      hosts: const [
        KnownHost(peerId: 'a', name: 'Alpha', local: true, usedAtMs: 2),
        remote,
      ],
      offerThisComputer: offerThisComputer(
        isDesktop: true,
        hosts: const [
          KnownHost(peerId: 'a', name: 'Alpha', local: true, usedAtMs: 2),
          remote,
        ],
      ),
    );
    expect(withLocal.map((entry) => entry.kind), [
      HostMenuKind.host,
      HostMenuKind.host,
      HostMenuKind.connect,
    ]);

    final onlyRemote = hostMenuEntries(
      hosts: const [remote],
      offerThisComputer:
          offerThisComputer(isDesktop: true, hosts: const [remote]),
    );
    expect(onlyRemote.map((entry) => entry.kind), [
      HostMenuKind.host,
      HostMenuKind.connect,
    ]);

    final firstRun = hostMenuEntries(
      hosts: const [],
      offerThisComputer: offerThisComputer(isDesktop: true, hosts: const []),
    );
    expect(firstRun.map((entry) => entry.kind), [
      HostMenuKind.thisComputer,
      HostMenuKind.connect,
    ]);
    expect(
      offerThisComputer(isDesktop: false, hosts: const []),
      isFalse,
    );
    expect(
      offerThisComputer(
        isDesktop: true,
        hosts: const [],
        currentIsThisComputer: true,
      ),
      isFalse,
    );
  });

  test('只配对还没选中时，不抢当前主机', () async {
    await KnownHostStore.remember(
      peerId: 'a',
      name: 'Alpha',
      local: true,
      usedAtMs: 5,
    );
    await KnownHostStore.remember(
      peerId: 'b',
      name: 'Beta',
      local: false,
      select: false,
    );
    final hosts = await KnownHostStore.read();
    expect(hosts.map((host) => host.peerId), ['a', 'b']);
    expect(await KnownHostStore.lastSelectedId(), 'a');
  });

  test('同时记下两台也不会丢', () async {
    await Future.wait([
      KnownHostStore.remember(
        peerId: 'a',
        name: 'Alpha',
        local: false,
        usedAtMs: 1,
      ),
      KnownHostStore.remember(
        peerId: 'b',
        name: 'Beta',
        local: false,
        usedAtMs: 2,
      ),
    ]);
    final hosts = await KnownHostStore.read();
    expect(hosts.map((host) => host.peerId).toSet(), {'a', 'b'});
  });

  test('写回去的 json 还能读出来', () async {
    await KnownHostStore.remember(
      peerId: 'peer-2',
      name: 'OFFICE-PC',
      local: false,
      usedAtMs: 9,
    );
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonDecode(prefs.getString(KnownHostStore.key)!);
    expect(raw, isA<List<Object?>>());
    final again = await KnownHostStore.read();
    expect(again.single.name, 'OFFICE-PC');
  });
}
