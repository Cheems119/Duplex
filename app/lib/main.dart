import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'branding.dart';
import 'data/local_engine.dart';
import 'data/models.dart';
import 'data/platform_tasks.dart';
import 'data/session.dart';
import 'shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Google Sans',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    for (final entry in const {
      appName: 'iperf3-gui',
      'Rust dependencies': 'rust',
      'iperf3': 'iperf3',
      'Material Symbols Rounded': 'material-symbols',
      'Cygwin': 'cygwin',
      'Cygwin (GPL text)': 'gpl',
    }.entries) {
      yield LicenseEntryWithLineBreaks([
        entry.key,
      ], await rootBundle.loadString('assets/licenses/${entry.value}.txt'));
    }
  });
  final engine = LocalEngine();
  Preferences? prefs;
  if (Platform.isWindows || Platform.isAndroid) {
    try {
      prefs = await engine.open();
    } catch (_) {
      if (kDebugMode) debugPrint('Engine initialization failed.');
    }
  }
  runApp(
    ProviderScope(
      overrides: [
        if (prefs != null) initialPrefs.overrideWithValue(prefs),
        if (prefs != null) engineProvider.overrideWithValue(engine),
        if (prefs != null)
          platformLink.overrideWithValue(
            PlatformLink(android: Platform.isAndroid),
          ),
      ],
      child: const IperfApp(),
    ),
  );
}
