import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/models.dart';
import 'theme.dart';
import '../l10n/strings.dart';

class ThroughputChart extends StatefulWidget {
  const ThroughputChart({
    super.key,
    required this.samples,
    required this.seconds,
    required this.unit,
    required this.direction,
    this.liveInterval,
  });

  /// Only a running measurement has a cadence. All other views render in full.
  final Duration? liveInterval;
  final List<Sample> samples;
  final int seconds;
  final RateUnit unit;
  final String direction;
  @override
  State<ThroughputChart> createState() => _ChartState();
}

extension _IntervalTime on Sample {
  double get midpoint => (start + end) / 2;
}

bool _adjacent(Sample a, Sample b) =>
    b.end > a.end && (b.start - a.end).abs() < .01;

bool _connected(List<Sample> data, int a, int b) {
  for (int i = math.min(a, b); i < math.max(a, b); i++) {
    if (!_adjacent(data[i], data[i + 1])) return false;
  }
  return true;
}

class _ChartState extends State<ThroughputChart> with TickerProviderStateMixin {
  // The reveal position is in measurement seconds, independent of viewport,
  // axis range and path length. Never extrapolate past a received interval.
  late final _head = AnimationController.unbounded(vsync: this, value: _end);
  late final AnimationController _marker;
  // Absorb sub-10 ms reporting jitter without stretching partial results.
  bool get _atLimit =>
      (widget.samples.lastOrNull?.end ?? 0) >= widget.seconds - .01;

  double get _end {
    final last = widget.samples.lastOrNull;
    if (last == null) return 0;
    // Keep the next half-interval free for the incoming cubic. A closed
    // trace can safely continue horizontally to the final interval boundary.
    return widget.liveInterval == null || _atLimit ? last.end : last.midpoint;
  }

  int get _lastVisible =>
      widget.samples.lastIndexWhere((s) => s.midpoint <= _head.value);
  bool _motion = false;

  @override
  void initState() {
    super.initState();
    _marker = AnimationController.unbounded(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!_motion) {
      _head.value = _end;
      if (cursor != null) _marker.value = widget.samples[cursor!].midpoint;
    }
  }

  @override
  void didUpdateWidget(ThroughputChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final data = widget.samples;
    final old = oldWidget.samples;
    final interval = widget.liveInterval;
    if (cursor != null && cursor! >= data.length) cursor = null;
    if (!_motion ||
        interval == null ||
        oldWidget.liveInterval != interval ||
        old.isEmpty ||
        data.length < old.length ||
        data[old.length - 1].end != old.last.end) {
      _head.value = _end;
      return;
    }
    // Rebuilds and updates to the other direction must not restart the sweep.
    if (data.length == old.length) return;
    if (!_connected(data, old.length - 1, data.length - 1)) {
      _head.value = _end;
      return;
    }
    // Retarget from the current position if reports arrive early or batched.
    // Bound visual lag to one reporting interval, even after a stall.
    _head.animateTo(_end, duration: interval, curve: Curves.linear);
  }

  @override
  void dispose() {
    _head.dispose();
    _marker.dispose();
    super.dispose();
  }

  int? cursor;
  bool focused = false;
  void select(int? index) {
    final previous = cursor;
    if (index == previous) return;
    if (index == null) {
      _marker.stop();
    } else {
      final data = widget.samples;
      final target = data[index].midpoint;
      if (_motion && previous != null && _connected(data, previous, index)) {
        // Retarget from the current position, even during a rapid reversal.
        _marker.animateTo(
          target,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
        );
      } else {
        _marker.value = target;
      }
    }
    setState(() => cursor = index);
  }

