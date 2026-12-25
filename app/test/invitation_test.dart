import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/invitation.dart';
import 'package:iperf_gui/data/history.dart';
import 'package:iperf_gui/data/report.dart';
import 'package:iperf_gui/data/lan.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/nearby.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/features/cooperative.dart';
import 'package:iperf_gui/l10n/strings.dart';

class _Side {
  _Side(
    this.name, {
    Duration timeout = const Duration(seconds: 3),
    bool desktop = false,
  }) {
    channel = Invitations(
      desktop: desktop,
      identity: () => (name: name, icon: 'tablet'),
      busy: () => busy,
      accepting: () => visible,
      timeout: timeout,
      show: (value) {
        request = value;
      },
      changed: () {},
      start: (config, key, serve) async {
        starts.add((config: config, key: key, serve: serve));
        return pending?.future ?? Future.value(name);
      },
      stop: (id) async => stops.add(id),
    );
  }
  final String name;
  late final Invitations channel;
  Invitation? request;
  bool busy = false, visible = true;
  final starts = <({Config config, String key, bool serve})>[];
  final stops = <String>[];
  Completer<String>? pending;
  void snapshot(Stage stage, {bool ready = false}) => channel.snapshot(
    Snapshot(
      id: name,
      cooperative: true,
      stage: stage,
      ready: ready,
      config: const Config(target: Target('peer', '127.0.0.1', 24567)),
    ),
  );
  void confirm() => channel.confirm(request!);
  void dismiss() => channel.dismiss(request!);
}

