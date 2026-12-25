import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/features/client.dart';
import 'package:iperf_gui/shell.dart';

import 'client_test.dart' show Replay, loadFonts, target;

final _panel = find.byType(ConfigPanel);
Finder _inside(Finder finder) => find.descendant(of: _panel, matching: finder);
final _direction = _inside(find.byType(SegmentedButton<TestDirection>));
final _duration = _inside(find.byType(SegmentedButton<int>));

Future<ProviderContainer> _show(
  WidgetTester tester, {
  double width = 1264 / 3.5,
  double scale = 1.15,
  int seconds = 10,
  AppLanguage language = AppLanguage.en,
  bool running = false,
}) async {
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  final draft = Config(target: target, seconds: seconds);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        engineProvider.overrideWithValue(Replay()),
        currentProvider.overrideWithValue(
          Snapshot(stage: running ? Stage.running : Stage.idle, config: draft),
        ),
        initialPrefs.overrideWithValue(
          Preferences(draft: draft, language: language),
        ),
      ],
      child: const IperfApp(),
    ),
  );
  await tester.pump();
  return ProviderScope.containerOf(tester.element(find.byType(Shell)));
}

// Check the actual glyph layout. maxLines: 1 alone can still clip the last letter.
void _expectUnbroken(WidgetTester tester, String label) {
  final finder = _inside(find.text(label));
  expect(finder, findsOneWidget);
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: finder, matching: find.byType(RichText)),
  );
  final boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: label.length),
  );
  // Digits and CJK glyphs use different fonts. Their boxes must share a line, even if their ascents differ.
  expect(boxes, isNotEmpty);
  final middle = (boxes.first.top + boxes.first.bottom) / 2;
  expect(
    boxes.every((b) => b.top <= middle && b.bottom >= middle),
    isTrue,
    reason: label,
  );
  expect(paragraph.didExceedMaxLines, isFalse, reason: label);
  expect(
    paragraph.getMaxIntrinsicWidth(double.infinity),
    lessThanOrEqualTo(paragraph.size.width + .1),
    reason: label,
  );
}

void _expectFullRows(WidgetTester tester, Finder group, int count) {
  final bounds = tester.getRect(group);
  final rows = find.descendant(of: group, matching: find.byType(TextButton));
  expect(rows, findsNWidgets(count));
  for (var i = 0; i < count; i++) {
    final row = rows.at(i);
    expect(tester.getSize(row).width, closeTo(bounds.width, .1));
    final text = find.descendant(of: row, matching: find.byType(Text));
    expect(tester.getCenter(text).dx, closeTo(bounds.center.dx, .1));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets(
    'English direction and time segments fit phones and narrow desktop panels',
    (tester) async {
      for (final (width, scale) in [
        (320.0, 1.0),
        (320.0, 1.15),
        (1264 / 3.5, 1.15),
        (390.0, 1.0),
        (320.0, 2.0),
        (600.0, 1.3),
        (840.0, 1.0),
        (1280.0, 1.0),
      ]) {
        await _show(tester, width: width, scale: scale);
        for (final label in ['Upload', 'Download', 'Both']) {
          _expectUnbroken(tester, label);
        }
        final direction = tester.widget<SegmentedButton<TestDirection>>(
          _direction,
        );
        final duration = tester.widget<SegmentedButton<int>>(_duration);
        if (scale <= 1.15) {
          expect(direction.direction, Axis.horizontal);
          expect(duration.direction, Axis.horizontal);
        }
        expect(duration.segments.map((s) => s.value), [10, 30, 60]);
        expect(duration.selected, {10});
        for (final n in [10, 30, 60]) {
          _expectUnbroken(tester, '$n s');
        }
        if (width == 1280) {
          expect(find.text('TCP · Upload · 1 stream · 10 s'), findsOneWidget);
        }
        expect(tester.takeException(), isNull, reason: '$width / $scale');
      }
    },
  );

  testWidgets(
    'large text keeps vertical segments centered and fully tappable',
    (tester) async {
      final scope = await _show(tester, width: 320, scale: 2, seconds: 17);
      for (final (group, count) in [(_direction, 3), (_duration, 4)]) {
        await tester.ensureVisible(group);
        await tester.pumpAndSettle();
        _expectFullRows(tester, group, count);
        final rect = tester.getRect(group);
        await tester.tapAt(
          Offset(rect.right - 12, rect.top + rect.height * 1.5 / count),
        );
        await tester.pumpAndSettle();
      }
      expect(scope.read(prefsProvider).draft.mode, TestDirection.download);
      expect(scope.read(prefsProvider).draft.seconds, 30);
    },
  );

  testWidgets(
    'duration preserves direction, custom value and 1–60 validation',
    (tester) async {
      final scope = await _show(tester);
      expect(
        tester.widget<Text>(_inside(find.text('30 s'))).semanticsLabel,
        '30 seconds',
      );
      expect(
        tester.widget<Text>(_inside(find.text('Both'))).semanticsLabel,
        'Bidirectional',
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(_inside(find.text('Download')));
      await tap(_inside(find.text('30 s')));
      expect(scope.read(prefsProvider).draft.seconds, 30);
      await tap(find.byTooltip('Custom duration'));
      expect(find.text('Duration (s)'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '61');
      await tap(find.text('OK'));
      expect(find.text('Enter 1–60'), findsOneWidget);
      expect(scope.read(prefsProvider).draft.seconds, 30);
      await tester.enterText(find.byType(TextFormField), '17');
      await tap(find.text('OK'));
      final custom = tester.widget<SegmentedButton<int>>(_duration);
      expect(custom.selected, {17});
      expect(custom.segments.map((s) => s.value), [10, 30, 60, 17]);
      expect(custom.direction, Axis.horizontal);
      _expectUnbroken(tester, '17 s');
      await tap(find.byTooltip('Custom duration'));
      await tap(find.text('Cancel'));
      expect(scope.read(prefsProvider).draft.seconds, 17);
      await tap(_inside(find.text('60 s')));
      expect(scope.read(prefsProvider).draft.seconds, 60);
      expect(scope.read(prefsProvider).draft.mode, TestDirection.download);
      expect(_inside(find.text('17 s')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Chinese units remain localized, including a custom time at 200%',
    (tester) async {
      for (final scale in [1.0, 2.0]) {
        await _show(
          tester,
          width: 320,
          scale: scale,
          language: AppLanguage.zh,
          seconds: 17,
        );
        for (final label in [
          '上传',
          '下载',
          '双向',
          '10 秒',
          '30 秒',
          '60 秒',
          '17 秒',
        ]) {
          _expectUnbroken(tester, label);
        }
        expect(tester.widget<SegmentedButton<int>>(_duration).selected, {17});
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('desktop running state locks both groups and the edit action', (
    tester,
  ) async {
    await _show(tester, width: 1280, scale: 1, running: true);
    expect(
      tester
          .widget<SegmentedButton<TestDirection>>(_direction)
          .onSelectionChanged,
      isNull,
    );
    expect(
      tester.widget<SegmentedButton<int>>(_duration).onSelectionChanged,
      isNull,
    );
    final edit = _inside(
      find.byWidgetPredicate(
        (w) => w is IconButton && w.tooltip == 'Custom duration',
      ),
    );
    expect(tester.widget<IconButton>(edit).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
