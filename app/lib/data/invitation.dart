import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'models.dart';
import 'nearby.dart';
import 'options.dart';

/// Only the parameters shown in the invitation, plus the sample interval,
/// travel between devices. No target, source binding, or command is accepted.
Config? invitationConfig(Json data) {
  final seconds = data['seconds'];
  final mode = data['mode'];
  final streams = data['streams'];
  final omit = data['omit'];
  final interval = data['interval'];
  final udp = data['udp'];
  final rate = data['rate'];
  if (seconds is! int ||
      seconds < 1 ||
      seconds > 60 ||
      mode is! String ||
      !TestDirection.values.any((v) => v.name == mode) ||
      streams is! int ||
      streams < 1 ||
      streams > 8 ||
      omit is! int ||
      omit < 0 ||
      omit > 30 ||
      interval is! int ||
      interval < 500 ||
      interval > 5000 ||
      udp is! bool ||
      (rate != null && (rate is! int || rate > 10000000000))) {
    return null;
  }
  final config = Config(
    seconds: seconds,
    mode: TestDirection.values.byName(mode),
    options: TestOptions(
      udp: udp,
      parallel: streams,
      omit: omit,
      intervalMs: interval,
      bitrate: rate,
      family: 4,
    ),
  );
  return config.connectionError == null ? config : null;
}

Json invitationParams(Config c) => {
  'seconds': c.seconds,
  'mode': c.mode.name,
  'streams': c.options.parallel,
  'omit': c.options.omit,
  'interval': c.options.intervalMs,
  'udp': c.options.udp,
  'rate': c.options.bitrate,
};

enum InvitePhase {
  confirm,
  incoming,
  waiting,
  preparing,
  started,
  declined,
  busy,
  expired,
  cancelled,
  unavailable,
  finished;

  bool get pending => index < started.index;
}

/// Each invitation owns one short-lived control connection. Losing it while
/// negotiating never authorizes a test. It is separate from iperf's sockets.
class Invitation extends ValueNotifier<InvitePhase> {
  Invitation(this.peer, this.config, this.incoming)
    : serving = incoming,
      super(incoming ? InvitePhase.incoming : InvitePhase.confirm);
  final NearbyPeer peer;
  final Config config;
  final bool incoming;
  // Invitation direction and iperf connection direction are independent.
  bool serving;
  Socket? socket;
  String? id, key;
  int? port;
  bool otherDone = false, sentReady = false;
  Timer? timer;

  Config get localConfig => incoming && !config.bidirectional
      ? config.copy(reverse: !config.reverse)
      : config;

  // Both workers take the iperf client's direction. The native listener
  // presents and stores its own local perspective.
  Config get clientConfig => serving && !config.bidirectional
      ? localConfig.copy(reverse: !localConfig.reverse)
      : localConfig;
}

typedef StartCooperative =
    Future<String> Function(Config config, String key, bool serve);

class Invitations {
  Invitations({
    required this.identity,
    required this.busy,
    required this.start,
    required this.stop,
    required this.show,
    required this.changed,
    required this.accepting,
    this.desktop = false,
    this.timeout = const Duration(seconds: 30),
  });
  final Device Function() identity;
  final bool Function() busy, accepting;
  final StartCooperative start;
  final Future<void> Function(String id) stop;
  final void Function(Invitation) show;
  final VoidCallback changed;
  final Duration timeout;
  final bool desktop;
  final _clock = Stopwatch()..start();
  final _recent = <String, Duration>{};
  final _reading = <Socket>{};
  Invitation? _active;
  Snapshot _latest = const Snapshot();

  bool get occupied => _active != null || busy();

  bool offer(NearbyPeer peer, Config draft) {
    final config = invitationConfig(invitationParams(draft));
    if (config == null || occupied || peer.busy) return false;
    _present(Invitation(peer, config, false));
    return true;
  }

  void _present(Invitation request) {
    _active = request;
    if (request.incoming) _deadline(request, timeout);
    changed();
    show(request);
  }

  void _deadline(Invitation request, Duration duration) {
    request.timer?.cancel();
    request.timer = Timer(
      duration,
      () => _end(request, InvitePhase.expired, 'expired'),
    );
  }

