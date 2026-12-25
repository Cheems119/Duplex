import 'dart:async';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/shell.dart';
import 'client_test.dart' show Replay, loadFonts;

class Records extends Replay {
  Records(int count) : items = List.generate(count, record);

  final List<Snapshot> items;
  final reads = <int>[];
  final deletes = <String>[];
  String? failId;
  int? failPage;
  Completer<void>? pending;

  static Snapshot record(int i) => Snapshot(
    id: '$i',
    time: DateTime(
      2026,
      12,
      23,
      13,
      25,
    ).subtract(Duration(minutes: i * 5)).millisecondsSinceEpoch,
    config: Config(
      target: Target('Router ${i + 1}', '192.168.1.${i + 1}', 5201),
    ),
    stage: Stage.completed,
    received: 936e6 - i * 1e6,
    samples: const [Sample(0, 1, 936e6, 117000000)],
  );

  @override
  Future<List<Snapshot>> listHistory(int offset) async {
    reads.add(offset);
    if (offset == failPage) throw StateError('unreadable');
    return items.skip(offset).take(20).toList();
  }

  @override
  Future<Snapshot> result(String id) async =>
      items.firstWhere((s) => s.id == id);

  @override
  Future<void> deleteResult(String id) async {
    deletes.add(id);
    await pending?.future;
    if (id == failId) throw StateError('locked');
    items.removeWhere((s) => s.id == id);
  }
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder row(int index) => find.byKey(ValueKey('$index'));

Future<Records> openHistory(
  WidgetTester t, {
  int count = 4,
  Size size = const Size(390, 844),
  AppLanguage language = AppLanguage.zh,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final engine = Records(count);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        engineProvider.overrideWithValue(engine),
        initialPrefs.overrideWithValue(Preferences(language: language)),
      ],
      child: const IperfApp(),
    ),
  );
  await t.pumpAndSettle();
  await tap(t, find.text(language == AppLanguage.zh ? '历史' : 'History'));
  return engine;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets(
    'long press moves rows, confirms exactly the checked IDs and preserves normal details',
    (t) async {
      final engine = await openHistory(t);
      final title = find.text('Router 1 · TCP · 上传');
      final x = t.getTopLeft(title).dx;
      await t.longPress(row(0));
      await t.pump();
      expect(find.text('已选择 1 项'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 55));
      expect(t.getTopLeft(title).dx, inExclusiveRange(x, x + 44));
      await t.pumpAndSettle();
      expect(t.getTopLeft(title).dx, closeTo(x + 44, .01));
      expect(t.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);
      await tap(t, row(2));
      expect(find.text('已选择 2 项'), findsOneWidget);
      expect(find.text('测速详情'), findsNothing);
      await tap(t, find.byTooltip('删除'));
      expect(find.text('删除 2 条记录？'), findsOneWidget);
      await tap(t, find.text('取消'));
      expect(engine.deletes, isEmpty);
      expect(find.text('已选择 2 项'), findsOneWidget);
      await tap(t, find.byTooltip('删除'));
      await tap(t, find.text('删除'));
      expect(engine.deletes, ['0', '2']);
      expect(find.byType(Checkbox), findsNothing);
      expect(row(0), findsNothing);
      await tap(t, row(1));
      expect(find.text('测速详情'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.longPress(row(1));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(Checkbox), findsNothing);
      expect(row(1), findsOneWidget);
    },
  );

  testWidgets('Windows right-click, details, keyboard, and all pages', (
    t,
  ) async {
    final engine = await openHistory(
      t,
      count: 43,
      size: const Size(1280, 800),
      language: AppLanguage.en,
    );
    expect(engine.reads, [0]);
    await t.tap(
      row(1),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await t.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.text('Reuse settings'), findsOneWidget);
    expect(find.textContaining('192.168.1.2:'), findsOneWidget);
    expect(find.text('Delete'), findsNothing);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.text('43 selected'), findsOneWidget);
    expect(engine.reads, containsAll([20, 40]));
    await tap(t, find.text('Deselect all'));
    expect(find.text('0 selected'), findsOneWidget);
    await tap(t, find.text('Select all'));
    await tap(t, find.byType(Checkbox).first);
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await t.pumpAndSettle();
    expect(find.text('Delete 42 records?'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('42 selected'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(Checkbox), findsNothing);
    expect(engine.deletes, isEmpty);
    await t.drag(find.byType(ListView).last, const Offset(0, -600));
    await t.pumpAndSettle();
    expect(find.text('Delete'), findsOneWidget);
  });

  testWidgets('reduced motion, large text, and narrow English toolbar', (
    t,
  ) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final engine = await openHistory(
      t,
      count: 1,
      size: const Size(320, 740),
      language: AppLanguage.en,
    );
    final title = find.text('Router 1 · TCP · Upload');
    final x = t.getTopLeft(title).dx;
    await t.longPress(row(0));
    await t.pump();
    expect(t.getTopLeft(title).dx, closeTo(x + 44, .01));
    expect(find.text('Deselect all'), findsOneWidget);
    await tap(t, find.byTooltip('Delete'));
    expect(find.text('Delete 1 record?'), findsOneWidget);
    await tap(t, find.text('Cancel'));
    await tap(t, find.byTooltip('Cancel'));
    expect(engine.deletes, isEmpty);
    expect(find.byType(Checkbox), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('selection survives loading the next page and scrolling back', (
    t,
  ) async {
    final engine = await openHistory(t, count: 25);
    await t.longPress(row(0));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('加载更多'), 400);
    await tap(t, find.text('加载更多'));
    await t.scrollUntilVisible(row(22), 250);
    await tap(t, row(22));
    expect(find.text('已选择 2 项'), findsOneWidget);
    await tap(t, find.byTooltip('删除'));
    await tap(t, find.text('删除'));
    expect(engine.deletes, ['0', '22']);
    expect(engine.items.length, 23);
  });

  testWidgets('clear snapshots all pages and never deletes a later result', (
    t,
  ) async {
    final engine = await openHistory(t, count: 100);
    await tap(t, find.byTooltip('更多选项'));
    await tap(t, find.text('清空历史'));
    expect(find.textContaining('全部 100 条记录'), findsOneWidget);
    await tap(t, find.text('取消'));
    expect(engine.deletes, isEmpty);
    await tap(t, find.byTooltip('更多选项'));
    await tap(t, find.text('清空历史'));
    engine.items.insert(0, Records.record(100));
    await tap(t, find.text('清空历史'));
    expect(engine.deletes.toSet(), {for (var i = 0; i < 100; i++) '$i'});
    expect(engine.items.single.id, '100');
    expect(row(100), findsOneWidget);
  });

  testWidgets(
    'failed deletions stay checked, busy dialog prevents duplicate deletes',
    (t) async {
      final engine = await openHistory(t, count: 3);
      engine.failId = '1';
      engine.pending = Completer<void>();
      await tap(t, find.byTooltip('更多选项'));
      await tap(t, find.text('选择记录'));
      expect(find.text('已选择 0 项'), findsOneWidget);
      await tap(t, find.text('全选'));
      await tap(t, find.byTooltip('删除'));
      await tap(t, find.text('删除'));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('正在删除…'), findsOneWidget);
      expect(engine.deletes, ['0']);
      engine.pending!.complete();
      await t.pumpAndSettle();
      expect(engine.deletes, ['0', '1', '2']);
      expect(find.text('已选择 1 项'), findsOneWidget);
      expect(find.textContaining('1 条记录未能删除'), findsOneWidget);
      expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      engine.failId = null;
      await tap(t, find.byTooltip('删除'));
      await tap(t, find.text('删除'));
      expect(engine.deletes, ['0', '1', '2', '1']);
      expect(find.text('完成首次测速后，可在这里查看记录。'), findsOneWidget);
    },
  );

  testWidgets('a page read failure never clears a partial list', (t) async {
    final engine = await openHistory(t, count: 21);
    engine.failPage = 20;
    await tap(t, find.byTooltip('更多选项'));
    await tap(t, find.text('清空历史'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('无法读取历史记录'), findsOneWidget);
    expect(engine.deletes, isEmpty);
    expect(row(0), findsOneWidget);
  });

  testWidgets(
    'rapid reversal and reduced motion settle on the latest selection',
    (t) async {
      final engine = await openHistory(t);
      final title = find.text('Router 1 · TCP · 上传');
      final x = t.getTopLeft(title).dx;
      await t.longPress(row(0));
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      final middle = t.getTopLeft(title).dx;
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(t.getTopLeft(title).dx, closeTo(middle, .01));
      await t.pump(const Duration(milliseconds: 40));
      await t.tap(
        row(1),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await t.pump();
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pump();
      expect(t.getTopLeft(title).dx, closeTo(x + 44, .01));
      expect(t.widget<Checkbox>(find.byType(Checkbox).at(1)).value, isTrue);
      expect(find.text('已选择 1 项'), findsOneWidget);
      expect(engine.deletes, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Ctrl+A from the history page selects every record', (t) async {
    await openHistory(t, size: const Size(1280, 800));
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.text('已选择 4 项'), findsOneWidget);
    await tap(t, find.text('取消全选'));
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
