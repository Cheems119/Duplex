import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';

import '../data/models.dart';
import '../l10n/strings.dart';
import 'theme.dart';

/// Keep the title and controls fixed even when the next label needs more room.
class TestHeader extends StatelessWidget {
  const TestHeader(this.stage, {super.key, this.roundTitle});

  final Stage stage;
  final String? roundTitle;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final label = roundTitle ?? strings.networkTest;
    final title = Text(
      label,
      style: roundTitle == null
          ? context.type.headlineSmall
          : context.type.titleMedium?.copyWith(fontFeatures: numbers),
    );
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.localeOf(context),
      text: TextSpan(
        text: Stage.values.map(strings.stageLabel).join('\n'),
        style: context.type.labelLarge,
      ),
    )..layout();
    final widest = painter.width.ceilToDouble() + 48;
    // A single line excludes the extra leading of multi-line CJK fallback.
    painter.text = TextSpan(text: strings.idle, style: context.type.labelLarge);
    painter.layout();
    final diameter = math.max(16.0, painter.height) + 12;
    painter.text = TextSpan(text: label, style: title.style);
    painter.layout();
    final titleWidth = painter.width.ceilToDouble();
    painter.dispose();

    return LayoutBuilder(
      builder: (context, box) {
        // Spatial Fast overshoots the travelling distance by just under 10%.
        final stacked =
            titleWidth + 8 + widest + (widest - diameter) * .1 > box.maxWidth;
        final badge = Align(
          alignment: Alignment.centerRight,
          child: _LiveBadge(stage, diameter),
        );
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [title, badge],
          );
        }
        return Row(
          children: [
            title,
            const SizedBox(width: 8),
            Expanded(child: badge),
          ],
        );
      },
    );
  }
}

typedef _Colors = (Color, Color);

_Colors _colors(Stage stage, BuildContext context) {
  final theme = Theme.of(context);
  final c = theme.colorScheme;
  if (stage == Stage.completed) {
    final success = theme.extension<SuccessColors>()!;
    return (success.container, success.onContainer);
  }
  return switch (stage) {
    Stage.failed || Stage.interrupted => (c.errorContainer, c.onErrorContainer),
    Stage.cancelled => (c.secondaryContainer, c.onSecondaryContainer),
    Stage.idle => (c.surfaceContainerHigh, c.onSurfaceVariant),
    _ => (c.primaryContainer, c.onPrimaryContainer),
  };
}

class _LiveBadge extends StatefulWidget {
  const _LiveBadge(this.stage, this.diameter);
  final Stage stage;
  final double diameter;

  @override
  State<_LiveBadge> createState() => _LiveBadgeState();
}