Future<void> _until(bool Function() condition) async {
  for (var tick = 0; tick < 300; tick++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('Timed out waiting for invitation state');
}

const _draft = Config(
  target: Target('private', '10.1.2.3', 5201),
  seconds: 4,
  options: TestOptions(bitrate: 10000000, bind: '10.1.2.4', localPort: 5600),
);

void main() {
  test('single-use ports do not split device history or appear in reports', () {
    Snapshot parse(int port) => Snapshot.from({
      'cooperative': true,
      'id': 'r$port',
      'time': 1,
      'revision': 3,
      'bytes': 0,
      'stage': 'completed',
      'saved': true,
      'incomplete': false,
      'config': _draft.copy(target: Target('A', '192.168.1.8', port)).toJson(),
    });
    final first = parse(34001), second = parse(34002);
    expect(differentConditions(first.config, second.config), isFalse);
    expect(
      const HistoryQuery(address: '192.168.1.8').apply([first, second]),
      hasLength(2),
    );
    final report = ResultReport([first, second], includeTarget: true);
    expect(utf8.decode(report.csvBytes()), isNot(contains('34001')));
    expect(utf8.decode(report.jsonBytes()), isNot(contains('34002')));
  });

  test('invitation discovery is distinct from legacy services and expires', () {
    final directory = NearbyDirectory();
    final address = InternetAddress('192.168.1.2');
    List<int> beacon({
      String status = 'ready',
      int port = 23000,
      String name = 'Tablet',
    }) => utf8.encode(
      jsonEncode({
        'service': invitationProtocol,
        'name': name,
        'icon': 'tablet',
        'host': '8.8.8.8',
        'port': port,
        'status': status,
      }),
    );
    bool add(List<int> bytes) =>
        directory.receive(address, bytes, Duration.zero);
    expect(add(lanPacket('old', 5201, 'ready')), isFalse);
    expect(LanDirectory().receive(address, beacon(), Duration.zero), isFalse);
    expect(
      directory.receive(InternetAddress('8.8.8.8'), beacon(), Duration.zero),
      isFalse,
    );
    expect(add(beacon(port: 22)), isFalse);
    expect(add(beacon(name: 'bad\nname')), isFalse);
    expect(add(beacon()), isTrue);
    expect(directory.peers.single.host, address.address);
    expect(add(beacon(status: 'busy')), isTrue);
    expect(directory.peers.single.busy, isTrue);
    expect(add(beacon(status: 'bye', port: 23001)), isFalse);
    expect(directory.expire(const Duration(seconds: 7)), isTrue);
    expect(directory.peers, isEmpty);
  });

  test(
    'requests carry bounded settings only, never a target or source binding',
    () {
      final data = invitationParams(_draft);
      expect(
        data.keys,
        unorderedEquals([
          'seconds',
          'mode',
          'streams',
          'omit',
          'interval',
          'udp',
          'rate',
        ]),
      );
      final config = invitationConfig({
        ...data,
        'host': '10.0.0.1',
        'port': 44,
        'bind': '10.0.0.1',
      })!;
      expect(config.target, isNull);
      expect(config.options.bind, isNull);
      expect(config.options.localPort, isNull);
      for (final bad in <Json>[
        {'seconds': 0},
        {'seconds': 61},
        {'mode': 'invalid'},
        {'streams': 9},
        {'streams': 0},
        {'omit': 31},
        {'interval': 499},
        {'udp': true, 'rate': null},
        {'rate': '0'},
        {'mode': 'bidirectional', 'rate': 5000000001},
      ]) {
        expect(invitationConfig({...data, ...bad}), isNull);
      }
      final prefs = Preferences.from(
        jsonDecode(
          jsonEncode(
            const Preferences(
              nearbyName: 'T',
              nearbyIcon: 'tablet',
              nearbyVisible: false,
            ),
          ),
        ),
      );
      expect(prefs.copy(seconds: 5).nearbyVisible, isFalse);
      expect(prefs.nearbyIcon, 'tablet');
      expect(prefs.nearbyName, 'T');
    },
  );

  group('two endpoints with a real TCP control channel', () {
    late _Side a, b;
    late ServerSocket listener;
    late NearbyPeer peer;
    setUp(() async {
      a = _Side('A');
      b = _Side('B');
      listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      listener.listen((socket) => b.channel.receive(socket));
      peer = (
        host: listener.address.address,
        port: listener.port,
        device: (name: 'B', icon: 'tablet'),
        busy: false,
      );
    });
    tearDown(() async {
      a.channel.suspend(dispose: true);
      b.channel.suspend(dispose: true);
      await listener.close();
    });
    Future<void> invite() async {
      expect(a.channel.offer(peer, _draft), isTrue);
      expect(a.request!.value, InvitePhase.confirm);
      expect(b.request, isNull);
      a.confirm();
      await _until(() => b.request != null);
      expect(b.request!.localConfig.reverse, isTrue);
      expect(b.request!.peer.device.name, 'A');
      expect(b.starts, isEmpty);
      expect(a.starts, isEmpty);
    }

    Future<void> accept() async {
      await invite();
      b.confirm();
      b.confirm();
      await _until(() => b.request!.id != null);
      expect(b.starts, hasLength(1));
      expect(a.starts, isEmpty);
      b.snapshot(Stage.starting, ready: true);
      await _until(() => a.request!.id != null);
      a.snapshot(Stage.running);
      expect(a.starts.single.key, b.starts.single.key);
      expect(a.starts.single.config.target!.port, 24567);
      expect(b.starts.single.serve, isTrue);
      expect(a.starts.single.serve, isFalse);
      expect(a.starts.single.config.options.bind, isNull);
    }

    test(
      'approval waits for listen success, completion on one end preserves late samples',
      () async {
        await accept();
        a.snapshot(Stage.completed);
        await _until(() => b.request!.otherDone);
        expect(b.stops, isEmpty);
        b.snapshot(Stage.completed);
        expect(b.request!.value, InvitePhase.finished);
        expect(b.channel.occupied, isFalse);
      },
    );
    for (final mode in TestDirection.values) {
      test(
        'mobile invites desktop, preserving local ${mode.name} direction',
        () async {
          b = _Side('B', desktop: true);
          a.channel.offer(peer, _draft.copy(mode: mode));
          a.confirm();
          await _until(() => b.request != null);
          expect(a.starts, isEmpty);
          expect(b.starts, isEmpty);
          b.confirm();
          await _until(() => a.request!.id != null);
          expect(a.starts.single.serve, isTrue);
          expect(b.starts, isEmpty);
          a.snapshot(Stage.starting, ready: true);
          await _until(() => b.request!.id != null);
          expect(b.starts.single.serve, isFalse);
          expect(a.starts.single.key, b.starts.single.key);
          expect(b.starts.single.config.target!.port, 24567);
          final other = switch (mode) {
            TestDirection.upload => TestDirection.download,
            TestDirection.download => TestDirection.upload,
            TestDirection.bidirectional => TestDirection.bidirectional,
          };
          expect(a.request!.localConfig.mode, mode);
          expect(b.request!.localConfig.mode, other);
          expect(a.starts.single.config.mode, other);
          expect(b.starts.single.config.mode, other);
        },
      );
    }
    test('desktop to desktop keeps the original listener role', () async {
      a = _Side('A', desktop: true);
      b = _Side('B', desktop: true);
      await accept();
    });
    test('decline, cooldown and busy never launch a worker', () async {
      await invite();
      b.dismiss();
      await _until(() => a.request!.value == InvitePhase.declined);
      expect(a.channel.offer(peer, _draft), isTrue);
      a.confirm();
      await _until(() => a.request!.value == InvitePhase.busy);
      expect(a.starts, isEmpty);
      expect(b.starts, isEmpty);
    });
    test('an occupied receiver does not prompt', () async {
      b.busy = true;
      a.channel.offer(peer, _draft);
      a.confirm();
      await _until(() => a.request!.value == InvitePhase.busy);
      expect(b.request, isNull);
    });
    test('foreground loss withdraws a pending invitation', () async {
      await invite();
      b.channel.suspend();
      await _until(() => a.request!.value == InvitePhase.cancelled);
      b.confirm();
      expect(b.starts, isEmpty);
    });
    test('expiry cannot be accepted afterwards', () async {
      b = _Side('B', timeout: const Duration(milliseconds: 100));
      await invite();
      await _until(() => a.request!.value == InvitePhase.expired);
      b.confirm();
      expect(b.starts, isEmpty);
    });
    test('cancellation during launch stops only that new worker', () async {
      await invite();
      b.pending = Completer<String>();
      b.confirm();
      await _until(() => b.starts.isNotEmpty);
      a.dismiss();
      await _until(() => b.request!.value == InvitePhase.cancelled);
      b.pending!.complete('late');
      await _until(() => b.stops.isNotEmpty);
      expect(b.stops, ['late']);
      expect(a.starts, isEmpty);
    });
    test('either endpoint can stop the active test', () async {
      await accept();
      b.snapshot(Stage.cancelling);
      await _until(() => a.stops.isNotEmpty);
      expect(a.stops, ['A']);
      expect(b.stops, isEmpty);
    });
  });

  testWidgets(
    'in-app invitation shows the local direction and works on a narrow screen',
    (tester) async {
      final b = _Side('B');
      final request = Invitation(
        (
          host: '192.168.1.123',
          port: 12345,
          device: (name: 'A', icon: 'phone'),
          busy: false,
        ),
        _draft,
        true,
      );
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final lang in ['zh', 'en']) {
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(lang),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(body: InvitationDialog(b.channel, request)),
          ),
        );
        await tester.pump();
        expect(
          find.textContaining(lang == 'zh' ? '下载' : 'Download'),
          findsOneWidget,
        );
        expect(find.text(lang == 'zh' ? '拒绝' : 'Decline'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
