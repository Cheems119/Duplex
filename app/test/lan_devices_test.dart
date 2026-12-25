import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/lan.dart';
import 'package:iperf_gui/data/lan_session.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/shell.dart';
import 'client_test.dart' show Replay, loadFonts;
import 'history_selection_test.dart' show tap;

const desk = (host: '192.168.1.20', port: 5201, name: 'Studio PC', busy: false);
const pad = (host: '192.168.1.32', port: 5201, name: 'MagicPad', busy: false);
const phone = (host: '192.168.1.53', port: 5201, name: 'Magic6', busy: true);
const router = Target('OpenWrt', '192.168.1.1', 5201);
const peers = [desk, pad, phone];

class _Service extends LanService {
  final changes = StreamController<List<LanPeer>>.broadcast();
  final names = <String>[];
  @override
  Stream<bool> announce(
    InternetAddress address,
    int serverPort,
    String name,
    bool Function() busy,
  ) {
    names.add(name);
    return Stream.value(true);
  }

  @override
  Stream<List<LanPeer>> browse() => changes.stream;
}

class _Client extends Replay {
  final service = _Service();
  final stream = StreamController<Snapshot>();
  final started = <Config>[];
  final completed = <String, Snapshot>{};
  final stopped = <String>[];

  @override
  Stream<Snapshot> watch() => stream.stream;

  @override
  Future<String> start(Config config) async {
    started.add(config);
    final id = '${started.length}';
    stream.add(
      Snapshot(
        id: id,
        config: config,
        stage: Stage.running,
        samples: const [Sample(0, 1, 821e6, 102625000)],
      ),
    );
    return id;
  }

  void finish([Stage stage = Stage.completed]) {
    final id = '${started.length}';
    final rate = started.length == 1 ? 926e6 : 618e6;
    final s = Snapshot(
      id: id,
      config: started.last,
      stage: stage,
      time: 1798042200000,
      received: rate,
      bytes: (rate * 1.25).round(),
      samples: [
        for (var i = 0; i < 10; i++)
          Sample(i.toDouble(), i + 1.0, rate, (rate / 8).round()),
      ],
    );
    completed[id] = s;
    stream.add(s);
  }

  @override
  Future<void> cancel(String id) async {
    stopped.add(id);
    finish(Stage.cancelled);
  }

  @override
  Future<Snapshot> result(String id) async => completed[id]!;
}

