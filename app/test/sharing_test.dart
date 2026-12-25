import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/report.dart';
import 'package:iperf_gui/data/report_files.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/chart.dart';
import 'package:iperf_gui/design/report_card.dart';
import 'package:iperf_gui/design/theme.dart';
import 'package:iperf_gui/features/sharing.dart';
import 'package:iperf_gui/shell.dart';
import 'client_test.dart' show loadFonts;
import 'history_enhancements_test.dart' show measurement;
import 'history_selection_test.dart' show Records, row, tap;

class _Sink extends ReportFiles {
  _Sink({required this.android});
  final bool android;
  @override
  bool get canSend => android;
  @override
  bool get canCopyImage => !android;
  String? sent;
  Uint8List? payload;
  ReportFormat? format;
  bool cancel = false;
  bool fail = false;
  int calls = 0;
  @override
  Future<bool> sendText(String text) async {
    sent = text;
    return true;
  }

  @override
  Future<bool> write(
    ReportFormat format,
    Uint8List bytes, {
    required bool send,
  }) async {
    calls++;
    if (fail) throw const FileSystemException();
    if (cancel) return false;
    this.format = format;
    payload = bytes;
    if (send) sent = format.mime;
    return true;
  }
}

class _Engine extends Records {
  _Engine(super.count);
  final details = <String>[];
  String? missing;
  @override
  Future<Snapshot> result(String id) async {
    details.add(id);
    if (id == missing) throw StateError('deleted');
    return super.result(id);
  }
}

final _screen = GlobalKey();
const _capture = bool.fromEnvironment('CAPTURE_REPORTS');

