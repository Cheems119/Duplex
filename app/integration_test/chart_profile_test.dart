import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:iperf_gui/data/local_engine.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/chart.dart';
import 'package:iperf_gui/shell.dart';
import 'package:path_provider/path_provider.dart';
import 'chart_checks.dart';

// Run against a loopback-only TCP peer on the host via adb reverse tcp:45304.
void main() {
  // Let Flutter schedule its own animation frames between test observations.
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'live Android trace advances between real TCP reports',
    (tester) async {
      final temp = await (await getTemporaryDirectory()).createTemp('chart-');
      final report = File(
        '${(await getExternalStorageDirectory())!.path}/chart-check.json',
      );
      final engine = LocalEngine();
      final timings = <FrameTiming>[];
      final results = <Map<String, Object>>[];
      void record(List<FrameTiming> batch) => timings.addAll(batch);
      binding.addTimingsCallback(record);
      addTearDown(() async {
        binding.removeTimingsCallback(record);
        await engine.stopForBackground();
        await temp.delete(recursive: true);
      });
      try {
        await engine.open(storage: temp);
        const target = Target('USB 回环', '127.0.0.1', 45304);
        const up = Config(target: target, seconds: 8);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              initialPrefs.overrideWithValue(
                const Preferences(draft: up, targets: [target]),
              ),
              engineProvider.overrideWithValue(engine),
            ],
            child: const IperfApp(),
          ),
        );
        await tester.pumpAndSettle();
        final state = ProviderScope.containerOf(
          tester.element(find.byType(Shell)),
          listen: false,
        );
        for (final cfg in [
          up,
          const Config(
            target: target,
            seconds: 4,
            reverse: true,
            options: TestOptions(intervalMs: 500),
          ),
        ]) {
          final id = await engine.start(cfg);
          final clock = Stopwatch()..start();
          var count = 0, advances = 0;
          double? previousX;
          while (clock.elapsed.inSeconds < 20) {
            await Future<void>.delayed(const Duration(milliseconds: 80));
            final s = state.read(currentProvider);
            if (s.id != id) continue;
            if (!s.stage.active) break;
            if (s.stage != Stage.running || s.samples.length < 2) continue;
            final chart = find.byType(ThroughputChart);
            final trace = find
                .descendant(of: chart, matching: find.byType(CustomPaint))
                .last;
            final canvas = TestRecordingCanvas();
            tester
                .widget<CustomPaint>(trace)
                .painter!
                .paint(canvas, tester.getSize(trace));
            final clip = canvas.invocations
                .map((r) => r.invocation)
                .where((call) => call.memberName == #clipRect)
                .firstOrNull;
            if (clip == null) continue;
            expect(
              canvas.invocations.any(
                (r) => r.invocation.memberName == #drawCircle,
              ),
              isFalse,
              reason: 'No detached sample or endpoint dot during live drawing',
            );
            final x = (clip.positionalArguments.first as Rect).right;
            if (count == s.samples.length && previousX != null) {
              expect(x, greaterThanOrEqualTo(previousX));
              if (x > previousX) advances++;
            }
            count = s.samples.length;
            previousX = x;
          }
          final end = state.read(currentProvider);
          expect(end.id, id);
          expect(end.stage, Stage.completed, reason: end.error);
          expect(end.received, greaterThan(0));
          expect(advances, greaterThan(3));
          await tester.pumpAndSettle();
          await checkCompletedChart(tester, mouse: false);
          results.add({
            'direction': cfg.mode.name,
            'intervalMs': cfg.options.intervalMs,
            'samples': end.samples.length,
            'betweenReports': advances,
            'firstMidpoint':
                (end.samples.first.start + end.samples.first.end) / 2,
            'lastMidpoint': (end.samples.last.start + end.samples.last.end) / 2,
            'end': end.samples.last.end,
          });
        }
        final data = {
          'profile': kProfileMode,
          'runs': results,
          'refreshHz': tester.view.display.refreshRate,
          'buildRasterUs': [
            for (final t in timings)
              [t.buildDuration.inMicroseconds, t.rasterDuration.inMicroseconds],
          ],
        };
        binding.reportData = data;
        await report.writeAsString(jsonEncode(data), flush: true);
      } catch (error, stack) {
        await report.writeAsString(
          jsonEncode({'error': '$error', 'stack': '$stack'}),
          flush: true,
        );
        rethrow;
      }
    },
    skip: !Platform.isAndroid,
  );
}
