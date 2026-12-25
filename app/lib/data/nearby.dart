import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'lan.dart';
import 'lan_session.dart';
import 'models.dart';

const invitationProtocol = 'iperf3-gui/invite/1';
const deviceIcons = ['phone', 'tablet', 'laptop', 'desktop'];

typedef Device = ({String name, String icon});
typedef NearbyPeer = ({String host, int port, Device device, bool busy});

Device? readDevice(Json data) {
  final name = data['name'];
  final icon = data['icon'];
  if (name is! String ||
      !validLanName(name) ||
      icon is! String ||
      !deviceIcons.contains(icon)) {
    return null;
  }
  return (name: name.trim(), icon: icon);
}

class NearbyDirectory {
  final _seen = <String, ({NearbyPeer peer, Duration time})>{};
  List<NearbyPeer> get peers => [for (final entry in _seen.values) entry.peer];

  bool receive(InternetAddress source, List<int> bytes, Duration now) {
    if (!isLanAddress(source) || bytes.length > 512) return false;
    try {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! Json || data['service'] != invitationProtocol) return false;
      final device = readDevice(data);
      final port = data['port'];
      final status = data['status'];
      if (device == null ||
          port is! int ||
          port < 1024 ||
          port > 65535 ||
          !const {'ready', 'busy', 'bye'}.contains(status)) {
        return false;
      }
      final host = source.address;
      final old = _seen[host]?.peer;
      if (status == 'bye') {
        return old?.port == port && _seen.remove(host) != null;
      }
      if (old == null && _seen.length >= 64) return false;
      final peer = (
        host: host,
        port: port,
        device: device,
        busy: status == 'busy',
      );
      _seen[host] = (peer: peer, time: now);
      return old != peer;
    } on FormatException {
      return false;
    }
  }

  bool expire(Duration now) {
    final count = _seen.length;
    _seen.removeWhere(
      (_, value) => now - value.time >= const Duration(seconds: 7),
    );
    return count != _seen.length;
  }
}

typedef _Endpoint = ({ServerSocket requests, RawDatagramSocket sender});

/// These are invitation ports only. A legacy browser must never interpret
/// a beacon as an open iperf server or add it to a test queue.
class NearbyNetwork {
  NearbyNetwork(this.device, this.visible, this.busy, this.receive);
  static const port = 45282;
  static final _broadcast = InternetAddress('255.255.255.255');
  Device device;
  final bool visible;
  final bool Function() busy;
  final void Function(Socket socket) receive;
  final peers = ValueNotifier<List<NearbyPeer>>([]);
  final available = ValueNotifier(false);
  final _watch = Stopwatch()..start();
  final _endpoints = <_Endpoint>[];
  RawDatagramSocket? _receiver;
  Timer? _timer;
  String? _interfaces;
  bool _refreshing = false, _closed = false;

  Future<void> start() async {
    try {
      await acquireMulticast();
    } catch (_) {
      // Networks without a multicast lock may still deliver beacons.
    }
    if (_closed) return;
    unawaited(refresh());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => refresh());
  }

  void _send(_Endpoint endpoint, String status) {
    final packet = utf8.encode(
      jsonEncode({
        'service': invitationProtocol,
        'name': device.name,
        'icon': device.icon,
        'status': status,
        'port': endpoint.requests.port,
      }),
    );
    bool send(InternetAddress address, {bool broadcast = false}) {
      try {
        if (broadcast) endpoint.sender.broadcastEnabled = true;
        return endpoint.sender.send(packet, address, port) > 0;
      } on SocketException {
        return false;
      } on OSError {
        return false;
      }
    }

    // Some Wi-Fi bridges only forward broadcast between wireless and wired
    // clients. A limited broadcast stays on the link. Peers deduplicate it.
    final multicast = send(LanService.group);
    final broadcast = send(_broadcast, broadcast: true);
    if (!multicast && !broadcast) _interfaces = null;
  }

  void announce() {
    for (final endpoint in _endpoints) {
      _send(endpoint, busy() ? 'busy' : 'ready');
    }
  }

  Future<void> refresh() async {
    if (_refreshing || _closed) return;
    _refreshing = true;
    try {
      final interfaces = await lanInterfaces();
      if (_closed) return;
      final addresses = {
        for (final i in interfaces)
          for (final a in i.addresses.where(isLanAddress)) a.address: i,
      };
      final fingerprint =
          (addresses.entries.map((e) => '${e.value.index}/${e.key}').toList()
                ..sort())
              .join(',');
      if (_interfaces != fingerprint) {
        _reset();
        if (addresses.isEmpty) return;
        final socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          port,
          reuseAddress: true,
        );
        if (_closed) {
          socket.close();
          return;
        }
        _receiver = socket;
        socket.writeEventsEnabled = false;
        final joined = <int>{};
        for (final entry in addresses.entries) {
          final address = InternetAddress(entry.key);
          if (joined.add(entry.value.index)) {
            try {
              socket.joinMulticast(LanService.group, entry.value);
            } on OSError {
              // Windows can report membership errors on virtual adapters.
            } on SocketException {
              // Fall back to limited broadcast on this interface.
            }
          }
          try {
            if (!visible) continue;
            final listener = await ServerSocket.bind(address, 0, backlog: 4);
            if (_closed) {
              await listener.close();
              return;
            }
            try {
              final sender = await LanService.bindSender(address);
              if (_closed) {
                sender.close();
                await listener.close();
                return;
              }
              _endpoints.add((requests: listener, sender: sender));
              listener.listen(receive, onError: (_) => _interfaces = null);
            } catch (_) {
              await listener.close();
              rethrow;
            }
          } on OSError {
            // Continue to the other local addresses.
          } on SocketException {
            // A disconnected adapter may still have a link-local address.
          }
        }
        if (_closed) return;
        if (visible && _endpoints.isEmpty) {
          _reset();
          return;
        }
        final directory = NearbyDirectory();
        _directory = directory;
        socket.listen((event) {
          if (event != RawSocketEvent.read || socket != _receiver) return;
          final packet = socket.receive();
          if (packet == null || addresses.containsKey(packet.address.address)) {
            return;
          }
          if (directory.receive(packet.address, packet.data, _watch.elapsed)) {
            peers.value = directory.peers;
          }
        }, onError: (_) => _interfaces = null);
        _interfaces = fingerprint;
        available.value = true;
      }
      if (_directory.expire(_watch.elapsed)) peers.value = _directory.peers;
      announce();
    } catch (_) {
      if (!_closed) _reset();
    } finally {
      _refreshing = false;
    }
  }

  NearbyDirectory _directory = NearbyDirectory();
  void _reset() {
    _interfaces = null;
    _receiver?.close();
    _receiver = null;
    for (final endpoint in _endpoints) {
      _send(endpoint, 'bye');
      endpoint.sender.close();
      unawaited(endpoint.requests.close());
    }
    _endpoints.clear();
    peers.value = [];
    available.value = false;
  }

  void dispose() {
    _closed = true;
    _timer?.cancel();
    _reset();
    peers.dispose();
    available.dispose();
    releaseMulticast();
  }
}
