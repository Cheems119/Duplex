import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'navigation_motion.dart';
import 'theme.dart';

typedef Destination = ({
  String label,
  IconData outline,
  Widget filled,
  bool badge,
  Widget body,
});

/// The Material controls keep ownership of input, focus, labels and safe areas.
/// Their per-item indicators are transparent. One capsule travels underneath.
class SlidingNavigation extends StatefulWidget {
  const SlidingNavigation({
    super.key,
    required this.rail,
    required this.expanded,
    required this.selectedIndex,
    required this.destinations,
    required this.onSelect,
  });

  final bool rail, expanded;
  final int selectedIndex;
  final List<Destination> destinations;
  final ValueChanged<int> onSelect;

  @override
  State<SlidingNavigation> createState() => _SlidingNavigationState();
}

class _SlidingNavigationState extends State<SlidingNavigation>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final _origin = GlobalKey();
  final _scroll = ValueNotifier<double>(0);
  late List<GlobalKey> _anchors = _makeAnchors();
  late final _time = AnimationController(vsync: this, value: 1);
  late final _emphasis = AnimationController(
    vsync: this,
    value: 1,
    duration: NavigationMotion.emphasis,
  );
  List<double> _weights = const [];
  CapsuleTravel? _travel;
  late final _repaint = Listenable.merge([_time, _scroll]);
  bool _enabled = false;
  double get _target => widget.selectedIndex.toDouble();

  Animation<double> _emphasisFor(int index) {
    final target = index == widget.selectedIndex ? 1.0 : 0.0;
    return _emphasis.isAnimating && _weights[index] != target
        ? _emphasis
        : kAlwaysCompleteAnimation;
  }

  double _weight(int i, int index) {
    final t = _emphasis.value;
    final end = i == index ? 1.0 : 0.0;
    if (t == 1) return end;
    return _weights[i] + (end - _weights[i]) * t * t * (3 - 2 * t);
  }

  void _finish() {
    _travel = null;
    _time.value = 1;
    _emphasis.value = 1;
  }

  List<GlobalKey> _makeAnchors() =>
      List.generate(widget.destinations.length, (_) => GlobalKey());

  @override
  void initState() {
    super.initState();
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
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _finish();
    }
  }

  @override
  void didUpdateWidget(SlidingNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    final resized =
        oldWidget.expanded != widget.expanded || oldWidget.rail != widget.rail;
    final changed = _anchors.length != widget.destinations.length;
    if (changed) _anchors = _makeAnchors();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (resized ||
        changed ||
        !_enabled ||
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused) {
      _finish();
    } else if (widget.selectedIndex != oldWidget.selectedIndex) {
      final start =
          _travel?.at(_time.value) ??
          CapsuleFrame(oldWidget.selectedIndex.toDouble());
      final travel = _travel = CapsuleTravel(start, _target, _anchors.length);
      _weights = List.generate(
        _anchors.length,
        (i) => _weight(i, oldWidget.selectedIndex),
      );
      _emphasis.forward(from: 0);
      _time.duration = travel.duration;
      _time.forward(from: 0);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    _time.dispose();
    _emphasis.dispose();
    super.dispose();
  }

  Widget _icon(int index) {
    final item = widget.destinations[index];
    final color = context.colors.onSecondaryContainer;
    // Reuse the glyphs throughout a fade. Only opacity changes, so there's
    // no need to shape icon text again on every animation tick.
    final outline = Icon(
      item.outline,
      size: 24,
      color: context.colors.onSurfaceVariant,
    );
    final filled = IconTheme.merge(
      data: IconThemeData(size: 24, color: color, opacity: 1),
      child: item.filled,
    );
    return Badge(
      isLabelVisible: index != widget.selectedIndex && item.badge,
      child: SizedBox.square(
        key: _anchors[index],
        dimension: 24,
        child: AnimatedBuilder(
          animation: _emphasisFor(index),
          builder: (_, _) {
            final weight = _weight(index, widget.selectedIndex);
            return Stack(
              alignment: Alignment.center,
              children: [
                if (weight < 1) Opacity(opacity: 1 - weight, child: outline),
                if (weight > 0) Opacity(opacity: weight, child: filled),
              ],
            );
          },
        ),
      ),
    );
  }

  TextStyle _label(int i) {
    final weight = _weight(i, widget.selectedIndex);
    final c = context.colors;
    return context.type.labelMedium!.copyWith(
      color: Color.lerp(c.onSurfaceVariant, c.onSurface, weight),
      // Bound the number of intermediate variable font instances at 120 Hz.
      fontWeight: FontWeight.lerp(
        FontWeight.w500,
        FontWeight.w600,
        (weight * 4).round() / 4,
      ),
    );
  }

  Widget _bar() => NavigationBar(
    selectedIndex: widget.selectedIndex,
    onDestinationSelected: widget.onSelect,
    elevation: 0,
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    indicatorColor: Colors.transparent,
    animationDuration: Duration.zero,
    overlayColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.pressed)
          ? context.colors.onSurface.withValues(alpha: .08)
          : null,
    ),
    destinations: [
      for (final (i, item) in widget.destinations.indexed)
        AnimatedBuilder(
          animation: _emphasisFor(i),
          child: NavigationDestination(icon: _icon(i), label: item.label),
          builder: (context, child) => NavigationBarTheme(
            data: NavigationBarTheme.of(
              context,
            ).copyWith(labelTextStyle: WidgetStatePropertyAll(_label(i))),
            child: child!,
          ),
        ),
    ],
  );

  Widget _rail() => NavigationRail(
    key: ValueKey(widget.expanded),
    extended: widget.expanded,
    scrollable: true,
    selectedIndex: widget.selectedIndex,
    onDestinationSelected: widget.onSelect,
    backgroundColor: Colors.transparent,
    indicatorColor: Colors.transparent,
    labelType: widget.expanded
        ? NavigationRailLabelType.none
        : NavigationRailLabelType.all,
    leading: Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          const Image(
            image: appLogo,
            width: 48,
            height: 48,
            excludeFromSemantics: true,
          ),
          if (widget.expanded) Text('iperf3', style: context.type.titleLarge),
        ],
      ),
    ),
    destinations: [
      for (final (i, item) in widget.destinations.indexed)
        NavigationRailDestination(
          icon: _icon(i),
          label: AnimatedBuilder(
            animation: _emphasisFor(i),
            builder: (_, _) => Text(item.label, style: _label(i)),
          ),
          padding: const EdgeInsets.symmetric(vertical: 6),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    // Repaint if the inherited layout changes without resizing the canvas.
    MediaQuery.paddingOf(context);
    MediaQuery.textScalerOf(context);
    Directionality.of(context);
    final colors = context.colors;
    return ColoredBox(
      color: widget.rail ? colors.surfaceContainerLow : colors.surfaceContainer,
      child: NotificationListener<ScrollNotification>(
        onNotification: (event) {
          _scroll.value = event.metrics.pixels;
          return false;
        },
        child: Stack(
          key: _origin,
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _CapsulePainter(
                      origin: _origin,
                      anchors: _anchors,
                      time: _time,
                      target: _target,
                      travel: _travel,
                      repaint: _repaint,
                      color: colors.secondaryContainer,
                      rail: widget.rail,
                    ),
                  ),
                ),
              ),
            ),
            Theme(
              data: Theme.of(context).copyWith(
                splashFactory: NoSplash.splashFactory,
                highlightColor: Colors.transparent,
              ),
              child: widget.rail ? _rail() : _bar(),
            ),
          ],
        ),
      ),
    );
  }
}

