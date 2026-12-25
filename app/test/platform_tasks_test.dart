import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/cooperative.dart';
import 'package:iperf_gui/data/device_queue.dart';
import 'package:iperf_gui/data/local_engine.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/nearby.dart';
import 'package:iperf_gui/data/platform_tasks.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/design/theme.dart';
import 'package:iperf_gui/design/windows_caption.dart';
import 'package:iperf_gui/features/cooperative.dart';
import 'package:iperf_gui/l10n/strings.dart';
import 'package:iperf_gui/shell.dart';

import 'client_test.dart' show Replay, loadFonts, target;
import 'history_selection_test.dart' show tap;

class _Nearby extends Fake implements Cooperative {
  @override
  Device get device => (name: 'Desktop', icon: 'desktop');
}

class _Link extends PlatformLink {
  _Link({super.android = true});
  final states = <Map<String, Object>>[];
  Map<String, Object> get last => states.last;
  String get token => last['token'] as String;
  bool allowed = true;
  Completer<bool>? ack;
  String? settingsOpened;
  Future<void> Function(String, String)? callback;
  @override
  void listen(Future<void> Function(String, String)? action) =>
      callback = action;
  @override
  Future<bool> sync(Map<String, Object> state) {
    states.add(state);
    return ack?.future ?? Future.value(allowed);
  }

  @override
  Future<bool> enableNotifications() async => allowed;
  @override
  Future<void> settings() async => settingsOpened = 'notifications';
}

class _Engine extends LocalEngine {
  int starts = 0, pauses = 0, resumes = 0, stops = 0;
  final cancelled = <String>[];
  @override
  Future<String> start(Config config) async => '${++starts}';
  @override
  Future<void> stopServer() async => stops++;
  @override
  Future<void> cancel(String id) async => cancelled.add(id);
  @override
  Future<void> stopForBackground() async => pauses++;
  @override
  void resume() => resumes++;
}

