import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/device_queue.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/chart.dart';
import 'package:iperf_gui/shell.dart';
import 'client_test.dart' show Replay, loadFonts;
import 'history_selection_test.dart' show tap;

const _desk = Target('Studio PC', '192.168.1.20', 5201);
const _config = Config(target: _desk, reverse: true);

class _Engine extends Replay {
  final stream = StreamController<Snapshot>.broadcast();
  final starts = <Config>[];
  final cancels = <String>[];

  @override
  Stream<Snapshot> watch() => stream.stream;

  @override
  Future<String> start(Config config) async {
    starts.add(config);
    stream.add(snapshot(Stage.running));
    return '${starts.length}';
  }

  Snapshot snapshot(Stage stage, {bool saved = true}) {
    final n = starts.length;
    final samples = <Sample>[];
    final count = stage == Stage.failed
        ? 0
        : stage == Stage.completed
        ? 10
        : 6;
    for (var i = 0; i < count; i++) {
      final bps =
          (const [732, 806, 851, 812, 866, 886, 937, 923, 867, 805][i] +
              n % 5 * 8) *
          1e6;
      samples.add(Sample(i.toDouble(), i + 1.0, bps, (bps / 8).round()));
    }
    final bytes = samples.fold(0, (v, s) => v + s.bytes);
    final mean = count > 0 ? bytes * 8 / count : null;
    return Snapshot(
      id: '$n',
      time: DateTime(2026, 12, 24, 15, 30, n * 10).millisecondsSinceEpoch,
      config: starts.last,
      stage: stage,
      samples: samples,
      saved: saved,
      received: stage == Stage.completed ? mean : null,
      mean: mean,
      bytes: bytes,
    );
  }

  void finish() => stream.add(snapshot(Stage.completed));

  @override
  Future<void> cancel(String id) async {
    cancels.add(id);
    stream.add(snapshot(Stage.cancelled));
  }
}

