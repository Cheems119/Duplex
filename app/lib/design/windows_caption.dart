import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Mirror the actual Material surface, including app-specific theme overrides.
class WindowsCaption extends StatefulWidget {
  const WindowsCaption({super.key, required this.child});

  final Widget child;

  @override
  State<WindowsCaption> createState() => _WindowsCaptionState();
}

class _WindowsCaptionState extends State<WindowsCaption> {
  static const _channel = OptionalMethodChannel('iperf_gui/window');
  (bool, int, int)? _last;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context);
    final systemColors = MediaQuery.highContrastOf(context);
    final dark = theme.brightness == Brightness.dark;
    // RGB fits the StandardMessageCodec's signed 32-bit integer. A negative
    // value restores Windows' own caption and text colors for contrast themes.
    final background = systemColors
        ? -1
        : theme.scaffoldBackgroundColor.toARGB32() & 0xffffff;
    final text = systemColors
        ? -1
        : theme.colorScheme.onSurface.toARGB32() & 0xffffff;
    final next = (dark, background, text);
    if (next == _last) return;
    _last = next;
    unawaited(_apply(dark, background, text));
  }

  Future<void> _apply(bool dark, int background, int text) async {
    try {
      await _channel.invokeMethod<void>('caption', [dark, background, text]);
    } on PlatformException catch (error) {
      debugPrint('Cannot update window caption: $error');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
