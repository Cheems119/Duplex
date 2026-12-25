import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/design/result.dart';
import 'package:iperf_gui/design/theme.dart';
import 'package:iperf_gui/l10n/strings.dart';

import 'client_test.dart' show loadFonts, target;

double? progress(WidgetTester tester) => tester
    .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
    .value;

Future<void> show(
  WidgetTester tester,
  int count, {
  int interval = 1000,
  Stage stage = Stage.running,
  bool live = true,
  bool reduce = false,
  String id = 'test',
}) async {
  final step = interval / 1000;
  final snapshot = Snapshot(
    id: id,
    stage: stage,
    config: Config(
      target: target,
      options: TestOptions(intervalMs: interval),
    ),
    samples: [
      for (var i = 0; i < count; i++)
        Sample(i * step, (i + 1) * step, 40e6, 5000000),
    ],
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(Brightness.light),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            size: const Size(800, 600),
            disableAnimations: reduce,
          ),
          child: SingleChildScrollView(
            child: Measurement(snapshot, live: live),
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  for (final ms in [500, 1000, 2500]) {
    testWidgets('progress advances linearly across $ms ms reports', (
      tester,
    ) async {
      await show(tester, 0, interval: ms);
      expect(progress(tester), isNull);
      for (var n = 1; n <= 2; n++) {
        await show(tester, n, interval: ms);
        expect(find.text('40.00'), findsOneWidget);
        for (var step = 1; step <= 4; step++) {
          await tester.pump(Duration(milliseconds: ms ~/ 4));
          expect(
            progress(tester),
            closeTo((n - 1 + step / 4) * ms / 10000, .0001),
          );
          if (step == 2) await show(tester, n, interval: ms);
        }
      }
      await tester.pump(const Duration(seconds: 4));
      expect(progress(tester), closeTo(2 * ms / 10000, .0001));
    });
  }

  testWidgets('early and batched reports continue without a jump or backlog', (
    tester,
  ) async {
    await show(tester, 1);
    expect(progress(tester), .1);
    await show(tester, 2);
    await tester.pump(const Duration(milliseconds: 500));
    expect(progress(tester), closeTo(.15, .0001));
    await show(tester, 4);
    expect(progress(tester), closeTo(.15, .0001));
    await tester.pump(const Duration(milliseconds: 500));
    expect(progress(tester), closeTo(.275, .0001));
    await tester.pump(const Duration(milliseconds: 500));
    expect(progress(tester), .4);
  });

  testWidgets(
    'static views and terminal states immediately show measured progress',
    (tester) async {
      await show(tester, 1);
      await show(tester, 2);
      await tester.pump(const Duration(milliseconds: 250));
      await show(tester, 2, reduce: true);
      expect(progress(tester), .2);
      await show(tester, 3, live: false);
      expect(progress(tester), .3);
      for (final stage in [
        Stage.cancelling,
        Stage.cancelled,
        Stage.failed,
        Stage.interrupted,
        Stage.finishing,
        Stage.completed,
      ]) {
        await show(tester, 1, id: stage.name);
        await show(tester, 2, id: stage.name);
        await tester.pump(const Duration(milliseconds: 250));
        await show(tester, 2, id: stage.name, stage: stage);
        expect(progress(tester), stage == Stage.completed ? 1 : .2);
      }
      await show(tester, 0, id: 'next', stage: Stage.starting);
      expect(progress(tester), isNull);
    },
  );
}
