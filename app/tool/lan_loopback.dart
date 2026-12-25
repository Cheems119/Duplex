import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:iperf_gui/data/device_queue.dart';
import 'package:iperf_gui/data/lan.dart';
import 'package:iperf_gui/data/local_engine.dart';
import 'package:iperf_gui/data/models.dart';

/// Standalone Windows runner, with no device enumeration or real LAN traffic.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final log = File('lan-loopback.log');
  log.writeAsStringSync('');
  void record(String line) =>
      log.writeAsStringSync('$line\n', mode: FileMode.append);
  var code = 0;
  try {
    await _multicast();
    record('Multicast loopback OK');
  } catch (error, stack) {
    record('Multicast failed: $error\n$stack');
    code = 1;
  }
  try {
    await _measure(record);
    record('Queue loopback OK');
  } catch (error, stack) {
    record('Queue failed: $error\n$stack');
    code = 1;
  }
  exit(code);
}

Future<void> _multicast() async {
  final loop = InternetAddress.loopbackIPv4;
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLoopback: true,
  );
  final interface = interfaces.firstWhere((i) => i.addresses.contains(loop));
  final receive = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  final sender = await LanService.bindSender(loop);
  try {
    receive.joinMulticast(LanService.group, interface);
    sender.multicastHops = 0;
    sender.multicastLoopback = true;
    final message = lanPacket('loopback', 5201, 'ready');
    final packet = receive
        .where((e) => e == RawSocketEvent.read)
        .map((_) => receive.receive())
        .firstWhere((d) => d?.address == loop);
    sender.send(message, LanService.group, receive.port);
    final received = await packet.timeout(const Duration(seconds: 3));
    if (utf8.decode(received!.data) != utf8.decode(message)) {
      throw StateError('Unexpected packet');
    }
  } finally {
    sender.close();
    receive.close();
  }
}

Future<void> _measure(void Function(String) record) async {
  final dir = await Directory.systemTemp.createTemp('iperf3-queue-');
  final peers = <Process>[];
  StreamSubscription<Snapshot>? stream;
  try {
    final engine = LocalEngine();
    await engine.open(storage: dir);
    final exe = File(
      Platform.resolvedExecutable,
    ).parent.uri.resolve('iperf3.exe').toFilePath();
    final targets = <Target>[];
    for (var i = 0; i < 2; i++) {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      final peer = await Process.start(exe, [
        '-s',
        if (i == 1) '-1',
        '-B',
        '127.0.0.1',
        '-p',
        '$port',
      ]);
      peers.add(peer);
      peer.stdout.drain<void>();
      peer.stderr.drain<void>();
      targets.add(Target('Local $i', '127.0.0.1', port));
    }
    var queue = DeviceQueue(engine, const Config(seconds: 2), targets);
    var current = const Snapshot();
    stream = engine.watch().listen((s) {
      current = s;
      queue.accept(s);
    });
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await queue.run(() => current);
    for (final s in queue.results) {
      record(
        '${s.config.target?.address} ${s.stage} ${s.samples.length} intervals, saved=${s.saved}, error=${s.error}',
      );
    }
    final history = await engine.listHistory(0);
    if (queue.results.length != 2 ||
        history.length != 2 ||
        queue.results.any(
          (r) => r.stage != Stage.completed || !r.saved || r.samples.isEmpty,
        )) {
      throw StateError('Missing measurements');
    }
    for (var i = 0; i < 2; i++) {
      final s = await engine.result(queue.results[i].id);
      if (s.config.target?.port != targets[i].port || s.samples.isEmpty) {
        throw StateError('Unexpected history');
      }
    }
    queue.dispose();
    // A zero-gap repeat is the case most likely to catch an overlapping
    // client or a server that has not finished cleaning up the last run.
    queue = DeviceQueue(engine, const Config(seconds: 2), [
      targets.first,
    ], repeat: const RepeatPlan(rounds: 3, gap: 0));
    await queue.run(() => current);
    for (final s in queue.results) {
      record(
        'Repeat ${s.id} ${s.stage} ${s.samples.length} intervals, saved=${s.saved}',
      );
    }
    final saved = await engine.listHistory(0);
    if (saved.length != 5 ||
        queue.results.map((s) => s.id).toSet().length != 3 ||
        queue.results.any(
          (s) =>
              !s.saved ||
              s.stage != Stage.completed ||
              s.samples.isEmpty ||
              s.config.target?.address != targets.first.address,
        )) {
      throw StateError('Repeated measurements were not saved independently');
    }
    queue.dispose();
    record('Continuous loopback OK');
  } finally {
    // The native watch stream stays open for the lifetime of this runner.
    unawaited(stream?.cancel());
    for (final p in peers) {
      p.kill();
      await p.exitCode;
    }
    await dir.delete(recursive: true);
  }
}