  void confirm(Invitation request) {
    if (request != _active) return;
    if (busy()) return _end(request, InvitePhase.busy, 'busy');
    if (request.value == InvitePhase.confirm) {
      request.value = InvitePhase.waiting;
      _deadline(request, timeout);
      unawaited(_connect(request));
    } else if (request.value == InvitePhase.incoming && accepting()) {
      request.value = InvitePhase.preparing;
      _deadline(request, const Duration(seconds: 10));
      _write(request, {'type': 'accepted', 'callerServes': !request.serving});
      if (request.serving) unawaited(_launch(request));
    }
  }

  void dismiss(Invitation request) {
    if (request.value == InvitePhase.incoming) {
      _end(request, InvitePhase.declined, 'declined');
    } else {
      _end(request, InvitePhase.cancelled, 'cancel');
    }
  }

  void suspend({bool dispose = false}) {
    for (final socket in _reading.toList()) {
      socket.destroy();
    }
    _reading.clear();
    final request = _active;
    if (request != null && (dispose || request.value.pending)) {
      _end(request, InvitePhase.cancelled, 'cancel');
    }
  }

  Future<void> _connect(Invitation request) async {
    try {
      final peer = request.peer;
      final socket = await Socket.connect(
        InternetAddress(peer.host),
        peer.port,
        timeout: const Duration(seconds: 4),
      );
      if (_active != request) {
        socket.destroy();
        return;
      }
      request.socket = socket;
      final me = identity();
      _write(request, {
        'type': 'invite',
        'service': invitationProtocol,
        'canServe': !desktop,
        'name': me.name,
        'icon': me.icon,
        ...invitationParams(request.config),
      });
      unawaited(_read(socket, request));
    } catch (_) {
      _end(request, InvitePhase.unavailable, null);
    }
  }

  void receive(Socket socket) {
    if (!accepting() || _reading.length >= 4) {
      socket.destroy();
      return;
    }
    _reading.add(socket);
    unawaited(_read(socket, null));
  }

  Invitation? _incoming(Socket socket, Json data) {
    final device = readDevice(data);
    final config = invitationConfig(data);
    if (!accepting() ||
        device == null ||
        config == null ||
        data['service'] != invitationProtocol ||
        data['type'] != 'invite') {
      return null;
    }
    final host = socket.remoteAddress.address;
    final now = _clock.elapsed;
    _recent.removeWhere((_, time) => now - time >= const Duration(minutes: 1));
    final last = _recent[host];
    if (occupied ||
        (last != null && now - last < const Duration(seconds: 5)) ||
        (last == null && _recent.length >= 8)) {
      socket.writeln('{"type":"busy"}');
      return null;
    }
    _recent[host] = now;
    final request = Invitation(
      (host: host, port: socket.remotePort, device: device, busy: false),
      config,
      true,
    )..socket = socket;
    // On Android ↔ Windows the desktop always makes the outbound iperf
    // connection. The user-selected upload/download direction is unchanged.
    if (desktop && data['canServe'] == true) request.serving = false;
    _present(request);
    return request;
  }

  Future<void> _read(Socket socket, Invitation? request) async {
    final buffer = <int>[];
    final deadline = Timer(const Duration(seconds: 3), () {
      if (_reading.remove(socket)) socket.destroy();
    });
    try {
      await for (final bytes in socket) {
        for (final byte in bytes) {
          if (byte != 10) {
            if (buffer.length >= 1024) throw const FormatException();
            buffer.add(byte);
            continue;
          }
          final data = jsonDecode(utf8.decode(buffer));
          buffer.clear();
          if (data is! Json) throw const FormatException();
          if (request == null) {
            if (!_reading.remove(socket)) return;
            deadline.cancel();
            request = _incoming(socket, data);
            if (request == null) return;
          } else {
            if (request != _active) return;
            _message(request, data);
          }
        }
      }
    } catch (_) {
      // A malformed or interrupted stream invalidates just this invitation.
    } finally {
      deadline.cancel();
      _reading.remove(socket);
      if (request == null) {
        await _close(socket);
      } else if (request == _active && !request.otherDone) {
        _end(request, InvitePhase.unavailable, null);
      }
    }
  }

