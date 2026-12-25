import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:iperf_gui/design/sliding_navigation.dart';
import 'package:iperf_gui/design/symbols.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/data/models.dart';
import 'package:iperf_gui/data/options.dart';
import 'package:iperf_gui/data/session.dart';
import 'package:iperf_gui/shell.dart';
import 'package:iperf_gui/design/theme.dart';
import 'package:iperf_gui/design/chart.dart';
import 'package:iperf_gui/design/stage_badge.dart';
import 'package:iperf_gui/features/history.dart';
import 'package:iperf_gui/features/server.dart';
import 'package:iperf_gui/l10n/strings.dart';

const screenshots = bool.fromEnvironment('CAPTURE');
const fullIconFont = String.fromEnvironment('REFERENCE_ICONS');
const sizes = [
  Size(390, 844),
  Size(768, 1024),
  Size(1280, 800),
  Size(1728, 1080),
];
const states = [
  Stage.idle,
  Stage.starting,
  Stage.running,
  Stage.completed,
  Stage.cancelled,
  Stage.failed,
];
const target = Target('回环测试', '127.0.0.1', 45291);

class Replay implements IperfEngine {
  Preferences? savedPreferences;
  @override
  bool get supportsServer => true;
  @override
  Stream<ServerStatus> watchServer() => const Stream.empty();
  @override
  Stream<Snapshot> watch() => const Stream.empty();
  @override
  Future<void> save(Preferences prefs) async {
    savedPreferences = prefs;
  }

