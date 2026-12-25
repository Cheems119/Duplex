import 'dart:async';

import 'package:flutter/foundation.dart';
import 'models.dart';
import 'session.dart';

/// Each round is an independent native test, including its own warm-up.
class RepeatPlan {
  const RepeatPlan({this.rounds = 3, this.gap = 0, this.untilStopped = false})
    : assert(rounds >= 2 && rounds <= limit),
      assert(gap >= 0 && gap <= maxGap);
  static const limit = 100;
  static const maxGap = 3600;
  final int rounds, gap;
  final bool untilStopped;
}

/// One client at a time. The owner forwards the existing engine
/// stream so a queued run never opens a second native subscription.
class DeviceQueue extends ChangeNotifier {
  DeviceQueue(this.engine, this.config, List<Target> targets, {this.repeat})
    : assert(repeat == null || targets.length == 1),
      targets = List.unmodifiable(targets);

  final RepeatPlan? repeat;
  final IperfEngine engine;
  final Config config;
  final List<Target> targets;
  final results = <Snapshot>[];
  Snapshot? current;
  String? _id;
  Completer<Snapshot?>? _terminal;
  bool stopped = false, done = false, _disposed = false, _started = false;
  int _discarded = 0;
  int get finishedCount => _discarded + results.length;
  int get firstRound => _discarded + 1;
  int remaining = 0;
  Completer<void>? _waiting;
  Timer? _timer;

  bool get _hasNext {
    final plan = repeat;
    if (plan == null) return finishedCount < targets.length;
    return plan.untilStopped || finishedCount < plan.rounds;
  }

  Future<void> _wait(int seconds) {
    final waiting = _waiting = Completer<void>();
    remaining = seconds;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      remaining = seconds - timer.tick;
      if (remaining <= 0) _endWait();
      _update();
    });
    _update();
    return waiting.future;
  }

  void _endWait() {
    _timer?.cancel();
    _timer = null;
    remaining = 0;
    _waiting?.complete();
    _waiting = null;
  }

  void accept(Snapshot snapshot) {
    final terminal = _terminal;
    if (terminal == null ||
        terminal.isCompleted ||
        snapshot.id != _id ||
        snapshot.stage == Stage.idle) {
      return;
    }
    current = snapshot;
    if (!snapshot.stage.active) terminal.complete(snapshot);
    _update();
  }

  void _update() {
    if (!_disposed) notifyListeners();
  }

  void stop() {
    if (done || stopped) return;
    stopped = true;
    _endWait();
    if (_id != null) _cancel(_id!);
    _update();
  }

  Future<void> _cancel(String id) async {
    try {
      await engine.cancel(id);
    } catch (_) {
      // Keep waiting for the engine's actual terminal state or deadline.
    }
  }

  void lostStream() {
    stop();
    final terminal = _terminal;
    if (terminal != null && !terminal.isCompleted) terminal.complete(null);
  }

  Future<void> run(Snapshot Function() latest) async {
    if (_started) return;
    _started = true;
    final deadline = Duration(
      seconds: config.seconds + config.options.omit + 12,
      milliseconds: config.options.connectMs,
    );
    while (!stopped && _hasNext) {
      final target = repeat == null ? targets[finishedCount] : targets.single;
      final next = config.copy(target: target);
      final terminal = _terminal = Completer<Snapshot?>();
      Snapshot? result;
      try {
        final start = engine.start(next);
        final id = _id = await start.timeout(
          const Duration(seconds: 10),
          onTimeout: () {
            stop();
            // If the native call eventually succeeds, only cancel its own id.
            unawaited(start.then(_cancel).catchError((Object _) {}));
            throw TimeoutException('No test id');
          },
        );
        // Fast failures can arrive before the bridge returns the new id.
        if (!_disposed) accept(latest());
        if (stopped) _cancel(id);
        result = await terminal.future.timeout(
          deadline,
          onTimeout: () {
            stop();
            return null;
          },
        );
      } catch (_) {
        if (_id != null) stop();
      } finally {
        _terminal = null;
        _id = null;
        current = null;
      }
      results.add(
        result ?? Snapshot(config: next, stage: Stage.failed, saved: false),
      );
      if (result?.stage == Stage.cancelled ||
          result?.stage == Stage.interrupted) {
        stopped = true;
      }
      final plan = repeat;
      if (plan != null) {
        if (results.length > RepeatPlan.limit) {
          results.removeAt(0);
          _discarded++;
        }
        // Do not create an unbounded backlog of unsaved native results.
        if (result == null || !result.saved) stopped = true;
        if (!stopped && _hasNext) {
          final delay = result?.stage == Stage.failed && plan.gap < 5
              ? 5
              : plan.gap;
          if (delay > 0) {
            await _wait(delay);
            continue;
          }
        }
      }
      // Publish the final result together with done, never as a new round.
      if (!stopped && _hasNext) _update();
    }
    done = true;
    _update();
  }

  @override
  void dispose() {
    _disposed = true;
    if (!done) lostStream();
    super.dispose();
  }
}
