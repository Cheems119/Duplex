import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/device_queue.dart';
import 'package:iperf_gui/data/lan.dart';
import 'package:iperf_gui/data/lan_session.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/session.dart';
import 'client_test.dart' show Replay;

class _Engine extends Replay {
  final servers = StreamController<ServerStatus>();
  @override
  Stream<ServerStatus> watchServer() => servers.stream;
  final started = <Config>[];
  final cancelled = <String>[];
  Completer<String>? pending;
  @override
  Future<String> start(Config config) async {
    started.add(config);
    if (config.target!.name == 'reject') throw StateError('reject');
    return pending?.future ?? Future.value('${started.length}');
  }

  @override
  Future<void> cancel(String id) async => cancelled.add(id);
}

class _Beacon extends LanService {
  String? live;
  bool Function()? checkBusy;
  @override
  Stream<bool> announce(
    InternetAddress address,
    int serverPort,
    String name,
    bool Function() busy,
  ) {
    late StreamController<bool> controller;
    controller = StreamController<bool>(
      onListen: () {
        live = '$name ${address.address}:$serverPort';
        checkBusy = busy;
        controller.add(true);
      },
      onCancel: () => live = null,
    );
    return controller.stream;
  }
}

void main() {
  const t1 = Target('A', '192.168.1.1', 5201);
  const t2 = Target('B', '192.168.1.2', 5201);
  final source = InternetAddress(t1.host);
  const now = Duration.zero;
  test(
    'beacons use packet source, deduplicate, expire, update busy and withdraw',
    () {
      final table = LanDirectory();
      final packet = lanPacket('客厅', 5201, 'ready');
      final data = jsonDecode(utf8.decode(packet)) as Map;
      data['host'] = '10.0.0.1';
      expect(table.receive(source, utf8.encode(jsonEncode(data)), now), isTrue);
      expect(table.peers.single.host, source.address);
      expect(
        table.receive(source, packet, const Duration(seconds: 2)),
        isFalse,
      );
      expect(table.expire(const Duration(seconds: 8)), isFalse);
      expect(table.expire(const Duration(seconds: 9)), isTrue);
      expect(table.receive(source, packet, now), isTrue);
      expect(table.receive(source, lanPacket('客厅', 5201, 'busy'), now), isTrue);
      expect(table.peers.single.busy, isTrue);
      expect(
        table.receive(source, lanPacket('客厅', 5202, 'ready'), now),
        isTrue,
      );
      expect(table.receive(source, lanPacket('客厅', 5201, 'bye'), now), isTrue);
      expect(table.peers.single.port, 5202);
    },
  );

  test('bounded directory rejects malformed or unrelated announcements', () {
    final table = LanDirectory();
    for (final bytes in [
      [255],
      [0],
      utf8.encode('[]'),
      utf8.encode('{"service":"iperf3-gui/2"}'),
      List.filled(513, 32),
      lanPacket('a', 0, 'ready'),
      lanPacket('a', 65536, 'ready'),
      lanPacket('a', 5201, 'start'),
      lanPacket('a\nb', 5201, 'ready'),
      lanPacket('a' * 49, 5201, 'ready'),
      lanPacket(' ', 1, 'ready'),
    ]) {
      expect(table.receive(source, bytes, now), isFalse);
    }
    for (final ip in [
      '127.0.0.1',
      '::1',
      '192.0.2.1',
      '172.32.0.1',
      '239.1.2.3',
    ]) {
      expect(
        table.receive(InternetAddress(ip), lanPacket('a', 1, 'ready'), now),
        isFalse,
      );
    }
    for (var i = 1; i <= 70; i++) {
      table.receive(source, lanPacket('a', i, 'ready'), now);
    }
    expect(table.peers.length, 64);
  });

  test('opt-in follows server lifetime and excludes loopback', () async {
    final engine = _Engine();
    final service = _Beacon();
    final scope = ProviderContainer(
      overrides: [
        engineProvider.overrideWithValue(engine),
        lanService.overrideWithValue(service),
      ],
    );
    addTearDown(scope.dispose);
    scope.listen(announcing, (_, _) {});
    scope.listen(serverProvider, (_, _) {});
    Future<void> send(String status, String ip) async {
      engine.servers.add(
        ServerStatus.from({
          'status': status,
          'host': ip,
          'port': 5201,
          'reverse': false,
        }),
      );
      await Future<void>.delayed(Duration.zero);
      await scope.pump();
    }

    await send('listening', t1.host);
    expect(service.live, isNull);
    scope.read(deviceName.notifier).state = 'Desk';
    scope.read(allowDiscovery.notifier).state = true;
    await scope.pump();
    expect(service.live, 'Desk 192.168.1.1:5201');
    expect(service.checkBusy!(), isFalse);
    await send('running', t1.host);
    expect(service.checkBusy!(), isTrue);
    await send('stopping', t1.host);
    expect(service.live, isNull);
    await send('listening', '127.0.0.1');
    expect(service.live, isNull);
    await send('listening', t2.host);
    expect(service.live, contains(t2.host));
    scope.read(allowDiscovery.notifier).state = false;
    await scope.pump();
    expect(service.live, isNull);
    await engine.servers.close();
  });

  test(
    'queue advances only on matching terminal state, preserves settings and skips failures',
    () async {
      final engine = _Engine();
      final q = DeviceQueue(engine, const Config(seconds: 30, reverse: true), [
        t1,
        const Target('reject', '192.168.1.3', 5201),
        t2,
      ]);
      final run = q.run(() => const Snapshot());
      await Future<void>.delayed(Duration.zero);
      q.accept(const Snapshot(id: 'stale', stage: Stage.completed));
      q.accept(const Snapshot(id: '1', stage: Stage.running));
      expect(engine.started.single.target, t1);
      q.accept(const Snapshot(id: '1', stage: Stage.failed));
      await Future<void>.delayed(Duration.zero);
      expect(engine.started.last.target, t2);
      expect(engine.started.last.reverse, isTrue);
      expect(engine.started.last.seconds, 30);
      q.accept(const Snapshot(id: '3', stage: Stage.completed));
      await run;
      expect(q.results.map((s) => s.stage), [
        Stage.failed,
        Stage.failed,
        Stage.completed,
      ]);
      expect(q.done, isTrue);
      q.dispose();
    },
  );

  testWidgets('unresponsive start aborts the queue and cancels a late id', (
    t,
  ) async {
    final engine = _Engine()..pending = Completer<String>();
    final q = DeviceQueue(engine, const Config(), [t1, t2]);
    final run = q.run(() => const Snapshot());
    await t.pump(const Duration(seconds: 11));
    await run;
    expect(q.done && q.stopped, isTrue);
    expect(engine.started.length, 1);
    q.dispose();
    engine.pending!.complete('late');
    await t.pump();
    expect(engine.cancelled, ['late']);
  });

  test('terminal snapshot can precede start response', () async {
    final engine = _Engine();
    final q = DeviceQueue(engine, const Config(), [t1, t2]);
    await q.run(
      () => Snapshot(id: '${engine.started.length}', stage: Stage.completed),
    );
    expect(q.results.map((s) => s.id), ['1', '2']);
    q.dispose();
  });

  test(
    'stop before start returns cancels once and never runs the next target',
    () async {
      final engine = _Engine()..pending = Completer<String>();
      final q = DeviceQueue(engine, const Config(), [t1, t2]);
      final run = q.run(() => const Snapshot());
      q.stop();
      engine.pending!.complete('first');
      await Future<void>.delayed(Duration.zero);
      q.stop();
      expect(engine.cancelled, ['first']);
      q.accept(const Snapshot(id: 'first', stage: Stage.cancelled));
      await run;
      expect(engine.started.length, 1);
      expect(q.results.single.stage, Stage.cancelled);
      q.dispose();
    },
  );

  test(
    'loss of status stream cancels the queue rather than overlapping tests',
    () async {
      final engine = _Engine();
      final q = DeviceQueue(engine, const Config(), [t1, t2]);
      final run = q.run(() => const Snapshot());
      await Future<void>.delayed(Duration.zero);
      q.lostStream();
      await run;
      expect(engine.cancelled, ['1']);
      expect(engine.started.length, 1);
      expect(q.stopped, isTrue);
      q.dispose();
    },
  );
}
