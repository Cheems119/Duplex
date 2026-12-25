import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iperf_gui/design/symbols.dart';
import '../branding.dart';
import '../data/models.dart';
import '../data/cooperative.dart';
import 'cooperative.dart';
import '../data/platform_tasks.dart';
import '../data/session.dart';
import '../design/theme.dart';
import 'targets.dart';
import '../l10n/strings.dart';

const _version = '1.0.0';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsProvider);
    final platform = ref.watch(platformLink);
    final l = context.l10n;
    final android = Theme.of(context).platform == TargetPlatform.android;
    Widget group(String name, List<Widget> children) => Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            name,
            style: context.type.titleMedium?.copyWith(
              color: context.colors.primary,
            ),
          ),
          Material(
            color: context.colors.surfaceContainer,
            borderRadius: groupRadius,
            child: Column(children: children),
          ),
        ],
      ),
    );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          children: [
            Text(context.l10n.settings, style: context.type.headlineSmall),
            group(context.l10n.language, [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<AppLanguage>(
                  // The renderer caches the expanded layout when it is created.
                  key: ValueKey(context.largeText),
                  direction: context.largeText
                      ? Axis.vertical
                      : Axis.horizontal,
                  expandedInsets: context.largeText ? null : EdgeInsets.zero,
                  showSelectedIcon: false,
                  segments: [
                    for (final value in AppLanguage.values)
                      ButtonSegment(
                        value: value,
                        label: Text(value.nativeName),
                      ),
                  ],
                  selected: {prefs.language},
                  onSelectionChanged: (value) =>
                      changePrefs(ref, prefs.copy(language: value.single)),
                ),
              ),
            ]),
            group(context.l10n.appearance, [
              Padding(
                padding: const EdgeInsets.all(12),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact =
                        context.largeText || constraints.maxWidth < 320;
                    return SegmentedButton<ThemeMode>(
                      expandedInsets: EdgeInsets.zero,
                      showSelectedIcon: false,
                      style: compact
                          ? SegmentedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 8,
                              ),
                            )
                          : null,
                      segments: [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: Text(
                            context.l10n.themeSystem,
                            textAlign: TextAlign.center,
                          ),
                          icon: compact
                              ? null
                              : Icon(
                                  android
                                      ? Icons.contrast_rounded
                                      : Symbols.contrast_rounded,
                                ),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text(
                            context.l10n.themeLight,
                            textAlign: TextAlign.center,
                          ),
                          icon: compact
                              ? null
                              : Icon(
                                  android
                                      ? Icons.light_mode_rounded
                                      : Symbols.light_mode_rounded,
                                ),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text(
                            context.l10n.themeDark,
                            textAlign: TextAlign.center,
                          ),
                          icon: compact
                              ? null
                              : Icon(
                                  android
                                      ? Icons.dark_mode_rounded
                                      : Symbols.dark_mode_rounded,
                                ),
                        ),
                      ],
                      selected: {prefs.theme},
                      onSelectionChanged: (value) =>
                          changePrefs(ref, prefs.copy(theme: value.single)),
                    );
                  },
                ),
              ),
            ]),
            group(context.l10n.testDefaults, [
              ListTile(
                title: Text(context.l10n.newTargetPort),
                trailing: Text('${prefs.port}'),
                onTap: () async {
                  final n = await numberDialog(
                    context,
                    context.l10n.defaultPort,
                    prefs.port,
                    65535,
                  );
                  if (n != null && context.mounted) {
                    changePrefs(ref, prefs.copy(port: n));
                  }
                },
              ),
              ListTile(
                title: Text(context.l10n.testDuration),
                trailing: Text(
                  context.l10n.seconds(prefs.seconds),
                  semanticsLabel: context.l10n.spokenSeconds(prefs.seconds),
                ),
                onTap: () async {
                  final n = await numberDialog(
                    context,
                    context.l10n.defaultDurationSeconds,
                    prefs.seconds,
                    60,
                  );
                  if (n != null && context.mounted) {
                    changePrefs(
                      ref,
                      prefs.copy(
                        seconds: n,
                        draft: prefs.draft.copy(seconds: n),
                      ),
                    );
                  }
                },
              ),
            ]),
            if (platform != null)
              group(l.platformSettings, [
                if (platform.android) ...[
                  SwitchListTile(
                    title: Text(l.keepScreenOn),
                    subtitle: Text(l.keepScreenHint),
                    value: prefs.keepScreenOn,
                    onChanged: (v) =>
                        changePrefs(ref, prefs.copy(keepScreenOn: v)),
                  ),
                  SwitchListTile(
                    title: Text(l.backgroundTasks),
                    subtitle: Text(l.backgroundHint),
                    value: prefs.backgroundTasks,
                    onChanged: (v) async {
                      if (v) {
                        var granted = false;
                        try {
                          granted = await platform.enableNotifications();
                        } catch (_) {
                          granted = false;
                        }
                        if (!context.mounted) return;
                        if (!granted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(l.notificationRequired),
                              action: SnackBarAction(
                                label: l.notificationSettings,
                                onPressed: platform.settings,
                              ),
                            ),
                          );
                          return;
                        }
                      }
                      changePrefs(
                        ref,
                        ref.read(prefsProvider).copy(backgroundTasks: v),
                      );
                    },
                  ),
                ] else ...[
                  ListTile(title: Text(l.platformProgress)),
                  SwitchListTile(
                    title: Text(l.minimizeTray),
                    value: prefs.minimizeToTray,
                    onChanged: (v) =>
                        changePrefs(ref, prefs.copy(minimizeToTray: v)),
                  ),
                ],
              ]),
            if (ref.watch(cooperativeProvider) != null)
              group(l.nearby, [const NearbySettings()]),
            group(context.l10n.engine, [
              ListTile(
                title: Text(
                  ref.watch(engineProvider) == null
                      ? context.l10n.unavailable
                      : Platform.isAndroid
                      ? 'libiperf 3.21 · Android arm64'
                      : 'iperf3 3.21 · Windows x64',
                ),
                subtitle: Text(context.l10n.engineDefaultSummary),
              ),
            ]),
            group(context.l10n.data, [
              ListTile(
                title: Text(context.l10n.localHistory),
                subtitle: Text(context.l10n.historyLimit),
              ),
            ]),
            group(context.l10n.about, [
              ListTile(
                title: const Text(appName),
                subtitle: Text(context.l10n.licensesVersion(_version)),
                trailing: const Icon(Symbols.chevron_right_rounded),
                onTap: () => showLicensePage(
                  context: context,
                  applicationVersion: _version,
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
