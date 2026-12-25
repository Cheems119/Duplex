import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../l10n/strings.dart';
import 'motion.dart';
import 'symbols.dart';
import 'theme.dart';

Future<bool> _write(BuildContext context, String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  } on PlatformException {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.copyFailed)));
    }
    return false;
  }
}

/// Use a message when the control itself disappears with the dialog.
Future<void> copyFromDialog(BuildContext context, String text) async {
  if (await _write(context, text) && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.l10n.copied),
        duration: const Duration(seconds: 1),
      ),
    );
  }
}

class CopyButton extends StatefulWidget {
  const CopyButton({
    super.key,
    required this.text,
    required this.label,
    this.showLabel = false,
  });

  final String text, label;
  final bool showLabel;

  @override
  State<CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<CopyButton> {
  Timer? _timer;
  bool _copied = false;
  int _request = 0;

  Future<void> _copy() async {
    final request = ++_request;
    final success = await _write(context, widget.text);
    if (!mounted || request != _request) return;
    _timer?.cancel();
    setState(() => _copied = success);
    if (success) {
      _timer = Timer(const Duration(milliseconds: 1500), () {
        setState(() => _copied = false);
      });
    }
  }

  @override
  void didUpdateWidget(CopyButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _request++;
      _timer?.cancel();
      _copied = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = _copied ? context.l10n.copied : widget.label;
    final icon = SpringTransition(
      key: ValueKey(widget.text),
      spring: _copied ? MotionSpring.effects : MotionSpring.effectsFast,
      active: _copied,
      builder: (context, value, child) {
        final t = value.clamp(0.0, 1.0);
        return CustomPaint(
          foregroundPainter: _CheckPainter(
            ((t - .3) / .7).clamp(0.0, 1.0),
            context.colors.primary,
          ),
          child: Opacity(opacity: (1 - t / .3).clamp(0.0, 1.0), child: child),
        );
      },
      child: const Icon(Symbols.content_copy_rounded),
    );
    return Semantics(
      liveRegion: _copied,
      child: widget.showLabel
          ? TextButton.icon(
              onPressed: _copy,
              icon: icon,
              label: IndexedStack(
                alignment: Alignment.center,
                index: _copied ? 1 : 0,
                children: [Text(widget.label), Text(context.l10n.copied)],
              ),
            )
          : IconButton(tooltip: label, icon: icon, onPressed: _copy),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress == 0) return;
    final side = size.shortestSide;
    final start = Offset(side * .18, side * .51);
    final corner = Offset(side * .41, side * .74);
    final end = Offset(side * .84, side * .31);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = side * .10;
    final path = Path()..moveTo(start.dx, start.dy);
    void line(Offset p) => path.lineTo(p.dx, p.dy);
    if (progress < .35) {
      line(Offset.lerp(start, corner, progress / .35)!);
    } else {
      line(corner);
      line(Offset.lerp(corner, end, (progress - .35) / .65)!);
    }
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) =>
      progress != oldDelegate.progress || color != oldDelegate.color;
}