class _LiveBadgeState extends State<_LiveBadge>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // Material 3 Expressive Spatial Fast and Effects Fast, normalized to 0..1.
  static final _spatial = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 800,
    ratio: .6,
  );
  static final _effect = SpringSimulation(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 3800),
    0,
    1,
    0,
  );
  static const _tolerance = Tolerance(distance: .001, velocity: .01);
  static final _open = SpringSimulation(
    _spatial,
    0,
    1,
    0,
    tolerance: _tolerance,
  );

  late final Ticker _ticker;
  late Stage _visible = widget.stage;
  late SpringSimulation _close;
  bool _enabled = false;
  double _extent = 1, _velocity = 0, _alpha = 1, _startAlpha = 1;
  double _lead = 0;
  double? _closedAt;
  _Colors? _from;
  double _tint = 1;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!_enabled) _finish();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden && _ticker.isActive) {
      setState(_finish);
    }
  }

  @override
  void didUpdateWidget(_LiveBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.stage == oldWidget.stage) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!_enabled ||
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused ||
        widget.stage == Stage.failed ||
        widget.stage == Stage.interrupted) {
      _finish();
      return;
    }
    // While closing, the latest stage replaces the destination, never queues.
    if (_ticker.isActive && _closedAt == null) return;
    _ticker.stop();
    if (_extent == 0) {
      _switchAt(0);
    } else {
      // Give the text a short head start. A reversal keeps its velocity.
      _lead = _closedAt != null ? 0 : .030;
      _close = SpringSimulation(_spatial, _extent, 0, _velocity);
      _startAlpha = _alpha;
      _closedAt = null;
    }
    _ticker.start();
  }

  _Colors get _paint {
    final target = _colors(_visible, context);
    final from = _from;
    if (from == null || _tint == 1) return target;
    return (
      Color.lerp(from.$1, target.$1, _tint)!,
      Color.lerp(from.$2, target.$2, _tint)!,
    );
  }

  void _switchAt(double time) {
    _from = _paint;
    _visible = widget.stage;
    _closedAt = time;
    _tint = _extent = _velocity = _alpha = 0;
  }

  void _tick(Duration elapsed) {
    final t = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    setState(() {
      final closedAt = _closedAt;
      if (closedAt == null) {
        final travel = math.max(0.0, t - _lead);
        _extent = _close.x(travel);
        _velocity = _close.dx(travel);
        _alpha = _startAlpha * (1 - _effect.x(t));
        // The circle is a hard geometry limit. Never rebound across it.
        if (_extent <= 0 || travel >= .14) _switchAt(t);
        return;
      }
      final tintTime = t - closedAt;
      _tint = _effect.x(tintTime);
      // Start opening when the tint is ~91% settled. Reveal the label only
      // once there is space between the moving indicator and the right edge.
      final opening = math.max(0.0, tintTime - .065);
      _extent = _open.x(opening);
      _velocity = _open.dx(opening);
      _alpha = _effect.x(math.max(0.0, opening - .095));
      if (_open.isDone(opening)) _finish();
    });
  }

  void _finish() {
    _ticker.stop();
    _visible = widget.stage;
    _from = null;
    _closedAt = null;
    _velocity = 0;
    _tint = _extent = _alpha = 1;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: context.l10n.stageLabel(widget.stage),
    excludeSemantics: true,
    child: StageBadge._(_visible, _paint, widget.diameter, _extent, _alpha),
  );
}

/// History uses the settled badge directly, without a ticker or live region.
class StageBadge extends StatelessWidget {
  const StageBadge(this.stage, {super.key})
    : _palette = null,
      _diameter = 0,
      _extent = 1,
      _alpha = 1;
  const StageBadge._(
    this.stage,
    this._palette,
    this._diameter,
    this._extent,
    this._alpha,
  );

  final Stage stage;
  final _Colors? _palette;
  final double _diameter, _extent, _alpha;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = _palette ?? _colors(stage, context);
    final inset = (_diameter - 16) / 2;
    final padding = inset + (12 - inset) * _extent;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: background,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: padding, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomPaint(
              size: const Size.square(16),
              painter: _LampPainter(stage, foreground, background),
            ),
            Flexible(
              child: ClipRect(
                child: Align(
                  widthFactor: _extent,
                  heightFactor: 1,
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Opacity(
                      opacity: _alpha,
                      child: Text(
                        context.l10n.stageLabel(stage),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.type.labelLarge?.copyWith(
                          color: foreground,
                        ),
                      ),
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

// Keep the lamp visible even when a device cannot render the filled icon font.
// The original 16 dp icon uses a 20-unit circle on a 24-unit grid.
class _LampPainter extends CustomPainter {
  const _LampPainter(this.stage, this.foreground, this.background);

  final Stage stage;
  final Color foreground, background;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()..color = foreground;
    canvas.drawCircle(const Offset(12, 12), 10, paint);
    paint.color = background;
    switch (stage) {
      case Stage.completed:
        canvas.drawPath(
          Path()
            ..moveTo(7, 12)
            ..lineTo(10.5, 15.5)
            ..lineTo(17, 9),
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      case Stage.failed:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(11, 6, 13, 13),
            const Radius.circular(1),
          ),
          paint,
        );
        canvas.drawCircle(const Offset(12, 17), 1, paint);
      case Stage.cancelled || Stage.interrupted:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(8, 8, 16, 16),
            const Radius.circular(1),
          ),
          paint,
        );
      default:
        break;
    }
  }

  @override
  bool shouldRepaint(_LampPainter oldDelegate) =>
      stage != oldDelegate.stage ||
      foreground != oldDelegate.foreground ||
      background != oldDelegate.background;
}
