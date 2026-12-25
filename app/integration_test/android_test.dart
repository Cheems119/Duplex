import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:iperf_gui/data/local_engine.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/report_files.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/shell.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Some Android builds restrict logcat. Keep diagnostics in test-only storage.
  final log = File('/data/data/dev.iperfgui.iperf_gui/files/device-check.txt');
  log.parent.createSync(recursive: true);
  log.writeAsStringSync("Starting device test\n");
  final original = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    log.writeAsStringSync('$message\n', mode: FileMode.append, flush: true);
    original(message, wrapWidth: wrapWidth);
  };
  testWidgets(
    'Android device worker and lifecycle',
    (tester) async {
      final dir = await (await getTemporaryDirectory()).createTemp(
        'device-check',
      );
      final engine = LocalEngine();
      final prefs = await engine.open(storage: dir);
      for (final method in ['save', 'sendFile']) {
        await expectLater(
          ReportFiles.channel.invokeMethod<bool>(method, {
            'name': '../outside.csv',
            'bytes': Uint8List(1),
            'mime': 'text/csv',
          }),
          throwsA(
            isA<PlatformException>().having(
              (e) => e.code,
              'code',
              'unavailable',
            ),
          ),
        );
      }
      final lifecycle = AppLifecycleListener(
        onPause: engine.stopForBackground,
        onResume: engine.resume,
      );
      addTearDown(() async {
        lifecycle.dispose();
        await engine.stopForBackground();
        await dir.delete(recursive: true);
      });
      const config = Config(
        target: Target('USB 回环', '127.0.0.1', 45301),
        seconds: 4,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            engineProvider.overrideWithValue(engine),
            initialPrefs.overrideWithValue(
              prefs.copy(draft: config, targets: [config.target!]),
            ),
          ],
          child: const IperfApp(),
        ),
      );
      await tester.pumpAndSettle();
      final state = ProviderScope.containerOf(
        tester.element(find.byType(Shell)),
        listen: false,
      );
      Future<void> tap(String text) async {
        await tester.tap(find.text(text).hitTestable().first);
        await tester.pump(const Duration(milliseconds: 350));
      }

      Future<Snapshot> until(bool Function(Snapshot s) check) async {
        final t = Stopwatch()..start();
        while (t.elapsed.inSeconds < 18) {
          final s = state.read(currentProvider);
          if (check(s)) {
            debugPrint(
              'DEVICE_CHECK ${s.stage.name} samples=${s.samples.length} received=${s.received} reverse=${s.config.reverse}',
            );
            await tester.pump(const Duration(milliseconds: 350));
            return s;
          }
          if (s.stage == Stage.failed) {
            throw StateError('DEVICE_CHECK failed ${s.error}');
          }
          await tester.pump(const Duration(milliseconds: 80));
        }
        throw StateError('timeout ${state.read(currentProvider).stage}');
      }

      bool sampled(Snapshot s) =>
          s.stage == Stage.running && s.samples.isNotEmpty;
      await tap('开始测速');
      await until(sampled);
      await tap('设置');
      await tap('返回当前测速');
      final up = await until((s) => s.stage == Stage.completed);
      expect(up.received, greaterThan(0));
      expect(up.config.reverse, false);
      await tap('修改参数');
      await tap('下载');
      await tap('开始测速');
      await until(sampled);
      await tap('停止测速');
      final stopped = await until((s) => s.stage == Stage.cancelled);
      expect(stopped.samples, isNotEmpty);
      expect(stopped.config.reverse, true);
      await tap('再次测速');
      final down = await until((s) => s.stage == Stage.completed);
      expect(down.config.reverse, true);
      expect(down.received, greaterThan(0));
      expect((await engine.listHistory(0)).length, 3);
      expect((await engine.result(stopped.id)).stage, Stage.cancelled);
      await engine.startServer('127.0.0.1', 45302);
      await engine
          .watchServer()
          .firstWhere((s) => s.status == 'listening')
          .timeout(const Duration(seconds: 6));
      debugPrint('DEVICE_CHECK LISTENING');
      await engine
          .watchServer()
          .firstWhere((s) => s.status == 'running' && s.bps != null)
          .timeout(const Duration(seconds: 20));
      await engine
          .watchServer()
          .firstWhere((s) => s.status == 'listening')
          .timeout(const Duration(seconds: 10));
      await engine.stopServer();
      debugPrint('DEVICE_CHECK SERVER_OK');
      await engine.start(config.copy(seconds: 20));
      await until(sampled);
      debugPrint('DEVICE_CHECK BACKGROUND');
      final partial = await until((s) => s.stage == Stage.cancelled);
      expect(partial.samples, isNotEmpty);
      expect((await engine.result(partial.id)).saved, true);
      final retryId = await engine.start(config);
      await until((s) => s.id == retryId && s.stage == Stage.completed);
      final fds = Directory('/proc/self/fd');
      final workers = Directory('/proc/self/task');
      for (int i = 1; i <= 100; i++) {
        final id = await engine.start(config.copy(reverse: i.isOdd));
        final wait = Stopwatch()..start();
        while (wait.elapsedMilliseconds < 6000) {
          final s = state.read(currentProvider);
          if (s.id == id &&
              (i % 10 == 0
                  ? sampled(s)
                  : i % 2 == 0
                  ? s.stage == Stage.running
                  : s.stage.active)) {
            break;
          }
          await tester.pump(const Duration(milliseconds: 15));
        }
        await engine.cancel(id);
        await engine.cancel(id);
        while (wait.elapsedMilliseconds < 8000) {
          final s = state.read(currentProvider);
          if (s.id == id && !s.stage.active) break;
          await tester.pump(const Duration(milliseconds: 20));
        }
        final outcome = await engine.result(id);
        expect(
          outcome.stage,
          Stage.cancelled,
          reason: 'cycle $i ${outcome.error}',
        );
        if (i % 10 == 0) {
          debugPrint(
            'DEVICE_CHECK cycle=$i fds=${fds.listSync(followLinks: false).length} '
            'threads=${workers.listSync(followLinks: false).length}',
          );
        }
        await tester.pump(const Duration(milliseconds: 130));
      }
      final finalId = await engine.start(config);
      await until((s) => s.id == finalId && s.stage == Stage.completed);
      const udp = Config(
        target: Target('手机回环 UDP', '127.0.0.1', 45303),
        seconds: 3,
        mode: TestDirection.bidirectional,
        options: TestOptions(
          udp: true,
          bitrate: 10000000,
          parallel: 4,
          omit: 1,
          intervalMs: 500,
          family: 4,
          length: 1200,
          udpCounters64: true,
          pacingUs: 1200,
        ),
      );
      final udpId = await engine.start(udp);
      final udpResult = await until(
        (s) => s.id == udpId && s.stage == Stage.completed,
      );
      expect(udpResult.received, greaterThan(0));
      expect(udpResult.download?.received, greaterThan(0));
      expect(udpResult.samples.length, greaterThanOrEqualTo(5));
      expect(udpResult.download!.samples.length, greaterThanOrEqualTo(5));
      // The omit timer and reporter can fire in either order at the boundary.
      // Keep the engine's timestamps and mark a missing initial interval.
      final first = udpResult.samples.first.start;
      expect(first, lessThan(.65));
      if (first > .01) expect(udpResult.incomplete, isTrue);
      expect(udpResult.samples.last.end - first, inInclusiveRange(2.4, 3.6));
      expect(udpResult.quality.jitter, isNotNull);
      expect(udpResult.download!.quality.packets, greaterThan(0));
      await tap('下载结果');
      expect(find.text('UDP 抖动'), findsOneWidget);
      final savedUdp = await engine.result(udpId);
      expect(savedUdp.config.options.perStream, 2500000);
      expect(savedUdp.download!.received, udpResult.download!.received);
      debugPrint(
        'DEVICE_CHECK UDP_OK up=${udpResult.received} down=${udpResult.download!.received}',
      );
      debugPrint('DEVICE_CHECK PASSED');
    },
    skip: !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