final _screen = GlobalKey();
Future<void> _shot(WidgetTester t, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_CONTINUOUS')) return;
  await t.runAsync(() async {
    final b =
        _screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await b.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('../dist/continuous-check')
      ..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

Future<_Engine> _open(
  WidgetTester t, {
  bool english = false,
  bool large = false,
  bool listening = false,
  Size size = const Size(390, 844),
}) async {
  final engine = _Engine();
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  if (large) {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  await t.pumpWidget(
    RepaintBoundary(
      key: _screen,
      child: ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(engine),
          initialPrefs.overrideWithValue(
            Preferences(
              draft: _config,
              language: english ? AppLanguage.en : AppLanguage.zh,
              theme: english ? ThemeMode.dark : ThemeMode.light,
            ),
          ),
          if (listening) serverActive.overrideWithValue(true),
        ],
        child: const IperfApp(),
      ),
    ),
  );
  await t.pumpAndSettle();
  final launch = find.text(english ? 'Continuous' : '连续测速');
  await t.ensureVisible(launch);
  if (!english && !listening) await _shot(t, 'entry');
  await tap(t, launch);
  return engine;
}

Finder _inDialog(String text) =>
    find.descendant(of: find.byType(Dialog), matching: find.text(text));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets(
    'wait only between tests, preserve settings and ignore stale snapshots',
    (t) async {
      final engine = _Engine();
      const config = Config(
        target: _desk,
        mode: TestDirection.bidirectional,
        seconds: 30,
        options: TestOptions(omit: 2, parallel: 3),
      );
      final q = DeviceQueue(engine, config, [
        _desk,
      ], repeat: const RepeatPlan(rounds: 2, gap: 5));
      final run = q.run(() => const Snapshot());
      await t.pump();
      q.accept(engine.snapshot(Stage.completed));
      await t.pump();
      expect(q.remaining, 5);
      await t.pump(const Duration(seconds: 4));
      expect(q.remaining, 1);
      expect(engine.starts, hasLength(1));
      await t.pump(const Duration(seconds: 1));
      expect(engine.starts, hasLength(2));
      expect(engine.starts.last.toJson(), config.toJson());
      q.accept(q.results.first);
      expect(q.finishedCount, 1);
      q.accept(engine.snapshot(Stage.completed));
      await run;
      expect(q.remaining, 0);
      expect(q.done, isTrue);
      expect(q.results.map((r) => r.id), ['1', '2']);
      q.dispose();
    },
  );

  testWidgets(
    'failed connection stays missing, retries after 5 s and stops on storage failure',
    (t) async {
      final engine = _Engine();
      final q = DeviceQueue(engine, _config, [
        _desk,
      ], repeat: const RepeatPlan(untilStopped: true));
      final run = q.run(() => const Snapshot());
      await t.pump();
      q.accept(engine.snapshot(Stage.failed));
      await t.pump(const Duration(seconds: 1));
      expect(q.results.single.rate, isNull);
      expect(q.results.single.samples, isEmpty);
      expect(engine.starts, hasLength(1));
      await t.pump(const Duration(seconds: 5));
      expect(engine.starts, hasLength(2));
      q.accept(engine.snapshot(Stage.completed, saved: false));
      await run;
      expect(q.stopped, isTrue);
      expect(q.results.last.saved, isFalse);
      q.dispose();
    },
  );

  test(
    'unbounded mode retains the latest 100 full records and original round numbers',
    () async {
      final engine = _Engine();
      final q = DeviceQueue(engine, _config, [
        _desk,
      ], repeat: const RepeatPlan(untilStopped: true));
      await q.run(
        () => engine.snapshot(
          engine.starts.length == 105 ? Stage.cancelled : Stage.completed,
        ),
      );
      expect(q.finishedCount, 105);
      expect(q.firstRound, 6);
      expect(q.results, hasLength(100));
      expect(q.results.first.id, '6');
      expect(q.results.first.samples, hasLength(10));
      expect(q.results.last.stage, Stage.cancelled);
      q.dispose();
    },
  );

  testWidgets(
    'three live rounds, independent curves, detail, comparison and export',
    (t) async {
      final engine = await _open(t);
      await _shot(t, 'setup');
      await tap(t, _inDialog('开始测速'));
      expect(find.text('第 1 轮 / 3'), findsOneWidget);
      engine.finish();
      await t.pumpAndSettle();
      expect(find.text('第 2 轮 / 3'), findsOneWidget);
      expect(
        t.widget<ThroughputChart>(find.byType(ThroughputChart)).samples.length,
        6,
      );
      await _shot(t, 'live');
      engine.finish();
      await t.pumpAndSettle();
      engine.finish();
      await t.pumpAndSettle();
      expect(engine.starts.length, 3);
      expect(find.text('测速汇总'), findsOneWidget);
      expect(find.text('第 3 轮'), findsOneWidget);
      expect(
        t.widgetList<Checkbox>(find.byType(Checkbox)).map((c) => c.value),
        [true, true, false],
      );
      await _shot(t, 'summary');
      await tap(t, find.byTooltip('测速详情').first);
      expect(
        t.widget<ThroughputChart>(find.byType(ThroughputChart)).samples.length,
        10,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(t, find.text('对比记录'));
      expect(find.byType(ComparisonChart), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('导出记录'));
      expect(find.textContaining('CSV'), findsWidgets);
    },
  );

  testWidgets(
    'stop during gap finishes immediately without cancelling the completed round',
    (t) async {
      final engine = await _open(t, english: true, size: const Size(1280, 800));
      await tap(t, _inDialog('Until stopped'));
      await tap(t, _inDialog('5 s'));
      await tap(t, _inDialog('Start'));
      engine.finish();
      await t.pumpAndSettle();
      expect(find.textContaining('Next round in'), findsOneWidget);
      await _shot(t, 'wait');
      await tap(t, find.text('Stop'));
      await t.pump(const Duration(minutes: 2));
      expect(engine.starts, hasLength(1));
      expect(engine.cancels, isEmpty);
      expect(find.text('Continuous test stopped'), findsOneWidget);
    },
  );

  testWidgets('backgrounding the app during a gap prevents restart', (t) async {
    final engine = await _open(t);
    await tap(t, _inDialog('30 秒'));
    await tap(t, _inDialog('开始测速'));
    engine.finish();
    await t.pumpAndSettle();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(minutes: 2));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(engine.starts, hasLength(1));
    expect(find.text('已停止连续测速'), findsOneWidget);
  });

  testWidgets('custom rounds and interval validation, active cancellation', (
    t,
  ) async {
    final engine = await _open(t);
    await tap(t, find.byTooltip('测速轮数'));
    await t.enterText(find.byType(TextFormField), '1');
    await tap(t, find.text('确定'));
    expect(find.textContaining('2 至 100'), findsOneWidget);
    await t.enterText(find.byType(TextFormField), '8');
    await tap(t, find.text('确定'));
    await tap(t, find.byTooltip('轮间间隔'));
    await t.enterText(find.byType(TextFormField), '3601');
    await tap(t, find.text('确定'));
    expect(find.textContaining('0 至 3600'), findsOneWidget);
    await t.enterText(find.byType(TextFormField), '12');
    await tap(t, find.text('确定'));
    await tap(t, _inDialog('开始测速'));
    expect(find.text('第 1 轮 / 8'), findsOneWidget);
    await tap(t, find.text('停止测速'));
    expect(engine.cancels, ['1']);
    expect(engine.starts, hasLength(1));
    expect(find.text('已取消'), findsOneWidget);
  });

  testWidgets('large text retains controls in live testing and summary', (
    t,
  ) async {
    final engine = await _open(
      t,
      english: true,
      large: true,
      size: const Size(320, 640),
    );
    await tap(t, _inDialog('Start'));
    expect(find.text('Round 1 / 3'), findsOneWidget);
    engine.finish();
    await t.pumpAndSettle();
    await tap(t, find.text('Stop'));
    expect(engine.cancels, ['2']);
    expect(find.text('Test summary'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('mobile 320 px at 200% text, no accidental start on dismiss', (
    t,
  ) async {
    final engine = await _open(
      t,
      english: true,
      large: true,
      size: const Size(320, 640),
    );
    expect(_inDialog('Rounds'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(engine.starts, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('active local listener blocks continuous client', (t) async {
    final engine = await _open(t, listening: true);
    expect(find.text('请先停止本机服务端监听'), findsOneWidget);
    expect(engine.starts, isEmpty);
  });
}