Future<void> _shot(WidgetTester t, String name) async {
  if (!_capture) return;
  await t.runAsync(() async {
    final boundary =
        _screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    _save('$name.png', bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void _save(String name, Uint8List data) {
  final dir = Directory('../dist/sharing-check')..createSync(recursive: true);
  File('${dir.path}/$name').writeAsBytesSync(data);
}

Future<_Engine> _open(
  WidgetTester t,
  _Sink sink, {
  int count = 2,
  bool dark = false,
  Size size = const Size(390, 844),
  bool liveResult = false,
  bool listening = false,
  AppLanguage language = AppLanguage.zh,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final engine = _Engine(count);
  engine.items[0] = measurement(0, note: '书房 · 关门');
  engine.items[1] = measurement(1, note: '书房 · 开门');
  await t.pumpWidget(
    RepaintBoundary(
      key: _screen,
      child: ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(engine),
          reportFilesProvider.overrideWithValue(sink),
          initialPrefs.overrideWithValue(
            Preferences(
              language: language,
              theme: dark ? ThemeMode.dark : ThemeMode.light,
            ),
          ),
          if (liveResult) currentProvider.overrideWithValue(engine.items.first),
          if (listening) serverActive.overrideWithValue(true),
        ],
        child: const IperfApp(),
      ),
    ),
  );
  await t.pumpAndSettle();
  if (!liveResult) {
    await tap(t, find.text(language == AppLanguage.zh ? '历史' : 'History'));
  }
  return engine;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);
  test(
    'desktop save writes the exact payload to the chosen Unicode path and respects cancel',
    () async {
      final temp = await Directory.systemTemp.createTemp('iperf-report-');
      final file = File.fromUri(temp.uri.resolve('对比.json'));
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      String? path;
      addTearDown(() async {
        messenger.setMockMethodCallHandler(ReportFiles.channel, null);
        if (await file.exists()) await file.delete();
        await temp.delete();
      });
      messenger.setMockMethodCallHandler(ReportFiles.channel, (call) async {
        expect(call.method, 'savePath');
        expect(call.arguments, matches(r'^Duplex-[0-9]+[.]json$'));
        return path;
      });
      final bytes = ResultReport([measurement(0)]).jsonBytes();
      Future<bool> save() =>
          const ReportFiles().write(ReportFormat.json, bytes, send: false);
      expect(await save(), isFalse);
      expect(await file.exists(), isFalse);
      path = file.path;
      expect(await save(), isTrue);
      expect(await file.readAsBytes(), bytes);
    },
    skip: !Platform.isWindows,
  );

  test(
    'comparison presentation follows the chosen direction while both full flows are exported',
    () {
      final report = ResultReport([
        measurement(0, direction: TestDirection.bidirectional),
        measurement(1, direction: TestDirection.bidirectional),
      ], compareDown: true);
      expect(
        report.series.map((flow) => flow.direction),
        everyElement(TestDirection.download),
      );
      expect(
        report.series.map((flow) => flow.values.average),
        everyElement(600e6),
      );
      final result = jsonDecode(utf8.decode(report.jsonBytes()));
      expect(result['format'], 'iperf3-gui-v1');
      expect(result['records'][0]['flows'], hasLength(2));
      expect(report.csvBytes(), isNotEmpty);
    },
  );
  test(
    'two solid inks are readable on both theme surfaces and in high contrast',
    () {
      for (final brightness in Brightness.values) {
        for (final contrast in [false, true]) {
          final c = appTheme(brightness, contrast: contrast).colorScheme;
          for (final bg in [
            c.surface,
            c.surfaceContainerLow,
            c.surfaceContainer,
          ]) {
            for (final color in [c.seriesA, c.seriesB]) {
              final x = bg.computeLuminance(), y = color.computeLuminance();
              expect(
                (math.max(x, y) + .05) / (math.min(x, y) + .05),
                greaterThanOrEqualTo(4.5),
              );
            }
          }
          expect(
            (c.seriesA.r - c.seriesB.r).abs() +
                (c.seriesA.b - c.seriesB.b).abs(),
            greaterThan(.65),
          );
        }
      }
    },
  );

  test(
    'raw JSON and CSV keep actual intervals, both directions, missing values and privacy',
    () {
      const partial = Snapshot(
        id: 'sensitive-id',
        stage: Stage.cancelled,
        note: '  =private,"line"\nnext',
        config: Config(
          target: Target('+gateway', '2001:db8::7', 5201),
          seconds: 60,
          options: TestOptions(bind: '10.0.0.1', localPort: 5222, udp: true),
        ),
        mean: 12,
        bytes: 5,
        incomplete: true,
        quality: FlowQuality(jitter: .09, lost: 0, packets: 5),
        samples: [Sample(0, 1.02, 0, 0), Sample(3, 4.2, 10.15, 5)],
      );
      final records = [
        partial,
        measurement(1, direction: TestDirection.bidirectional),
        const Snapshot(
          stage: Stage.failed,
          config: Config(target: Target('failed', '10.0.0.1', 5201)),
        ),
      ];
      final data = ResultReport(records);
      final json = utf8.decode(data.jsonBytes());
      final csv = utf8.decode(data.csvBytes());
      for (final private in [
        '10.0.0.1',
        '2001:db8',
        'private',
        'gateway',
        'sensitive-id',
        '5222',
        '5201',
      ]) {
        expect(json, isNot(contains(private)));
        expect(csv, isNot(contains(private)));
      }
      final rows = jsonDecode(json)['records'] as List;
      expect(rows.first['status'], 'cancelled');
      final flow = rows.first['flows'][0];
      expect(flow['jitter_ms'], .09);
      expect(flow['lost_packets'], 0);
      expect(flow['average_bps'], 12);
      expect(flow['intervals'], hasLength(2));
      expect(flow['intervals'].last['end_s'], 4.2);
      expect(flow['intervals'].last['bps'], 10.15);
      expect(rows.last['flows'][0]['bytes'], isNull);
      expect(rows[1]['flows'][1]['direction'], 'download');
      expect(csv.trim().split('\r\n'), hasLength(5));
      expect(data.csvBytes().take(3), [239, 187, 191]);
      final open = ResultReport(
        records,
        includeTarget: true,
        includeNotes: true,
      );
      final openCsv = utf8.decode(open.csvBytes());
      expect(openCsv, contains("\"'+gateway\""));
      expect(openCsv, contains("\"'  =private,\"\"line\"\"\nnext\""));
      final original = jsonDecode(utf8.decode(open.jsonBytes()))['records'][0];
      expect(original['note'], partial.note);
      expect(original['options']['bind'], '10.0.0.1');
      expect(original['host'], '2001:db8::7');
      if (_capture) {
        final example = ResultReport([measurement(0), measurement(1)]);
        _save('example.csv', example.csvBytes());
        _save('example.json', example.jsonBytes());
      }
    },
  );

  testWidgets(
    'share a completed result, opt in per field and pass text only on request',
    (t) async {
      final sink = _Sink(android: true);
      await _open(t, sink, liveResult: true);
      await tap(t, find.text('分享'));
      expect(sink.sent, isNull);
      final preview = find.byType(SelectableText);
      String text() => t.widget<SelectableText>(preview).data!;
        expect(text(), startsWith('Duplex\n'));
      expect(text(), isNot(contains('192.168.1.1')));
      expect(text(), isNot(contains('书房')));
      expect(text(), contains('500.0 Mbps'));
      await _shot(t, 'summary');
      await tap(t, find.text('包含备注'));
      expect(text(), contains('书房'));
      expect(text(), isNot(contains('192.168.1.1')));
      await tap(t, find.text('包含设备名和地址'));
      await tap(t, find.text('分享').hitTestable());
      expect(sink.sent, contains('192.168.1.1'));
      expect(sink.sent, contains('书房'));
      expect(sink.calls, 0);
    },
  );

  testWidgets(
    'filtered export across pages and selected export use fixed ordered IDs',
    (t) async {
      final sink = _Sink(android: true);
      final engine = await _open(t, sink, count: 45);
      await tap(t, find.byTooltip('排序与筛选'));
      await t.enterText(find.byType(TextField), 'Router 4');
      await tap(t, find.text('应用'));
      await tap(t, find.byTooltip('更多选项'));
      await tap(t, find.text('导出筛选结果'));
      expect(find.text('7 条'), findsOneWidget);
      await tap(t, find.text('JSON'));
      await _shot(t, 'export');
      await tap(t, find.text('分享'));
      expect(sink.sent, 'application/json');
      expect(engine.details, ['3', '39', '40', '41', '42', '43', '44']);
      expect(jsonDecode(utf8.decode(sink.payload!))['records'], hasLength(7));
      engine.details.clear();
      await t.longPress(row(3));
      await t.pumpAndSettle();
      await tap(t, row(39));
      await tap(t, find.byTooltip('导出所选记录'));
      engine.missing = '39';
      await tap(t, find.text('另存为'));
      expect(sink.calls, 1);
      expect(engine.details, ['3', '39']);
      engine.missing = null;
      await tap(t, find.text('另存为'));
      expect(sink.calls, 2);
      expect(sink.format, ReportFormat.csv);
      expect(utf8.decode(sink.payload!).trim().split('\r\n'), hasLength(3));
      expect(find.text('已选择 2 项'), findsOneWidget);
    },
  );

  testWidgets('cancel and storage failure keep the preview and allow retry', (
    t,
  ) async {
    final sink = _Sink(android: false)..cancel = true;
    await _open(t, sink);
    await tap(t, row(0));
    await tap(t, find.byTooltip('分享结果'));
    await tap(t, find.text('另存为'));
    expect(find.text('文件已保存'), findsNothing);
    sink.cancel = false;
    sink.fail = true;
    await tap(t, find.text('另存为'));
    expect(find.textContaining('无法处理文件'), findsOneWidget);
    sink.fail = false;
    await tap(t, find.text('另存为'));
    expect(find.text('文件已保存'), findsOneWidget);
    expect(sink.format, ReportFormat.summary);
  });

  testWidgets(
    'the PNG contains the selected comparison and both series in order',
    (t) async {
      final sink = _Sink(android: false);
      await _open(t, sink, dark: true, size: const Size(1200, 880));
      await t.longPress(row(0));
      await t.pumpAndSettle();
      await tap(t, row(1));
      await tap(t, find.byTooltip('对比记录'));
      await _shot(t, 'desktop');
      await tap(t, find.byTooltip('交换对比顺序'));
      await tap(t, find.byTooltip('分享结果'));
      await tap(t, find.text('图片'));
      expect(find.byType(ReportCard), findsOneWidget);
        expect(find.text('Duplex'), findsOneWidget);
      expect(find.text('-23.1%'), findsWidgets);
      final chart = t.widget<ComparisonChart>(
        find.descendant(
          of: find.byType(ReportCard),
          matching: find.byType(ComparisonChart),
        ),
      );
      expect(chart.a.first.bps, 600e6);
      expect(chart.b.first.bps, 460e6);
      await t.runAsync(
        () =>
            precacheImage(ReportCard.logo, t.element(find.byType(ReportCard))),
      );
      await t.pumpAndSettle();
      await _shot(t, 'preview');
      await t.ensureVisible(find.text('另存为'));
      await t.pumpAndSettle();
      await t.tap(find.text('另存为'));
      for (int i = 0; i < 60 && sink.payload == null; i++) {
        await t.pump(const Duration(milliseconds: 30));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
      }
      await t.pumpAndSettle();
      expect(sink.format, ReportFormat.image);
      final bytes = sink.payload!;
      expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
      expect(ByteData.sublistView(bytes).getUint32(16), 1080);
      if (_capture) await t.runAsync(() async => _save('report.png', bytes));
    },
  );

  testWidgets(
    'phone comparison retains solid keys and does not pause a listener',
    (t) async {
      final sink = _Sink(android: true);
      await _open(t, sink, listening: true);
      await t.longPress(row(0));
      await t.pumpAndSettle();
      await tap(t, row(1));
      await tap(t, find.byTooltip('对比记录'));
      expect(find.byType(ChartKey), findsNWidgets(2));
      await _shot(t, 'mobile');
      await tap(t, find.byTooltip('分享结果'));
      expect(find.textContaining('测速或监听期间'), findsOneWidget);
      expect(find.text('复制摘要'), findsOneWidget);
      final action = find.ancestor(
        of: find.text('分享'),
        matching: find.byType(FilledButton),
      );
      expect(t.widget<FilledButton>(action).onPressed, isNull);
    },
  );

  testWidgets(
    'narrow English share controls at 200 percent text remain scrollable',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(
        t,
        _Sink(android: true),
        size: const Size(320, 740),
        language: AppLanguage.en,
      );
      await tap(t, row(0));
      await tap(t, find.byTooltip('Share results'));
      for (final label in ['Image', 'CSV', 'JSON', 'Summary']) {
        final button = find.widgetWithText(ChoiceChip, label);
        await t.ensureVisible(button);
        await tap(t, button);
        expect(t.takeException(), isNull);
      }
      await t.ensureVisible(find.text('Copy summary'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );
}
