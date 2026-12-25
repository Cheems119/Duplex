import 'dart:async';
import 'dart:convert';
import 'dart:io';

bool isLanAddress(InternetAddress ip) {
  if (ip.type != InternetAddressType.IPv4) return false;
  final b = ip.rawAddress;
  return b[0] == 10 ||
      b[0] == 172 && b[1] >= 16 && b[1] <= 31 ||
      b[0] == 192 && b[1] == 168 ||
      ip.isLinkLocal;
}

Future<List<NetworkInterface>> lanInterfaces() => NetworkInterface.list(
  type: InternetAddressType.IPv4,
  includeLinkLocal: true,
);

bool validLanName(String name) =>
    name.trim().isNotEmpty &&
    name.runes.length <= 48 &&
    !RegExp(r'[\x00-\x1f\x7f-\x9f\u2028-\u202e\u2066-\u2069]').hasMatch(name);

typedef LanPeer = ({String host, int port, String name, bool busy});

List<int> lanPacket(String name, int port, String status) => utf8.encode(
  jsonEncode({
    'service': 'iperf3-gui/1',
    'name': name,
    'port': port,
    'status': status,
  }),
);

/// Only the UDP source can become a target. A beacon never supplies a
/// command, an alternate destination, or permission to start a test.
class LanDirectory {
  final _peers = <String, ({LanPeer peer, Duration seen})>{};
  List<LanPeer> get peers => [for (final e in _peers.values) e.peer];

  bool receive(InternetAddress source, List<int> bytes, Duration now) {
    if (!isLanAddress(source) || bytes.length > 512) return false;
    try {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! Map || data['service'] != 'iperf3-gui/1') return false;
      final port = data['port'];
      final name = data['name'];
      final status = data['status'];
      if (port is! int ||
          port < 1 ||
          port > 65535 ||
          name is! String ||
          !validLanName(name) ||
          !const {'ready', 'busy', 'bye'}.contains(status)) {
        return false;
      }
      final key = '${source.address}:$port';
      if (status == 'bye') return _peers.remove(key) != null;
      final old = _peers[key];
      if (old == null && _peers.length >= 64) return false;
      final peer = (
        host: source.address,
        port: port,
        name: name.trim(),
        busy: status == 'busy',
      );
      _peers[key] = (peer: peer, seen: now);
      return old?.peer != peer;
    } on FormatException {
      return false;
    }
  }

  bool expire(Duration now) {
    final count = _peers.length;
    _peers.removeWhere((_, e) => now - e.seen >= const Duration(seconds: 7));
    return count != _peers.length;
  }
}

class LanService {
  const LanService();
  static final group = InternetAddress('239.255.73.33');
  static const port = 45281;

  Stream<bool> announce(
    InternetAddress address,
    int serverPort,
    String name,
    bool Function() busy,
  ) {
    if (!isLanAddress(address) || !validLanName(name)) {
      throw ArgumentError('Invalid announcement');
    }
    final state = StreamController<bool>();
    RawDatagramSocket? socket;
    Timer? timer;
    var closed = false;
    bool send(String status) =>
        socket!.send(lanPacket(name, serverPort, status), group, port) > 0;
    void announceStatus() {
      try {
        state.add(send(busy() ? 'busy' : 'ready'));
      } on SocketException {
        state.add(false);
      }
    }

    state.onListen = () async {
      try {
        socket = await bindSender(address);
        if (closed) {
          socket!.close();
          return;
        }
        announceStatus();
        timer = Timer.periodic(
          const Duration(seconds: 2),
          (_) => announceStatus(),
        );
      } catch (error, stack) {
        if (!closed) state.addError(error, stack);
      }
    };
    state.onCancel = () {
      closed = true;
      timer?.cancel();
      if (socket == null) return;
      try {
        send('bye');
      } on SocketException {
        // A disconnected interface cannot send its goodbye. Peers expire it.
      } finally {
        socket!.close();
      }
    };
    return state.stream.distinct();
  }

  static Future<RawDatagramSocket> bindSender(InternetAddress address) async {
    final socket = await RawDatagramSocket.bind(address, 0);
    try {
      socket.writeEventsEnabled = false;
      socket.readEventsEnabled = false;
      socket.multicastHops = 1;
      socket.setRawOption(
        RawSocketOption(
          RawSocketOption.levelIPv4,
          RawSocketOption.IPv4MulticastInterface,
          address.rawAddress,
        ),
      );
      return socket;
    } catch (_) {
      socket.close();
      rethrow;
    }
  }

  Stream<List<LanPeer>> browse() async* {
    final interfaces = await lanInterfaces();
    final local = {
      for (final i in interfaces)
        for (final a in i.addresses) a.address,
    };
    final socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: true,
    );
    Timer? timer;
    StreamSubscription<RawSocketEvent>? events;
    try {
      socket.writeEventsEnabled = false;
      var joined = false;
      for (final i in interfaces) {
        if (!i.addresses.any(isLanAddress)) continue;
        try {
          socket.joinMulticast(group, i);
          joined = true;
        } on OSError {
          // Windows can return a raw Winsock error for an offline adapter.
        } on SocketException {
          // Other interfaces may still be usable.
        }
      }
      if (!joined) throw const SocketException('No LAN interface');
      final directory = LanDirectory();
      final clock = Stopwatch()..start();
      final changes = StreamController<List<LanPeer>>();
      events = socket.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          final packet = socket.receive();
          if (packet == null || local.contains(packet.address.address)) return;
          if (directory.receive(packet.address, packet.data, clock.elapsed)) {
            changes.add(directory.peers);
          }
        },
        onError: changes.addError,
        onDone: changes.close,
      );
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!changes.isClosed && directory.expire(clock.elapsed)) {
          changes.add(directory.peers);
        }
      });
      yield const [];
      yield* changes.stream;
    } finally {
      timer?.cancel();
      await events?.cancel();
      socket.close();
    }
  }
}
