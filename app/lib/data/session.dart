import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'models.dart';

abstract interface class IperfEngine {
  bool get supportsServer;
  Stream<ServerStatus> watchServer();
  Future<void> startServer(String host, int port);
  Future<void> stopServer();
  Stream<Snapshot> watch();
  Future<String> start(Config config);
  Future<void> cancel(String id);
  Future<List<Snapshot>> listHistory(int offset);
  Future<Snapshot> result(String id);
  Future<void> setHistoryNote(String id, String note);
  Future<void> deleteResult(String id);
  Future<void> retrySave(String id);
  Future<void> save(Preferences prefs);
}

final engineProvider = Provider<IperfEngine?>((_) => null);
final serverProvider = StreamProvider<ServerStatus>((ref) {
  final engine = ref.watch(engineProvider);
  return engine != null && engine.supportsServer
      ? engine.watchServer()
      : const Stream.empty();
});
final serverActive = Provider<bool>(
  (ref) =>
      ref.watch(serverProvider.select((s) => s.valueOrNull?.active ?? false)),
);
final initialPrefs = Provider<Preferences>((_) => const Preferences());
final prefsProvider = StateNotifierProvider<PrefsController, Preferences>(
  (ref) => PrefsController(ref.watch(initialPrefs), ref.watch(engineProvider)),
);
final snapshotProvider = StreamProvider<Snapshot>(
  (ref) => ref.watch(engineProvider)?.watch() ?? const Stream.empty(),
);
final currentProvider = Provider<Snapshot>(
  (ref) => ref.watch(snapshotProvider).valueOrNull ?? const Snapshot(),
);
final pageProvider = StateProvider<int>((_) => 0);
final editingProvider = StateProvider<bool>((_) => false);
final prefsSaveFailed = StateProvider<bool>((_) => false);

class PrefsController extends StateNotifier<Preferences> {
  PrefsController(super.state, this.engine);
  final IperfEngine? engine;
  Future<void> _writes = Future.value();
  Future<void> update(Preferences prefs) {
    state = prefs;
    final write = _writes.then((_) => engine?.save(prefs));
    _writes = write.catchError((Object _) {});
    return write;
  }
}

void changePrefs(WidgetRef ref, Preferences prefs) {
  final warning = ref.read(prefsSaveFailed.notifier);
  ref.read(prefsProvider.notifier).update(prefs).catchError((Object _) {
    warning.state = true;
  });
}
