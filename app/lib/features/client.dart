import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:iperf_gui/design/symbols.dart';
import '../data/device_queue.dart';
import '../data/cooperative.dart';
import 'cooperative.dart';
import '../data/models.dart';
import '../data/options.dart';
import '../data/session.dart';
import '../design/copy_button.dart';
import '../design/motion.dart';
import '../design/theme.dart';
import '../design/result.dart';
import 'advanced_options.dart';
import 'device_tests.dart';
import 'lan_devices.dart';
import 'sharing.dart';
import 'targets.dart';
import '../l10n/strings.dart';

part 'continuous.dart';

class Client extends ConsumerStatefulWidget {
  const Client({super.key});

  @override
  ConsumerState<Client> createState() => _ClientState();
}

class _ClientState extends ConsumerState<Client> {
  // Short windows replace their keyed scroll view when a new test starts.
  // Keep the badge alive while the scroll position resets.
  final _headerKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = size.width;
    final stage = ref.watch(currentProvider.select((s) => s.stage));
    final testId = ref.watch(currentProvider.select((s) => s.id));
    final showResult =
        stage.active || stage != Stage.idle && !ref.watch(editingProvider);
    final prefs = ref.watch(prefsProvider);
    final locked = stage.active;
    final header = TestHeader(showResult ? stage : Stage.idle, key: _headerKey);
    return LayoutBuilder(
      builder: (context, b) {
        final stacked = width >= 600 && size.height > width;
        final dual =
            !stacked && width >= 840 && b.maxWidth >= 728 && !context.largeText;
        final formWidth = (b.maxWidth * .34).clamp(
          304.0,
          math.min(400.0, math.max(304.0, b.maxWidth - 424)),
        );
        final config = ConfigPanel(prefs.draft, locked: locked);
        final result = Consumer(
          builder: (context, ref, _) => Measurement(
            ref.watch(currentProvider),
            compact: !dual,
            live: true,
          ),
        );
        final action = PrimaryAction(showResult ? stage : Stage.idle);
        final short =
            b.maxHeight < 400 || context.largeText && b.maxHeight < 600;
        Widget scroll(Widget child, {Key? key}) =>
            SingleChildScrollView(key: key, child: child);
        Widget formColumn() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [config, const SizedBox(height: 20), action],
        );
        Widget panel(Widget child) => Container(
          decoration: BoxDecoration(
            color: context.colors.surfaceContainerLow,
            borderRadius: panelRadius,
          ),
          padding: EdgeInsets.all(dual ? 24 : 16),
          child: child,
        );
        if (dual) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 24),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: formWidth.toDouble(),
                      child: short
                          ? scroll(formColumn())
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Flexible(
                                  child: scroll(
                                    config,
                                    key: const PageStorageKey('config-scroll'),
                                  ),
                                ),
                                const SizedBox(height: 20),
                                action,
                              ],
                            ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: panel(
                        _PanelTransition(
                          showResult: showResult,
                          child: showResult
                              ? _ResultScroll(
                                  key: ValueKey(testId),
                                  child: result,
                                )
                              : LayoutBuilder(
                                  builder: (context, box) => scroll(
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: box.maxHeight,
                                      ),
                                      child: PathPreview(prefs.draft),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        // Keep the action outside the scroll view. The preview takes spare
        // height, then scrolls with the form as advanced options expand.
        Widget form() {
          const key = PageStorageKey('config-scroll');
          if (!stacked) return scroll(config, key: key);
          return CustomScrollView(
            key: key,
            slivers: [
              SliverToBoxAdapter(child: config),
              SliverPadding(
                padding: const EdgeInsets.only(top: 16),
                sliver: SliverFillRemaining(
                  hasScrollBody: false,
                  child: panel(PathPreview(prefs.draft)),
                ),
              ),
            ],
          );
        }

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: short
                ? scroll(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 16,
                      children: [
                        header,
                        showResult ? panel(result) : config,
                        if (stacked && !showResult)
                          panel(PathPreview(prefs.draft)),
                        action,
                      ],
                    ),
                    key: showResult
                        ? ValueKey(testId)
                        : const PageStorageKey('short-config'),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 16),
                      Expanded(
                        child: _PanelTransition(
                          showResult: showResult,
                          child: showResult
                              ? _ResultScroll(
                                  key: ValueKey(testId),
                                  child: panel(result),
                                )
                              : form(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      action,
                    ],
                  ),
          ),
        );
      },
    );
  }
}

class _ResultScroll extends StatefulWidget {
  const _ResultScroll({super.key, required this.child});
  final Widget child;

  @override
  State<_ResultScroll> createState() => _ResultScrollState();
}