  void _message(Invitation request, Json data) {
    final phase = request.value;
    final type = data['type'];
    if (type == 'cancel') return _end(request, InvitePhase.cancelled, null);
    if (type == 'expired') return _end(request, InvitePhase.expired, null);
    if (type == 'busy') return _end(request, InvitePhase.busy, null);
    if (type == 'declined') return _end(request, InvitePhase.declined, null);
    if (type == 'done' && phase == InvitePhase.started && !request.otherDone) {
      // The peer can finish and close its socket before our final JSON event.
      request.otherDone = true;
      _deadline(request, const Duration(seconds: 5));
      return;
    }
    if (!request.incoming &&
        phase == InvitePhase.waiting &&
        type == 'accepted') {
      if (data['callerServes'] == true) {
        if (desktop) return _end(request, InvitePhase.unavailable, 'cancel');
        request.serving = true;
      }
      request.value = InvitePhase.preparing;
      _deadline(request, const Duration(seconds: 10));
      if (request.serving) unawaited(_launch(request));
      return;
    }
    if (!request.serving &&
        phase == InvitePhase.preparing &&
        type == 'ready' &&
        request.key == null) {
      final key = data['key'];
      final port = data['port'];
      if (port is int &&
          port >= 1024 &&
          port <= 65535 &&
          key is String &&
          RegExp(r'^[0-9a-f]{36}$').hasMatch(key)) {
        request.key = key;
        request.port = port;
        unawaited(_launch(request));
        return;
      }
    }
    _end(request, InvitePhase.unavailable, null);
  }

  Future<void> _launch(Invitation request) async {
    try {
      if (request != _active) return;
      if (busy()) return _end(request, InvitePhase.busy, 'busy');
      if (request.serving) {
        final random = Random.secure();
        request.key = List.generate(
          18,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
      }
      final peer = request.peer;
      final target = Target(
        peer.device.name,
        peer.host,
        request.port ?? 0,
        temporary: true,
      );
      final id = await start(
        request.clientConfig.withTarget(target),
        request.key!,
        request.serving,
      );
      if (request != _active) {
        await stop(id);
        return;
      }
      request.id = id;
      snapshot(_latest);
    } catch (_) {
      _end(request, InvitePhase.unavailable, 'failed');
    }
  }

  void snapshot(Snapshot data) {
    _latest = data;
    final request = _active;
    if (request == null || request.id == null || request.id != data.id) return;
    if (!data.stage.active || data.stage == Stage.cancelling) {
      final completed = data.stage == Stage.completed;
      _end(
        request,
        request.value == InvitePhase.started
            ? InvitePhase.finished
            : InvitePhase.unavailable,
        completed ? 'done' : 'cancel',
        stopNative: false,
      );
      return;
    }
    if (request.serving && !request.sentReady) {
      if (!data.ready) return;
      final port = data.config.target?.port;
      if (port == null || port < 1024 || port > 65535) {
        return _end(request, InvitePhase.unavailable, 'failed');
      }
      request.sentReady = true;
      _write(request, {'type': 'ready', 'key': request.key, 'port': port});
      if (request != _active) return;
    }
    if (request.value != InvitePhase.started) {
      request.timer?.cancel();
      request.value = InvitePhase.started;
    }
  }

  void _write(Invitation request, Json data) {
    try {
      request.socket!.writeln(jsonEncode(data));
    } catch (_) {
      _end(request, InvitePhase.unavailable, null);
    }
  }

  Future<void> _close(Socket socket) async {
    try {
      await socket.close().timeout(const Duration(seconds: 1));
    } catch (_) {
      // The remote endpoint may have already hung up.
    } finally {
      socket.destroy();
    }
  }

  void _end(
    Invitation request,
    InvitePhase reason,
    String? message, {
    bool stopNative = true,
  }) {
    if (_active != request) return;
    _active = null;
    request.timer?.cancel();
    if (request.socket case final socket?) {
      if (message != null && !request.otherDone) {
        _write(request, {'type': message});
      }
      unawaited(_close(socket));
    }
    if (stopNative && request.id != null) {
      unawaited(stop(request.id!).catchError((Object _) {}));
    }
    request.value = reason;
    changed();
  }
}
