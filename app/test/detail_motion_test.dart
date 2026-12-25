import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/copy_button.dart';
import 'package:iperf_gui/design/motion.dart';
import 'package:iperf_gui/design/result.dart';
import 'package:iperf_gui/design/symbols.dart';
import 'package:iperf_gui/features/client.dart';
import 'package:iperf_gui/features/server.dart';
import 'package:iperf_gui/shell.dart';

import 'client_test.dart' show Replay, loadFonts, target;
import 'destination_transition_test.dart' show open;
import 'history_selection_test.dart' show openHistory, row;

const _phone = Size(390, 844);
const _wide = Size(1280, 820);
const _step = Duration(milliseconds: 50);

Finder _reveal(Type owner) => find.descendant(
  of: find.byType(owner),
  matching: find.byType(MotionReveal),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets(
    'advanced options reverse from the current height and release focus',
    (t) async {
      await open(t, _phone);
      final header = find.text('高级参数');
      final panel = _reveal(ConfigPanel);
      final start = t.getCenter(header);
      expect(t.getSize(panel).height, 0);
      await t.tap(header);
      await t.pump();
      await t.pump(_step);
      final height = t.getSize(panel).height;
      expect(height, greaterThan(0));
      expect(t.getCenter(header), start);
      final body = find
          .descendant(of: panel, matching: find.byType(Opacity))
          .first;
      expect(t.widget<Opacity>(body).opacity, closeTo(.594, .01));
      await t.tap(header);
      await t.pump();
      expect(t.getSize(panel).height, closeTo(height, .01));
      expect(find.text('编辑高级参数').hitTestable(), findsNothing);
      await t.pump(const Duration(milliseconds: 40));
      await t.tap(header);
      await t.pumpAndSettle();
      expect(t.getSize(panel).height, greaterThan(height));
      final edit = find.text('编辑高级参数');
      Focus.of(t.element(edit)).requestFocus();
      await t.pump();
      await t.tap(header);
      await t.pumpAndSettle();
      expect(find.text('编辑高级参数'), findsNothing);
      expect(t.getSize(panel).height, 0);
      expect(Focus.of(t.element(header)).hasFocus, isTrue);
    },
  );

  testWidgets(
    'reduce motion or backgrounding settles the section without playback',
    (t) async {
      await open(t, _phone);
      final panel = _reveal(ConfigPanel);
      final header = find.text('高级参数');
      await t.tap(header);
      await t.pump();
      await t.pump(_step);
      final height = t.getSize(panel).height;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(t.getSize(panel).height, greaterThan(height));
      await t.tap(header);
      await t.pump();
      await t.pump(_step);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pump();
      expect(t.getSize(panel).height, 0);
      await t.tap(header);
      await t.pump();
      expect(t.getSize(panel).height, greaterThan(height));
      expect(find.text('编辑高级参数').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'finishing reveals Edit without moving or blocking the main phone action',
    (t) async {
      const config = Config(target: target);
      final state = StateProvider<Stage>((_) => Stage.running);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = _phone;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            engineProvider.overrideWithValue(Replay()),
            initialPrefs.overrideWithValue(const Preferences(draft: config)),
            currentProvider.overrideWith(
              (ref) => Snapshot(
                id: 'live',
                stage: ref.watch(state),
                config: config,
                samples: const [Sample(0, 1, 40e6, 5000000)],
                received: 40e6,
              ),
            ),
          ],
          child: const IperfApp(),
        ),
      );
      final scope = ProviderScope.containerOf(t.element(find.byType(Shell)));
      final action = find.descendant(
        of: find.byType(PrimaryAction),
        matching: find.bySubtype<FilledButton>(),
      );
      final rect = t.getRect(action);
      final panel = _reveal(PrimaryAction);
      scope.read(state.notifier).state = Stage.completed;
      await t.pump();
      expect(find.text('再次测速').hitTestable(), findsOneWidget);
      expect(find.text('40.00'), findsOneWidget);
      await t.pump(_step);
      final height = t.getSize(panel).height;
      expect(height, greaterThan(0));
      expect(t.getRect(action), rect);
      await t.pumpAndSettle();
      expect(t.getSize(panel).height, greaterThan(height));
      expect(t.getRect(action), rect);
      scope.read(state.notifier).state = Stage.running;
      await t.pump();
      expect(find.text('停止测速').hitTestable(), findsOneWidget);
      expect(find.text('修改参数').hitTestable(), findsNothing);
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'direction keeps both endpoints fixed and only plays on direction changes',
    (t) async {
      await open(t, _wide);
      final preview = find.byType(PathPreview);
      Finder inside(Finder finder) =>
          find.descendant(of: preview, matching: finder);
      final local = inside(find.byIcon(Symbols.devices_rounded));
      final remote = inside(find.byIcon(Symbols.router_rounded));
      final arrows = inside(find.byIcon(Symbols.arrow_forward_rounded));
      final a = t.getCenter(local), b = t.getCenter(remote);
      final forward = t.getCenter(arrows);
      await t.tap(
        find.descendant(
          of: find.byType(ConfigPanel),
          matching: find.text('下载'),
        ),
      );
      await t.pump();
      expect(t.getCenter(arrows).dx, lessThan(forward.dx));
      expect(t.getCenter(local), a);
      expect(t.getCenter(remote), b);
      await t.pump(_step);
      await t.tap(
        find.descendant(
          of: find.byType(ConfigPanel),
          matching: find.text('双向'),
        ),
      );
      await t.pumpAndSettle();
      expect(arrows, findsNWidgets(2));
      expect(t.getCenter(local), a);
      expect(t.getCenter(remote), b);
      expect(t.binding.transientCallbackCount, 0);
    },
  );

  testWidgets('server settings yield input as soon as the engine starts', (
    t,
  ) async {
    final events = StreamController<ServerStatus>();
    addTearDown(events.close);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = _phone;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(Replay()),
          initialPrefs.overrideWithValue(const Preferences()),
          serverProvider.overrideWith((_) => events.stream),
        ],
        child: const IperfApp(),
      ),
    );
    await t.tap(find.text('服务端'));
    await t.pumpAndSettle();
    final panel = _reveal(ServerPage);
    final full = t.getSize(panel).height;
    Future<void> status(String state) async {
      events.add(
        ServerStatus.from({
          'status': state,
          'host': '127.0.0.1',
          'port': 5201,
          'reverse': false,
        }),
      );
      await t.pump();
      await t.pump();
    }

    await status('starting');
    expect(find.text('正在启动'), findsOneWidget);
    expect(find.text('正在监听'), findsNothing);
    expect(find.text('端口').hitTestable(), findsNothing);
    expect(find.text('停止监听').hitTestable(), findsOneWidget);
    await t.pump(_step);
    expect(t.getSize(panel).height, inExclusiveRange(0, full));
    await status('listening');
    await t.pumpAndSettle();
    expect(t.getSize(panel).height, 0);
    expect(find.text('正在监听'), findsOneWidget);
    await status('idle');
    await t.pumpAndSettle();
    expect(t.getSize(panel).height, full);
    expect(find.text('端口').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'copy confirms only after success, resets on change and handles failure',
    (t) async {
      await open(t, _phone);
      final response = Completer<void>();
      final writes = <String>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            writes.add(call.arguments['text'] as String);
            if (writes.length == 3) {
              throw PlatformException(code: 'unavailable');
            }
            await response.future;
          }
          return null;
        },
      );
      await t.tap(find.text('高级参数'));
      await t.pumpAndSettle();
      final button = find.byType(CopyButton);
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      final bounds = t.getRect(button);
      await t.tap(button);
      await t.pump(_step);
      expect(writes.single, const Config(target: target).command);
      expect(find.byTooltip('已复制'), findsNothing);
      response.complete();
      await t.pump();
      await t.pump(_step);
      expect(find.byTooltip('已复制'), findsOneWidget);
      expect(t.getRect(button), bounds);
      await t.pump(const Duration(seconds: 1));
      await t.tap(button);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byTooltip('已复制'), findsOneWidget);
      await t.tap(find.text('30 秒'));
      await t.pump();
      expect(find.byTooltip('复制命令'), findsOneWidget);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(writes.last, contains('-t 30 '));
      expect(find.byTooltip('已复制'), findsNothing);
      expect(find.text('复制失败，请重试。'), findsOneWidget);
    },
  );

  testWidgets(
    'rapid history changes show the latest result once and leave the list anchored',
    (t) async {
      await openHistory(t, size: _wide);
      final before = t.getRect(row(0));
      await t.tap(row(1));
      await t.pump();
      await t.pump(_step);
      final details = find.byType(Measurement);
      final opacity = find
          .ancestor(of: details, matching: find.byType(Opacity))
          .first;
      expect(t.widget<Opacity>(opacity).opacity, inExclusiveRange(0, 1));
      await t.tap(row(2));
      await t.pumpAndSettle();
      expect(t.widget<Measurement>(details).snapshot.id, '2');
      expect(t.widget<Opacity>(opacity).opacity, 1);
      expect(t.getRect(row(0)), before);
      await t.tap(row(2));
      await t.pump();
      expect(t.widget<Opacity>(opacity).opacity, 1);
    },
  );
}