class FilledHistoryIcon extends StatelessWidget {
  const FilledHistoryIcon({super.key});

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(24),
    painter: _HistoryPainter(IconTheme.of(context).color!),
  );
}

class _HistoryPainter extends CustomPainter {
  const _HistoryPainter(this.color);
  final Color color;

  // One center leaves just over 2 dp of clear space around the dial.
  static const _center = Offset(12.6, 12.15);
  static final _arrow = Path()
    ..moveTo(3.95, 4.1)
    ..lineTo(3.95, 7.95)
    ..lineTo(7.35, 7.95);

  // Cut the rounded hands out of the face so the moving capsule shows through.
  static const _cap = Radius.circular(.725);
  static final _dial = Path()
    ..fillType = PathFillType.evenOdd
    ..addOval(Rect.fromCircle(center: _center, radius: 5.35))
    ..moveTo(11.875, 9.25)
    ..arcToPoint(const Offset(13.325, 9.25), radius: _cap)
    ..lineTo(13.325, 11.85)
    ..lineTo(15.063, 13.587)
    ..arcToPoint(const Offset(14.037, 14.613), radius: _cap)
    ..lineTo(12.087, 12.663)
    ..arcToPoint(const Offset(11.875, 12.15), radius: _cap)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.05
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawArc(
      Rect.fromCircle(center: _center, radius: 8.5),
      3.67,
      5.45,
      false,
      paint,
    );
    canvas.drawPath(_arrow, paint);
    canvas.drawPath(_dial, paint..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(_HistoryPainter oldDelegate) => color != oldDelegate.color;
}

// Interpolate the actual icon centers after layout. This also handles safe
// areas, scaled labels, a hidden server tab and a scrolled short rail.
class _CapsulePainter extends CustomPainter {
  _CapsulePainter({
    required this.origin,
    required this.anchors,
    required this.time,
    required this.target,
    required this.travel,
    required Listenable repaint,
    required this.color,
    required this.rail,
  }) : super(repaint: repaint);

  final GlobalKey origin;
  final List<GlobalKey> anchors;
  final Animation<double> time;
  final double target;
  final CapsuleTravel? travel;
  final Color color;
  final bool rail;

  @override
  void paint(Canvas canvas, Size size) {
    final root = origin.currentContext!.findRenderObject()!;
    final frame = travel?.at(time.value) ?? CapsuleFrame(target);
    final index = frame.position.clamp(0.0, anchors.length - 1.0);
    RenderBox box(int i) =>
        anchors[i].currentContext!.findRenderObject()! as RenderBox;
    Offset center(RenderBox icon) =>
        icon.localToGlobal(icon.size.center(Offset.zero), ancestor: root);
    final from = box(index.floor());
    final to = box(index.ceil());
    final point = Offset.lerp(center(from), center(to), index % 1)!;
    final pill = NavigationMotion.capsule(point, frame.shape, rail: rail);
    canvas.save();
    if (rail) {
      final viewport = RenderAbstractViewport.maybeOf(from);
      if (viewport != null) {
        canvas.clipRect(
          MatrixUtils.transformRect(
            viewport.getTransformTo(root),
            viewport.paintBounds,
          ),
        );
      }
    }
    canvas.drawRRect(pill, Paint()..color = color);
    canvas.restore();
  }

  // A rebuild can also move the anchors without resizing the canvas (RTL,
  // insets, text scaling). Ticks between layouts only repaint this layer.
  @override
  bool shouldRepaint(_CapsulePainter oldDelegate) => true;
}