  @override
  Widget build(BuildContext context) {
    final samples = widget.samples;
    final unit = widget.unit;
    final c = context.colors;
    final selected = cursor != null && cursor! < samples.length
        ? samples[cursor!]
        : null;
    final peak = samples.fold<double>(
      0,
      (m, p) => math.max(m, p.bps / unit.factor),
    );
    final top = _axisTop(peak);
    final maxTime = _atLimit ? samples.last.end : widget.seconds.toDouble();
    String detail(Sample s) {
      final range = context.l10n.intervalRange(
        s.start.toStringAsFixed(2),
        s.end.toStringAsFixed(2),
      );
      return '$range   ${unit.number(s.bps)} ${unit.label}';
    }

    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 500;
        final shortWindow = MediaQuery.sizeOf(context).height < 850;
        final scale = MediaQuery.textScalerOf(context).scale(12);
        final left = top.toString().length * scale * .68 + 12;
        final height =
            (narrow
                ? 176.0
                : shortWindow
                ? 204.0
                : 260.0) +
            (scale - 12) * 2;
        final plot = Rect.fromLTRB(
          left,
          scale,
          box.maxWidth - scale * 1.5,
          height - scale * 2,
        );
        void locate(Offset p) {
          if (samples.isEmpty) return;
          final t = (p.dx - plot.left) / plot.width * maxTime;
          final last = _lastVisible;
          if (last < 0 ||
              p.dx < plot.left - 6 ||
              t > _head.value + 6 * maxTime / plot.width) {
            select(null);
            return;
          }
          // Use interval boundaries, including for unequal durations. Only
          // select a midpoint once the sweep has reached it.
          final time = t.clamp(0.0, _head.value);
          for (int i = last; i >= 0; i--) {
            final s = samples[i];
            if (time < s.start) continue;
            final joining =
                i + 1 < samples.length && _adjacent(s, samples[i + 1]);
            select(time <= s.end || joining ? i : null);
            return;
          }
          select(null);
        }

        return Semantics(
          label: context.l10n.chartDescription(
            widget.direction,
            samples.length,
            '${unit.number(peak * unit.factor)} ${unit.label}',
          ),
          value: selected == null ? null : detail(selected),
          child: Focus(
            onFocusChange: (v) {
              setState(() => focused = v);
              if (!v) select(null);
            },
            onKeyEvent: (node, event) {
              if (event is KeyUpEvent || samples.isEmpty) {
                return KeyEventResult.ignored;
              }
              final delta = event.logicalKey == LogicalKeyboardKey.arrowLeft
                  ? -1
                  : event.logicalKey == LogicalKeyboardKey.arrowRight
                  ? 1
                  : 0;
              if (delta == 0) return KeyEventResult.ignored;
              final last = _lastVisible;
              if (last < 0) return KeyEventResult.ignored;
              select(
                ((cursor ?? (delta == 1 ? -1 : last + 1)) + delta).clamp(
                  0,
                  last,
                ),
              );
              return KeyEventResult.handled;
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text(
                      context.l10n.throughput,
                      style: context.type.titleMedium,
                    ),
                    Text(
                      '${widget.direction} · ${unit.label}',
                      style: context.type.labelLarge?.copyWith(
                        color: c.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                MouseRegion(
                  cursor: SystemMouseCursors.precise,
                  onHover: (e) => locate(e.localPosition),
                  onExit: (_) => select(null),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => locate(d.localPosition),
                    onHorizontalDragUpdate: (d) => locate(d.localPosition),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: focused
                            ? Border.all(color: c.primary, width: 2)
                            : null,
                      ),
                      child: CustomPaint(
                        painter: _Grid(plot, maxTime, top, c, scale, narrow),
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: Size(box.maxWidth, height),
                            painter: _Trace(
                              samples,
                              plot,
                              maxTime,
                              top * unit.factor,
                              selected == null ? null : _marker,
                              c.primary,
                              _head,
                              _end,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Text(
                  selected != null
                      ? detail(selected)
                      : samples.isEmpty
                      ? context.l10n.noIntervalData
                      : context.l10n.chartHint(samples.length),
                  style: context.type.bodySmall?.copyWith(
                    color: c.onSurfaceVariant,
                    fontFeatures: numbers,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

int _axisTop(double peak) {
  final step = math
      .pow(
        10,
        math.max(0, (math.log(math.max(1, peak / 4)) / math.ln10).floor()),
      )
      .toInt();
  return 4 * step * math.max<int>(1, (peak / 4 / step).ceil());
}

/// Static traces share both axes, but each ends at its last measured interval.
class ComparisonChart extends StatelessWidget {
  const ComparisonChart({
    super.key,
    required this.a,
    required this.b,
    required this.seconds,
    required this.unit,
  });
  final List<Sample> a, b;
  final int seconds;
  final RateUnit unit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final peak = a
        .followedBy(b)
        .fold<double>(0, (m, s) => math.max(m, s.bps / unit.factor));
    final top = _axisTop(peak);
    final horizon = math.max(
      seconds.toDouble(),
      math.max(a.lastOrNull?.end ?? 0.0, b.lastOrNull?.end ?? 0.0),
    );
    final scale = MediaQuery.textScalerOf(context).scale(12);
    return LayoutBuilder(
      builder: (context, box) {
        final narrow = box.maxWidth < 500;
        final height = (narrow ? 176.0 : 232.0) + (scale - 12) * 2;
        final plot = Rect.fromLTRB(
          top.toString().length * scale * .68 + 12,
          scale,
          box.maxWidth - scale * 1.5,
          height - scale * 2,
        );
        _Trace trace(
          List<Sample> samples,
          Color color, {
          required bool second,
        }) {
          final end = samples.lastOrNull?.end ?? 0.0;
          return _Trace(
            samples,
            plot,
            horizon,
            top * unit.factor,
            null,
            color,
            AlwaysStoppedAnimation(end),
            end,
            series: second ? _Series.b : _Series.a,
          );
        }

        return CustomPaint(
          painter: _Grid(plot, horizon, top, c, scale, narrow),
          child: CustomPaint(
            size: Size(box.maxWidth, height),
            painter: trace(a, c.seriesA, second: false),
            foregroundPainter: trace(b, c.seriesB, second: true),
          ),
        );
      },
    );
  }
}

class _Grid extends CustomPainter {
  _Grid(this.plot, this.seconds, this.top, this.c, this.fontSize, this.narrow);
  final Rect plot;
  final double seconds, fontSize;
  final int top;
  final ColorScheme c;
  final bool narrow;
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = c.outlineVariant.withValues(alpha: .65);
    void label(String text, Offset pos, {bool right = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'Google Sans',
            fontSize: fontSize,
            color: c.onSurfaceVariant,
            fontFeatures: numbers,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          (pos.dx - tp.width * (right ? 1 : .5)).clamp(
            0,
            size.width - tp.width,
          ),
          pos.dy - tp.height / 2,
        ),
      );
      tp.dispose();
    }

    for (int i = 0; i <= 4; i++) {
      final y = plot.bottom - plot.height * i / 4;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      label('${top * i ~/ 4}', Offset(plot.left - 8, y), right: true);
    }
    final count = math.min(seconds.round(), narrow || fontSize > 16 ? 2 : 5);
    for (int i = 0; i <= count; i++) {
      label(
        '${(seconds * i / count).round()} s',
        Offset(plot.left + plot.width * i / count, plot.bottom + fontSize),
      );
    }
  }

  @override
  bool shouldRepaint(_Grid old) =>
      old.plot != plot ||
      old.seconds != seconds ||
      old.top != top ||
      old.c != c ||
      old.fontSize != fontSize ||
      old.narrow != narrow;
}

enum _Series { a, b }

class ChartKey extends StatelessWidget {
  const ChartKey(this.label, {super.key, required this.second});
  final String label;
  final bool second;

  @override
  Widget build(BuildContext context) {
    final ink = second ? context.colors.seriesB : context.colors.seriesA;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 7,
      children: [
        Transform.rotate(
          angle: second ? math.pi / 4 : 0,
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: ink,
              shape: second ? BoxShape.rectangle : BoxShape.circle,
            ),
          ),
        ),
        Flexible(
          child: Text(
            label,
            style: context.type.labelLarge?.copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}

class _Trace extends CustomPainter {
  _Trace(
    this.data,
    this.plot,
    this.seconds,
    this.maxRate,
    this.marker,
    this.color,
    this.head,
    this.end, {
    this.series,
  }) : super(repaint: Listenable.merge([head, marker])) {
    // Cache both paths once per snapshot, outside the animation's paint loop.
    for (var i = 0; i < data.length;) {
      final left = _x(data[i].start);
      var p = point(data[i]);
      final line = Path()
        ..moveTo(left, p.dy)
        ..lineTo(p.dx, p.dy);
      while (++i < data.length && _adjacent(data[i - 1], data[i])) {
        final next = point(data[i]);
        final dx = (next.dx - p.dx) / 3;
        // Cubic Hermite with horizontal tangents at samples. X is linear,
        // Y stays between the endpoints. Appending never bends an old span.
        line.cubicTo(p.dx + dx, p.dy, next.dx - dx, next.dy, next.dx, next.dy);
        p = next;
      }
      // Close each measured run separately so a missing interval stays blank.
      final right = _x(i == data.length ? end : data[i - 1].end);
      if (right > p.dx) line.lineTo(right, p.dy);
      _line.addPath(line, Offset.zero);
      if (series != null) continue;
      _area.addPath(
        line
          ..lineTo(right, plot.bottom)
          ..lineTo(left, plot.bottom)
          ..close(),
        Offset.zero,
      );
    }
  }

  final List<Sample> data;
  final _Series? series;
  final Rect plot;
  final double seconds, maxRate, end;
  final Animation<double>? marker;
  final Color color;
  final Animation<double> head;
  final _line = Path(), _area = Path();
  late final _stroke = Paint()
    ..color = color
    ..strokeWidth = 2.8
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;
  late final _fill = Paint()
    ..shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [color.withValues(alpha: .20), color.withValues(alpha: .01)],
    ).createShader(plot);
  double _x(double time) => plot.left + plot.width * time / seconds;

  Offset point(Sample s) =>
      Offset(_x(s.midpoint), plot.bottom - plot.height * s.bps / maxRate);

  Offset _pointAt(double time) {
    for (int i = data.length - 1; i > 0; i--) {
      final a = data[i - 1], b = data[i];
      if (time >= b.midpoint) return point(b);
      if (time < a.midpoint) continue;
      if (time == a.midpoint) return point(a);
      final t = (time - a.midpoint) / (b.midpoint - a.midpoint);
      final start = point(a), end = point(b);
      // Keep the moving marker exactly on the cached cubic.
      return Offset(
        _x(time),
        start.dy + (end.dy - start.dy) * t * t * (3 - 2 * t),
      );
    }
    return point(data.first);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (data.isEmpty) return;
    final drawing = head.value < end;
    if (drawing) {
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(0, 0, _x(head.value), size.height),
        doAntiAlias: true,
      );
    }
    if (series == null) canvas.drawPath(_area, _fill);
    canvas.drawPath(_line, _stroke);
    // Opposite endpoints stay identifiable even when both paths coincide.
    if (series == _Series.a) {
      canvas.drawCircle(
        Offset(_x(data.first.start), point(data.first).dy),
        4.5,
        Paint()..color = color,
      );
    } else if (series == _Series.b) {
      final p = Offset(_x(end), point(data.last).dy);
      canvas.drawPath(
        Path()
          ..moveTo(p.dx, p.dy - 6)
          ..lineTo(p.dx + 6, p.dy)
          ..lineTo(p.dx, p.dy + 6)
          ..lineTo(p.dx - 6, p.dy)
          ..close(),
        Paint()..color = color,
      );
    }
    if (drawing) canvas.restore();
    if (marker == null) return;
    final focus = _pointAt(marker!.value);
    final dot = Paint()..color = color;
    canvas.drawLine(focus, Offset(focus.dx, plot.bottom), dot);
    canvas.drawCircle(focus, 8, Paint()..color = color.withValues(alpha: .18));
    canvas.drawCircle(focus, 4, dot);
  }

  @override
  bool shouldRepaint(_Trace old) =>
      old.data != data ||
      old.series != series ||
      old.marker != marker ||
      old.color != color ||
      old.plot != plot ||
      old.seconds != seconds ||
      old.end != end ||
      old.maxRate != maxRate ||
      old.head != head;
}
