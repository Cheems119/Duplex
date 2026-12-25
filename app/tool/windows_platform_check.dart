import 'dart:io';

import 'package:flutter/material.dart';
import 'package:iperf_gui/branding.dart';
import 'package:iperf_gui/data/platform_tasks.dart';
import 'package:iperf_gui/design/theme.dart';
import 'package:iperf_gui/design/windows_caption.dart';

// Standalone runner for tools/check-windows-platform.ps1. No engine or user data.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final theme = appTheme(Brightness.dark);
  runApp(
    MaterialApp(
      theme: theme,
      home: const WindowsCaption(
        child: Scaffold(
          body: Center(child: Text('$appName · Windows platform check')),
        ),
      ),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  const link = PlatformLink(android: false);
  final log = File('platform-$pid.txt');
  Future<bool> progress(int value, bool tray) => link.sync({
    'tray': tray,
    'progress': value,
    'token': value == -2 ? '' : 'check',
    'status': 'Test',
    'stop': 'Stop',
    'show': 'Show',
    'exit': 'Exit',
  });
  try {
    final timer = Stopwatch()..start();
    while (!await progress(-1, false)) {
      if (timer.elapsed > const Duration(seconds: 8)) {
        throw StateError('No taskbar');
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    for (final value in [25, 100, -2]) {
      if (!await progress(value, true)) {
        throw StateError('Taskbar state $value');
      }
    }
    final contrast = WidgetsBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .highContrast;
    final rgb = theme.scaffoldBackgroundColor.toARGB32() & 0xffffff;
    log.writeAsStringSync('taskbar OK\n${contrast ? -1 : rgb}');
    await Future<void>.delayed(const Duration(seconds: 20));
  } catch (error) {
    log.writeAsStringSync(error.toString());
  }
  exit(1);
}
