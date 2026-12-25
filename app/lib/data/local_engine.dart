import 'dart:convert';
import 'dart:io';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:path_provider/path_provider.dart';
import 'models.dart';
import 'session.dart';
import 'native/api.dart' as api;
import 'native/frb_generated.dart';

// path_provider derives the Windows folder from the executable's ProductName.
// Keep existing profiles in place so older versions can still read them.
Future<Directory> windowsProfileDirectory(Directory support) async {
  final previous = Directory.fromUri(support.parent.uri.resolve('iperf_gui/'));
  return await previous.exists() ? previous : support;
}

Future<Directory> _profileDirectory() async {
  final support = await getApplicationSupportDirectory();
  if (Platform.isWindows) return windowsProfileDirectory(support);
  return support;
}

class LocalEngine implements IperfEngine {
  String? _activeId;
  bool _background = false;
  void resume() => _background = false;
  Future<void> stopForBackground() async {
    _background = true;
    final id = _activeId;
    if (id != null) await cancel(id);
    if (supportsServer) await api.stopServer();
  }

  @override
  bool supportsServer = false;
  @override
  Stream<ServerStatus> watchServer() =>
      api.watchServer().map((s) => ServerStatus.from(jsonDecode(s)));
  @override
  Future<void> startServer(String host, int port) =>
      api.startServer(host: host, port: port);
  @override
  Future<void> stopServer() async {
    await api.stopServer();
    await watchServer()
        .firstWhere((s) => !s.active)
        .timeout(const Duration(seconds: 5));
  }

  Future<Preferences> open({Directory? storage}) async {
    final library = Platform.isAndroid
        ? "libiperf_bridge.so"
        : File(
            Platform.resolvedExecutable,
          ).parent.uri.resolve('iperf_bridge.dll').toFilePath();
    await RustLib.init(externalLibrary: ExternalLibrary.open(library));
    final directory = storage ?? await _profileDirectory();
    final init = jsonDecode(await api.initialize(directory: directory.path));
    supportsServer = init['capabilities']['server'] == true;
    if (init['capabilities']['client'] != true) {
      throw UnsupportedError('client');
    }
    return init['preferences'] == null
        ? const Preferences()
        : Preferences.from(init['preferences']);
  }

  @override
  Stream<Snapshot> watch() async* {
    String id = '';
    int revision = -1;
    await for (final json in api.watch()) {
      if (json == 'null') {
        yield const Snapshot();
        continue;
      }
      final snap = Snapshot.from(jsonDecode(json));
      if (id == snap.id && snap.revision <= revision) continue;
      if (id != snap.id && id.isNotEmpty && snap.stage != Stage.starting) {
        continue;
      }
      id = snap.id;
      revision = snap.revision;
      _activeId = snap.stage.active ? snap.id : null;
      if (_background && snap.stage.active && snap.stage != Stage.cancelling) {
        await cancel(snap.id);
      }
      yield snap;
    }
  }

  @override
  Future<String> start(Config config) => api.start(config: jsonEncode(config));
  Future<String> startCooperative(Config config, String key, bool serve) =>
      api.startCooperative(config: jsonEncode(config), key: key, serve: serve);
  @override
  Future<void> cancel(String id) => api.cancel(id: id);
  @override
  Future<void> save(Preferences prefs) =>
      api.savePreferences(data: jsonEncode(prefs));
  @override
  Future<List<Snapshot>> listHistory(int offset) async => [
    for (final item in jsonDecode(await api.listHistory(offset: offset)))
      Snapshot.from(item),
  ];
  @override
  Future<Snapshot> result(String id) async =>
      Snapshot.from(jsonDecode(await api.result(id: id)));
  @override
  Future<void> setHistoryNote(String id, String note) =>
      api.setHistoryNote(id: id, note: note);
  @override
  Future<void> deleteResult(String id) => api.deleteResult(id: id);
  @override
  Future<void> retrySave(String id) => api.retrySave(id: id);
}
