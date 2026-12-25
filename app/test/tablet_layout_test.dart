import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/result.dart';
import 'package:iperf_gui/features/client.dart';
import 'package:iperf_gui/shell.dart';

import 'client_test.dart' show loadFonts, target;
import 'destination_transition_test.dart' show open;

const _portrait = Size(814, 1219);
final _form = find.byType(ConfigPanel);
final _path = find.byType(PathPreview);
final _button = find.byType(PrimaryAction);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets(
    'tablet preview follows choices and survives rotating with options open',
    (t) async {
      await open(t, _portrait);
      final button = t.getRect(_button);
      void checkStack() {
        final preview = t.getRect(_path);
        expect(preview.top, greaterThan(t.getRect(_form).bottom));
        expect(preview.bottom, lessThan(button.top));
        expect(preview.center.dx, closeTo(button.center.dx, .1));
        expect(t.getRect(_button), button);
      }

      checkStack();
      for (final label in ['下载', '30 秒', '高级参数']) {
        await t.tap(find.descendant(of: _form, matching: find.text(label)));
        await t.pumpAndSettle();
      }
      checkStack();
      final config = t.widget<PathPreview>(_path).config;
      expect(config.mode, TestDirection.download);
      expect(config.seconds, 30);
      expect(config.target, target);
      t.view.physicalSize = _portrait.flipped;
      await t.pumpAndSettle();
      expect(t.getRect(_path).left, greaterThan(t.getRect(_form).right));
      expect(find.text('编辑高级参数'), findsOneWidget);
      t.view.physicalSize = _portrait;
      await t.pumpAndSettle();
      checkStack();
      expect(t.widget<PathPreview>(_path).config, same(config));
      expect(find.text('编辑高级参数'), findsOneWidget);
    },
  );

  testWidgets(
    'empty tablet preview scrolls with the form and keeps the action fixed',
    (t) async {
      await open(t, const Size(600, 860));
      final scope = ProviderScope.containerOf(t.element(find.byType(Shell)));
      await scope.read(prefsProvider.notifier).update(const Preferences());
      await t.pumpAndSettle();
      final button = t.getRect(_button);
      final top = t.getRect(_form).top;
      await t.drag(_form, const Offset(0, -400));
      await t.pumpAndSettle();
      expect(t.getRect(_form).top, lessThan(top));
      expect(find.text('添加第一台设备').hitTestable(), findsOneWidget);
      expect(t.getRect(_button), button);
      expect(t.getRect(_path).bottom, lessThan(button.top));
      expect(
        find.descendant(of: _button, matching: find.text('添加目标')).hitTestable(),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'portrait tablets stack even above 840 dp, phones keep the original form',
    (t) async {
      await open(t, const Size(1024, 1536));
      expect(t.getRect(_path).top, greaterThan(t.getRect(_form).bottom));
      for (final size in [
        const Size(599, 980),
        const Size(390, 844),
        const Size(814, 600),
      ]) {
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        expect(_path, findsNothing);
        expect(find.text('开始测速').hitTestable(), findsOneWidget);
      }
    },
  );

  testWidgets('running replaces the portrait preview and keeps Stop visible', (
    t,
  ) async {
    await open(t, _portrait, active: true);
    expect(_path, findsNothing);
    expect(_form, findsNothing);
    expect(find.byType(Measurement), findsOneWidget);
    expect(find.text('停止测速').hitTestable(), findsOneWidget);
    t.view.physicalSize = _portrait.flipped;
    await t.pumpAndSettle();
    expect(_form, findsOneWidget);
    expect(_path, findsNothing);
    expect(find.text('停止测速').hitTestable(), findsOneWidget);
  });
}
