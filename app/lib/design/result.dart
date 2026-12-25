import 'package:flutter/material.dart';
import 'package:iperf_gui/design/symbols.dart';
import '../data/models.dart';
import '../data/options.dart';
import 'chart.dart';
import 'copy_button.dart';
import 'motion.dart';
import 'theme.dart';
import '../l10n/strings.dart';

export 'stage_badge.dart';

part 'history_summary.dart';

class PathPreview extends StatelessWidget {
  const PathPreview(this.config, {super.key});
  final Config config;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = config.target;
    Widget endpoint(bool local) => Expanded(
      child: Column(
        spacing: 12,
        children: [
          Container(
            width: 88,
            height: 88,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: local ? c.primaryContainer : c.tertiaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              local ? Symbols.devices_rounded : Symbols.router_rounded,
              size: 44,
              weight: 360,
              color: local ? c.onPrimaryContainer : c.onTertiaryContainer,
            ),
          ),
          Text(
            local
                ? context.l10n.localDevice
                : t?.name ?? context.l10n.testTarget,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: context.type.titleMedium,
          ),
        ],
      ),
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  endpoint(true),
                  Expanded(
                    child: Column(
                      children: [
                        const SizedBox(height: 12),
                        Text(
                          context.l10n.directionLabel(config.mode),
                          style: context.type.labelLarge?.copyWith(
                            color: c.primary,
                          ),
                        ),
                        _DirectionPath(config.mode),
                      ],
                    ),
                  ),
                  endpoint(false),
                ],
              ),
            ),
            const SizedBox(height: 40),
            Text(
              t == null ? context.l10n.addFirstDevice : context.l10n.ready,
              style: context.type.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              t == null ? context.l10n.addTargetDescription : t.address,
              style: context.type.bodyLarge?.copyWith(
                color: c.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Text(
              context.l10n.testSummary(config),
              semanticsLabel: context.l10n.testSummary(config, spoken: true),
              style: context.type.labelLarge?.copyWith(color: c.primary),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keep both endpoints anchored. The dotted line illustrates a selection,
/// never live traffic, so there is just one pass per change of direction.
class _DirectionPath extends StatelessWidget {
  const _DirectionPath(this.mode);
  final TestDirection mode;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.primary;
    final arrow = Icon(Symbols.arrow_forward_rounded, size: 24, color: color);
    return RepaintBoundary(
      child: Row(
        children: [
          if (mode != TestDirection.upload)
            RotatedBox(quarterTurns: 2, child: arrow)
          else
            const SizedBox.square(dimension: 24),
          Expanded(
            child: SpringTransition(
              spring: MotionSpring.spatial,
              trigger: mode,
              builder: (_, value, _) => CustomPaint(
                size: const Size(double.infinity, 24),
                painter: _FlowDots(mode, color, value.clamp(0.0, 1.0)),
              ),
            ),
          ),
          if (mode != TestDirection.download)
            arrow
          else
            const SizedBox.square(dimension: 24),
        ],
      ),
    );
  }
}

class _FlowDots extends CustomPainter {
  const _FlowDots(this.mode, this.color, this.progress);
  final TestDirection mode;
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final count = (size.width / 14).ceil();
    final paint = Paint();
    for (var i = 0; i < count; i++) {
      final x = (i + .5) / count;
      final distance = switch (mode) {
        TestDirection.upload => x,
        TestDirection.download => 1 - x,
        TestDirection.bidirectional => (2 * x - 1).abs(),
      };
      final offset = (distance - (progress * 1.5 - .25)).abs();
      final wave = (1 - offset * 4).clamp(0.0, 1.0);
      final base = .35 + .5 * distance;
      paint.color = color.withValues(alpha: base + (1 - base) * wave);
      canvas.drawCircle(
        Offset(x * size.width, size.height / 2),
        2.5 + wave,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_FlowDots oldDelegate) =>
      oldDelegate.mode != mode ||
      oldDelegate.color != color ||
      oldDelegate.progress != progress;
}

Widget _transferArrow(
  TestDirection mode,
  Color color, {
  bool vertical = false,
  double size = 24,
}) => RotatedBox(
  quarterTurns: switch (mode) {
    TestDirection.upload => vertical ? 3 : 0,
    TestDirection.download => vertical ? 1 : 2,
    TestDirection.bidirectional => vertical ? 1 : 0,
  },
  child: Icon(
    mode == TestDirection.bidirectional
        ? Symbols.swap_horiz_rounded
        : Symbols.arrow_forward_rounded,
    color: color,
    size: size,
  ),
);

class TransferRoute extends StatelessWidget {
  const TransferRoute(
    this.config, {
    super.key,
    this.prominent = false,
    this.maxLines = 2,
  });

  final Config config;
  final bool prominent;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final local = l.localDevice;
    final peer = config.target!.name;
    final style = prominent
        ? context.type.titleLarge
        : context.type.titleMedium;
    // Match PathPreview and keep the arrow visible even if the peer is truncated.
    return Text.rich(
      TextSpan(
        text: local,
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: _transferArrow(
                config.mode,
                context.colors.primary,
                size: prominent ? (maxLines == null ? 24 : 21) : 20,
              ),
            ),
          ),
          TextSpan(text: peer),
        ],
      ),
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? TextOverflow.clip : TextOverflow.ellipsis,
      semanticsLabel: '$local · ${l.directionLabel(config.mode)} · $peer',
    );
  }
}

