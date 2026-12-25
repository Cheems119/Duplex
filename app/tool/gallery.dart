// Run from app/ with flutter test --no-pub tool/gallery.dart.
// Uses the real widgets with in-memory records. No sockets or user data.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/cooperative.dart';
import 'package:iperf_gui/data/invitation.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/theme.dart';
import 'package:iperf_gui/shell.dart';

import '../test/client_test.dart' show loadFonts;
import '../test/history_selection_test.dart' show Records, tap;

const _peer = (
  host: '192.0.2.10',
  port: 24000,
  device: (name: 'Studio PC', icon: 'desktop'),
  busy: false,
);

class _Demo extends ChangeNotifier implements Cooperative {
  @override
  void Function(Invitation)? onInvite;

  @override
  final peers = [_peer];

  @override
  late final invitations = Invitations(
    identity: () => (name: 'Phone', icon: 'phone'),
    busy: () => false,
    accepting: () => true,
    start: (_, _, _) => throw UnsupportedError('Preview only'),
    stop: (_) async {},
    show: (request) => onInvite!(request),
    changed: () {},
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _target = Target('Home NAS', '192.0.2.20', 5201);
const _config = Config(target: _target, reverse: true);

Snapshot _sample(int index, {bool running = false}) {
  final values = [714, 782, 749, 816, 855, 807, 794, 869, 901, 872];
  final samples = [
    for (final (i, v) in values.take(running ? 8 : 10).indexed)
      Sample(
        i.toDouble(),
        i + 1.0,
        (v - 29 * index) * 1e6,
        (v - 29 * index) * 125000,
      ),
  ];
  final bytes = samples.fold(0, (total, value) => total + value.bytes);
  final mean = bytes * 8 / samples.length;
  return Snapshot(
    id: '$index',
    time: DateTime(2026, 10, 16, 14, 30 - index * 6).millisecondsSinceEpoch,
    stage: running ? Stage.running : Stage.completed,
    cooperative: running,
    config: running
        ? _config.copy(
            target: Target(
              _peer.device.name,
              _peer.host,
              _peer.port,
              temporary: true,
            ),
          )
        : _config,
    samples: samples,
    mean: mean,
    bytes: bytes,
    sent: running ? null : mean + 2e6,
    received: running ? null : mean,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);
  for (final lang in AppLanguage.values) {
    for (final (name, size, theme) in [
      ('windows', const Size(1280, 896), ThemeMode.light),
      ('tablet', const Size(1000, 760), ThemeMode.dark),
      ('phone', const Size(390, 844), ThemeMode.dark),
      ('nearby', const Size(390, 844), ThemeMode.light),
      ('invite', const Size(390, 844), ThemeMode.light),
    ]) {
      testWidgets('${lang.name} $name', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.reset);
        final key = GlobalKey();
        final peers = _Demo();
        final history = Records(0)..items.addAll(List.generate(4, _sample));
        final idle = name == 'nearby' || name == 'invite';
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: ProviderScope(
              overrides: [
                engineProvider.overrideWithValue(history),
                cooperativeProvider.overrideWithValue(peers),
                initialPrefs.overrideWithValue(
                  Preferences(
                    theme: theme,
                    language: lang,
                    draft: _config,
                    targets: const [_target],
                  ),
                ),
                currentProvider.overrideWithValue(
                  idle
                      ? const Snapshot()
                      : _sample(0, running: name == 'phone'),
                ),
              ],
              child: const IperfApp(),
            ),
          ),
        );
        if (size.width >= 600) {
          await t.runAsync(() => precacheImage(appLogo, key.currentContext!));
        }
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        if (name == 'tablet') {
          await tap(t, find.text(lang == AppLanguage.zh ? '历史' : 'History'));
        }
        if (name == 'invite') {
          peers.onInvite!(Invitation(_peer, const Config(), true));
          await t.pump();
          await t.pump(const Duration(milliseconds: 500));
        }
        await t.pump(const Duration(milliseconds: 400));
        expect(t.takeException(), isNull);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await boundary.toImage(
            pixelRatio: size.width < 600 ? 2 : 1,
          );
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory('build/gallery/${lang.name}')
            ..createSync(recursive: true);
          File(
            '${dir.path}/$name.png',
          ).writeAsBytesSync(png!.buffer.asUint8List());
          image.dispose();
        });
        await t.pumpWidget(const SizedBox.shrink());
        peers.dispose();
      });
    }
  }
}
