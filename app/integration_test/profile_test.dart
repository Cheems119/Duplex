import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:iperf_gui/data/local_engine.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/shell.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('paired Windows loopback measurements', (tester) async {
    final dir = await Directory.systemTemp.createTemp('iperf3-gui-profile-');
    final engine = LocalEngine();
    await engine.open(storage: dir);
    final exe = File(
      Platform.resolvedExecutable,
    ).parent.uri.resolve('iperf3.exe').toFilePath();
    // Several live intervals per run exercise the animated trace before EOF.
    const cfg = Config(
      target: Target('回环测试', '127.0.0.1', 45296),
      seconds: 2,
      options: TestOptions(intervalMs: 500),
    );
    final server = await Process.start(exe, [
      '-s',
      '-B',
      '127.0.0.1',
      '-p',
      '45296',
    ]);
    server.stdout.drain<void>();
    server.stderr.drain<void>();
    var exited = false;
    server.exitCode.then((_) {
      exited = true;
    });
    addTearDown(() async {
      if (!exited) server.kill();
      await server.exitCode;
      await dir.delete(recursive: true);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialPrefs.overrideWithValue(
            const Preferences(
              draft: cfg,
              targets: [Target('回环测试', '127.0.0.1', 45296)],
            ),
          ),
          engineProvider.overrideWithValue(engine),
        ],
        child: const IperfApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Shell)),
      listen: false,
    );
    final timing = <FrameTiming>[];
    final latency = <int>[];
    final clock = Stopwatch()..start();
    binding.addTimingsCallback(timing.addAll);
    final sub = container.listen(currentProvider, (prev, s) {
      if (s.stage != Stage.running || s.samples.isEmpty) return;
      final at = clock.elapsedMicroseconds;
      binding.addPostFrameCallback((_) {
        latency.add(clock.elapsedMicroseconds - at);
      });
    });
    final pairs = <List<double>>[];
    Future<double> cli() async {
      final result = await Process.run(
        exe,
        cfg.command.split(' ').skip(1).toList(),
      );
      expect(result.exitCode, 0);
      final end = const LineSplitter()
          .convert(result.stdout as String)
          .map(jsonDecode)
          .firstWhere((v) => v['event'] == 'end');
      return (end['data']['sum_received']['bits_per_second'] as num).toDouble();
    }

    Future<double> gui() async {
      final id = await engine.start(cfg);
      for (int i = 0; i < 600; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 16));
        final s = container.read(currentProvider);
        if (s.id == id && !s.stage.active) {
          expect(s.stage, Stage.completed);
          return s.received!;
        }
      }
      throw StateError('deadline');
    }

    for (int i = 0; i < 10; i++) {
      expect(exited, false);
      final first = await (i.isEven ? cli() : gui());
      await tester.pump(const Duration(milliseconds: 250));
      final second = await (i.isEven ? gui() : cli());
      pairs.add(i.isEven ? [first, second] : [second, first]);
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pump(const Duration(seconds: 1));
    sub.close();
    binding.removeTimingsCallback(timing.addAll);
    final result = {
      'profile': kProfileMode,
      'refreshHz': tester.view.display.refreshRate,
      'pairsCliUiBps': pairs,
      'snapshotToPostFrameUs': latency,
      'buildRasterUs': [
        for (final t in timing)
          [t.buildDuration.inMicroseconds, t.rasterDuration.inMicroseconds],
      ],
    };
    binding.reportData = result;
    expect(latency, isNotEmpty);
    expect(timing, isNotEmpty);
  }, skip: !Platform.isWindows);
}