Future<void> showTransferAddress(
  BuildContext context,
  Config config, {
  String? command,
}) {
  final address = config.target!.address;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: TransferRoute(config, prominent: true, maxLines: null),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(address),
          if (command != null) ...[
            const Divider(height: 32),
            SelectableText(command, style: ctx.type.bodySmall),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.pop(ctx);
            copyFromDialog(context, address);
          },
          child: Text(context.l10n.copyAddress),
        ),
      ],
    ),
  );
}

class Measurement extends StatefulWidget {
  const Measurement(
    this.snapshot, {
    super.key,
    this.compact = false,
    this.live = false,
  }) : history = false;
  const Measurement.history(this.snapshot, {super.key})
    : history = true,
      live = false,
      compact = false;

  final Snapshot snapshot;
  final bool history;
  final bool compact;
  final bool live;
  @override
  State<Measurement> createState() => _MeasurementState();
}

class _MeasurementState extends State<Measurement> {
  bool showDownload = false;

  @override
  void didUpdateWidget(Measurement oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapshot.id != widget.snapshot.id) showDownload = false;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final compact = widget.compact;
    final history = widget.history;
    final cfg = s.config;
    final c = context.colors;
    final t = context.type;
    final done = s.stage == Stage.completed;
    final download = s.download;
    final selectedDownload = cfg.bidirectional && showDownload;
    final samples = selectedDownload
        ? download?.samples ?? const <Sample>[]
        : s.samples;
    final received = selectedDownload ? download?.received : s.received;
    final sent = selectedDownload ? download?.sent : s.sent;
    final mean = selectedDownload ? download?.mean : s.mean;
    final bytes = selectedDownload ? download?.bytes ?? 0 : s.bytes;
    final quality = selectedDownload
        ? download?.quality ?? const FlowQuality()
        : s.quality;
    final incomplete = selectedDownload
        ? download?.incomplete ?? false
        : s.incomplete;
    final elapsed = samples.lastOrNull?.end;
    final rate = done ? received ?? sent : samples.lastOrNull?.bps;
    final unit = (samples.firstOrNull?.bps ?? rate ?? 0) >= 1e9
        ? RateUnit.giga
        : RateUnit.mega;
    final hasData = rate != null;
    final direction = cfg.bidirectional
        ? (showDownload ? context.l10n.download : context.l10n.upload)
        : context.l10n.directionLabel(cfg.mode);
    final label = done
        ? received != null
              ? context.l10n.receiverAverageRate
              : context.l10n.senderAverageRate
        : s.stage.partial
        ? context.l10n.partialResults
        : selectedDownload || cfg.reverse
        ? context.l10n.localReceiveRate
        : context.l10n.localSendRate;
    final name = cfg.target!.name;
    final address = cfg.target!.address;
    final time = context.l10n.durationProgress(
      done ? cfg.seconds : elapsed?.round() ?? 0,
      cfg.seconds,
    );
    String formatRate(double? value) {
      final rateUnit = (value ?? 0) >= 1e9 ? RateUnit.giga : RateUnit.mega;
      return value == null
          ? '—'
          : '${rateUnit.number(value)} ${rateUnit.label}';
    }