class _ResultScrollState extends State<_ResultScroll> {
  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SingleChildScrollView(controller: _scroll, child: widget.child);
}

class _PanelTransition extends StatelessWidget {
  const _PanelTransition({required this.showResult, required this.child});
  final bool showResult;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(key: ValueKey(showResult), child: child);
    final duration = motion(context, 240);
    if (duration == Duration.zero) return content;
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: const Duration(milliseconds: 150),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [
          for (final outgoing in previous)
            ExcludeFocus(
              child: ExcludeSemantics(child: IgnorePointer(child: outgoing)),
            ),
          ?current,
        ],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: animation.drive(
            Tween(begin: const Offset(0, .018), end: Offset.zero),
          ),
          child: child,
        ),
      ),
      child: content,
    );
  }
}

ButtonStyle _stopButtonStyle(BuildContext context) {
  final c = context.colors;
  final light = c.brightness == Brightness.light;
  return FilledButton.styleFrom(
    backgroundColor: light ? c.error : c.errorContainer,
    foregroundColor: light ? c.onError : c.onErrorContainer,
  );
}

class PrimaryAction extends ConsumerStatefulWidget {
  const PrimaryAction(this.stage, {super.key});
  final Stage stage;
  @override
  ConsumerState<PrimaryAction> createState() => _ActionState();
}

class _ActionState extends ConsumerState<PrimaryAction> {
  bool pending = false;
  Future<void> submit() async {
    if (pending) return;
    final s = ref.read(currentProvider);
    final config = widget.stage == Stage.idle
        ? ref.read(prefsProvider).draft
        : s.config;
    if (!s.stage.active && widget.stage != Stage.idle && s.cooperative) {
      final service = ref.read(cooperativeProvider);
      final peer = service?.peers
          .where(
            (p) =>
                p.host == config.target?.host &&
                p.device.name == config.target?.name,
          )
          .firstOrNull;
      if (service != null && peer != null) {
        requestTest(context, service, peer, config);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.nearbyOffline)));
      }
      return;
    }
    if (config.target == null) {
      await chooseTarget(context, ref, add: true);
      return;
    }
    if ((s.stage.active ? null : config.connectionError) case final error?) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.connectionError(error))),
      );
      return;
    }
    setState(() => pending = true);
    try {
      final engine = ref.read(engineProvider)!;
      if (s.stage.active) {
        await engine.cancel(s.id);
      } else {
        if (ref.read(serverActive)) await engine.stopServer();
        if (!mounted) return;
        ref.read(editingProvider.notifier).state = false;
        await engine.start(config);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.operationFailedRetry)),
        );
      }
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stage = widget.stage;
    final active = stage.active;
    final engine = ref.watch(engineProvider);
    final listening = ref.watch(serverActive);
    final target = ref.watch(prefsProvider.select((p) => p.draft.target));
    final stopping = stage == Stage.cancelling || pending && active;
    final label = stopping
        ? context.l10n.stopping
        : active
        ? context.l10n.stopTest
        : pending
        ? context.l10n.startingConnection
        : listening && target != null
        ? context.l10n.stopServerAndTest
        : stage == Stage.idle
        ? target == null
              ? context.l10n.addTarget
              : context.l10n.startTest
        : stage == Stage.failed
        ? context.l10n.retry
        : context.l10n.testAgain;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (stage != Stage.idle &&
            !active &&
            !ref.watch(currentProvider.select((s) => s.saved)))
          TextButton.icon(
            icon: const Icon(Symbols.save_rounded),
            label: Text(context.l10n.retryHistorySave),
            onPressed: () async {
              try {
                await engine!.retrySave(ref.read(currentProvider).id);
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(context.l10n.saveFailed)),
                  );
                }
              }
            },
          ),
        // Only the secondary action takes up space gradually. The primary
        // action always shows the current stage and stays directly tappable.
        MotionReveal(
          open: !active && stage != Stage.idle,
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                TextButton.icon(
                  onPressed: () =>
                      ref.read(editingProvider.notifier).state = true,
                  icon: const Icon(Symbols.tune_rounded),
                  label: Text(context.l10n.editParameters),
                ),
                if (!active && stage != Stage.idle)
                  TextButton.icon(
                    onPressed: () async {
                      var result = ref.read(currentProvider);
                      // The history detail may have a newer note. A deleted
                      // record can still be shared from its visible result.
                      if (result.saved && engine != null) {
                        try {
                          result = await engine.result(result.id);
                        } catch (_) {
                          // Keep the original in-memory measurement.
                        }
                      }
                      if (context.mounted &&
                          ModalRoute.isCurrentOf(context) == true) {
                        await showReport(context, [result]);
                      }
                    },
                    icon: const Icon(Symbols.share_rounded),
                    label: Text(context.l10n.shareAction),
                  ),
              ],
            ),
          ),
        ),
        FilledButton.icon(
          onPressed: pending || stopping || engine == null && target != null
              ? null
              : submit,
          style: active ? _stopButtonStyle(context) : null,
          icon: Icon(
            stopping || pending
                ? Icons.hourglass_top_rounded
                : active
                ? FilledSymbols.stop_rounded
                : stage != Stage.idle
                ? FilledSymbols.replay_rounded
                : target == null
                ? FilledSymbols.add_rounded
                : FilledSymbols.play_arrow_rounded,
          ),
          label: Text(label),
        ),
      ],
    );
  }
}

