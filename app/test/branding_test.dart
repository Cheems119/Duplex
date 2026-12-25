import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/local_engine.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/shell.dart';

void main() {
  test(
    'Windows keeps existing profiles and uses Duplex for new ones',
    () async {
      final root = await Directory.systemTemp.createTemp('duplex-profile-');
      final current = Directory.fromUri(root.uri.resolve('Duplex/'));
      final previous = Directory.fromUri(root.uri.resolve('iperf_gui/'));
      addTearDown(() async {
        if (await previous.exists()) await previous.delete();
        await current.delete();
        await root.delete();
      });
      await current.create();
      expect((await windowsProfileDirectory(current)).path, current.path);
      await previous.create();
      expect((await windowsProfileDirectory(current)).path, previous.path);
    },
  );

  for (final language in [AppLanguage.en, AppLanguage.zh]) {
    testWidgets('Duplex is the app and About title in ${language.name}', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            initialPrefs.overrideWithValue(Preferences(language: language)),
          ],
          child: const IperfApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
        'Duplex',
      );
      await tester.tap(
        find.text(language == AppLanguage.en ? 'Settings' : '设置'),
      );
      await tester.pumpAndSettle();
      final title = find.text('Duplex');
      await tester.dragUntilVisible(
        title,
        find.byType(ListView).last,
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(title.hitTestable(), findsOneWidget);
    });
  }
}
