import 'package:flutter/material.dart';

import 'navigation_motion.dart';

/// Lazily mount destinations. Only the incoming page is interactive, even
/// while the old content is still visible. Keep visited pages offstage so
/// scroll controllers, form fields and nested selections remain intact.
class DestinationTransition extends StatefulWidget {
  const DestinationTransition({
    super.key,
    required this.index,
    required this.pages,
  });

  final int index;
  final List<Widget> pages;

  @override
  State<DestinationTransition> createState() => _DestinationTransitionState();
}

class _DestinationTransitionState extends State<DestinationTransition>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _time = AnimationController(
    vsync: this,
    value: 1,
    duration: NavigationMotion.page,
  );
  final _visited = <int>{};
  int? _previous;
  bool _enabled = false;
  double _inStart = 0, _outStart = 0;

  double get _outOpacity {
    final t = (_time.value / NavigationMotion.exitFraction).clamp(0.0, 1.0);
    return _outStart * (1 - t) * (1 - t);
  }

  double get _opacity {
    final delay = _inStart > 0
        ? 0.0
        : NavigationMotion.enterFraction * _outStart;
    final t = ((_time.value - delay) / (1 - delay)).clamp(0.0, 1.0);
    return 1 - (1 - _inStart) * (1 - t) * (1 - t);
  }

  @override
  void initState() {
    super.initState();
    _visited.add(widget.index);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!_enabled) _time.value = 1;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _time.value = 1;
    }
  }

  @override
  void didUpdateWidget(DestinationTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pages.length != oldWidget.pages.length) {
      _visited
        ..clear()
        ..add(widget.index);
      _time.value = 1;
      return;
    }
    if (widget.index == oldWidget.index) return;
    _visited.add(widget.index);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!_enabled ||
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused) {
      _time.value = 1;
      return;
    }

    final visible = _opacity;
    final returning = widget.index == _previous && _outOpacity > 0;
    // While the incoming page is invisible, change the destination without
    // restarting the outgoing fade. A reversal starts at its exact opacity.
    if (!returning && visible == 0) return;
    _inStart = returning ? _outOpacity : 0;
    _previous = visible > 0 ? oldWidget.index : null;
    _outStart = visible;
    _time.forward(from: 0);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _time.dispose();
    super.dispose();
  }

  Widget _page(int index) {
    final current = index == widget.index;
    final fading = !current && index == _previous;
    return AnimatedBuilder(
      key: ValueKey(index),
      animation: current || fading ? _time : kAlwaysCompleteAnimation,
      child: TickerMode(
        enabled: current,
        child: ExcludeFocus(
          excluding: !current,
          child: ExcludeSemantics(
            excluding: !current,
            child: IgnorePointer(
              ignoring: !current,
              child: RepaintBoundary(
                child: Material(
                  type: MaterialType.transparency,
                  child: widget.pages[index],
                ),
              ),
            ),
          ),
        ),
      ),
      builder: (context, child) {
        final alpha = current
            ? _opacity
            : fading
            ? _outOpacity
            : 0.0;
        return Offstage(
          offstage: !current && alpha == 0,
          child: Opacity(
            opacity: alpha,
            alwaysIncludeSemantics: current,
            child: child,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      fit: StackFit.expand,
      children: [
        for (final i in _visited)
          if (i != widget.index) _page(i),
        _page(widget.index),
      ],
    ),
  );
}
