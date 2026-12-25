import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iperf_gui/design/symbols.dart';
import 'branding.dart';
import 'data/session.dart';
import 'data/cooperative.dart';
import 'features/cooperative.dart';
import 'data/lan_session.dart';
import 'data/platform_tasks.dart';
import 'design/destination_transition.dart';
import 'design/sliding_navigation.dart';
import 'design/theme.dart';
import 'design/windows_caption.dart';
import 'features/client.dart';
import 'features/history.dart';
import 'features/settings.dart';
import 'features/server.dart';
import 'l10n/strings.dart';

class IperfApp extends ConsumerWidget {
  const IperfApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: appName,
    theme: appTheme(Brightness.light),
    darkTheme: appTheme(Brightness.dark),
    highContrastTheme: appTheme(Brightness.light, contrast: true),
    highContrastDarkTheme: appTheme(Brightness.dark, contrast: true),
    themeMode: ref.watch(prefsProvider.select((p) => p.theme)),
    themeAnimationDuration: motion(context, 240),
    locale: ref.watch(prefsProvider.select((p) => p.language)).locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Platform.isWindows
        ? const WindowsCaption(child: Shell())
        : const Shell(),
  );
}

class Shell extends ConsumerWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(platformTasks);
    final nearby = ref.watch(cooperativeProvider);
    if (nearby != null) {
      nearby.onInvite = (request) =>
          showInvitation(context, ref, nearby, request);
    }
    final size = MediaQuery.sizeOf(context);
    final rail = size.width >= 600;
    final expanded = size.width >= 1600 && !context.largeText;
    final page = ref.watch(pageProvider);
    final active = ref.watch(currentProvider.select((s) => s.stage.active));
    final available = ref.watch(engineProvider) != null;
    final server = ref.watch(engineProvider)?.supportsServer ?? false;
    final listening = ref.watch(serverActive);
    if (listening) ref.watch(announcing);
    final destinations = <Destination>[
      (
        label: context.l10n.navTest,
        outline: Symbols.speed_rounded,
        filled: const Icon(FilledSymbols.speed_rounded),
        body: const Client(),
        badge: active,
      ),
      if (server)
        (
          label: context.l10n.navServer,
          outline: Symbols.dns_rounded,
          filled: const Icon(FilledSymbols.dns_rounded),
          body: const ServerPage(),
          badge: listening,
        ),
      (
        label: context.l10n.navHistory,
        outline: Symbols.history_rounded,
        filled: const FilledHistoryIcon(),
        body: const HistoryPage(),
        badge: false,
      ),
      (
        label: context.l10n.settings,
        outline: Symbols.settings_rounded,
        filled: const Icon(FilledSymbols.settings_rounded),
        body: const SettingsPage(),
        badge: false,
      ),
    ];
    final warning = ref.watch(prefsSaveFailed);
    final c = context.colors;
    void navigate(int i) {
      if (i == page) return;
      if (destinations[i].body is HistoryPage) HistoryPage.refresh(ref);
      ref.read(pageProvider.notifier).state = i;
    }

    final nav = SlidingNavigation(
      rail: rail,
      expanded: expanded,
      selectedIndex: page,
      onSelect: navigate,
      destinations: destinations,
    );
    final padding = rail
        ? size.width < 900
              ? 16.0
              : 32.0
        : 16.0;
    return Scaffold(
      bottomNavigationBar: rail ? null : nav,
      body: SafeArea(
        child: Row(
          children: [
            if (rail) nav,
            Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(padding),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1440),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ValueListenableBuilder<bool>(
                          valueListenable: tasks.unavailable,
                          builder: (context, failed, _) => failed
                              ? Text(
                                  context.l10n.backgroundFailed,
                                  style: TextStyle(color: c.error),
                                )
                              : const SizedBox.shrink(),
                        ),
                        if (active && page != 0)
                          TextButton.icon(
                            onPressed: () => navigate(0),
                            icon: const Icon(Icons.speed_rounded),
                            label: Text(context.l10n.backToTest),
                          ),
                        if (warning || !available)
                          Text(
                            warning
                                ? context.l10n.settingsSaveFailed
                                : Platform.isAndroid
                                ? context.l10n.androidEngineUnavailable
                                : context.l10n.desktopEngineUnavailable,
                            style: context.type.bodyMedium?.copyWith(
                              color: c.error,
                            ),
                          ),
                        Expanded(
                          child: DestinationTransition(
                            index: page,
                            pages: [for (final item in destinations) item.body],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
