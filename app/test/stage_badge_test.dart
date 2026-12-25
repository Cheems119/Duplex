import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/shell.dart';
import 'package:iperf_gui/design/stage_badge.dart';
import 'package:iperf_gui/design/theme.dart';
import 'package:iperf_gui/l10n/strings.dart';

import 'client_test.dart' show Replay, loadFonts, target;

final badge = find.byType(StageBadge);
Finder inside(Type type) =>
    find.descendant(of: badge, matching: find.byType(type));
double alpha(WidgetTester tester) =>
    tester.widget<Opacity>(inside(Opacity)).opacity;
Color light(WidgetTester tester) =>
    tester.widget<Text>(inside(Text)).style!.color!;
Rect pill(WidgetTester tester) => tester.getRect(badge);
const _header = ValueKey('header');

// Check the rendered pixels. A missing glyph can still occupy a 16 dp box.
Future<void> checkLamp(WidgetTester tester, Stage stage) async {
  final header = find.byKey(_header);
  final boundary = tester.renderObject<RenderRepaintBoundary>(header);
  final origin =
      tester.getTopLeft(inside(CustomPaint)) - tester.getTopLeft(header);
  final foreground = light(tester);
  final box = tester.widget<DecoratedBox>(inside(DecoratedBox));
  final background = (box.decoration as ShapeDecoration).color!;
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 3));
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  final width = image!.width;
  image.dispose();
  Color pixel(int x, int y) {
    final offset =
        4 *
        (((origin.dy * 3).round() + y * 2) * width +
            (origin.dx * 3).round() +
            x * 2);
    return Color.fromARGB(
      255,
      bytes!.getUint8(offset),
      bytes.getUint8(offset + 1),
      bytes.getUint8(offset + 2),
    );
  }

  expect(pixel(5, 12), foreground, reason: 'Missing lamp for $stage');
  expect(pixel(1, 1), background);
  switch (stage) {
    case Stage.completed:
      expect(pixel(10, 15), background);
      expect(pixel(15, 10), background);
      expect(pixel(12, 10), foreground);
    case Stage.failed:
      expect(pixel(12, 9), background);
      expect(pixel(12, 17), background);
      expect(pixel(12, 15), foreground);
    case Stage.cancelled || Stage.interrupted:
      expect(pixel(9, 9), background);
      expect(pixel(14, 14), background);
    default:
      expect(pixel(12, 12), foreground);
  }
}

