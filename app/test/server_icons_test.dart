import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/symbols.dart';
import 'package:iperf_gui/features/server.dart';
import 'package:iperf_gui/shell.dart';

import 'client_test.dart' show Replay, loadFonts;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  for (final (size, language, scale) in [
    (const Size(814, 1219), AppLanguage.en, 1.0),
    (const Size(1219, 814), AppLanguage.zh, 1.0),
    (const Size(390, 844), AppLanguage.en, 1.0),
    (const Size(814, 1219), AppLanguage.zh, 2.0),
  ]) {
    testWidgets(
      'floating listen label paints above the border at $size $language $scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final english = language == AppLanguage.en;
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ProviderScope(
              overrides: [
                engineProvider.overrideWithValue(Replay()),
                initialPrefs.overrideWithValue(
                  Preferences(
                    language: language,
                    theme: english ? ThemeMode.dark : ThemeMode.light,
                  ),
                ),
              ],
              child: const IperfApp(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(english ? 'Server' : '服务端'));
        await tester.pumpAndSettle();

        // A clipped label still has the correct widget bounds. Inspect the ink
        // in the upper half, excluding the outline and its antialiased edge.
        final label = find.text(english ? 'Listen address' : '监听地址');
        final rect = tester.getRect(label);
        final field = tester.getRect(
          find.byType(DropdownButtonFormField<String>),
        );
        final surface =
            Theme.of(tester.element(label)).colorScheme.surface.toARGB32() &
            0xffffff;
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(key),
        );
        final count = await tester.runAsync(() async {
          final frame = await boundary.toImage();
          try {
            final data = await frame.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            var ink = 0;
            for (var y = rect.top.ceil(); y < field.top.floor() - 1; y++) {
              for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
                if (data!.getUint32((y * frame.width + x) * 4) >> 8 !=
                    surface) {
                  ink++;
                }
              }
            }
            return ink;
          } finally {
            frame.dispose();
          }
        });
        expect(count, greaterThan(12), reason: 'label $rect, field $field');
      },
    );
  }

  testWidgets(
    'server rack is visible above the label in both listening states',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final events = StreamController<ServerStatus>();
      addTearDown(events.close);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ProviderScope(
            overrides: [
              engineProvider.overrideWithValue(Replay()),
              serverProvider.overrideWith((ref) => events.stream),
              initialPrefs.overrideWithValue(
                const Preferences(language: AppLanguage.en),
              ),
            ],
            child: const IperfApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Server'));
      await tester.pumpAndSettle();

      Future<int> inkPixels(IconData symbol, String label) async {
        final icon = find.descendant(
          of: find.byType(ServerPage),
          matching: find.byIcon(symbol),
        );
        final rect = tester.getRect(icon);
        expect(rect.size, const Size.square(48));
        expect(rect.bottom, lessThan(tester.getTopLeft(find.text(label)).dy));
        final ink = tester.widget<Icon>(icon).color!.toARGB32() & 0xffffff;
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final count = await tester.runAsync(() async {
          final image = await boundary.toImage();
          try {
            final data = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            var pixels = 0;
            for (var y = rect.top.round(); y < rect.bottom.round(); y++) {
              for (var x = rect.left.round(); x < rect.right.round(); x++) {
                if (data!.getUint32((y * image.width + x) * 4) >> 8 == ink) {
                  pixels++;
                }
              }
            }
            return pixels;
          } finally {
            image.dispose();
          }
        });
        return count!;
      }

      final outline = await inkPixels(Symbols.dns_rounded, 'Not listening');
      expect(outline, greaterThan(160));
      events.add(
        ServerStatus.from({
          'status': 'listening',
          'host': '127.0.0.1',
          'port': 5201,
          'protocol': 'TCP',
          'reverse': false,
        }),
      );
      await tester.pumpAndSettle();
      final filled = await inkPixels(FilledSymbols.dns_rounded, 'Listening');
      expect(filled, greaterThan(outline * 1.25));
    },
  );
}
