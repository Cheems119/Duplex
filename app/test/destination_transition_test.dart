import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/destination_transition.dart';
import 'package:iperf_gui/design/sliding_navigation.dart';
import 'package:iperf_gui/features/client.dart';
import 'package:iperf_gui/features/history.dart';
import 'package:iperf_gui/features/server.dart';
import 'package:iperf_gui/features/settings.dart';
import 'package:iperf_gui/shell.dart';

import 'client_test.dart' show Replay, loadFonts, target;
import 'history_selection_test.dart' show openHistory, row;

const _root = ValueKey('app');
final navigation = find.byType(SlidingNavigation);
final icons = find.descendant(of: navigation, matching: find.byType(Badge));
final body = find.byType(DestinationTransition);

class _NoServer extends Replay {
  @override
  bool get supportsServer => false;
}

Future<void> open(
  WidgetTester t,
  Size size, {
  bool server = true,
  bool active = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  const config = Config(target: target);
  await t.pumpWidget(
    RepaintBoundary(
      key: _root,
      child: ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(server ? Replay() : _NoServer()),
          initialPrefs.overrideWithValue(const Preferences(draft: config)),
          if (active)
            currentProvider.overrideWithValue(
              const Snapshot(
                id: 'active',
                stage: Stage.running,
                config: config,
                samples: [Sample(0, 1, 40e6, 5000000)],
              ),
            ),
        ],
        child: const IperfApp(),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> select(WidgetTester t, int index) async {
  await t.tapAt(t.getCenter(icons.at(index)));
  await t.pump();
}

double opacity(WidgetTester t, Type page) => t
    .widget<Opacity>(
      find
          .ancestor(of: find.byType(page), matching: find.byType(Opacity))
          .first,
    )
    .opacity;

// Check what was actually painted, including whether a second pill appeared.
Future<Rect> capsule(WidgetTester t, {bool isolate = false}) async {
  final bar = t.getRect(navigation);
  final region = isolate ? Offset.zero & bar.size : bar;
  final color =
      Theme.of(
        t.element(navigation),
      ).colorScheme.secondaryContainer.toARGB32() &
      0xffffff;
  final boundary = t.renderObject<RenderRepaintBoundary>(
    isolate
        ? find
              .descendant(
                of: navigation,
                matching: find.byType(RepaintBoundary),
              )
              .first
        : find.byKey(_root),
  );
  final rect = await t.runAsync(() async {
    final frame = await boundary.toImage();
    try {
      final bytes = await frame.toByteData(format: ui.ImageByteFormat.rawRgba);
      Rect? result;
      for (var y = region.top.ceil(); y < region.bottom.floor(); y++) {
        for (var x = region.left.ceil(); x < region.right.floor(); x++) {
          if (bytes!.getUint32(4 * (y * frame.width + x)) >> 8 != color) {
            continue;
          }
          final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
          result = result?.expandToInclude(pixel) ?? pixel;
        }
      }
      return result;
    } finally {
      frame.dispose();
    }
  });
  expect(rect, isNotNull);
  final bottom = region.width > region.height;
  expect(
    rect!.width,
    bottom ? inInclusiveRange(62, 82) : inInclusiveRange(50, 58),
  );
  expect(
    rect.height,
    bottom ? inInclusiveRange(28, 34) : inInclusiveRange(30, 42),
  );
  return isolate ? rect.shift(bar.topLeft) : rect;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets('the app logo heads both rail layouts and stays off the bar', (
    t,
  ) async {
    final logo = find.descendant(
      of: navigation,
      matching: find.image(
        const AssetImage('assets/branding/iperf3-09-icon.png'),
      ),
    );
    await open(t, const Size(768, 1024));
    for (final width in [768.0, 1280.0, 1728.0]) {
      t.view.physicalSize = Size(width, 1024);
      await t.pumpAndSettle();
      expect(logo, findsOneWidget);
      expect(t.getSize(logo), const Size.square(48));
      expect(t.getBottomLeft(logo).dy, lessThan(t.getTopLeft(icons.first).dy));
    }
    t.view.physicalSize = const Size(390, 844);
    await t.pumpAndSettle();
    expect(logo, findsNothing);
    expect(t.takeException(), isNull);
  });

  for (final size in [
    const Size(390, 844),
    const Size(1280, 800),
    const Size(1728, 800),
  ]) {
    testWidgets('one capsule glides while pages fade through at $size', (
      t,
    ) async {
      await open(t, size);
      final start = t.getCenter(icons.first);
      final target = t.getCenter(icons.last);
      final frame = t.getRect(navigation);
      final top = t.getTopLeft(body);
      Iterable<String> labels() => t.semantics
          .simulatedAccessibilityTraversal()
          .map((node) => node.label);
      expect(labels(), contains('开始测速'));
      expect(((await capsule(t)).center - start).distance, lessThan(1));
      await select(t, 3);
      expect(opacity(t, Client), 1);
      expect(opacity(t, SettingsPage), 0);
      expect(find.text('开始测速').hitTestable(), findsNothing);
      expect(labels(), isNot(contains('开始测速')));
      expect(t.getTopLeft(find.byType(SettingsPage)), top);
      expect(find.byType(ServerPage, skipOffstage: false), findsNothing);
      expect(find.byType(HistoryPage, skipOffstage: false), findsNothing);
      await t.pump(const Duration(milliseconds: 50));
      expect(opacity(t, Client), closeTo(.093, .01));
      expect(opacity(t, SettingsPage), 0);
      final first = (await capsule(t)).center;
      await t.pump(const Duration(milliseconds: 50));
      final peak = await capsule(t);
      final mid = peak.center;
      expect(peak.width, closeTo(size.width < 600 ? 80 : 52.5, 2));
      expect(peak.height, closeTo(size.width < 600 ? 30 : 40, 2));
      expect(
        (mid - Offset.lerp(start, target, 11 / 27)!).distance,
        lessThan(1.5),
      );
      expect((first - start).distance, greaterThan(8));
      expect((mid - start).distance, greaterThan((first - start).distance));
      expect((mid - start).distance, lessThan((target - start).distance));
      expect(opacity(t, SettingsPage), closeTo(.597, .015));
      expect(t.getTopLeft(find.byType(SettingsPage)), top);
      expect(t.getRect(navigation), frame);
      await t.pump(const Duration(milliseconds: 80));
      expect(find.byType(Client), findsNothing);
      expect(opacity(t, SettingsPage), 1);
      expect(t.getTopLeft(find.byType(SettingsPage)), top);
      await t.pump(const Duration(milliseconds: 120));
      expect(((await capsule(t)).center - target).distance, lessThan(1));
    });
  }

  testWidgets(
    'fast taps keep one exit, retarget without jumping, and never queue',
    (t) async {
      await open(t, const Size(390, 844));
      await select(t, 1);
      await t.pump(const Duration(milliseconds: 35));
      final before = await capsule(t);
      await select(t, 2);
      expect(find.byType(ServerPage), findsNothing);
      expect(opacity(t, HistoryPage), 0);
      expect(await capsule(t), before);
      await t.pump(const Duration(milliseconds: 70));
      final alpha = opacity(t, HistoryPage);
      expect(alpha, greaterThan(.4));
      await select(t, 2);
      expect(opacity(t, HistoryPage), alpha);
      await select(t, 3);
      await t.pump(const Duration(milliseconds: 40));
      final turn = await capsule(t);
      await select(t, 0);
      expect(await capsule(t), turn);
      await t.pumpAndSettle();
      expect(opacity(t, Client), 1);
      expect(find.byType(HistoryPage), findsNothing);
      expect(find.byType(SettingsPage), findsNothing);
      expect(
        ((await capsule(t)).center - t.getCenter(icons.first)).distance,
        lessThan(1),
      );
      expect(t.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'reversing during fade and returning to an active test keeps controls usable',
    (t) async {
      await open(t, const Size(390, 844), active: true);
      await select(t, 3);
      await t.pump(const Duration(milliseconds: 40));
      final fading = opacity(t, Client);
      expect(find.text('返回当前测速').hitTestable(), findsOneWidget);
      await t.tap(find.text('返回当前测速'));
      await t.pump();
      expect(opacity(t, Client), closeTo(fading, .01));
      expect(find.text('停止测速').hitTestable(), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.text('40.00'), findsOneWidget);
      expect(find.text('返回当前测速'), findsNothing);
      expect(find.byType(Client), findsOneWidget);
    },
  );

  testWidgets(
    'reduced motion and backgrounding snap to the latest destination',
    (t) async {
      await open(t, const Size(390, 844), server: false);
      expect(icons, findsNWidgets(3));
      await select(t, 2);
      await t.pump(const Duration(milliseconds: 50));
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pump();
      expect(opacity(t, SettingsPage), 1);
      expect(find.byType(Client), findsNothing);
      expect(
        ((await capsule(t)).center - t.getCenter(icons.last)).distance,
        lessThan(1),
      );
      await select(t, 1);
      expect(opacity(t, HistoryPage), 1);
      expect(
        ((await capsule(t)).center - t.getCenter(icons.at(1))).distance,
        lessThan(1),
      );
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await t.pumpAndSettle();
      await select(t, 0);
      await t.pump(const Duration(milliseconds: 45));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(opacity(t, Client), 1);
      expect(
        ((await capsule(t)).center - t.getCenter(icons.first)).distance,
        lessThan(1),
      );
    },
  );

  testWidgets('a fading multiselect page releases Back immediately', (t) async {
    final records = await openHistory(t);
    await t.longPress(row(0));
    await t.pumpAndSettle();
    final route = ModalRoute.of(t.element(find.byType(HistoryPage)))!;
    expect(route.popDisposition, RoutePopDisposition.doNotPop);
    await select(t, 3);
    expect(find.byType(HistoryPage), findsOneWidget);
    expect(route.popDisposition, RoutePopDisposition.bubble);
    await t.pump(const Duration(milliseconds: 40));
    await select(t, 2);
    expect(route.popDisposition, RoutePopDisposition.doNotPop);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(Checkbox), findsNothing);
    expect(records.deletes, isEmpty);
  });

  testWidgets('safe-area insets and RTL map to the current icon centers', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(420, 800);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    final destinations = [
      for (final label in ['One', 'Two', 'Three', 'Four'])
        (
          label: label,
          outline: Icons.star_border,
          filled: const Icon(Icons.star),
          badge: false,
          body: const SizedBox(),
        ),
    ];
    var index = 0;
    await t.pumpWidget(
      RepaintBoundary(
        key: _root,
        child: MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              bottomNavigationBar: MediaQuery(
                data: const MediaQueryData(
                  padding: EdgeInsets.fromLTRB(32, 0, 8, 18),
                ),
                child: StatefulBuilder(
                  builder: (context, setState) => SlidingNavigation(
                    rail: false,
                    expanded: false,
                    selectedIndex: index,
                    destinations: destinations,
                    onSelect: (i) => setState(() => index = i),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final start = t.getCenter(icons.first);
    final end = t.getCenter(icons.last);
    expect(start.dx, greaterThan(end.dx));
    expect(((await capsule(t)).center - start).distance, lessThan(1));
    await select(t, 3);
    await t.pump(const Duration(milliseconds: 100));
    expect(
      ((await capsule(t)).center - Offset.lerp(start, end, 11 / 27)!).distance,
      lessThan(1.5),
    );
    await t.pump(const Duration(milliseconds: 200));
    expect(((await capsule(t)).center - end).distance, lessThan(1));
  });

  testWidgets('text fields retain unsaved input and release focus offstage', (
    t,
  ) async {
    Future<void> show(int index) => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DestinationTransition(
            index: index,
            pages: const [TextField(), SizedBox()],
          ),
        ),
      ),
    );
    await show(0);
    await t.enterText(find.byType(TextField), 'target.local');
    final field = t.widget<EditableText>(find.byType(EditableText));
    await show(1);
    await t.pumpAndSettle();
    expect(field.focusNode.hasFocus, false);
    expect(find.text('target.local'), findsNothing);
    await show(0);
    await t.pumpAndSettle();
    expect(find.text('target.local'), findsOneWidget);
  });

  testWidgets('short rail follows scroll, then realigns on layout change', (
    t,
  ) async {
    await open(t, const Size(900, 340));
    await t.drag(icons.at(1), const Offset(0, -180));
    await t.pumpAndSettle();
    await select(t, 3);
    await t.pumpAndSettle();
    expect(
      ((await capsule(t)).center - t.getCenter(icons.last)).distance,
      lessThan(1),
    );
    t.view.physicalSize = const Size(390, 844);
    await t.pump();
    expect(
      ((await capsule(t)).center - t.getCenter(icons.last)).distance,
      lessThan(1),
    );
    expect(opacity(t, SettingsPage), 1);
  });

  testWidgets(
    'the adjacent peak is centered on the icon line in both directions',
    (t) async {
      await open(t, const Size(320, 760));
      final scope = ProviderScope.containerOf(
        t.element(navigation),
        listen: false,
      );
      final prefs = scope.read(prefsProvider);
      await scope
          .read(prefsProvider.notifier)
          .update(prefs.copy(theme: ThemeMode.dark, language: AppLanguage.en));
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      final label = find.descendant(
        of: navigation,
        matching: find.text('Server'),
      );
      final position = t.getCenter(label);
      for (final (from, to) in [(0, 1), (1, 0)]) {
        final start = t.getCenter(icons.at(from));
        final end = t.getCenter(icons.at(to));
        await select(t, to);
        final resting = await capsule(t);
        expect(resting.width, closeTo(64, 2));
        expect(resting.height, closeTo(32, 2));
        await t.pump(const Duration(milliseconds: 80));
        // At this width the icon and press overlay cover the edge of the
        // adjacent pill. Check its own painted layer as well as the composite.
        final peak = await capsule(t, isolate: true);
        expect(((await capsule(t)).center - peak.center).distance, lessThan(2));
        expect(
          (peak.center - Offset.lerp(start, end, 11 / 27)!).distance,
          lessThan(1.5),
        );
        expect(peak.width, closeTo(80, 2));
        expect(peak.height, closeTo(30, 2));
        expect((t.getCenter(label) - position).distance, lessThan(.6));
        await t.pump(const Duration(milliseconds: 160));
        final arrived = await capsule(t);
        expect((arrived.center - end).distance, lessThan(1));
        expect(arrived.width, closeTo(64, 2));
        expect(arrived.height, closeTo(32, 2));
        expect(t.getCenter(icons.at(to)), end);
      }
    },
  );

  testWidgets('0 → 3 → 1 → 2 preserves dimensions on both interruptions', (
    t,
  ) async {
    await open(t, const Size(390, 844));
    final scope = ProviderScope.containerOf(
      t.element(navigation),
      listen: false,
    );
    await select(t, 3);
    await t.pump(const Duration(milliseconds: 110));
    final forward = await capsule(t);
    expect(scope.read(pageProvider), 3);
    expect(forward.center.dx, greaterThan(t.getCenter(icons.at(1)).dx));
    await select(t, 1);
    expect(await capsule(t), forward);
    await t.pump(const Duration(milliseconds: 75));
    final reverse = await capsule(t);
    expect(reverse.center.dx, lessThan(forward.center.dx));
    await select(t, 2);
    expect(await capsule(t), reverse);
    expect(scope.read(pageProvider), 2);
    await t.pump(const Duration(milliseconds: 100));
    await select(t, 2);
    await t.pump(const Duration(milliseconds: 140));
    expect(
      ((await capsule(t)).center - t.getCenter(icons.at(2))).distance,
      lessThan(1),
    );
    expect(opacity(t, HistoryPage), 1);
    expect(find.byType(ServerPage), findsNothing);
    expect(find.byType(SettingsPage), findsNothing);
  });

  testWidgets(
    'history retains scroll, selection and its list across a full round trip',
    (t) async {
      final engine = await openHistory(t, count: 30);
      await t.drag(row(3), const Offset(0, -260));
      await t.pumpAndSettle();
      await t.longPress(row(5));
      await t.pumpAndSettle();
      final center = t.getCenter(row(5));
      final reads = engine.reads.length;
      await select(t, 3);
      await t.pumpAndSettle();
      expect(find.byType(HistoryPage), findsNothing);
      await select(t, 0);
      await t.pumpAndSettle();
      expect(engine.reads.length, reads);
      expect(find.byType(HistoryPage, skipOffstage: false), findsOneWidget);
      await select(t, 2);
      await t.pumpAndSettle();
      expect(t.getCenter(row(5)), center);
      expect(engine.reads.length, greaterThan(reads));
      expect(find.byType(Checkbox), findsWidgets);
    },
  );

  testWidgets('keyboard activation targets one tab and preserves its focus', (
    t,
  ) async {
    await open(t, const Size(390, 844));
    final focus = Focus.of(t.element(icons.last));
    focus.requestFocus();
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(
      t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
    await t.pumpAndSettle();
    expect(focus.hasFocus, true);
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(HistoryPage, skipOffstage: false), findsNothing);
  });
}