Future<void> show(
  WidgetTester tester,
  Stage stage, {
  String language = 'en',
  double scale = 1,
  bool reduce = false,
  bool enabled = true,
  Brightness brightness = Brightness.light,
  bool contrast = false,
  bool history = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(brightness, contrast: contrast),
      locale: Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 288,
            child: MediaQuery(
              data: MediaQueryData(
                textScaler: TextScaler.linear(scale),
                disableAnimations: reduce,
              ),
              child: TickerMode(
                enabled: enabled,
                child: RepaintBoundary(
                  key: _header,
                  child: history ? StageBadge(stage) : TestHeader(stage),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets('lamp and status marks remain visible across live transitions', (
    tester,
  ) async {
    for (final stage in Stage.values) {
      await show(tester, stage);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      await checkLamp(tester, stage);
    }
  });

  testWidgets('completed test and history share the approved green palette', (
    tester,
  ) async {
    const pale = Color(0xffbcf0b4);
    const deep = Color(0xff245024);
    for (final brightness in Brightness.values) {
      for (final contrast in [false, true]) {
        for (final history in [false, true]) {
          await show(
            tester,
            Stage.completed,
            brightness: brightness,
            contrast: contrast,
            history: history,
          );
          await tester.pumpAndSettle();
          final box = tester.widget<DecoratedBox>(inside(DecoratedBox));
          final fill = (box.decoration as ShapeDecoration).color!;
          final ink = light(tester);
          await checkLamp(tester, Stage.completed);
          if (!contrast) {
            expect(fill, brightness == Brightness.light ? pale : deep);
            expect(ink, brightness == Brightness.light ? deep : pale);
          }
          final lum = [ink.computeLuminance(), fill.computeLuminance()]..sort();
          expect(
            (lum.last + .05) / (lum.first + .05),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    }
  });

  testWidgets(
    'Idle folds into a circle before the lamp changes and Connecting opens',
    (tester) async {
      await show(tester, Stage.idle);
      final start = pill(tester);
      final original = light(tester);
      final lamp = tester.getCenter(inside(CustomPaint));
      final title = tester.getRect(find.text('Test'));

      await show(tester, Stage.starting);
      expect(find.bySemanticsLabel('Connecting'), findsOneWidget);
      expect(find.bySemanticsLabel('Idle'), findsNothing);
      await tester.pump(const Duration(milliseconds: 50));
      final halfway = pill(tester);
      expect(halfway.left, greaterThan(start.left));
      expect(halfway.width, greaterThan(start.height));
      expect(halfway.right, closeTo(start.right, .01));
      expect(tester.getCenter(inside(CustomPaint)).dx, greaterThan(lamp.dx));
      expect(light(tester), original);
      expect(alpha(tester), closeTo(.187, .015));
      expect(find.text('Idle'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 80));
      final circle = pill(tester);
      expect(circle.width, closeTo(circle.height, .01));
      expect(circle.right, closeTo(start.right, .01));
      expect(tester.getCenter(inside(CustomPaint)), circle.center);
      await checkLamp(tester, Stage.starting);
      expect(alpha(tester), 0);
      expect(light(tester), original);
      await tester.pump(const Duration(milliseconds: 40));
      expect(pill(tester), circle);
      final tint = light(tester);
      expect(tint, isNot(original));

      await tester.pump(const Duration(milliseconds: 140));
      expect(pill(tester).left, lessThan(circle.left));
      expect(alpha(tester), inExclusiveRange(0, 1));
      expect(find.text('Idle'), findsNothing);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      expect(light(tester), isNot(tint));
      expect(find.text('Connecting'), findsOneWidget);
      expect(alpha(tester), 1);
      expect(pill(tester).width, greaterThan(start.width));
      expect(pill(tester).right, closeTo(start.right, .01));
      expect(tester.getRect(find.text('Test')), title);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets('a newer stage wins during closing, tinting and expansion', (
    tester,
  ) async {
    await show(tester, Stage.idle);
    await show(tester, Stage.starting);
    await tester.pump(const Duration(milliseconds: 40));
    await show(tester, Stage.running);
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.text('Connecting'), findsNothing);
    expect(find.text('Testing'), findsOneWidget);
    expect(alpha(tester), 0);
    await tester.pump(const Duration(milliseconds: 30));
    final before = light(tester);
    await show(tester, Stage.finishing);
    expect(light(tester), before);
    expect(find.bySemanticsLabel('Finalizing'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));
    final width = pill(tester).width;
    await show(tester, Stage.completed);
    expect(pill(tester).width, closeTo(width, .01));
    await tester.pumpAndSettle(const Duration(milliseconds: 16));
    expect(find.text('Completed'), findsOneWidget);
    expect(light(tester), const Color(0xff245024));
    expect(alpha(tester), 1);
    await show(tester, Stage.completed);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'failure and reduced motion cancel the current transition immediately',
    (tester) async {
      await show(tester, Stage.starting);
      await show(tester, Stage.running);
      await tester.pump(const Duration(milliseconds: 60));
      await show(tester, Stage.failed);
      expect(find.text('Failed'), findsOneWidget);
      expect(alpha(tester), 1);
      await show(tester, Stage.starting);
      await tester.pump(const Duration(milliseconds: 50));
      await show(tester, Stage.starting, reduce: true);
      expect(find.text('Connecting'), findsOneWidget);
      expect(alpha(tester), 1);
      await show(tester, Stage.running, reduce: true);
      expect(find.text('Testing'), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
      await show(tester, Stage.cancelling);
      await tester.pump(const Duration(milliseconds: 40));
      await show(tester, Stage.cancelled, enabled: false);
      await show(tester, Stage.cancelled);
      expect(find.text('Canceled'), findsOneWidget);
      expect(alpha(tester), 1);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets('backgrounding ends the old animation without replay', (
    tester,
  ) async {
    await show(tester, Stage.idle);
    await show(tester, Stage.starting);
    await tester.pump(const Duration(milliseconds: 60));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    try {
      await show(tester, Stage.running);
    } finally {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await tester.pump();
    expect(alpha(tester), 1);
    expect(find.text('Testing'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'short window keeps the live badge when the scroll view changes',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(740, 380);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const draft = Config(target: target);
      final timeline = StateProvider<Snapshot>(
        (_) => const Snapshot(config: draft),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            engineProvider.overrideWithValue(Replay()),
            currentProvider.overrideWith((ref) => ref.watch(timeline)),
            initialPrefs.overrideWithValue(const Preferences(draft: draft)),
          ],
          child: const IperfApp(),
        ),
      );
      await tester.pumpAndSettle();
      final start = pill(tester);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(Shell)),
      );
      scope.read(timeline.notifier).state = const Snapshot(
        id: 'short',
        stage: Stage.starting,
        config: draft,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 135));
      expect(pill(tester).right, closeTo(start.right, .01));
      expect(pill(tester).width, closeTo(start.height, .01));
      expect(alpha(tester), 0);
      await tester.pump(const Duration(milliseconds: 550));
      expect(alpha(tester), 1);
      expect(find.text('连接中'), findsOneWidget);
    },
  );

  for (final language in ['zh', 'en']) {
    testWidgets(
      '$language 200% keeps the anchor and a centered circle at phone width',
      (tester) async {
        await show(tester, Stage.idle, language: language, scale: 2);
        final header = tester.getRect(find.byType(TestHeader));
        await show(tester, Stage.starting, language: language, scale: 2);
        for (var i = 1; i <= 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          final pending = pill(tester);
          expect(pending.right, closeTo(288, .01));
          expect(tester.getRect(find.byType(TestHeader)), header);
          if (i == 9) {
            expect(pending.width, closeTo(pending.height, .01));
            expect(tester.getCenter(inside(CustomPaint)), pending.center);
          }
        }
        expect(
          find.text(language == 'zh' ? '连接中' : 'Connecting'),
          findsOneWidget,
        );
        expect(alpha(tester), 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