class ConfigPanel extends ConsumerWidget {
  const ConfigPanel(this.config, {super.key, required this.locked});
  final Config config;
  final bool locked;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final t = config.target;
    void update(Config cfg) {
      changePrefs(ref, ref.read(prefsProvider).copy(draft: cfg));
      ref.read(editingProvider.notifier).state = true;
    }

    Widget title(String s) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        s,
        style: context.type.labelLarge?.copyWith(color: c.onSurfaceVariant),
      ),
    );
    final large = context.largeText;
    return Material(
      color: c.surfaceContainer,
      borderRadius: groupRadius,
      child: Padding(
        padding: EdgeInsets.all(large ? 12 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.testConfiguration,
                    style: context.type.titleLarge,
                  ),
                ),
                if (!large)
                  Text(
                    config.options.protocol,
                    style: context.type.labelLarge?.copyWith(color: c.primary),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.testTarget,
                    style: context.type.labelLarge?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Symbols.devices_rounded),
                  onPressed: locked
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            settings: const RouteSettings(name: 'lan'),
                            builder: (_) => const LanDevices(),
                          ),
                        ),
                  label: Text(context.l10n.lan),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Material(
              color: c.surface,
              borderRadius: groupRadius,
              child: InkWell(
                onTap: locked
                    ? null
                    : () async {
                        final old = config.target;
                        await chooseTarget(context, ref);
                        if (context.mounted &&
                            ref.read(prefsProvider).draft.target != old) {
                          ref.read(editingProvider.notifier).state = true;
                        }
                      },
                borderRadius: groupRadius,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 16,
                  ),
                  child: Row(
                    spacing: 12,
                    children: [
                      if (!large)
                        Icon(
                          t == null
                              ? Symbols.add_circle_rounded
                              : Symbols.router_rounded,
                          color: c.primary,
                        ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            Text(
                              t?.name ?? context.l10n.addTarget,
                              style: context.type.titleMedium,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              t?.address ?? context.l10n.targetHint,
                              style: context.type.bodyMedium?.copyWith(
                                color: c.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        locked
                            ? Symbols.lock_rounded
                            : Icons.expand_more_rounded,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            NearbyDevices(compact: true, locked: locked),
            const SizedBox(height: 24),
            title(context.l10n.transferDirection),
            _TestSegments<TestDirection>(
              values: TestDirection.values,
              selected: config.mode,
              label: (mode) => mode == TestDirection.bidirectional
                  ? context.l10n.bidirShort
                  : context.l10n.directionLabel(mode),
              semanticLabel: context.l10n.directionLabel,
              onChanged: locked
                  ? null
                  : (mode) => update(config.copy(mode: mode)),
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  context.l10n.testDuration,
                  style: context.type.labelLarge?.copyWith(
                    color: c.onSurfaceVariant,
                  ),
                ),
                TextButton.icon(
                  onPressed: locked
                      ? null
                      : () => _startContinuous(context, ref),
                  icon: const Icon(Symbols.refresh_rounded),
                  label: Text(context.l10n.continuous),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: _TestSegments<int>(
                    values: [
                      ..._presetDurations,
                      if (!_presetDurations.contains(config.seconds))
                        config.seconds,
                    ],
                    selected: config.seconds,
                    label: context.l10n.seconds,
                    semanticLabel: context.l10n.spokenSeconds,
                    onChanged: locked
                        ? null
                        : (seconds) => update(config.copy(seconds: seconds)),
                  ),
                ),
                IconButton(
                  tooltip: context.l10n.customDuration,
                  onPressed: locked
                      ? null
                      : () async {
                          final seconds = await numberDialog(
                            context,
                            context.l10n.testDurationSeconds,
                            config.seconds,
                            60,
                          );
                          if (seconds != null && context.mounted) {
                            update(config.copy(seconds: seconds));
                          }
                        },
                  icon: const Icon(Symbols.edit_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(),
            _AdvancedSection(
              key: const PageStorageKey('client-advanced'),
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l10n.editAdvancedParameters),
                  subtitle: Text(
                    [
                      config.options.protocol,
                      context.l10n.streamCount(config.options.parallel),
                      context.l10n.sampleInterval(config.options.intervalMs),
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.tune_rounded),
                  enabled: !locked,
                  onTap: locked
                      ? null
                      : () async {
                          final options = await editAdvancedOptions(
                            context,
                            config,
                          );
                          if (!context.mounted ||
                              options == null ||
                              ref.read(currentProvider).stage.active) {
                            return;
                          }
                          update(
                            ref
                                .read(prefsProvider)
                                .draft
                                .copy(options: options),
                          );
                        },
                ),
                if (t != null && config.connectionError == null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(config.command, style: context.type.bodySmall),
                    trailing: CopyButton(
                      text: config.command,
                      label: context.l10n.copyCommand,
                    ),
                  ),
              ],
            ),
            if (config.connectionError case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  context.l10n.connectionError(error),
                  style: TextStyle(color: c.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AdvancedSection extends StatefulWidget {
  const _AdvancedSection({super.key, required this.children});
  final List<Widget> children;

  @override
  State<_AdvancedSection> createState() => _AdvancedSectionState();
}

class _AdvancedSectionState extends State<_AdvancedSection> {
  final _header = FocusNode();
  final _details = FocusNode(canRequestFocus: false);
  late bool _open;

  @override
  void initState() {
    super.initState();
    _open = PageStorage.maybeOf(context)?.readState(context) == true;
  }

  void _toggle() {
    if (_open && _details.hasFocus) _header.requestFocus();
    setState(() => _open = !_open);
    PageStorage.maybeOf(context)?.writeState(context, _open);
  }

  @override
  void dispose() {
    _header.dispose();
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        expanded: _open,
        onExpand: _open ? null : _toggle,
        onCollapse: _open ? _toggle : null,
        child: ListTile(
          focusNode: _header,
          onTap: _toggle,
          contentPadding: EdgeInsets.zero,
          title: Text(
            context.l10n.advancedParameters,
            style: context.type.labelLarge,
          ),
          trailing: SpringTransition(
            active: _open,
            spring: MotionSpring.spatialFast,
            builder: (_, value, icon) =>
                Transform.rotate(angle: math.pi * value, child: icon),
            child: const Icon(Icons.expand_more_rounded),
          ),
        ),
      ),
      MotionReveal(
        open: _open,
        child: Focus(
          focusNode: _details,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: widget.children,
          ),
        ),
      ),
    ],
  );
}

const _presetDurations = [10, 30, 60];

/// Direction and duration share the same shape and hit targets.
class _TestSegments<T> extends StatelessWidget {
  const _TestSegments({
    required this.values,
    required this.selected,
    required this.label,
    required this.onChanged,
    required this.semanticLabel,
  });

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final String Function(T) semanticLabel;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.symmetric(horizontal: 2, vertical: 8);
    final style = context.type.labelLarge!;
    final measureStyle = MediaQuery.boldTextOf(context)
        ? style.copyWith(fontWeight: FontWeight.bold)
        : style;
    // A multi-line paragraph measures the widest localized segment at once.
    final labels = values.map(label).toList();
    final width =
        TextPainter.computeWidth(
          text: TextSpan(text: labels.join('\n'), style: measureStyle),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
          locale: Localizations.localeOf(context),
        ).ceilToDouble() +
        padding.horizontal;

    return LayoutBuilder(
      builder: (context, constraints) {
        final slot = constraints.maxWidth / values.length;
        final vertical = slot < math.max(kMinInteractiveDimension, width);
        // Flutter sizes vertical segments to their widest label, even when
        // the surrounding outline stretches to the full panel width.
        final labelWidth = vertical
            ? constraints.maxWidth - padding.horizontal
            : null;
        return SegmentedButton<T>(
          key: ValueKey(vertical),
          direction: vertical ? Axis.vertical : Axis.horizontal,
          expandedInsets: vertical ? null : EdgeInsets.zero,
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            padding: padding,
            // Round the ends by one row, even when four rows form a square.
            shape: vertical
                ? const RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(
                      Radius.circular(kMinInteractiveDimension / 2),
                    ),
                  )
                : null,
          ),
          segments: [
            for (int i = 0; i < values.length; i++)
              ButtonSegment(
                value: values[i],
                label: SizedBox(
                  width: labelWidth,
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    softWrap: false,
                    semanticsLabel: semanticLabel(values[i]),
                  ),
                ),
              ),
          ],
          selected: {selected},
          onSelectionChanged: onChanged == null
              ? null
              : (selection) => onChanged!(selection.single),
        );
      },
    );
  }
}
