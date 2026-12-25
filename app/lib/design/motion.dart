import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

enum MotionSpring {
  spatialFast(800, .6),
  spatial(380, .8),
  effectsFast(3800, 1),
  effects(1600, 1);

  const MotionSpring(this.stiffness, this.ratio);
  final double stiffness, ratio;
}

/// Follows a boolean state, or plays once when [trigger] changes. Initial
/// layout, returning from the background and reduced motion show the end state.
class SpringTransition extends StatefulWidget {
  const SpringTransition({
    super.key,
    required this.spring,
    this.active = true,
    this.trigger,
    required this.builder,
    this.child,
  });

  final MotionSpring spring;
  final bool active;
  final Object? trigger;
  final ValueWidgetBuilder<double> builder;
  final Widget? child;

  @override
  State<SpringTransition> createState() => _SpringTransitionState();
}

class _SpringTransitionState extends State<SpringTransition>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  double get _target => widget.active ? 1 : 0;
  late final _progress = AnimationController.unbounded(
    vsync: this,
    value: _target,
  );
  bool _enabled = false;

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
    if (!_enabled) _progress.value = _target;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _progress.value = _target;
    }
  }

  @override
  void didUpdateWidget(SpringTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    final restart = widget.trigger != oldWidget.trigger;
    if (!restart && widget.active == oldWidget.active) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (!_enabled ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _progress.value = _target;
      return;
    }
    final spring = widget.spring;
    _progress.animateWith(
      SpringSimulation(
        SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: spring.stiffness,
          ratio: spring.ratio,
        ),
        restart ? 0 : _progress.value,
        _target,
        restart ? 0 : _progress.velocity,
        tolerance: const Tolerance(distance: .001, velocity: .01),
        snapToEnd: true,
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _progress,
    child: widget.child,
    builder: (context, child) =>
        widget.builder(context, _progress.value, child),
  );
}

/// Only the visible height changes. Keep the contents at their natural size,
/// and release input, focus and semantics as soon as closing begins.
class MotionReveal extends StatelessWidget {
  const MotionReveal({
    super.key,
    required this.open,
    required this.child,
    this.topOverflow = 0,
  });
  final bool open;
  final Widget child;

  /// Space above the child that can be painted into, e.g. by floating labels.
  final double topOverflow;

  @override
  Widget build(BuildContext context) => SpringTransition(
    active: open,
    spring: MotionSpring.spatial,
    builder: (context, height, content) => ClipRect(
      clipper: topOverflow > 0 ? _RevealClipper(topOverflow) : null,
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: height.clamp(0.0, 1.0),
        child: SpringTransition(
          spring: open ? MotionSpring.effects : MotionSpring.effectsFast,
          active: open,
          builder: (_, alpha, body) => Opacity(
            alwaysIncludeSemantics: true,
            opacity: alpha.clamp(0.0, 1.0),
            child: body,
          ),
          child: !open && height < .001 ? null : content,
        ),
      ),
    ),
    child: ExcludeFocus(
      excluding: !open,
      child: ExcludeSemantics(
        excluding: !open,
        child: IgnorePointer(ignoring: !open, child: child),
      ),
    ),
  );
}

class _RevealClipper extends CustomClipper<Rect> {
  const _RevealClipper(this.topOverflow);
  final double topOverflow;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, -topOverflow, size.width, size.height);

  @override
  bool shouldReclip(_RevealClipper oldClipper) =>
      topOverflow != oldClipper.topOverflow;
}
