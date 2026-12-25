import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/history.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/chart.dart';
import 'package:iperf_gui/design/symbols.dart';
import 'package:iperf_gui/shell.dart';
import 'client_test.dart' show Replay, loadFonts;
import 'history_selection_test.dart' show Records, openHistory, row, tap;

const router = Target('客厅路由器', '192.168.1.1', 5201);

Snapshot measurement(
  int i, {
  Target target = router,
  TestDirection direction = TestDirection.upload,
  bool udp = false,
  String note = '',
  bool summary = false,
}) {
  final levels = i.isEven
      ? [460, 580, 510, 420, 520, 480, 530, 470, 510, 520]
      : [600, 650, 720, 680, 640, 620, 700, 650, 630, 610];
  final average = levels.reduce((x, y) => x + y) * 1e5;
  return Snapshot(
    id: '$i',
    time: Records.record(i).time,
    stage: Stage.completed,
    cooperative: target.temporary,
    note: note,
    config: Config(
      target: target,
      mode: direction,
      options: TestOptions(udp: udp),
    ),
    received: average,
    bytes: (average * 10 / 8).round(),
    samples: [
      if (!summary)
        for (final (index, rate) in levels.indexed)
          Sample(index.toDouble(), index + 1.0, rate * 1e6, rate * 125000),
    ],
    download: direction != TestDirection.bidirectional
        ? null
        : DownloadFlow.from({
            'bytes': 750000000,
            'received': 600e6,
            'incomplete': false,
            'samples': [
              if (!summary)
                {'start': 0, 'end': 1, 'bps': 600e6, 'bytes': 75000000},
            ],
          }),
  );
}

class _Records extends Records {
  _Records(this.direction) : super(0) {
    items.addAll([for (var i = 0; i < 2; i++) make(i)]);
  }
  final TestDirection direction;
  final details = <String>[];
  final notes = {'0': '书房 · 关门', '1': '书房 · 开门'};
  bool fail = false;
  Snapshot make(int i, {bool summary = false}) => measurement(
    i,
    note: notes['$i']!,
    direction: direction,
    summary: summary,
  );
  @override
  Future<List<Snapshot>> listHistory(int offset) async => [
    for (var i = offset; i < 2; i++) make(i, summary: true),
  ];
  @override
  Future<Snapshot> result(String id) async {
    details.add(id);
    return make(int.parse(id));
  }

  @override
  Future<void> setHistoryNote(String id, String note) async {
    if (fail) throw StateError('disk full');
    notes[id] = note;
  }
}

final _screen = GlobalKey();
Future<_Records> _start(
  WidgetTester t, {
  Size size = const Size(390, 844),
  TestDirection mode = TestDirection.upload,
  bool dark = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  final engine = _Records(mode);
  await t.pumpWidget(
    RepaintBoundary(
      key: _screen,
      child: ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(engine),
          initialPrefs.overrideWithValue(
            Preferences(theme: dark ? ThemeMode.dark : ThemeMode.light),
          ),
        ],
        child: const IperfApp(),
      ),
    ),
  );
  await t.pumpAndSettle();
  await tap(t, find.text('历史'));
  return engine;
}

Future<void> capture(WidgetTester t, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_HISTORY')) return;
  await t.runAsync(() async {
    final boundary =
        _screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory('../dist/history-check')
      ..createSync(recursive: true);
    File(
      '${folder.path}/$name.png',
    ).writeAsBytesSync(png!.buffer.asUint8List());
    image.dispose();
  });
}