  @override
  Future<List<Snapshot>> listHistory(int offset) async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SavedTest extends Replay {
  final Snapshot entry;
  _SavedTest(this.entry);

  @override
  Future<List<Snapshot>> listHistory(int offset) async => [entry];

  @override
  Future<Snapshot> result(String id) async => entry;
}

late List<Sample> samples;
late Json summary;
Snapshot replay(Stage stage, Config config) {
  final done = stage == Stage.completed;
  final data = samples
      .take(
        done
            ? samples.length
            : stage == Stage.running || stage == Stage.cancelled
            ? 7
            : 0,
      )
      .toList();
  final bytes = data.fold<int>(0, (sum, s) => sum + s.bytes);
  return Snapshot(
    id: '1',
    stage: stage,
    config: config,
    samples: data,
    bytes: bytes,
    sent: done ? summary['sum_sent']['bits_per_second'] : null,
    received: done ? summary['sum_received']['bits_per_second'] : null,
    mean: data.isEmpty ? null : bytes * 8 / data.last.end,
    error: stage == Stage.failed ? 'timeout' : null,
  );
}

Future<void> loadFonts() async {
  for (final entry in {
    'Google Sans': 'assets/fonts/GoogleSans.ttf',
    'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
    'MaterialSymbolsRounded': fullIconFont.isEmpty
        ? 'assets/fonts/MaterialSymbolsRounded.ttf'
        : fullIconFont,
    'MaterialSymbolsFilled': 'assets/fonts/MaterialSymbolsFilled.ttf',
    if (Platform.isWindows && File('C:/Windows/Fonts/msyh.ttc').existsSync())
      'Microsoft YaHei UI': 'C:/Windows/Fonts/msyh.ttc',
  }.entries) {
    final font = FontLoader(entry.key);
    font.addFont(
      !entry.value.startsWith('assets/') && !entry.value.startsWith('fonts/')
          ? File(entry.value).readAsBytes().then(ByteData.sublistView)
          : rootBundle.load(entry.value),
    );
    await font.load();
  }
}

Future<void> render(
  WidgetTester tester,
  Size size,
  Stage stage,
  ThemeMode theme, {
  Target device = target,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final key = GlobalKey();
  final config = Config(target: device);
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: ProviderScope(
        key: UniqueKey(),
        overrides: [
          engineProvider.overrideWithValue(Replay()),
          currentProvider.overrideWithValue(replay(stage, config)),
          initialPrefs.overrideWithValue(
            Preferences(theme: theme, draft: config, targets: [device]),
          ),
        ],
        child: const IperfApp(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  expect(tester.takeException(), isNull, reason: '$size $stage $theme');
  if (screenshots && sizes.contains(size) && states.contains(stage)) {
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final folder = Directory(
        '${fullIconFont.isEmpty ? "../verification/screenshots" : "build/reference"}/${size.width.toInt()}x${size.height.toInt()}',
      )..createSync(recursive: true);
      File(
        '${folder.path}/${theme.name}-${stage.name}.png',
      ).writeAsBytesSync(png.buffer.asUint8List());
      image.dispose();
    });
  }
}

double _contrast(Color a, Color b) {
  final values = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (values.last + .05) / (values.first + .05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadFonts();
    final lines = File(
      '../fixtures/upload.jsonl',
    ).readAsLinesSync().map(jsonDecode).toList();
    samples = [
      for (final e in lines)
        if (e['event'] == 'interval')
          Sample.from({
            ...e['data']['sum'] as Json,
            'bps': e['data']['sum']['bits_per_second'],
          }),
    ];
    summary = lines.last['data'];
  });
  test('contrast and tabular speed figures', () {
    for (final brightness in Brightness.values) {
      final theme = appTheme(brightness);
      final c = theme.colorScheme;
      for (final pair in [
        (c.onSurface, c.surface),
        (c.onSurfaceVariant, c.surfaceContainer),
        (c.primary, c.surfaceContainerLow),
        (c.onPrimary, c.primary),
        (c.onErrorContainer, c.errorContainer),
      ]) {
        expect(_contrast(pair.$1, pair.$2), greaterThanOrEqualTo(4.5));
      }
      double width(String text) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: theme.textTheme.displayLarge),
          textDirection: TextDirection.ltr,
        )..layout();
        final result = painter.width;
        painter.dispose();
        return result;
      }

      expect(width('11.11'), closeTo(width('88.88'), .1));
    }
  });

  testWidgets(
    'light stop uses a solid error fill and dark keeps its container',
    (tester) async {
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      for (final highContrast in [false, true]) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(highContrast: highContrast);
        for (final theme in [ThemeMode.light, ThemeMode.dark]) {
          await render(tester, const Size(360, 800), Stage.running, theme);
          final label = find.text('停止测速');
          final c = Theme.of(tester.element(label)).colorScheme;
          final button = find
              .ancestor(of: label, matching: find.byType(Material))
              .first;
          final fill = tester.widget<Material>(button).color!;
          final ink = DefaultTextStyle.of(tester.element(label)).style.color!;
          final icon = find.descendant(of: button, matching: find.byType(Icon));
          expect(IconTheme.of(tester.element(icon)).color, ink);
          expect(_contrast(fill, ink), greaterThanOrEqualTo(4.5));
          if (theme == ThemeMode.light) {
            expect(fill, c.error);
            expect(ink, c.onError);
            expect(_contrast(fill, c.surface), greaterThanOrEqualTo(4.5));
          } else {
            expect(fill, c.errorContainer);
            expect(ink, c.onErrorContainer);
          }
        }
      }
    },
  );

  test(
    'language preferences round-trip and older files default to Chinese',
    () {
      const original = Preferences(language: AppLanguage.en);
      final encoded = jsonDecode(jsonEncode(original.toJson())) as Json;
      expect(Preferences.from(encoded).language, AppLanguage.en);
      encoded.remove('language');
      expect(Preferences.from(encoded).language, AppLanguage.zh);
      encoded['language'] = 'unknown';
      expect(Preferences.from(encoded).language, AppLanguage.zh);
    },
  );

  testWidgets('English applies immediately across narrow layouts and dialogs', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    const config = Config(target: target);
    final engine = Replay();
    final timeline = StateProvider<Snapshot>((_) => const Snapshot());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(engine),
          currentProvider.overrideWith((ref) => ref.watch(timeline)),
          initialPrefs.overrideWithValue(const Preferences(draft: config)),
        ],
        child: const IperfApp(),
      ),
    );

    Future<void> tap(String text) async {
      final item = find.text(text).first;
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    expect(find.text('网络测速'), findsOneWidget);
    await tap('设置');
    await tap('English');
    expect(find.text('Language'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    await tap('Duration');
    expect(find.text('Default duration (s)'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '1');
    await tap('OK');
    expect(tester.widget<Text>(find.text('1 s')).semanticsLabel, '1 second');
    expect(engine.savedPreferences?.language, AppLanguage.en);
    expect(engine.savedPreferences?.draft.target?.address, target.address);
    expect(
      Localizations.localeOf(tester.element(find.byType(Shell))).languageCode,
      'en',
    );

    await tap('Test');
    expect(
      find.descendant(of: find.byType(TestHeader), matching: find.text('Test')),
      findsOneWidget,
    );
    for (final text in ['Configuration', 'Duration', '1 s', 'Start']) {
      expect(find.text(text), findsOneWidget);
    }
    await tap(target.name);
    expect(find.text('Address'), findsOneWidget);
    expect(find.text('Name (optional)'), findsOneWidget);
    await tap('Cancel');
    await tap('Advanced');
    expect(find.text('TCP · 1 stream · 1 s sampling'), findsOneWidget);
    final strings = tester.element(find.byType(Shell)).l10n;
    expect(strings.sampleInterval(500), '0.5 s sampling');
    expect(strings.sampleInterval(1013), '1.013 s sampling');
    await tap('Edit options');
    expect(find.text('Warm-up (s)'), findsOneWidget);
    expect(find.text('Sample interval (ms)'), findsOneWidget);
    await tap('UDP');
    await tap('Apply');
    expect(find.text('UDP requires a rate'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tap('Server');
    expect(
      find.descendant(
        of: find.byType(ServerPage),
        matching: find.text('Server'),
      ),
      findsOneWidget,
    );
    expect(find.text('Not listening'), findsOneWidget);
    await tap('History');
    expect(
      find.descendant(
        of: find.byType(HistoryPage),
        matching: find.text('History'),
      ),
      findsOneWidget,
    );
    expect(find.text('No tests yet'), findsOneWidget);
    await tap('Test');
    final scope = ProviderScope.containerOf(tester.element(find.byType(Shell)));
    scope.read(timeline.notifier).state = replay(Stage.failed, config);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(find.text('Failed'), findsOneWidget);
    expect(find.textContaining('Connection timed out.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'English history keeps seconds, packet loss and interval units clear',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const result = Snapshot(
        id: 'udp',
        config: Config(
          target: target,
          seconds: 1,
          options: TestOptions(udp: true, bitrate: 1000000),
        ),
        stage: Stage.completed,
        samples: [Sample(0, 1, 960000, 120000)],
        bytes: 120000,
        received: 960000,
        quality: FlowQuality(jitter: 0.125, lost: 1, packets: 25),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            engineProvider.overrideWithValue(_SavedTest(result)),
            initialPrefs.overrideWithValue(
              const Preferences(language: AppLanguage.en),
            ),
          ],
          child: const IperfApp(),
        ),
      );
      Future<void> tap(String text) async {
        final item = find.text(text);
        await tester.ensureVisible(item);
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await tap('History');
      await tap('${target.name} · UDP · Upload');
      expect(find.text('Details'), findsOneWidget);
      expect(find.text('1 / 1 s'), findsNothing);
      expect(find.text('1 / 25 (4.00%)'), findsOneWidget);
      expect(find.text('0.125 ms'), findsOneWidget);
      expect(
        find.textContaining('UDP · Upload · 1 stream · 1 s'),
        findsOneWidget,
      );
      await tap('Intervals');
      expect(find.text('0.000–1.000 s'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('keyboard and touch inspect the real interval', (tester) async {
    await render(
      tester,
      const Size(1280, 801),
      Stage.completed,
      ThemeMode.light,
    );
    final chart = find.byType(ThroughputChart);
    final focus = find
        .descendant(of: chart, matching: find.byType(Focus))
        .first;
    Focus.of(
      tester.element(find.descendant(of: focus, matching: find.text('吞吐量'))),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.textContaining('0.00–1.01 秒'), findsOneWidget);
    await tester.tapAt(tester.getCenter(chart));
    await tester.pump();
    expect(find.textContaining('0.00–1.01 秒'), findsNothing);
    await tester.ensureVisible(find.text('查看区间数据'));
    await tester.tap(find.text('查看区间数据'));
    await tester.pumpAndSettle();
    expect(find.text('区间数据'), findsOneWidget);
    expect(find.text('0.000–1.013 秒'), findsOneWidget);
  });
  testWidgets('zero throughput remains a real reading', (tester) async {
    const snapshot = Snapshot(
      id: '0',
      stage: Stage.running,
      config: Config(target: target),
      samples: [Sample(0, 1, 0, 0)],
      mean: 0,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(Replay()),
          currentProvider.overrideWithValue(snapshot),
        ],
        child: const IperfApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0.00'), findsOneWidget);
    expect(find.text('等待采样'), findsNothing);
  });
  for (final size in sizes) {
    testWidgets('six states $size', (tester) async {
      for (final theme in [ThemeMode.light, ThemeMode.dark]) {
        for (final stage in states) {
          await render(tester, size, stage, theme);
          final l10n = tester.element(find.byType(Shell)).l10n;
          expect(find.text(l10n.stageLabel(stage)), findsOneWidget);
          expect(
            find
                .text(
                  stage.active
                      ? '停止测速'
                      : stage == Stage.failed
                      ? '重试'
                      : stage == Stage.idle
                      ? '开始测速'
                      : '再次测速',
                )
                .hitTestable(),
            findsOneWidget,
          );
          if (stage == Stage.starting) {
            expect(find.text('等待采样'), findsOneWidget);
          }
        }
      }
    });
  }
  testWidgets('breakpoints and large text', (tester) async {
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });
    const ipv6 = Target(
      '局域网设备',
      '2001:0db8:85a3:0000:0000:8a2e:0370:7334',
      65535,
    );
    for (final w in [320, 599, 600, 839, 840, 1599, 1600]) {
      for (final scale in [1.0, 2.0]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(
              disableAnimations: true,
              highContrast: true,
            );
        for (final stage in [Stage.idle, Stage.running, Stage.failed]) {
          await render(
            tester,
            Size(w.toDouble(), 740),
            stage,
            ThemeMode.dark,
            device: ipv6,
          );
          expect(
            find.byType(NavigationRail),
            w >= 600 ? findsOneWidget : findsNothing,
          );
        }
      }
    }
  });
  testWidgets('switch direction and navigate without losing form', (
    tester,
  ) async {
    await render(tester, const Size(390, 845), Stage.idle, ThemeMode.light);
    await tester.tap(find.text('下载'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测速'));
    await tester.pumpAndSettle();
    final scope = ProviderScope.containerOf(tester.element(find.byType(Shell)));
    expect(scope.read(prefsProvider).draft.reverse, isTrue);
    expect(scope.read(prefsProvider).theme, ThemeMode.dark);
  });

  testWidgets(
    'one filled icon settles after each fade without rotation or resizing',
    (tester) async {
      await render(tester, const Size(390, 844), Stage.idle, ThemeMode.light);
      for (final width in [390.0, 1280.0, 1728.0, 390.0]) {
        tester.view.physicalSize = Size(width, 844);
        await tester.pumpAndSettle();
        final icons = find.descendant(
          of: find.byType(SlidingNavigation),
          matching: find.byType(Badge),
        );
        expect(icons, findsNWidgets(4));
        for (final i in [1, 2, 3, 3, 0]) {
          await tester.tapAt(tester.getCenter(icons.at(i)));
          await tester.pump();
          final centers = [
            for (var j = 0; j < 4; j++) tester.getCenter(icons.at(j)),
          ];
          await tester.pump(const Duration(milliseconds: 70));
          for (var j = 0; j < 4; j++) {
            expect(tester.getCenter(icons.at(j)), centers[j]);
          }
          await tester.pump(const Duration(milliseconds: 70));
          for (var j = 0; j < 4; j++) {
            final filled = find.descendant(
              of: icons.at(j),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is FilledHistoryIcon ||
                    w is Icon && w.icon?.fontFamily == 'MaterialSymbolsFilled',
              ),
            );
            expect(filled, j == i ? findsOneWidget : findsNothing);
            if (j == i && i == 2) {
              expect(tester.widget(filled), isA<FilledHistoryIcon>());
              expect(tester.getSize(filled), const Size.square(24));
            }
          }
          expect(tester.getCenter(icons.at(i)), centers[i]);
          final scope = ProviderScope.containerOf(
            tester.element(find.byType(Shell)),
          );
          expect(scope.read(pageProvider), i);
        }
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: icons, matching: find.byType(RotationTransition)),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'Android navigation glyphs and horizontal appearance controls',
    (tester) async {
      addTearDown(() {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await render(tester, const Size(320, 800), Stage.idle, ThemeMode.light);

      final navigation = find.byType(NavigationBar);
      for (final (label, index, symbol) in [
        ('服务端', 1, FilledSymbols.dns_rounded),
        ('设置', 3, FilledSymbols.settings_rounded),
      ]) {
        await tester.tap(
          find.descendant(of: navigation, matching: find.text(label)),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<NavigationBar>(navigation).selectedIndex, index);
        final icon = find.descendant(
          of: navigation,
          matching: find.byIcon(symbol),
        );
        expect(icon, findsOneWidget);
        expect(tester.getSize(icon), const Size.square(24));
      }

      final appearance = find.byWidgetPredicate(
        (w) => w is SegmentedButton<ThemeMode>,
      );
      expect(
        tester.widget<SegmentedButton<ThemeMode>>(appearance).direction,
        Axis.horizontal,
      );
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(Shell)),
      );
      await scope
          .read(prefsProvider.notifier)
          .update(scope.read(prefsProvider).copy(language: AppLanguage.en));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      expect(
        tester.widget<SegmentedButton<ThemeMode>>(appearance).direction,
        Axis.horizontal,
      );
      final dark = find.descendant(of: appearance, matching: find.text('Dark'));
      await tester.ensureVisible(dark);
      await tester.tap(dark);
      await tester.pumpAndSettle();
      expect(scope.read(prefsProvider).theme, ThemeMode.dark);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets('mobile transitions keep the stop action and restore the form', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    const config = Config(target: target);
    final timeline = StateProvider<Snapshot>((_) => replay(Stage.idle, config));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(Replay()),
          currentProvider.overrideWith((ref) => ref.watch(timeline)),
          initialPrefs.overrideWithValue(const Preferences(draft: config)),
        ],
        child: const IperfApp(),
      ),
    );
    final scope = ProviderScope.containerOf(tester.element(find.byType(Shell)));
    final advanced = find.text('高级参数');
    await tester.ensureVisible(advanced);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    expect(find.text('编辑高级参数'), findsOneWidget);

    final state = scope.read(timeline.notifier);
    state.state = replay(Stage.starting, config);
    await tester.pump();
    expect(find.text('停止测速').hitTestable(), findsOneWidget);
    expect(find.text('编辑高级参数').hitTestable(), findsNothing);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      isNull,
    );
    await tester.pump(const Duration(milliseconds: 250));
    state.state = replay(Stage.running, config);
    await tester.pump();
    final current = RateUnit.forSnapshot(state.state).number(state.state.rate);
    expect(find.text(current), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(ThroughputChart), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(ThroughputChart)).dy,
      lessThan(tester.getTopLeft(find.text('已传输')).dy),
    );

    state.state = replay(Stage.completed, config);
    await tester.pumpAndSettle();
    await tester.tap(find.text('修改参数'));
    await tester.pumpAndSettle();
    expect(find.text('编辑高级参数'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion and large text keep both direction readings', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    });
    const config = Config(target: target, mode: TestDirection.bidirectional);
    final timeline = StateProvider<Snapshot>((_) => replay(Stage.idle, config));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineProvider.overrideWithValue(Replay()),
          currentProvider.overrideWith((ref) => ref.watch(timeline)),
          initialPrefs.overrideWithValue(const Preferences(draft: config)),
        ],
        child: const IperfApp(),
      ),
    );
    final scope = ProviderScope.containerOf(tester.element(find.byType(Shell)));
    final state = scope.read(timeline.notifier);
    state.state = replay(Stage.starting, config);
    await tester.pump();
    expect(find.text('测试配置'), findsNothing);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0,
    );
    state.state = Snapshot(
      id: '1',
      stage: Stage.completed,
      config: config,
      received: 20000000,
      download: DownloadFlow.from({
        'bytes': 1000000,
        'received': 10000000,
        'incomplete': false,
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('20.00 Mbps'), findsOneWidget);
    expect(find.text('10.00 Mbps'), findsOneWidget);
    final download = find.text('下载结果');
    await tester.ensureVisible(download);
    await tester.tap(download);
    await tester.pumpAndSettle();
    expect(find.text('10.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('apply UDP advanced options and preview the per-stream rate', (
    tester,
  ) async {
    await render(tester, const Size(390, 845), Stage.idle, ThemeMode.light);
    final scope = ProviderScope.containerOf(tester.element(find.byType(Shell)));
    await tester.tap(find.text('双向'));
    await tester.pumpAndSettle();
    final advanced = find.text('高级参数');
    await tester.ensureVisible(advanced);
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    final edit = find.text('编辑高级参数');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('UDP'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用参数'));
    await tester.pumpAndSettle();
    expect(find.text('UDP 需要目标速率'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('parallel')), '4');
    final bitrate = find.byKey(const ValueKey('bitrate'));
    await tester.ensureVisible(bitrate);
    await tester.enterText(bitrate, '100.000003');
    await tester.pumpAndSettle();
    expect(find.textContaining('上传 100 Mbps · 下载 100 Mbps'), findsOneWidget);
    await tester.tap(find.text('应用参数'));
    await tester.pumpAndSettle();
    final config = Config.from(scope.read(prefsProvider).draft.toJson());
    expect(config.bidirectional, isTrue);
    expect(config.options.udp, isTrue);
    expect(config.options.effectiveBitrate, 100000000);
    expect(config.command, contains('--bidir -u -P 4 -b 25000000'));
  });
}
