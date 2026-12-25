import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/chart.dart';
import 'package:iperf_gui/design/result.dart';
import 'package:iperf_gui/design/sliding_navigation.dart';
import 'package:iperf_gui/shell.dart';
import 'client_test.dart' show loadFonts;
import 'history_enhancements_test.dart' show measurement;
import 'history_selection_test.dart' show Records, row, tap;

const _screen = ValueKey('history-screen');
const _config = Config(target: Target('Router', '192.168.1.1', 5201));
final _record = Snapshot(
  id: '0',
  time: Records.record(0).time,
  config: _config,
  stage: Stage.completed,
  sent: 634.6e6,
  received: 628.3e6,
  bytes: 790200000,
  samples: [
    for (final (i, v) in [
      920,
      720,
      670,
      692,
      616,
      559,
      580,
      695,
      690,
      141,
    ].indexed)
      Sample(i.toDouble(), i + 1.0, v * 1e6, v * 125000),
  ],
);

Future<void> _open(
  WidgetTester t,
  Size size, {
  Snapshot? record,
  AppLanguage language = AppLanguage.zh,
  bool dark = false,
  double pixelRatio = 1,
}) async {
  t.view.devicePixelRatio = pixelRatio;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  final engine = Records(0)..items.add(record ?? _record);
  await t.pumpWidget(
    RepaintBoundary(
      key: _screen,
      child: ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(engine),
          initialPrefs.overrideWithValue(
            Preferences(
              language: language,
              theme: dark ? ThemeMode.dark : ThemeMode.light,
            ),
          ),
        ],
        child: const IperfApp(),
      ),
    ),
  );
  await t.pumpAndSettle();
  await tap(t, find.text(language == AppLanguage.zh ? '历史' : 'History'));
  if (find.byType(Measurement).evaluate().isEmpty) await tap(t, row(0));
  expect(t.takeException(), isNull);
}

