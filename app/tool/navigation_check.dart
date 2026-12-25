import 'dart:io';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/material.dart';
import 'package:iperf_gui/design/sliding_navigation.dart';
import 'package:iperf_gui/main.dart' as app;
import 'package:path_provider/path_provider.dart';

/// Profile-only entry point. Exercise the normal app via touch hit testing,
/// without changing its destinations, routing, time dilation or user data.
Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  if (!(await getApplicationSupportDirectory()).path.contains(
    '.platformcheck/',
  )) {
    throw StateError('Use the isolated -PplatformCheck=true Android build.');
  }
  await app.main();
  await binding.endOfFrame;

  final frames = <FrameTiming>[];
  void timings(List<FrameTiming> batch) => frames.addAll(batch);

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  int pointer = 100;
  Future<void> tap(int index) async {
    final icons = <RenderBox>[];
    void collect(Element e) {
      if (e.widget is Badge) {
        icons.add(e.findRenderObject()! as RenderBox);
      } else {
        e.visitChildren(collect);
      }
    }

    void locate(Element e) {
      if (e.widget is SlidingNavigation) {
        e.visitChildren(collect);
      } else {
        e.visitChildren(locate);
      }
    }

    locate(binding.rootElement!);
    if (icons.length != 4) throw StateError('Expected four destinations');
    final icon = icons[index];
    final point = icon.localToGlobal(icon.size.center(Offset.zero));
    binding.handlePointerEvent(
      PointerDownEvent(pointer: ++pointer, position: point),
    );
    await wait(24);
    binding.handlePointerEvent(
      PointerUpEvent(pointer: pointer, position: point),
    );
    await binding.endOfFrame;
  }

  await wait(4500);
  binding.addTimingsCallback(timings);
  for (int cycle = 0; cycle < 3; cycle++) {
    await tap(3);
    await wait(850);
    await tap(0);
    await wait(700);
    await tap(3);
    await wait(107);
    await tap(1);
    await wait(800);
    await tap(0);
    await wait(650);
    await tap(3);
    await wait(104);
    await tap(1);
    await wait(57);
    await tap(2);
    await wait(820);
    if (cycle < 2) {
      await tap(0);
      await wait(720);
    }
  }
  await wait(1100);
  binding.removeTimingsCallback(timings);
  final hz = binding.platformDispatcher.views.first.display.refreshRate;
  final period = 1000000 / hz;
  final starts = [
    for (final frame in frames)
      frame.timestampInMicroseconds(FramePhase.vsyncStart),
  ];
  final gaps = [
    for (var i = 1; i < starts.length; i++)
      if (starts[i] - starts[i - 1] < 40000) starts[i] - starts[i - 1],
  ];
  String stats(List<int> values) {
    if (values.isEmpty) return 'empty';
    values.sort();
    String ms(double p) =>
        (values[((values.length - 1) * p).round()] / 1000).toStringAsFixed(2);
    return 'p50=${ms(.5)},p95=${ms(.95)},max=${ms(1)}';
  }

  final builds = [for (final f in frames) f.buildDuration.inMicroseconds];
  final rasters = [for (final f in frames) f.rasterDuration.inMicroseconds];
  final overBudget = frames
      .where(
        (f) =>
            f.buildDuration.inMicroseconds > period ||
            f.rasterDuration.inMicroseconds > period,
      )
      .length;
  final report =
      'NAV_CHECK hz=$hz frames=${frames.length} '
      'build_ms[${stats(builds)}] raster_ms[${stats(rasters)}] '
      'vsync_ms[${stats(gaps)}] overBudget=$overBudget '
      'under10ms=${gaps.where((gap) => gap < 10000).length}/${gaps.length} '
      'over16ms=${frames.where((f) => f.buildDuration.inMicroseconds > 16667 || f.rasterDuration.inMicroseconds > 16667).length}';
  debugPrint(report);
  // Some devices suppress logcat output. This directory belongs only to QA.
  final dir = await getExternalStorageDirectory();
  if (dir != null) {
    await File(
      '${dir.path}/navigation-timing.txt',
    ).writeAsString(report, flush: true);
  }
}
