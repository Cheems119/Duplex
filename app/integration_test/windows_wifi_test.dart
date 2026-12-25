import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:iperf_gui/data/local_engine.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/l10n/strings.dart';
import 'package:iperf_gui/shell.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const host = String.fromEnvironment('IPERF_WIFI_SERVER');
  testWidgets(
    'Android UI to Windows over Wi-Fi in all UDP directions',
    (tester) async {
      final log = File(
        '/data/data/dev.iperfgui.iperf_gui/files/wifi-check.txt',
      );
      log.parent.createSync(recursive: true);
      log.writeAsStringSync('WIFI_CLIENT_START\n');
      final originalPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        log.writeAsStringSync('$message\n', mode: FileMode.append, flush: true);
        originalPrint(message, wrapWidth: wrapWidth);
      };
      addTearDown(() => debugPrint = originalPrint);
      final dir = await (await getTemporaryDirectory()).createTemp(
        'wifi-check',
      );
      addTearDown(() => dir.delete(recursive: true));
      final engine = LocalEngine();
      final prefs = await engine.open(storage: dir);
      const config = Config(
        target: Target('Windows Wi-Fi', host, 45463),
        seconds: 4,
        options: TestOptions(
          udp: true,
          parallel: 4,
          bitrate: 20000000,
          family: 4,
          intervalMs: 500,
          omit: 1,
          length: 1200,
        ),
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
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label).hitTestable().first);
        await tester.pump(const Duration(milliseconds: 300));
      }

      String previous = '';
      for (final mode in TestDirection.values) {
        if (mode != TestDirection.upload) {
          await tap('修改参数');
          final l10n = tester.element(find.byType(Shell)).l10n;
          await tap(
            mode == TestDirection.bidirectional
                ? l10n.bidirShort
                : l10n.directionLabel(mode),
          );
        }
        await tap('开始测速');
        final clock = Stopwatch()..start();
        Snapshot result;
        do {
          await tester.pump(const Duration(milliseconds: 80));
          result = state.read(currentProvider);
        } while (clock.elapsed.inSeconds < 22 &&
            (result.id == previous || result.stage.active));
        expect(result.id, isNot(previous));
        previous = result.id;
        expect(result.stage, Stage.completed, reason: result.error);
        expect(result.config.mode, mode);
        expect(result.config.options.parallel, 4);
        expect(result.config.options.perStream, 5000000);
        expect(result.samples.length, greaterThanOrEqualTo(6));
        expect(result.received, greaterThan(16000000));
        expect(result.quality.jitter, isNotNull);
        expect(result.quality.packets, greaterThan(0));
        if (mode == TestDirection.bidirectional) {
          expect(result.download?.received, greaterThan(16000000));
          expect(result.download?.quality.packets, greaterThan(0));
          await tap('下载结果');
          expect(find.text('UDP 抖动'), findsOneWidget);
        }
        expect((await engine.result(result.id)).saved, isTrue);
        debugPrint(
          'WIFI_CLIENT_RESULT ${mode.name} rx=${result.received} '
          'lost=${result.quality.lost}/${result.quality.packets} '
          'oppositeRx=${result.download?.received} '
          'oppositeLost=${result.download?.quality.lost}/${result.download?.quality.packets}',
        );
      }
      expect(await engine.listHistory(0), hasLength(3));
      debugPrint('WIFI_CLIENT_PASSED');
    },
    skip: !Platform.isAndroid || host.isEmpty,
  );
}