Future<void> compare(WidgetTester t) async {
  await t.longPress(row(0));
  await t.pumpAndSettle();
  expect(find.byTooltip('对比记录'), findsNothing);
  await tap(t, row(1));
  await tap(t, find.byTooltip('对比记录'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets('address dialog shows the bidirectional icon at phone widths', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 800);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    const peer = Target(
      'Android Tablet',
      '192.168.1.20',
      5201,
      temporary: true,
    );
    await t.pumpWidget(
      RepaintBoundary(
        key: _screen,
        child: ProviderScope(
          overrides: [
            engineProvider.overrideWithValue(Replay()),
            currentProvider.overrideWithValue(
              measurement(
                0,
                target: peer,
                direction: TestDirection.bidirectional,
              ),
            ),
            initialPrefs.overrideWithValue(
              const Preferences(language: AppLanguage.en),
            ),
          ],
          child: const IperfApp(),
        ),
      ),
    );
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('View address'));
    final icon = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byIcon(Symbols.swap_horiz_rounded),
    );
    expect(icon, findsOneWidget);
    expect(
      find.bySemanticsLabel('This device · Bidirectional · Android Tablet'),
      findsOneWidget,
    );
    expect(
      t.widget<SelectableText>(find.byType(SelectableText)).data,
      peer.host,
    );
    await capture(t, 'route-phone');
    t.view.physicalSize = const Size(320, 740);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    expect(icon, findsOneWidget);
    expect(find.text('Copy address').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    await capture(t, 'route-large-text');
  });

  for (final direction in TestDirection.values) {
    testWidgets('wide history and address dialog show ${direction.name}', (
      t,
    ) async {
      final engine = await openHistory(t, size: const Size(1100, 900));
      final peer = Target('设备' * 24, router.host, router.port);
      engine.items[1] = measurement(1, target: peer, direction: direction);
      await tap(t, row(1));
      final arrow = direction == TestDirection.bidirectional
          ? Symbols.swap_horiz_rounded
          : Symbols.arrow_forward_rounded;
      final route = find.text('本机\uFFFC${peer.name}');
      expect(route, findsOneWidget);
      expect(
        t.getRect(route).contains(t.getCenter(find.byIcon(arrow))),
        isTrue,
      );
      final rotation = find.ancestor(
        of: find.byIcon(arrow),
        matching: find.byType(RotatedBox),
      );
      expect(
        t.widget<RotatedBox>(rotation).quarterTurns,
        direction == TestDirection.download ? 2 : 0,
      );
      await tap(t, find.byTooltip('查看与复制地址'));
      expect(
        find.descendant(of: find.byType(AlertDialog), matching: route),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byIcon(arrow),
        ),
        findsOneWidget,
      );
    });
  }

  test(
    'summary sorting, direction totals, filters and partial measurements',
    () {
      final both = measurement(
        2,
        direction: TestDirection.bidirectional,
        summary: true,
      );
      final other = measurement(3, udp: true, note: 'Office');
      const missing = Snapshot(
        id: 'failed',
        stage: Stage.failed,
        config: Config(target: router),
      );
      const partial = Snapshot(
        id: 'partial',
        stage: Stage.cancelled,
        config: Config(target: router),
        samples: [Sample(1, 2, 900e6, 1)],
        mean: 10e6,
        bytes: 1,
      );
      final records = [missing, other, both, partial];
      for (final key in [HistorySort.average, HistorySort.transferred]) {
        expect(HistoryQuery(sort: key).apply(records), [
          both,
          other,
          partial,
          missing,
        ]);
        expect(HistoryQuery(sort: key, ascending: true).apply(records), [
          partial,
          other,
          both,
          missing,
        ]);
      }
      expect(records.first, missing);
      expect(
        HistoryQuery(
          address: router.address,
          protocol: 'UDP',
          direction: TestDirection.upload,
          search: 'office',
        ).apply(records),
        [other],
      );
      expect(
        const HistoryQuery(direction: TestDirection.download).apply(records),
        isEmpty,
      );
      expect(HistoryFlow.of(both, download: true).average, 600e6);
      expect(HistoryFlow.of(both).peak, isNull);
      expect(HistoryFlow.of(partial).average, 10e6);
      expect(HistoryFlow.of(partial).minimum, 900e6);
      expect(HistoryFlow.of(missing).bytes, isNull);
      expect(changePercent(0, 50), isNull);
      expect(changePercent(5, null), isNull);
      expect(changePercent(5, 0), -100);
    },
  );

  testWidgets(
    'sort all pages, restrict select all and delete, reset no matches',
    (t) async {
      final engine = await openHistory(t, count: 45);
      await tap(t, find.byTooltip('排序与筛选'));
      expect(engine.reads, contains(40));
      await tap(t, find.text('平均速率'));
      await tap(t, find.widgetWithText(ChoiceChip, '升序'));
      await t.enterText(find.byType(TextField), 'Router 4');
      await tap(t, find.text('应用'));
      expect(find.byIcon(Symbols.north_rounded), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('平均速率 · 升序 · Router 4')),
        findsOneWidget,
      );
      await tap(t, find.text('测速').last);
      await tap(t, find.text('历史'));
      expect(find.textContaining('Router 4').first, findsOneWidget);
      expect(t.getTopLeft(row(44)).dy, lessThan(t.getTopLeft(row(43)).dy));
      await tap(t, find.byTooltip('更多选项'));
      expect(find.text('清空历史'), findsNothing);
      await tap(t, find.text('选择记录'));
      await tap(t, find.text('全选'));
      expect(find.text('已选择 7 项'), findsOneWidget);
      await tap(t, find.byTooltip('删除'));
      await tap(t, find.text('删除'));
      expect(engine.deletes, ['44', '43', '42', '41', '40', '39', '3']);
      expect(find.text('没有符合条件的记录'), findsOneWidget);
      await tap(t, find.byTooltip('重置'));
      expect(row(0), findsOneWidget);
      expect(engine.items.length, 38);
    },
  );

  testWidgets('edit, retry, search, clear and refresh note on mobile', (
    t,
  ) async {
    final engine = await _start(t);
    await capture(t, 'history-mobile');
    await tap(t, row(0));
    await tap(t, find.text('书房 · 关门'));
    await capture(t, 'note');
    await t.enterText(find.byType(TextField), '  Studio  ');
    engine.fail = true;
    await tap(t, find.text('保存'));
    expect(find.textContaining('备注未保存'), findsOneWidget);
    expect(find.text('  Studio  '), findsOneWidget);
    engine.fail = false;
    await tap(t, find.text('保存'));
    expect(engine.notes['0'], 'Studio');
    expect(find.text('Studio'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Studio'), findsOneWidget);
    await tap(t, find.byTooltip('排序与筛选'));
    await t.enterText(find.byType(TextField), 'studio');
    await tap(t, find.text('应用'));
    expect(row(1), findsNothing);
    await tap(t, row(0));
    await tap(t, find.text('Studio'));
    await tap(t, find.byTooltip('清除备注'));
    await tap(t, find.text('保存'));
    expect(engine.notes['0'], isEmpty);
    await tap(t, find.byTooltip('添加备注'));
    expect(find.text('备注'), findsOneWidget);
    await tap(t, find.text('取消'));
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('没有符合条件的记录'), findsOneWidget);
  });

  testWidgets('two full results, measured curves, swap and keep selection', (
    t,
  ) async {
    final engine = await _start(t);
    await tap(t, find.byTooltip('排序与筛选'));
    await tap(t, find.text('平均速率'));
    await capture(t, 'filters');
    await tap(t, find.text('取消'));
    expect(engine.details, isEmpty);
    await compare(t);
    expect(engine.details, ['0', '1']);
    expect(find.text('+30.0%'), findsNWidgets(2));
    ComparisonChart chart() =>
        t.widget<ComparisonChart>(find.byType(ComparisonChart));
    expect(chart().a.first.bps, 460e6);
    expect(chart().b.first.bps, 600e6);
    await capture(t, 'comparison');
    await tap(t, find.byTooltip('交换对比顺序'));
    expect(chart().a.first.bps, 600e6);
    expect(find.text('-23.1%'), findsNWidgets(2));
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('已选择 2 项'), findsOneWidget);
  });

  testWidgets('desktop bidirectional comparison switches both traces', (
    t,
  ) async {
    await _start(
      t,
      size: const Size(1200, 960),
      mode: TestDirection.bidirectional,
      dark: true,
    );
    await tap(t, find.byTooltip('排序与筛选'));
    await tap(t, find.text('TCP'));
    await tap(t, find.widgetWithText(ChoiceChip, '双向'));
    await tap(t, find.text('应用'));
    expect(find.byIcon(Symbols.south_rounded), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('测速时间 · 降序 · TCP · 双向')),
      findsOneWidget,
    );
    await capture(t, 'history-desktop');
    await compare(t);
    await capture(t, 'comparison-desktop');
    await tap(t, find.widgetWithText(ChoiceChip, '下载'));
    final chart = t.widget<ComparisonChart>(find.byType(ComparisonChart));
    expect(chart.a.single.bps, 600e6);
    expect(chart.b.single.bps, 600e6);
    expect(find.text('0.0%'), findsNWidgets(4));
  });

  testWidgets(
    'target filtering and comparison from menu use only the common direction',
    (t) async {
      final engine = await openHistory(t, count: 3);
      engine.items[0] = measurement(0, direction: TestDirection.bidirectional);
      engine.items[1] = measurement(1, direction: TestDirection.download);
      await tap(t, find.text('测速').last);
      await tap(t, find.text('历史'));
      await tap(t, find.byTooltip('排序与筛选'));
      await tap(t, find.text('全部设备').hitTestable());
      await tap(t, find.text('客厅路由器 · 192.168.1.1:5201').hitTestable());
      await tap(t, find.text('应用'));
      expect(row(2), findsNothing);
      await tap(t, find.byTooltip('更多选项'));
      await tap(t, find.text('对比记录'));
      await tap(t, row(1));
      await tap(t, row(0));
      await tap(t, find.byTooltip('对比记录'));
      expect(find.textContaining('仅对比相同的传输方向 · 下载'), findsOneWidget);
      final chart = t.widget<ComparisonChart>(find.byType(ComparisonChart));
      expect(chart.a.length, 10);
      expect(chart.b.single.bps, 600e6);
    },
  );

  testWidgets(
    'incomplete and empty results show missing measurements, never a zero baseline',
    (t) async {
      final engine = await openHistory(t, count: 2);
      engine.items[0] = const Snapshot(
        id: '0',
        config: Config(target: router),
        stage: Stage.failed,
      );
      engine.items[1] = const Snapshot(
        id: '1',
        config: Config(target: router),
        stage: Stage.cancelled,
        samples: [Sample(0, 1, 0, 0), Sample(2, 3, 500e6, 62500000)],
        mean: 250e6,
        incomplete: true,
      );
      await compare(t);
      expect(find.textContaining('存在不完整的结果'), findsOneWidget);
      expect(find.text('A  —'), findsNWidgets(4));
      expect(find.text('B  250.0 Mbps'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      final chart = t.widget<ComparisonChart>(find.byType(ComparisonChart));
      expect(chart.a, isEmpty);
      expect(chart.b.last.end, 3);
      expect(chart.seconds, 10);
    },
  );

  testWidgets('narrow English filters and comparison with large text', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await openHistory(t, size: const Size(320, 740), language: AppLanguage.en);
    await tap(t, find.byTooltip('Sort & filter'));
    await tap(t, find.text('Apply'));
    await t.longPress(row(0));
    await t.pumpAndSettle();
    await t.ensureVisible(row(1));
    await t.pumpAndSettle();
    await tap(t, row(1));
    await tap(t, find.byTooltip('Compare'));
    await t.scrollUntilVisible(
      find.textContaining('Test conditions differ'),
      240,
    );
    expect(find.textContaining('Test conditions differ'), findsOneWidget);
    await t.scrollUntilVisible(find.byType(ComparisonChart), 360);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