final _screen = GlobalKey();
Future<void> _shot(WidgetTester t, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_LAN')) return;
  await t.runAsync(() async {
    final b =
        _screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('../dist/lan-check')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<_Client> _open(
  WidgetTester t, {
  Size size = const Size(390, 844),
  bool english = false,
  bool large = false,
  List<Target> saved = const [router],
  bool listening = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  if (large) {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  final client = _Client();
  await t.pumpWidget(
    RepaintBoundary(
      key: _screen,
      child: ProviderScope(
        overrides: [
          lanService.overrideWithValue(client.service),
          engineProvider.overrideWithValue(client),
          if (listening) serverActive.overrideWithValue(true),
          initialPrefs.overrideWithValue(
            Preferences(
              targets: saved,
              language: english ? AppLanguage.en : AppLanguage.zh,
              theme: english ? ThemeMode.dark : ThemeMode.light,
            ),
          ),
        ],
        child: const IperfApp(),
      ),
    ),
  );
  await t.pumpAndSettle();
  if (!large && !english) await _shot(t, 'entry');
  final button = find.text(english ? 'LAN' : '局域网');
  await t.ensureVisible(button);
  await tap(t, button);
  expect(client.service.changes.hasListener, isTrue);
  client.service.changes.add(peers);
  await t.pumpAndSettle();
  return client;
}

Finder check(String host) => find.descendant(
  of: find.byKey(ValueKey('$host:5201')),
  matching: find.byType(Checkbox),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);
  testWidgets('server opt-in, editable alias and active announcement', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final client = _Client();
    await t.pumpWidget(
      RepaintBoundary(
        key: _screen,
        child: ProviderScope(
          overrides: [
            lanService.overrideWithValue(client.service),
            engineProvider.overrideWithValue(client),
            serverProvider.overrideWith(
              (ref) => Stream.value(
                ServerStatus.from({
                  'status': 'listening',
                  'host': desk.host,
                  'port': desk.port,
                  'reverse': false,
                }),
              ),
            ),
          ],
          child: const IperfApp(),
        ),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, find.text('服务端'));
    expect(client.service.names, isEmpty);
    final allow = find.text('在局域网公布此服务端');
    await t.ensureVisible(allow);
    await tap(t, allow);
    final active = find.text('正在通告此服务端');
    await t.ensureVisible(active);
    await tap(t, active);
    await t.enterText(find.byType(TextFormField), 'Studio PC');
    await t.pumpAndSettle();
    await tap(t, find.text('保存'));
    expect(client.service.names.last, desk.name);
    await _shot(t, 'server');
    await tap(t, allow);
    expect(active, findsNothing);
  });

  testWidgets('sending the queue to background stops the remaining runs', (
    t,
  ) async {
    final client = await _open(t);
    await tap(t, check(desk.host));
    await tap(t, check(pad.host));
    await tap(t, find.text('依次测速 (2)'));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(client.stopped, ['1']);
    expect(client.started, hasLength(1));
    expect(find.text('已跳过'), findsOneWidget);
  });
  testWidgets('device selection, live queue, summary, comparison and export', (
    t,
  ) async {
    final client = await _open(t);
    expect(t.widget<Checkbox>(check(phone.host)).onChanged, isNull);
    await tap(t, check(desk.host));
    await tap(t, check(pad.host));
    await _shot(t, 'devices');
    await tap(t, find.text('依次测速 (2)'));
    expect(client.service.changes.hasListener, isFalse);
    expect(client.started.single.target!.host, desk.host);
    expect(find.text('等待中'), findsOneWidget);
    client.finish();
    await t.pumpAndSettle();
    expect(client.started.last.target!.host, pad.host);
    await _shot(t, 'queue');
    client.finish();
    await t.pumpAndSettle();
    expect(find.text('测速汇总'), findsOneWidget);
    expect(find.textContaining('926'), findsOneWidget);
    expect(find.textContaining('618'), findsOneWidget);
    await _shot(t, 'summary');
    client.completed.clear();
    await tap(t, find.text('对比记录'));
    expect(find.byTooltip('分享结果'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('导出记录'));
    expect(find.textContaining('CSV'), findsWidgets);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(client.service.changes.hasListener, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('tap a discovered target, remember it and release the receiver', (
    t,
  ) async {
    final client = await _open(t);
    await tap(t, find.text(desk.name));
    expect(client.savedPreferences?.draft.target?.host, desk.host);
    expect(client.savedPreferences?.targets.length, 2);
    expect(client.service.changes.hasListener, isFalse);
    expect(client.started, isEmpty);
  });

  testWidgets('deduplicate saved addresses and remove stale selections', (
    t,
  ) async {
    final client = await _open(
      t,
      saved: const [Target('Desk', '192.168.1.20', 5201), router],
    );
    expect(find.text('Desk'), findsOneWidget);
    expect(find.text(desk.name), findsNothing);
    await tap(t, check(desk.host));
    await tap(t, check(pad.host));
    client.service.changes.add([
      (host: desk.host, name: desk.name, port: desk.port, busy: true),
    ]);
    await t.pumpAndSettle();
    expect(find.text('依次测速 (2)'), findsNothing);
    expect(t.widget<Checkbox>(check(desk.host)).value, isFalse);
    expect(t.widget<Checkbox>(check(desk.host)).onChanged, isNull);
    expect(find.text(pad.name), findsNothing);
    await tap(t, find.byTooltip('刷新设备'));
    client.service.changes.addError(const SocketException('offline'));
    await t.pumpAndSettle();
    expect(find.textContaining('检查网络'), findsOneWidget);
    expect(find.text(router.name), findsOneWidget);
  });

  testWidgets(
    'Windows layout, selection order, stop queue and skip remaining targets',
    (t) async {
      final client = await _open(t, english: true, size: const Size(1280, 800));
      await tap(t, check(router.host));
      await tap(t, check(pad.host));
      await _shot(t, 'desktop');
      await tap(t, find.text('Run in order (2)'));
      expect(client.started.single.target?.address, router.address);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(t, find.text('Stop queue'));
      expect(client.stopped, ['1']);
      expect(client.started.length, 1);
      expect(find.text('Skipped'), findsOneWidget);
      expect(find.text('Queue stopped'), findsOneWidget);
    },
  );

  testWidgets('320 px, large English text and local listener interlock', (
    t,
  ) async {
    final client = await _open(
      t,
      size: const Size(320, 640),
      english: true,
      large: true,
      listening: true,
    );
    await tap(t, check(desk.host));
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Start'))
          .onPressed,
      isNull,
    );
    expect(client.started, isEmpty);
    expect(t.takeException(), isNull);
  });
}
