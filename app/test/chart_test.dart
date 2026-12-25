import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/design/chart.dart';
import 'package:iperf_gui/l10n/strings.dart';

const samples = [
  Sample(0, 1, 0, 0),
  Sample(1, 2, 80e6, 10000000),
  Sample(2, 3, 0, 0),
  Sample(3, 4, 40e6, 5000000),
];

Future<void> showChart(
  WidgetTester tester,
  List<Sample> data, {
  int? interval = 1000,
  bool reduce = false,
  String session = 'up',
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            size: const Size(800, 600),
            disableAnimations: reduce,
          ),
          child: ThroughputChart(
            key: ValueKey(session),
            samples: data,
            seconds: 4,
            unit: RateUnit.mega,
            direction: session,
            liveInterval: interval == null
                ? null
                : Duration(milliseconds: interval),
          ),
        ),
      ),
    ),
  );
}

// Inspect the paint output, including the data path, without exposing test
// state or adding callbacks to the production frame loop.
Finder get plot => find
    .descendant(
      of: find.byType(ThroughputChart),
      matching: find.byType(CustomPaint),
    )
    .last;

({Path path, Path area, Rect? clip, List<Offset> dots, List<Offset> guide})
frame(WidgetTester tester) {
  final canvas = TestRecordingCanvas();
  tester.widget<CustomPaint>(plot).painter!.paint(canvas, tester.getSize(plot));
  Iterable<Object?> calls(Symbol name) => canvas.invocations
      .map((r) => r.invocation)
      .where((invocation) => invocation.memberName == name)
      .map((invocation) => invocation.positionalArguments.first);
  final guide = canvas.invocations
      .map((r) => r.invocation)
      .where((c) => c.memberName == #drawLine)
      .expand((line) => line.positionalArguments.take(2))
      .cast<Offset>()
      .toList();
  return (
    guide: guide,
    area: calls(#drawPath).first as Path,
    path: calls(#drawPath).last as Path,
    clip: calls(#clipRect).firstOrNull as Rect?,
    dots: calls(#drawCircle).cast<Offset>().toList(),
  );
}

void main() {
  testWidgets(
    'linear reveal between midpoints without drawing a provisional tail',
    (tester) async {
      await showChart(tester, samples.take(1).toList());
      await showChart(tester, samples.take(2).toList());
      final start = frame(tester);
      final bounds = start.path.getBounds();
      // The 80 Mbps scale has two digits. The grid still spans four seconds.
      const left = 2 * 12 * .68 + 12;
      expect(bounds.left, closeTo(left, .01));
      const step = (800 - 18 - left) / 4;
      expect(bounds.width, closeTo(step * 1.5, .01));
      expect(start.clip!.right, closeTo(left + step / 2, .01));
      expect(start.dots, isEmpty);
      for (int i = 1; i <= 4; i++) {
        await tester.pump(const Duration(milliseconds: 250));
        final now = frame(tester);
        expect(now.path, same(start.path));
        final t = i / 4;
        expect(now.dots, isEmpty);
        if (i < 4) {
          expect(now.clip!.right, closeTo(left + step * (.5 + t), .01));
        }
      }
      expect(frame(tester).clip, isNull);
      await tester.pump(const Duration(seconds: 2));
      expect(frame(tester).clip, isNull);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'completion closes both half intervals and the fill at the grid edges',
    (tester) async {
      await showChart(tester, samples.take(3).toList());
      final live = frame(tester);
      const left = 2 * 12 * .68 + 12;
      const right = 800.0 - 18;
      const step = (right - left) / 4;
      expect(live.path.getBounds().right, closeTo(right - step * 1.5, .01));
      await showChart(tester, samples, interval: null);
      final done = frame(tester);
      for (final path in [done.path, done.area]) {
        expect(path.getBounds().left, closeTo(left, .01));
        expect(path.getBounds().right, closeTo(right, .01));
      }
      final line = done.path.computeMetrics().single;
      final first = line.getTangentForOffset(0)!.position;
      final last = line.getTangentForOffset(line.length)!.position;
      for (final fraction in [.25, .5]) {
        final a = line.getTangentForOffset(step * fraction)!.position;
        final b = line
            .getTangentForOffset(line.length - step * fraction)!
            .position;
        expect(a.dy, closeTo(first.dy, .01));
        expect(b.dy, closeTo(last.dy, .01));
        expect(a.dx, closeTo(left + step * fraction, .01));
        expect(b.dx, closeTo(right - step * fraction, .01));
      }
      expect(done.dots, isEmpty);
      expect(done.clip, isNull);
    },
  );

  testWidgets(
    'a single interval spans only the measured time, even when stopped early',
    (tester) async {
      const one = [Sample(0, 1, 80e6, 10000000)];
      await showChart(tester, one);
      final first = frame(tester).path.getBounds();
      final width = 800 - 18 - first.left;
      expect(first.width, closeTo(width / 8, .01));
      await showChart(tester, one, interval: null);
      final stopped = frame(tester).path.getBounds();
      expect(stopped.width, closeTo(width / 4, .01));
      expect(stopped.height, 0);
      await showChart(tester, const [
        Sample(0, 3.998, 80e6, 39980000),
      ], interval: null);
      final done = frame(tester).path.getBounds();
      expect(done.width, closeTo(width, .01));
      expect(done.height, 0);
    },
  );

  testWidgets('early and duplicate reports never rewind or restart the sweep', (
    tester,
  ) async {
    await showChart(tester, samples.take(1).toList());
    await showChart(tester, samples.take(2).toList());
    await tester.pump(const Duration(milliseconds: 700));
    final before = frame(tester);
    await showChart(tester, samples.take(3).toList());
    expect(frame(tester).clip, before.clip);
    await tester.pump(const Duration(milliseconds: 500));
    final half = frame(tester);
    expect(
      half.clip!.right,
      closeTo((before.clip!.right + half.path.getBounds().right) / 2, .01),
    );
    await showChart(tester, samples.take(3).toList());
    await tester.pump(const Duration(milliseconds: 500));
    expect(frame(tester).clip, isNull);
    expect(frame(tester).dots, isEmpty);
  });

  testWidgets(
    'terminal states, reduced motion and direction changes snap to data',
    (tester) async {
      await showChart(tester, samples.take(1).toList(), interval: 500);
      await showChart(tester, samples.take(3).toList(), interval: 500);
      final bounds = frame(tester).path.getBounds();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        frame(tester).clip!.right,
        closeTo(bounds.left + bounds.width * 1.5 / 2.5, .01),
      );
      await showChart(
        tester,
        samples.take(3).toList(),
        interval: 500,
        reduce: true,
      );
      expect(frame(tester).clip, isNull);
      await showChart(tester, samples.take(3).toList(), interval: 500);
      await showChart(tester, samples, interval: 500);
      expect(frame(tester).clip, isNotNull);
      await showChart(tester, samples, interval: null);
      final latest = frame(tester);
      expect(latest.clip, isNull);
      await showChart(tester, samples, session: 'down');
      expect(frame(tester).path.getBounds(), latest.path.getBounds());
      expect(frame(tester).clip, isNull);
    },
  );

  testWidgets(
    'mouse selection slides along the curve with a lower guide only',
    (tester) async {
      await showChart(tester, samples, interval: null);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      addTearDown(mouse.removePointer);
      final origin = tester.getTopLeft(plot);
      final bounds = frame(tester).path.getBounds();
      final dx = bounds.width / 4;
      final x0 = bounds.left + dx / 2;
      Future<void> hover(double x) async {
        await mouse.moveTo(origin + Offset(x, 90));
        await tester.pump();
      }

      await hover(bounds.left);
      expect(find.textContaining('0.00–1.00 秒'), findsOneWidget);
      final start = frame(tester).dots.last;
      expect(start.dx, closeTo(x0, .01));
      await hover(x0 + dx);
      expect(find.textContaining('1.00–2.00 秒'), findsOneWidget);
      expect(frame(tester).dots.last, start);
      await tester.pump(const Duration(milliseconds: 42));
      final middle = frame(tester);
      final p = middle.dots.last;
      final t = (p.dx - x0) / dx;
      expect(t, inExclusiveRange(0, 1));
      expect(
        p.dy,
        closeTo(bounds.bottom - bounds.height * t * t * (3 - 2 * t), .01),
      );
      expect(middle.guide, [p, Offset(p.dx, bounds.bottom)]);
      await hover(x0);
      expect(frame(tester).dots.last, p);
      await tester.pump(const Duration(milliseconds: 140));
      expect(frame(tester).dots.last, start);
      await hover(x0 + dx);
      await tester.pumpAndSettle();
      expect(frame(tester).dots.last.dx, closeTo(x0 + dx, .01));
      expect(frame(tester).guide.first.dy, closeTo(bounds.top, .01));
      await hover(bounds.right);
      await tester.pumpAndSettle();
      expect(frame(tester).dots.last.dx, closeTo(bounds.right - dx / 2, .01));
      expect(find.textContaining('3.00–4.00 秒'), findsOneWidget);
      await hover(bounds.right + 30);
      expect(frame(tester).dots, isEmpty);
      expect(frame(tester).guide, isEmpty);
    },
  );

  testWidgets('inspection skips gaps and respects reduced motion', (
    tester,
  ) async {
    const data = [
      ...samples,
      Sample(5, 6, 60e6, 7500000),
      Sample(6, 7, 40e6, 5000000),
    ];
    await showChart(tester, data, interval: null);
    final bounds = frame(tester).path.getBounds();
    Future<void> tap(double x) async {
      await tester.tapAt(tester.getTopLeft(plot) + Offset(x, 80));
      await tester.pump();
    }

    await tap(bounds.left);
    await tap(bounds.right);
    expect(
      frame(tester).dots.last.dx,
      closeTo(bounds.right - bounds.width / 14, .01),
    );
    await tap(bounds.left + bounds.width * 4.5 / 7);
    expect(frame(tester).dots, isEmpty);
    await showChart(tester, samples, reduce: true);
    final end = frame(tester).path.getBounds();
    await tap(bounds.left);
    await tap(end.right);
    expect(frame(tester).dots.last.dx, closeTo(end.right - end.width / 8, .01));
  });

  testWidgets('unrevealed samples cannot produce a floating hover marker', (
    tester,
  ) async {
    await showChart(tester, samples.take(1).toList());
    await showChart(tester, samples.take(2).toList());
    await tester.pump(const Duration(milliseconds: 300));
    final bounds = frame(tester).path.getBounds();
    await tester.tapAt(tester.getTopLeft(plot) + bounds.topRight);
    await tester.pump();
    expect(frame(tester).dots, isEmpty);
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getTopLeft(plot) + bounds.topRight);
    await tester.pump();
    expect(frame(tester).dots.last.dx, closeTo(bounds.right, .01));
  });

  testWidgets('zero, peak, irregular spacing and gaps retain measured bounds', (
    tester,
  ) async {
    const data = [
      Sample(0, .5, 0, 0),
      Sample(.5, 1.25, 80e6, 7500000),
      Sample(1.25, 2, 0, 0),
      Sample(3, 3.5, 0, 0),
      Sample(3.5, 4, 40e6, 2500000),
    ];
    await showChart(tester, data.take(3).toList());
    await showChart(tester, data, interval: null);
    final trace = frame(tester);
    expect(trace.clip, isNull);
    final parts = trace.path.computeMetrics().toList();
    expect(parts, hasLength(2));
    final first = parts.first;
    final zero = first.getTangentForOffset(0)!.position;
    expect(zero.dy, closeTo(180, .2));
    expect(trace.path.getBounds().top, closeTo(12, .2));
    expect(trace.path.getBounds().bottom, closeTo(zero.dy, .2));
    final gapStart = first.getTangentForOffset(first.length)!.position;
    final gapEnd = parts.last.getTangentForOffset(0)!.position;
    final step = trace.path.getBounds().width / 4;
    expect(gapStart.dx - zero.dx, closeTo(2 * step, .2));
    expect(gapEnd.dx - gapStart.dx, closeTo(step, .2));
    expect(trace.area.computeMetrics(), hasLength(2));
    // At 0.51 s the first midpoint is closer, but the second interval owns it.
    await tester.tapAt(
      tester.getTopLeft(plot) + Offset(zero.dx + .51 * step, 80),
    );
    await tester.pump();
    final peak = frame(tester).dots.last;
    expect(peak.dx, closeTo(zero.dx + .875 * step, .01));
    expect(peak.dy, closeTo(12, .01));
    expect(find.textContaining('0.50–1.25 秒'), findsOneWidget);
  });
}