Future<void> _capture(WidgetTester t, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_HISTORY')) return;
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_screen));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('../dist/history-layout')
      ..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets('filled clock leaves the hands and the ring gap transparent', (
    t,
  ) async {
    await t.pumpWidget(
      const Center(
        child: RepaintBoundary(
          key: _screen,
          child: IconTheme(
            data: IconThemeData(color: Colors.black),
            child: FilledHistoryIcon(),
          ),
        ),
      ),
    );
    final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_screen));
    await t.runAsync(() async {
      const scale = 4;
      final image = await boundary.toImage(pixelRatio: scale.toDouble());
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        int alpha(double x, double y) => data!.getUint8(
          4 * ((y * scale).floor() * image.width + (x * scale).floor()) + 3,
        );
        expect(alpha(12.6, 10.5), 0); // Minute hand.
        expect(alpha(16, 12), 255); // Dial.
        for (final x in [18.25, 19.0, 19.75]) {
          expect(alpha(x, 12), 0);
        }
        expect(alpha(21, 12), 255); // Return arrow.
      } finally {
        image.dispose();
      }
    });
  });

  for (final (name, size, split, inline) in [
    ('phone', const Size(390, 844), false, false),
    ('tablet-portrait', const Size(814, 1219), false, true),
    ('compact-split', const Size(980, 740), true, false),
    ('tablet-landscape', const Size(1219, 814), true, true),
    ('desktop', const Size(1280, 800), true, true),
  ]) {
    testWidgets('history detail adapts to $name', (t) async {
      await _open(
        t,
        size,
        dark: name == 'desktop' || name == 'tablet-portrait',
      );
      expect(find.byType(BackButton), split ? findsNothing : findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('添加备注'), findsNothing);
      expect(find.byTooltip('添加备注').hitTestable(), findsOneWidget);
      expect(find.byTooltip('分享结果').hitTestable(), findsOneWidget);
      expect(find.byType(StageBadge), findsOneWidget);
      expect(find.text('TCP · 上传 · 1 流 · 10 秒'), findsOneWidget);
      expect(find.text(_config.target!.address), findsOneWidget);
      expect(
        t.getTopLeft(find.byType(TransferRoute)).dx,
        closeTo(t.getTopLeft(find.text(_config.target!.address)).dx, 1),
      );
      expect(find.text('634.6 Mbps'), findsOneWidget);
      expect(find.text('790.2 MB'), findsOneWidget);
      final main = t.getRect(find.text('628.3'));
      final sender = t.getRect(find.text('发送端'));
      if (inline) {
        expect(sender.left, greaterThan(main.right));
        expect(sender.top, lessThan(main.bottom));
      } else {
        expect(sender.top, greaterThanOrEqualTo(main.bottom));
      }
      final chart = t.widget<ThroughputChart>(find.byType(ThroughputChart));
      expect(chart.liveInterval, isNull);
      expect(chart.samples, same(_record.samples));
      await _capture(t, name);
      await tap(t, find.text('复用参数'));
      final scope = ProviderScope.containerOf(t.element(find.byType(Shell)));
      expect(scope.read(pageProvider), 0);
      expect(scope.read(prefsProvider).draft, same(_config));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'English phone puts status and reuse between the route and the address',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.15;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      const peer = Target(
        'Android Tablet',
        '192.168.1.175',
        5201,
        temporary: true,
      );
      final record = measurement(
        0,
        target: peer,
        direction: TestDirection.bidirectional,
      );
      await _open(
        t,
        const Size(1264, 2800),
        pixelRatio: 3.5,
        record: record,
        language: AppLanguage.en,
      );
      final route = t.getRect(find.byType(TransferRoute));
      final badge = t.getRect(find.byType(StageBadge));
      final reuse = t.getRect(find.byWidgetPredicate((w) => w is FilledButton));
      final address = t.getRect(find.text(peer.address));
      expect(badge.center.dy, closeTo(reuse.center.dy, .5));
      expect(reuse.left - badge.right, greaterThanOrEqualTo(12));
      expect(badge.left, closeTo(address.left, .5));
      expect(reuse.right, closeTo(route.right, .5));
      expect(reuse.top, greaterThan(route.bottom));
      expect(reuse.bottom, lessThan(address.top));
      expect(find.text('Reuse settings').hitTestable(), findsOneWidget);
      await _capture(t, 'phone-en-reuse');
      await tap(t, find.text('Reuse settings'));
      final scope = ProviderScope.containerOf(t.element(find.byType(Shell)));
      expect(scope.read(pageProvider), 0);
      expect(scope.read(prefsProvider).draft.mode, TestDirection.bidirectional);
      expect(scope.read(prefsProvider).draft.target, isNull);
    },
  );

  testWidgets(
    'address and command copy independently, with full text available',
    (t) async {
      final writes = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            writes.add(call.arguments['text'] as String);
          }
          return null;
        },
      );
      await _open(t, const Size(390, 844));
      await tap(t, find.byTooltip('复制地址'));
      expect(find.byTooltip('已复制'), findsOneWidget);
      await tap(t, find.text('复制命令'));
      expect(writes, [_config.target!.address, _config.command]);
      await tap(t, find.text(_config.target!.address));
      expect(find.text(_config.command), findsOneWidget);
    },
  );

  testWidgets(
    'a pushed tablet detail survives rotation and keeps the chosen flow',
    (t) async {
      final record = measurement(
        0,
        direction: TestDirection.bidirectional,
        note: '客厅 · 5 GHz',
      );
      await _open(t, const Size(814, 1219), record: record);
      await tap(t, find.text('下载结果'));
      t.view.physicalSize = const Size(1219, 814);
      await t.pumpAndSettle();
      expect(
        t.widget<ThroughputChart>(find.byType(ThroughputChart)).samples,
        same(record.download!.samples),
      );
      expect(find.text(record.note), findsOneWidget);
      await tap(t, find.byType(BackButton));
      expect(find.byType(Measurement), findsOneWidget);
      expect(find.byType(FilledHistoryIcon), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'English, long IPv6 and scaled text keep both flows and actions reachable',
    (t) async {
      final record = measurement(
        0,
        direction: TestDirection.bidirectional,
        target: Target(
          'Android Tablet ' * 4,
          '2001:db8:abcd:1234:1234:1:2:3',
          5201,
        ),
      );
      await _open(
        t,
        const Size(320, 740),
        record: record,
        language: AppLanguage.en,
      );
      await _capture(t, 'narrow-en');
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      await _capture(t, 'scaled-en');
      final reuse = t.getRect(find.text('Reuse settings'));
      expect(
        reuse.top,
        greaterThan(t.getBottomLeft(find.byType(StageBadge)).dy),
      );
      expect(
        reuse.bottom,
        lessThan(t.getTopLeft(find.text(record.config.target!.address)).dy),
      );
      final toggle = find.byWidgetPredicate((w) => w is SegmentedButton<bool>);
      final bounds = t.getRect(toggle);
      for (final label in ['Upload', 'Download', '500.0 Mbps', '600.0 Mbps']) {
        final text = t.getRect(
          find.descendant(of: toggle, matching: find.text(label)),
        );
        expect(text.center.dx, closeTo(bounds.center.dx, 1));
        expect(text.top, greaterThan(bounds.top + 4));
        expect(text.bottom, lessThan(bounds.bottom - 4));
      }
      await t.ensureVisible(find.text('Download'));
      await tap(t, find.text('Download'));
      expect(
        t.widget<ThroughputChart>(find.byType(ThroughputChart)).samples,
        same(record.download!.samples),
      );
      for (final label in ['Intervals', 'Copy command', 'Delete']) {
        await t.ensureVisible(find.text(label));
        await t.pumpAndSettle();
        expect(find.text(label).hitTestable(), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'partial cooperative results preserve gaps and hide temporary commands',
    (t) async {
      const partial = Snapshot(
        id: '0',
        stage: Stage.cancelled,
        cooperative: true,
        incomplete: true,
        config: Config(
          target: Target('Phone', '192.168.1.5', 51001, temporary: true),
        ),
        samples: [Sample(2, 3, 150e6, 18750000)],
        mean: 150e6,
        bytes: 18750000,
      );
      await _open(t, const Size(360, 800), record: partial);
      expect(find.text('3 / 10 秒'), findsOneWidget);
      expect(find.text('均速（缺样）'), findsOneWidget);
      expect(find.text('复制命令'), findsNothing);
      expect(find.textContaining('51001'), findsNothing);
      expect(
        t.widget<ThroughputChart>(find.byType(ThroughputChart)).samples,
        same(partial.samples),
      );
      await tap(t, find.text('复用参数'));
      final scope = ProviderScope.containerOf(t.element(find.byType(Shell)));
      expect(scope.read(prefsProvider).draft.target, isNull);
    },
  );
}
