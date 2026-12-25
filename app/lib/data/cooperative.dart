import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'invitation.dart';
import 'lan.dart';
import 'local_engine.dart';
import 'models.dart';
import 'nearby.dart';
import 'platform_tasks.dart';
import 'session.dart';

final cooperativeProvider = Provider<Cooperative?>((ref) {
  final engine = ref.watch(engineProvider);
  if (engine is! LocalEngine || ref.watch(platformLink) == null) return null;
  final tasks = ref.watch(platformTasks);
  final service = Cooperative(
    engine,
    ref.read(prefsProvider),
    () =>
        tasks.queueActive ||
        ref.read(serverActive) ||
        ref.read(currentProvider).stage.active,
  );
  ref.onDispose(service.dispose);
  ref.listen(prefsProvider, (_, next) => service.configure(next));
  ref.listen(currentProvider, (_, next) => service.invitations.snapshot(next));
  return service;
});

class Cooperative extends ChangeNotifier with WidgetsBindingObserver {
  Cooperative(LocalEngine engine, this.prefs, bool Function() busy) {
    invitations = Invitations(
      desktop: Platform.isWindows,
      identity: () => device,
      busy: busy,
      accepting: () => _foreground && prefs.nearbyVisible && onInvite != null,
      start: engine.startCooperative,
      stop: engine.cancel,
      show: (request) => onInvite?.call(request),
      changed: () => _network?.announce(),
    );
    WidgetsBinding.instance.addObserver(this);
    didChangeAppLifecycleState(
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
    );
  }

  Preferences prefs;
  late final Invitations invitations;
  void Function(Invitation)? onInvite;
  bool _foreground = false;
  NearbyNetwork? _network;
  List<NearbyPeer> get peers => _network?.peers.value ?? [];
  bool get available => _network?.available.value == true;

  String get defaultIcon {
    if (Platform.isWindows) return 'desktop';
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    return view.physicalSize.shortestSide / view.devicePixelRatio >= 600
        ? 'tablet'
        : 'phone';
  }

  String get defaultName => Platform.isWindows
      ? 'Windows'
      : defaultIcon == 'tablet'
      ? 'Android Tablet'
      : 'Android';

  Device get device => (
    name: validLanName(prefs.nearbyName) ? prefs.nearbyName : defaultName,
    icon: deviceIcons.contains(prefs.nearbyIcon)
        ? prefs.nearbyIcon
        : defaultIcon,
  );

  void configure(Preferences next) {
    final previous = prefs;
    prefs = next;
    if (previous.nearbyVisible != next.nearbyVisible) {
      _restart();
    } else if (previous.nearbyName != next.nearbyName ||
        previous.nearbyIcon != next.nearbyIcon) {
      _network?.device = device;
      _network?.announce();
    }
  }

  void refresh() => unawaited(_network?.refresh());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible =
        state == AppLifecycleState.resumed ||
        (Platform.isWindows && state == AppLifecycleState.inactive);
    if (_foreground == visible) return;
    _foreground = visible;
    _restart();
  }

  void _restart() {
    _close();
    if (_foreground) {
      final network = _network = NearbyNetwork(
        device,
        prefs.nearbyVisible,
        () => invitations.occupied,
        (socket) {
          if (isLanAddress(socket.remoteAddress)) {
            invitations.receive(socket);
          } else {
            socket.destroy();
          }
        },
      );
      network.peers.addListener(notifyListeners);
      network.available.addListener(notifyListeners);
      unawaited(network.start());
    }
    notifyListeners();
  }

  void _close() {
    final old = _network;
    _network = null;
    old?.peers.removeListener(notifyListeners);
    old?.available.removeListener(notifyListeners);
    old?.dispose();
    invitations.suspend();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foreground = false;
    _close();
    invitations.suspend(dispose: true);
    super.dispose();
  }
}
