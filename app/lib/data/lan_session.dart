import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'lan.dart';
import 'session.dart';

final lanService = Provider((_) => const LanService());
// Opt-in only lasts until the app exits. Never send the system hostname.
final allowDiscovery = StateProvider((_) => false);
final deviceName = StateProvider(
  (_) => Platform.isAndroid ? 'Android' : 'Windows',
);

final announcing = StreamProvider.autoDispose<bool>((ref) {
  if (!ref.watch(allowDiscovery)) return Stream.value(false);
  final endpoint = ref.watch(
    serverProvider.select((value) {
      final s = value.asData?.value;
      if (s == null || (s.status != 'listening' && s.status != 'running')) {
        return null;
      }
      return (ip: s.host, port: s.port);
    }),
  );
  if (endpoint == null) return Stream.value(false);
  final address = InternetAddress.tryParse(endpoint.ip);
  if (address == null || !isLanAddress(address)) return Stream.value(false);
  return ref
      .watch(lanService)
      .announce(
        address,
        endpoint.port,
        ref.watch(deviceName),
        () => ref.read(serverProvider).valueOrNull?.status == 'running',
      );
});

const _wifi = MethodChannel('iperf_gui/lan');

// Android holds one non-reference-counted lock for both discovery protocols.
int _users = 0;
Future<void> acquireMulticast() async {
  if (!Platform.isAndroid) return;
  _users++;
  // onStop releases the native lock, so reacquire even on a shared lease.
  await _wifi.invokeMethod<void>('acquire');
}

void releaseMulticast() {
  if (Platform.isAndroid && --_users == 0) {
    _wifi.invokeMethod<void>('release').catchError((Object _) {});
  }
}

final nearbyDevices = StreamProvider.autoDispose<List<LanPeer>>((ref) {
  final service = ref.watch(lanService);
  if (!Platform.isAndroid) return service.browse();
  var closed = false;
  var acquired = false;
  void release() {
    if (closed) return;
    closed = true;
    if (acquired) releaseMulticast();
  }

  ref.onDispose(release);
  return (() async* {
    if (closed) return;
    try {
      acquired = true;
      await acquireMulticast();
      if (!closed) yield* service.browse();
    } finally {
      release();
    }
  })();
});
