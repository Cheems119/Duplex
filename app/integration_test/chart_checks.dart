import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/design/chart.dart';

// Compare the painted data against the grid, independent of screen size,
// text scale, rate units and the time jitter of the native TCP peer.
Future<void> checkCompletedChart(
  WidgetTester tester, {
  required bool mouse,
}) async {
  final chart = find.byType(ThroughputChart);
  final widget = tester.widget<ThroughputChart>(chart);
  expect(widget.liveInterval, isNull);
  final samples = widget.samples;
  final paints = find.descendant(of: chart, matching: find.byType(CustomPaint));
  final trace = paints.last;
  await tester.ensureVisible(trace);
  await tester.pumpAndSettle();

  Iterable<Invocation> calls(Finder finder, Symbol method) {
    final canvas = TestRecordingCanvas();
    tester
        .widget<CustomPaint>(finder)
        .painter!
        .paint(canvas, tester.getSize(finder));
    return canvas.invocations
        .map((r) => r.invocation)
        .where((c) => c.memberName == method);
  }

  final axis = calls(paints.first, #drawLine)
      .map((c) => c.positionalArguments)
      .reduce((a, b) => (a[0] as Offset).dy > (b[0] as Offset).dy ? a : b);
  final left = (axis[0] as Offset).dx;
  final right = (axis[1] as Offset).dx;
  final paths = calls(trace, #drawPath);
  expect(paths, hasLength(2));
  for (final call in paths) {
    final bounds = (call.positionalArguments.first as Path).getBounds();
    expect(bounds.left, closeTo(left, .01));
    expect(bounds.right, closeTo(right, .01));
  }
  final pointer = mouse
      ? await tester.createGesture(kind: PointerDeviceKind.mouse)
      : null;
  if (pointer != null) {
    await pointer.addPointer();
    addTearDown(pointer.removePointer);
  }
  final origin = tester.getRect(trace).centerLeft;
  final scale = (right - left) / samples.last.end;
  for (final i in [0, 1, samples.length - 1]) {
    final sample = samples[i];
    final center = left + scale * (sample.start + sample.end) / 2;
    final x = i == 0
        ? left
        : i == samples.length - 1
        ? right
        : center;
    if (pointer != null) {
      await pointer.moveTo(origin + Offset(x, 0));
    } else {
      await tester.tapAt(origin + Offset(x, 0));
    }
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        '${sample.start.toStringAsFixed(2)}–${sample.end.toStringAsFixed(2)}',
      ),
      findsOneWidget,
    );
    final guide = calls(trace, #drawLine).single.positionalArguments;
    expect((guide[0] as Offset).dx, closeTo(center, .01));
    expect((guide[1] as Offset).dy, closeTo((axis[0] as Offset).dy, .01));
  }
  if (pointer != null) {
    await pointer.moveTo(Offset.zero);
    await tester.pump();
  }
}