    Widget directions(BuildContext context, BoxConstraints box) {
      final vertical = context.largeText;
      Widget directionLabel(String name, double? value) {
        final label = Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            Text(name),
            Text(
              formatRate(value),
              style: t.labelSmall?.copyWith(fontFeatures: numbers),
            ),
          ],
        );
        if (!vertical) return label;
        // In a scroll view vertical segments use their intrinsic width. Make
        // the entire row tappable and keep the values clear of the end caps.
        return SizedBox(
          width: box.maxWidth,
          child: Padding(padding: const EdgeInsets.all(8), child: label),
        );
      }

      return SegmentedButton<bool>(
        key: ValueKey(vertical),
        expandedInsets: vertical ? null : EdgeInsets.zero,
        showSelectedIcon: false,
        direction: vertical ? Axis.vertical : Axis.horizontal,
        style: vertical
            ? SegmentedButton.styleFrom(
                padding: EdgeInsets.zero,
                shape: const RoundedRectangleBorder(borderRadius: groupRadius),
              )
            : null,
        segments: [
          ButtonSegment(
            value: false,
            label: directionLabel(
              context.l10n.uploadResults,
              done ? s.received ?? s.sent : s.samples.lastOrNull?.bps,
            ),
          ),
          ButtonSegment(
            value: true,
            label: directionLabel(
              context.l10n.downloadResults,
              done
                  ? download?.received ?? download?.sent
                  : download?.samples.lastOrNull?.bps,
            ),
          ),
        ],
        selected: {showDownload},
        onSelectionChanged: (v) => setState(() => showDownload = v.single),
      );
    }

    Widget stat(String title, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          title,
          style: (history ? t.bodySmall : t.bodyMedium)?.copyWith(
            color: c.onSurfaceVariant,
          ),
        ),
        Text(value, style: t.titleMedium?.copyWith(fontFeatures: numbers)),
      ],
    );
    final totals = [
      if (!done || !s.cooperative || sent != null && received != null)
        stat(
          done
              ? context.l10n.sender
              : incomplete
              ? context.l10n.averageMissingSamples
              : context.l10n.averageRate,
          (done ? sent : mean) == null
              ? '—'
              : '${unit.number(done ? sent : mean)} ${unit.label}',
        ),
      stat(context.l10n.transferred, hasData ? volume(bytes) : '—'),
    ];
    final additional = [
      if (history && !done) stat(context.l10n.testTime, time),
      if (quality.retransmits case final retransmits?)
        stat(
          context.l10n.tcpRetransmits,
          context.l10n.retransmitValue(retransmits),
        ),
      if (quality.jitter case final jitter?)
        stat(context.l10n.udpJitter, '${jitter.toStringAsFixed(3)} ms'),
      if (quality.lost case final lost?)
        stat(context.l10n.udpLoss, switch (quality.packets) {
          final int packets when packets > 0 => context.l10n.packetLoss(
            lost,
            packets,
            (lost * 100 / packets).toStringAsFixed(2),
          ),
          _ => context.l10n.lostPackets(lost),
        }),
    ];
    late final stats = Wrap(
      spacing: compact ? 20 : 40,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      children: [
        if (!compact) stat(context.l10n.testTime, time),
        ...totals,
        ...additional,
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!history)
          Row(
            children: [
              if (compact) ...[
                _transferArrow(cfg.mode, c.primary, vertical: true),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    if (compact)
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.titleMedium,
                      )
                    else
                      TransferRoute(cfg),
                    Tooltip(
                      message: address,
                      child: Text(
                        address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(color: c.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: context.l10n.viewAndCopyAddress,
                icon: const Icon(Symbols.info_rounded),
                onPressed: () => showTransferAddress(context, cfg),
              ),
            ],
          ),
        if (s.stage == Stage.failed || s.stage == Stage.interrupted)
          Container(
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: c.errorContainer,
              borderRadius: groupRadius,
            ),
            child: Text(
              context.l10n.testError(s),
              style: t.bodyLarge?.copyWith(color: c.onErrorContainer),
            ),
          ),
        if (!history) ...[
          const SizedBox(height: 12),
          Text(
            [
              cfg.options.protocol,
              context.l10n.directionLabel(cfg.mode),
              context.l10n.streamCount(cfg.options.parallel),
            ].join(' · '),
            style: t.labelMedium?.copyWith(color: c.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
        ],
        if (cfg.bidirectional) ...[
          LayoutBuilder(builder: directions),
          const SizedBox(height: 12),
        ],
        if (history)
          _HistorySummary(
            label: label,
            value: hasData ? unit.number(rate) : null,
            unit: unit.label,
            totals: totals,
            additional: additional,
          )
        else
          DecoratedBox(
            decoration: BoxDecoration(
              color: c.surfaceContainer,
              borderRadius: groupRadius,
            ),
            child: Padding(
              padding: EdgeInsets.all(compact ? 14 : 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        AnimatedSwitcher(
                          duration: widget.live
                              ? motion(context)
                              : Duration.zero,
                          child: Text(
                            label,
                            key: ValueKey(label),
                            style: t.labelLarge?.copyWith(
                              color: c.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (compact)
                          Text(
                            time,
                            semanticsLabel: context.l10n.testTimeDescription(
                              time,
                            ),
                            style: t.bodySmall?.copyWith(
                              color: c.onSurfaceVariant,
                              fontFeatures: numbers,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Semantics(
                    liveRegion: done && widget.live,
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.end,
                      spacing: 10,
                      children: [
                        if (hasData) ...[
                          Text(
                            unit.number(rate),
                            style: (compact ? t.displayMedium : t.displayLarge)
                                ?.copyWith(color: c.primary),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              unit.label,
                              style: t.titleMedium?.copyWith(
                                color: c.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ] else
                          Text(
                            s.stage == Stage.running && cfg.options.omit > 0
                                ? context.l10n.warmingUp
                                : s.stage.active
                                ? context.l10n.waitingForSamples
                                : context.l10n.noSamples,
                            style: t.headlineSmall,
                          ),
                      ],
                    ),
                  ),
                  _MeasurementProgress(
                    key: ValueKey((s.id, selectedDownload)),
                    value: done
                        ? 1
                        : s.stage == Stage.starting ||
                              (s.stage == Stage.running && elapsed == null)
                        ? null
                        : ((elapsed ?? 0) / cfg.seconds).clamp(0, 1),
                    live: widget.live,
                    running: s.stage == Stage.running,
                    seconds: cfg.seconds,
                    intervalMs: cfg.options.intervalMs,
                  ),
                ],
              ),
            ),
          ),
        if (!history && (!compact || samples.isEmpty)) ...[
          const SizedBox(height: 16),
          stats,
        ],
        if (samples.isNotEmpty) ...[
          SizedBox(height: compact ? 16 : 24),
          if (!history && !compact) ...[
            const Divider(),
            const SizedBox(height: 20),
          ],
          ThroughputChart(
            key: ValueKey((s.id, showDownload)),
            samples: samples,
            liveInterval: widget.live && s.stage == Stage.running
                ? Duration(milliseconds: cfg.options.intervalMs)
                : null,
            seconds: cfg.seconds,
            unit: unit,
            direction: direction,
          ),
        ],
        if (samples.isNotEmpty || (history && !s.cooperative)) ...[
          if (history) ...[
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 5),
          ] else
            SizedBox(height: compact ? 4 : 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (samples.isNotEmpty)
                TextButton.icon(
                  icon: Icon(
                    Symbols.table_rows_rounded,
                    size: history ? 18 : null,
                  ),
                  label: Text(context.l10n.viewIntervalData),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    useSafeArea: true,
                    builder: (ctx) => SafeArea(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          Text(
                            context.l10n.intervalData,
                            style: ctx.type.titleLarge,
                          ),
                          Text(
                            ctx.l10n.intervalDetails(direction, samples.length),
                            style: ctx.type.bodyMedium,
                          ),
                          const SizedBox(height: 12),
                          for (final interval in samples)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                ctx.l10n.intervalRange(
                                  interval.start.toStringAsFixed(3),
                                  interval.end.toStringAsFixed(3),
                                ),
                              ),
                              subtitle: Text(
                                '${unit.number(interval.bps)} ${unit.label}  ·  ${volume(interval.bytes)}',
                                style: ctx.type.bodyLarge?.copyWith(
                                  color: ctx.colors.primary,
                                  fontFeatures: numbers,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (history && !s.cooperative)
                Tooltip(
                  message: cfg.command,
                  child: CopyButton(
                    text: cfg.command,
                    label: context.l10n.copyCommand,
                    showLabel: true,
                  ),
                ),
            ],
          ),
          if (compact) ...[const Divider(), const SizedBox(height: 16), stats],
        ],
      ],
    );
  }
}

class _MeasurementProgress extends StatefulWidget {
  const _MeasurementProgress({
    super.key,
    required this.value,
    required this.live,
    required this.running,
    required this.seconds,
    required this.intervalMs,
  });
  final double? value;
  final bool live, running;
  final int seconds, intervalMs;

  @override
  State<_MeasurementProgress> createState() => _MeasurementProgressState();
}

class _MeasurementProgressState extends State<_MeasurementProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress;
  bool _motion = false;

  @override
  void initState() {
    super.initState();
    // Reopening a live test or changing direction starts at the current sample.
    _progress = AnimationController(vsync: this, value: widget.value ?? 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!_motion) _progress.value = widget.value ?? 0;
  }

  @override
  void didUpdateWidget(_MeasurementProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.value;
    if (!_motion ||
        !widget.live ||
        !widget.running ||
        target == null ||
        widget.seconds != oldWidget.seconds ||
        target < _progress.value) {
      _progress.value = target ?? 0;
      return;
    }
    if (target == oldWidget.value) return;
    // Move at one test second per second, never past the latest report.
    // Coalesced reports should not leave a backlog of old animations.
    final remaining =
        Duration(seconds: widget.seconds) * (target - _progress.value);
    final interval = Duration(milliseconds: widget.intervalMs);
    _progress.animateTo(
      target,
      duration: remaining < interval ? remaining : interval,
      curve: Curves.linear,
    );
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget bar(double? fraction) => LinearProgressIndicator(
      value: fraction,
      semanticsLabel: context.l10n.testProgress,
      borderRadius: BorderRadius.circular(8),
      minHeight: 6,
    );
    if (!_motion || !widget.live) return bar(widget.value ?? 0);
    if (widget.value == null) return bar(null);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _progress,
        builder: (_, _) => bar(_progress.value),
      ),
    );
  }
}
