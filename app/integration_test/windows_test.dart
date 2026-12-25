import 'dart:io';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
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
import 'chart_checks.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Windows UI, bridge, peer, storage and recovery', (tester) async {
    final dir = await Directory.systemTemp.createTemp('iperf3-gui-test-');
    final engine = LocalEngine();
    final prefs = await engine.open(storage: dir);
    // Probe the actual runner without opening a modal picker or touching the clipboard.
    await expectLater(
      ReportFiles.channel.invokeMethod<String>('savePath', '../invalid.csv'),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'filename'),
      ),
    );
    expect(await const ReportFiles().copyImage(8, 8, Uint8List(1)), isFalse);
    final exe = File(
      Platform.resolvedExecutable,
    ).parent.uri.resolve('iperf3.exe').toFilePath();
    final peer = await Process.start(exe, [
      '-s',
      '-B',
      '127.0.0.1',
      '-p',
      '45293',
    ]);
    peer.stdout.drain<void>();
    peer.stderr.drain<void>();
    bool exited = false;
    peer.exitCode.then((_) {
      exited = true;
    });
    addTearDown(() async {
      if (!exited) peer.kill();
      await peer.exitCode;
      await dir.delete(recursive: true);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialPrefs.overrideWithValue(
            prefs.copy(draft: const Config(seconds: 3)),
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
    Future<void> waitFor(bool Function(Snapshot) condition) async {
      final watch = Stopwatch()..start();
      while (!condition(container.read(currentProvider)) &&
          watch.elapsed.inSeconds < 18) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final snapshot = container.read(currentProvider);
      expect(
        condition(snapshot),
        isTrue,
        reason:
            '${snapshot.stage} ${snapshot.error} ${snapshot.samples.length}',
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> tap(String label) async {
      await tester.tap(find.text(label).hitTestable().first);
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tap('添加目标');
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '本机回环');
    await tester.enterText(fields.at(1), '127.0.0.1');
    await tester.enterText(fields.at(2), '45293');
    await tap('保存');
    await tester.pumpAndSettle();
    expect(exited, isFalse);
    await tap('开始测速');
    await waitFor((s) => s.stage == Stage.running && s.samples.isNotEmpty);
    await tap('设置');
    await tap('返回当前测速');
    await waitFor((s) => s.stage == Stage.completed);
    expect(container.read(currentProvider).received, greaterThan(0));
    await checkCompletedChart(tester, mouse: true);
    debugPrint('Verified both chart edges and interval centers by mouse');
    await tap('下载');
    await tap('开始测速');
    await waitFor(
      (s) =>
          s.stage == Stage.running && s.config.reverse && s.samples.isNotEmpty,
    );
    await tap('停止测速');
    await waitFor((s) => s.stage == Stage.cancelled);
    expect(container.read(currentProvider).samples, isNotEmpty);
    await tap('再次测速');
    await waitFor((s) => s.stage == Stage.completed && s.config.reverse);
    final records = await engine.listHistory(0);
    expect(records.map((e) => e.stage), [
      Stage.completed,
      Stage.cancelled,
      Stage.completed,
    ]);
    final id = records.first.id;
    final original = await engine.result(id);
    expect(original.samples, isNotEmpty);
    await engine.setHistoryNote(id, '工作室 · 5 GHz');
    expect((await engine.listHistory(0)).first.note, '工作室 · 5 GHz');
    final edited = await engine.result(id);
    expect(edited.note, '工作室 · 5 GHz');
    expect(
      edited.samples.map((s) => s.bps),
      original.samples.map((s) => s.bps),
    );
    await engine.setHistoryNote(id, '');
    expect((await engine.result(id)).note, isEmpty);
    expect(
      await File.fromUri(dir.uri.resolve('preferences.json')).readAsString(),
      contains('127.0.0.1'),
    );
    await tap('历史');
    await tester.pumpAndSettle();
    await tap('复用参数');
    // Make only this test's private history path unwritable. Restore it
    // before retrying so the completed result can be committed once.
    final history = Directory.fromUri(dir.uri.resolve('history'));
    final moved = await history.rename(
      dir.uri.resolve('temporarily-offline').toFilePath(),
    );
    final blocker = await File(history.path).create();
    await tap('开始测速');
    await waitFor((s) => s.stage == Stage.completed && !s.saved);
    final unsaved = container.read(currentProvider);
    expect(unsaved.received, greaterThan(0));
    await blocker.delete();
    await moved.rename(history.path);
    await tap('历史未保存，重试保存');
    await waitFor((s) => s.id == unsaved.id && s.saved);
    expect((await engine.result(unsaved.id)).received, unsaved.received);
    debugPrint('Recovered history, stopping loopback peer');
    peer.kill();
    await peer.exitCode;
    await tap('再次测速');
    await waitFor((s) => s.stage == Stage.failed);
    expect(container.read(currentProvider).received, isNull);
    expect(find.text('重试'), findsOneWidget);
    await tap('服务端');
    await tester.pumpAndSettle();
    expect(find.text('本机服务端'), findsOneWidget);
    await engine.startServer('127.0.0.1', 45293);
    for (int i = 0; i < 60 && find.text('正在监听').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('正在监听'), findsOneWidget);
    await tap('测速');
    await tap('停止监听后测速');
    await waitFor((s) => s.stage.active);
    expect(container.read(serverActive), false);
    await tap('停止测速');
    await waitFor((s) => s.stage == Stage.cancelled);
    final advancedPeer = Platform.environment['IPERF_ADVANCED_PEER'];
    if (advancedPeer != null) {
      final advanced = Config(
        target: Target('Wi-Fi 对端', advancedPeer, 45449),
        seconds: 3,
        mode: TestDirection.bidirectional,
        options: const TestOptions(
          udp: true,
          bitrate: 10000000,
          parallel: 4,
          intervalMs: 500,
          omit: 1,
          length: 1200,
        ),
      );
      final advancedId = await engine.start(advanced);
      await waitFor((s) => s.id == advancedId && s.stage == Stage.completed);
      final result = await engine.result(advancedId);
      expect(result.received, greaterThan(0));
      expect(result.download?.received, greaterThan(0));
      expect(result.quality.jitter, isNotNull);
      expect(result.download!.quality.packets, greaterThan(0));
      debugPrint(
        'Windows UDP Wi-Fi up=${result.received} down=${result.download!.received}',
      );
      await tap('下载结果');
      expect(find.text('UDP 抖动'), findsOneWidget);
    }

    // Only the temporary directory passed to engine.open is used here.
    final before = await engine.listHistory(0);
    expect(before.length, greaterThan(2));
    await tap('历史');
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey(before.first.id)),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey(before[1].id)));
    await tester.pumpAndSettle();
    expect(find.text('已选择 2 项'), findsOneWidget);
    await tester.tap(find.byTooltip('对比记录'));
    await tester.pumpAndSettle();
    expect(find.text('B 相对 A 的变化'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('已选择 2 项'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.text('删除 2 条记录？'), findsOneWidget);
    await tap('删除');
    await tester.pumpAndSettle();
    expect(
      (await engine.listHistory(0)).map((s) => s.id),
      before.skip(2).map((s) => s.id),
    );
    await tester.tap(find.byTooltip('更多选项'));
    await tester.pumpAndSettle();
    await tap('清空历史');
    await tester.pumpAndSettle();
    expect(find.textContaining('全部 ${before.length - 2} 条记录'), findsOneWidget);
    await tap('清空历史');
    await tester.pumpAndSettle();
    expect(await engine.listHistory(0), isEmpty);
    expect(find.text('完成首次测速后，可在这里查看记录。'), findsOneWidget);
    expect(
      await File.fromUri(dir.uri.resolve('preferences.json')).exists(),
      isTrue,
    );
    debugPrint('Verified batch delete and clear with isolated history');
  }, skip: !Platform.isWindows);
}
