import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/strings.dart';
import 'device_queue.dart';
import 'local_engine.dart';
import 'models.dart';
import 'session.dart';

final platformLink = Provider<PlatformLink?>((_) => null);

class PlatformLink {
  const PlatformLink({required this.android});
  final bool android;
  static const channel = MethodChannel('iperf_gui/tasks');

  Future<bool> enableNotifications() async =>
      await channel.invokeMethod<bool>('permission') ?? false;

  Future<void> settings() => channel.invokeMethod<void>('settings');

  Future<bool> sync(Map<String, Object> state) async =>
      await channel.invokeMethod<bool>('sync', state) ?? false;

  void listen(Future<void> Function(String, String)? action) {
    channel.setMethodCallHandler(
      action == null
          ? null
          : (call) => action(call.method, call.arguments as String),
    );
  }
}

final platformTasks = Provider<PlatformTasks>((ref) {
  final link = ref.watch(platformLink);
  final tasks = PlatformTasks(link, ref.watch(engineProvider));
  ref.onDispose(tasks.dispose);
  if (link != null) {
    ref.listen(
      prefsProvider,
      (_, next) => tasks.preferences(next),
      fireImmediately: true,
    );
    ref.listen(snapshotProvider, (_, next) {
      if (next.asData?.value case final s?) tasks.client(s);
    }, fireImmediately: true);
    ref.listen(serverProvider, (_, next) {
      if (next.asData?.value case final s?) tasks.server(s);
    }, fireImmediately: true);
  }
  return tasks;
});

/// Listens to native snapshots even when Flutter isn't rendering frames.
/// A queue owns one task token across all its runs and interval timers.
class PlatformTasks with WidgetsBindingObserver {
  PlatformTasks(this.link, this.engine) {
    link?.listen(action);
    WidgetsBinding.instance.addObserver(this);
  }

  final PlatformLink? link;
  final IperfEngine? engine;
  final unavailable = ValueNotifier(false);
  Preferences _prefs = const Preferences();
  Snapshot _client = const Snapshot();
  ServerStatus? _server;
  DeviceQueue? _queue;
  bool get queueActive => _queue?.done == false;
  Map<String, Object>? _last;
  int _sequence = 0, _delivery = 0;
  String _serverToken = '', _queueToken = '', _readyToken = '';
  bool _paused = false, _disposed = false;

  void preferences(Preferences next) {
    _prefs = next;
    _publish();
  }

  void client(Snapshot next) {
    _client = next;
    _publish();
  }

  void server(ServerStatus next) {
    if (next.active && _server?.active != true) {
      _serverToken = _newToken('server');
    }
    _server = next;
    _publish();
  }

  String _newToken(String type) =>
      '$type-${DateTime.now().microsecondsSinceEpoch}-${++_sequence}';

  void attach(DeviceQueue queue) {
    _queue = queue;
    _queueToken = _newToken('queue');
    queue.addListener(_publish);
    _publish();
  }

  void detach(DeviceQueue queue) {
    queue.removeListener(_publish);
    if (_queue == queue) _queue = null;
    _publish();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Minimizing a desktop window never interrupts a client or a queue.
    if (link?.android == false) return;
    switch (state) {
      case AppLifecycleState.paused:
        pause();
      case AppLifecycleState.resumed:
        resume();
      case AppLifecycleState.detached:
        _stopForBackground();
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        break;
    }
  }

  void pause() {
    _paused = true;
    if (!_canContinue) _stopForBackground();
  }

  void resume() {
    _paused = false;
    if (engine case LocalEngine local) local.resume();
    _last = null;
    _publish();
  }

  bool get _canContinue =>
      _readyToken.isNotEmpty &&
      _last?['token'] == _readyToken &&
      _prefs.backgroundTasks;

  Future<void> _stopForBackground() async {
    _queue?.stop();
    final local = engine;
    if (link?.android == true && local is LocalEngine) {
      await local.stopForBackground();
    }
  }

  Future<void> action(String method, String token) async {
    if (_disposed || token.isEmpty || token != _last?['token']) return;
    if (method == 'lost') {
      // A pending delivery acknowledgement must not revive a lost service.
      _delivery++;
      _readyToken = '';
      unavailable.value = true;
      if (_paused) await _stopForBackground();
      return;
    }
    if (method != 'stop') return;
    final queue = _queue;
    if (queue != null && !queue.done) {
      queue.stop();
    } else if (_client.stage.active) {
      await engine?.cancel(_client.id);
    } else if (_server?.active == true) {
      await engine?.stopServer();
    }
  }

  Map<String, Object> _state() {
    final l = lookupAppLocalizations(_prefs.language.locale);
    final queue = _queue?.done == false ? _queue : null;
    final server = _server;
    final client = _client;
    var token = '', status = l.idle, stop = l.stopTest;
    // -2 clears the taskbar. -1 indicates a connection without samples.
    var progress = -2;
    if (queue != null || client.stage.active) {
      token = queue != null ? _queueToken : client.id;
      status = client.stage.active ? l.stageLabel(client.stage) : l.connecting;
      final elapsed = client.samples.lastOrNull?.end;
      progress = client.stage.active && elapsed != null
          ? (elapsed * 100 / client.config.seconds).floor().clamp(0, 100)
          : -1;
      if (queue != null) {
        if (queue.remaining > 0) {
          status = l.repeatWait(queue.remaining);
          progress = -2;
        } else if (queue.stopped) {
          status = l.stopping;
        } else {
          final round = queue.finishedCount + 1;
          final plan = queue.repeat;
          final label = plan == null
              ? '$round / ${queue.targets.length}'
              : plan.untilStopped
              ? l.repeatRound(round)
              : '${l.repeatRound(round)} / ${plan.rounds}';
          status = '$label · $status';
        }
        if (queue.repeat == null) stop = l.lanStop;
      }
    } else if (server != null && server.active) {
      token = _serverToken;
      stop = l.stopListening;
      status = switch (server.status) {
        'starting' => l.serverStarting,
        'stopping' => l.stopping,
        'running' => '${l.navServer} · ${l.testing}',
        _ => l.serverListening,
      };
    }
    return {
      'token': token,
      'status': status,
      'progress': progress,
      'stop': stop,
      'show': l.trayShow,
      'exit': l.trayExit,
      'channel': l.tasksChannel,
      'screen': token.isNotEmpty && _prefs.keepScreenOn,
      'background': token.isNotEmpty && _prefs.backgroundTasks,
      'tray': _prefs.minimizeToTray,
    };
  }

  Future<void> _publish() async {
    if (_disposed || link == null) return;
    final state = _state();
    if (mapEquals(state, _last)) return;
    _last = state;
    final delivery = ++_delivery;
    final requested = link!.android && state['background'] == true;
    final token = state['token'] as String;
    if (!requested || token != _readyToken) _readyToken = '';
    bool ready;
    try {
      ready = await link!.sync(state);
    } on PlatformException {
      ready = false;
    } on MissingPluginException {
      ready = false;
    }
    if (_disposed || _delivery != delivery) return;
    _readyToken = requested && ready ? token : '';
    unavailable.value = requested && !ready;
    if (_paused && requested && !ready) await _stopForBackground();
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _queue?.removeListener(_publish);
    link?.listen(null);
    unavailable.dispose();
  }
}
