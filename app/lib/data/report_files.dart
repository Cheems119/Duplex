import 'dart:io';
import 'package:flutter/services.dart';
import '../branding.dart';
import 'report.dart';

class ReportFiles {
  const ReportFiles();
  static const channel = MethodChannel('iperf_gui/reports');
  bool get canSend => Platform.isAndroid;
  bool get canCopyImage => Platform.isWindows;

  Future<bool> copyImage(int width, int height, Uint8List rgba) async =>
      await channel.invokeMethod<bool>('copyImage', {
        'width': width,
        'height': height,
        'rgba': rgba,
      }) ??
      false;

  Future<bool> sendText(String text) async =>
      await channel.invokeMethod<bool>('sendText', {'text': text}) ?? false;

  Future<bool> write(
    ReportFormat format,
    Uint8List bytes, {
    required bool send,
  }) async {
    final name =
        '$appName-${DateTime.now().microsecondsSinceEpoch}.${format.extension}';
    if (canSend) {
      return await channel.invokeMethod<bool>(send ? 'sendFile' : 'save', {
            'name': name,
            'bytes': bytes,
            'mime': format.mime,
          }) ??
          false;
    }
    if (send) throw UnsupportedError('sendFile');
    final path = await channel.invokeMethod<String>('savePath', name);
    if (path == null || path.isEmpty) return false;
    await File(path).writeAsBytes(bytes, flush: true);
    return true;
  }
}