const _enabled = Preferences(keepScreenOn: true, backgroundTasks: true);
ServerStatus _server(String status) => ServerStatus.from({
  'status': status,
  'host': '192.168.1.7',
  'port': 5201,
  'reverse': false,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadFonts);

  testWidgets('caption follows the app palette and defers to high contrast', (
    t,
  ) async {
    const channel = MethodChannel('iperf_gui/window');
    final messenger = t.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> paint(Brightness brightness, {bool contrast = false}) async {
      final theme = appTheme(brightness, contrast: contrast);
      await t.pumpWidget(
        MediaQuery(
          data: MediaQueryData(highContrast: contrast),
          child: Theme(
            data: theme,
            child: const WindowsCaption(child: SizedBox.shrink()),
          ),
        ),
      );
      expect(calls.last.method, 'caption');
      expect(calls.last.arguments, [
        brightness == Brightness.dark,
        contrast ? -1 : theme.scaffoldBackgroundColor.toARGB32() & 0xffffff,
        contrast ? -1 : theme.colorScheme.onSurface.toARGB32() & 0xffffff,
      ]);
    }

    await paint(Brightness.dark);
    await paint(Brightness.dark);
    await paint(Brightness.light);
    await paint(Brightness.dark, contrast: true);
    await paint(Brightness.dark);
    expect(calls, hasLength(4));
  });

  testWidgets('nearby visibility is a single line switch in both languages', (
    t,
  ) async {
    for (final (language, label) in [
      ('zh', '对附近设备可见'),
      ('en', 'Visible to nearby devices'),
    ]) {
      final engine = Replay();
      await t.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            engineProvider.overrideWithValue(engine),
            cooperativeProvider.overrideWithValue(_Nearby()),
          ],
          child: MaterialApp(
            locale: Locale(language),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const Scaffold(body: NearbySettings()),
          ),
        ),
      );
      await t.pumpAndSettle();
      final tile = t.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, label),
      );
      expect(tile.subtitle, isNull);
      await tap(t, find.text(label));
      expect(engine.savedPreferences!.nearbyVisible, isFalse);
    }
  });

  test('old preferences stay opt-in and new switches round-trip', () {
    final old = const Preferences().toJson()
      ..remove('backgroundTasks')
      ..remove('keepScreenOn')
      ..remove('minimizeToTray');
    final restored = Preferences.from(jsonDecode(jsonEncode(old)));
    expect(
      restored.backgroundTasks ||
          restored.keepScreenOn ||
          restored.minimizeToTray,
      isFalse,
    );
    final prefs = _enabled.copy(minimizeToTray: true);
    final next = Preferences.from(jsonDecode(jsonEncode(prefs)));
    expect(
      jsonEncode(next.copy(seconds: 20)),
      jsonEncode(prefs.copy(seconds: 20)),
    );
  });

  testWidgets(
    'progress uses actual intervals, ignores duplicates and clears on stop',
    (t) async {
      final link = _Link(android: false);
      final engine = _Engine();
      final tasks = PlatformTasks(link, engine)
        ..preferences(
          const Preferences(minimizeToTray: true, language: AppLanguage.en),
        );
      addTearDown(tasks.dispose);
      expect(link.last['tray'], true);
      expect(link.last['progress'], -2);
      tasks.client(const Snapshot(id: 'old', stage: Stage.starting));
      expect(link.last['progress'], -1);
      const run = Snapshot(
        id: 'new',
        stage: Stage.running,
        config: Config(target: target),
        samples: [Sample(1, 2.5, 80, 15)],
      );
      tasks.client(run);
      final n = link.states.length;
      tasks.client(run);
      expect(link.states.length, n);
      expect(link.last['progress'], 25);
      expect(link.last.toString(), isNot(contains(target.host)));
      await link.callback!('stop', 'old');
      expect(engine.cancelled, isEmpty);
      await link.callback!('stop', 'new');
      expect(engine.cancelled, ['new']);
      tasks.client(const Snapshot(id: 'new', stage: Stage.cancelled));
      expect(link.last['progress'], -2);
      expect(link.token, isEmpty);
    },
  );

  testWidgets('only an acknowledged Android task survives a pause', (t) async {
    final link = _Link();
    final engine = _Engine();
    final tasks = PlatformTasks(link, engine)..preferences(_enabled);
    addTearDown(tasks.dispose);
    expect(link.last['screen'], false);
    tasks.server(_server('listening'));
    await t.pump();
    final server = link.token;
    expect(link.last['screen'], true);
    expect(link.last.toString(), isNot(contains('192.168.1.7')));
    tasks.pause();
    expect(engine.pauses, 0);
    await link.callback!('stop', server);
    expect(engine.stops, 1);
    tasks.server(_server('idle'));
    expect(link.last['screen'], false);
    expect(link.last['background'], false);
    tasks.resume();
    expect(engine.resumes, 1);
    link.allowed = false;
    tasks.server(_server('listening'));
    await t.pump();
    expect(tasks.unavailable.value, true);
    await link.callback!('stop', server);
    expect(engine.stops, 1);
    tasks.pause();
    expect(engine.pauses, 1);
    tasks.server(_server('idle'));
    await t.pump();
    expect(tasks.unavailable.value, false);
  });

  testWidgets(
    'service loss invalidates pending replies and stops background work',
    (t) async {
      final link = _Link();
      final engine = _Engine();
      final tasks = PlatformTasks(link, engine)..preferences(_enabled);
      addTearDown(tasks.dispose);
      tasks.server(_server('listening'));
      await t.pump();
      tasks.pause();
      link.ack = Completer<bool>();
      tasks.server(_server('running'));
      await link.callback!('lost', link.token);
      link.ack!.complete(true);
      await t.pump();
      expect(tasks.unavailable.value, true);
      expect(engine.pauses, 1);
    },
  );

  testWidgets('pause before acknowledgement stops the queue only on Android', (
    t,
  ) async {
    for (final android in [true, false]) {
      final link = _Link(android: android)..ack = Completer<bool>();
      final engine = _Engine();
      final tasks = PlatformTasks(link, engine)..preferences(_enabled);
      final queue = DeviceQueue(engine, const Config(), [target]);
      tasks.attach(queue);
      tasks.didChangeAppLifecycleState(AppLifecycleState.hidden);
      expect(queue.stopped, false);
      tasks.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(queue.stopped, android);
      expect(engine.pauses, android ? 1 : 0);
      tasks.detach(queue);
      queue.dispose();
      tasks.dispose();
      link.ack!.complete(true);
      await t.pump();
      expect(t.takeException(), isNull);
    }
  });

  for (final stop in [true, false]) {
    testWidgets('queue uses one token during background gaps, stop=$stop', (
      t,
    ) async {
      final link = _Link();
      final engine = _Engine();
      final tasks = PlatformTasks(link, engine)..preferences(_enabled);
      final queue = DeviceQueue(engine, const Config(), [
        target,
      ], repeat: const RepeatPlan(rounds: 2, gap: 5));
      tasks.attach(queue);
      final token = link.token;
      final run = queue.run(() => const Snapshot());
      await t.pump();
      queue.accept(const Snapshot(id: '1', stage: Stage.completed));
      await t.pump();
      expect(link.last['progress'], -2);
      expect(link.last['screen'], true);
      expect(link.token, token);
      tasks.pause();
      expect(engine.pauses, 0);
      if (stop) await link.callback!('stop', token);
      await t.pump(const Duration(seconds: 5));
      expect(engine.starts, stop ? 1 : 2);
      if (!stop) {
        expect(link.token, token);
        queue.accept(const Snapshot(id: '2', stage: Stage.completed));
      }
      await run;
      expect(
        link.states.where((s) => s['status'].toString().contains('第 3 轮')),
        isEmpty,
      );
      expect(link.last['background'], false);
      expect(link.last['screen'], false);
      expect(link.token, isEmpty);
      tasks.detach(queue);
      queue.dispose();
      tasks.dispose();
      expect(link.callback, isNull);
    });
  }

  for (final android in [true, false]) {
    testWidgets(
      'settings expose just the supported switches, Android=$android',
      (t) async {
        final link = _Link(android: android)..allowed = false;
        final engine = Replay();
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = android
            ? const Size(320, 690)
            : const Size(1280, 800);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPhysicalSize);
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              engineProvider.overrideWithValue(engine),
              platformLink.overrideWithValue(link),
              initialPrefs.overrideWithValue(
                Preferences(
                  theme: ThemeMode.dark,
                  language: android ? AppLanguage.en : AppLanguage.zh,
                ),
              ),
              pageProvider.overrideWith((_) => 3),
            ],
            child: const IperfApp(),
          ),
        );
        await t.pumpAndSettle();
        Future<void> toggle(String title) async {
          final finder = find.text(title);
          if (finder.evaluate().isEmpty) {
            await t.drag(find.byType(ListView).first, const Offset(0, -350));
            await t.pumpAndSettle();
          }
          await Scrollable.ensureVisible(t.element(finder), alignment: 0.4);
          await t.pumpAndSettle();
          await tap(t, finder);
        }

        if (android) {
          await toggle('Keep screen on');
          expect(engine.savedPreferences!.keepScreenOn, true);
          expect(find.text('Minimize to tray'), findsNothing);
          await toggle('Run in background');
          expect(engine.savedPreferences!.backgroundTasks, false);
          await tap(t, find.text('Notification settings'));
          expect(link.settingsOpened, 'notifications');
          link.allowed = true;
          await toggle('Run in background');
          expect(engine.savedPreferences!.backgroundTasks, true);
          expect(engine.savedPreferences!.keepScreenOn, true);
        } else {
          await toggle('最小化到托盘');
          expect(
            t
                .widget<SwitchListTile>(
                  find.widgetWithText(SwitchListTile, '最小化到托盘'),
                )
                .subtitle,
            isNull,
          );
          expect(engine.savedPreferences!.minimizeToTray, true);
          expect(link.last['tray'], true);
          expect(find.text('允许后台运行'), findsNothing);
        }
        expect(t.takeException(), isNull);
      },
    );
  }
}
