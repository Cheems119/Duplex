import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:iperf_gui/data/cooperative.dart';
import 'package:iperf_gui/data/local_engine.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/platform_tasks.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/features/cooperative.dart';
import 'package:iperf_gui/shell.dart';

/// Optional real LAN check. Both roles exercise the in-app consent dialog.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const host = String.fromEnvironment('IPERF_NEARBY_HOST');
  const name = String.fromEnvironment('IPERF_NEARBY_NAME');
  const receive = bool.fromEnvironment('IPERF_NEARBY_RECEIVE');
  testWidgets(
    'Windows discovery and a single approved download',
    (tester) async {
      final storage = await Directory.systemTemp.createTemp('iperf-nearby-');
      addTearDown(() async => storage.delete(recursive: true));
      final engine = LocalEngine();
      await engine.open(storage: storage);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            engineProvider.overrideWithValue(engine),
            platformLink.overrideWithValue(const PlatformLink(android: false)),
            initialPrefs.overrideWithValue(
              const Preferences(
                nearbyName: 'Windows QA',
                draft: Config(
                  reverse: true,
                  seconds: 4,
                  options: TestOptions(udp: true, omit: 1, bitrate: 2000000),
                ),
              ),
            ),
          ],
          child: const IperfApp(),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(Shell)),
        listen: false,
      );
      final service = container.read(cooperativeProvider)!;
      Future<void> until(bool Function() check, int seconds) async {
        final watch = Stopwatch()..start();
        while (!check() && watch.elapsed.inSeconds < seconds) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          check(),
          isTrue,
          reason:
              '${WidgetsBinding.instance.lifecycleState}, '
              'available=${service.available}, peers=${service.peers.length}, '
              'matched=${service.peers.where((p) => p.host == host).length}, '
              'stage=${container.read(currentProvider).stage}',
        );
      }

      if (receive) {
        await until(() => service.available, 10);
        debugPrint('Awaiting an invitation from the selected device');
        final dialog = find.byType(InvitationDialog);
        await until(() => dialog.evaluate().isNotEmpty, 35);
        await tester.pump(const Duration(milliseconds: 400));
        final request = tester.widget<InvitationDialog>(dialog).request;
        debugPrint(
          'Peer listed before approval: ${service.peers.any((p) => p.host == host && p.device.name == name)}',
        );
        expect(request.incoming, isTrue);
        expect(request.peer.host, host);
        expect(request.peer.device.name, name);
        expect(request.config.mode, TestDirection.upload);
        expect(request.config.seconds, 4);
        expect(request.config.options.udp, isFalse);
        expect(request.config.options.parallel, 1);
        expect(request.config.options.omit, 0);
        expect(request.config.options.bitrate, 5000000);
        await tester.tap(find.widgetWithText(FilledButton, '接受并测速'));
      } else {
        await until(
          () => service.peers.any(
            (p) => p.host == host && p.device.name == name && !p.busy,
          ),
          24,
        );
        final peer = service.peers.singleWhere(
          (p) => p.host == host && p.device.name == name,
        );
        expect(
          service.invitations.offer(peer, container.read(prefsProvider).draft),
          isTrue,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, '发起测速'));
        debugPrint('Awaiting in-app approval on the selected device');
      }
      await until(() => container.read(currentProvider).stage.active, 35);
      await until(() => !container.read(currentProvider).stage.active, 20);
      final result = container.read(currentProvider);
      expect(result.stage, Stage.completed, reason: result.error);
      expect(result.cooperative, isTrue);
      expect(result.config.target!.address, host);
      expect(result.config.reverse, isTrue);
      expect(result.samples, isNotEmpty);
      expect(result.received, greaterThan(0));
      expect((await engine.listHistory(0)).single.id, result.id);
      debugPrint('Approved download completed and saved');
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isWindows || host.isEmpty || name.isEmpty,
  );
}
