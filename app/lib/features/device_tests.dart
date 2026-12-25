import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/device_queue.dart';
import '../data/history.dart';
import '../data/models.dart';
import '../data/platform_tasks.dart';
import '../data/report.dart';
import '../data/session.dart';
import '../design/motion.dart';
import '../design/result.dart';
import '../design/symbols.dart';
import '../design/theme.dart';
import '../l10n/strings.dart';
import 'history.dart';
import 'sharing.dart';

class DeviceTests extends ConsumerStatefulWidget {
  const DeviceTests({
    super.key,
    required this.config,
    required this.targets,
    this.repeat,
  });
  final Config config;
  final List<Target> targets;
  final RepeatPlan? repeat;

  @override
  ConsumerState<DeviceTests> createState() => _DeviceTestsState();
}

class _DeviceTestsState extends ConsumerState<DeviceTests> {
  late final DeviceQueue queue;
  late final PlatformTasks _tasks;
  final _compare = <String>{};

  @override
  void initState() {
    super.initState();
    queue = DeviceQueue(
      ref.read(engineProvider)!,
      widget.config,
      widget.targets,
      repeat: widget.repeat,
    );
    _tasks = ref.read(platformTasks)..attach(queue);
    ref.listenManual(snapshotProvider, (_, value) {
      if (value.hasError) {
        queue.lostStream();
      } else if (value.hasValue) {
        queue.accept(value.requireValue);
      }
    });
    queue.addListener(_refresh);
    queue.run(() => ref.read(currentProvider));
  }

  void _refresh() {
    setState(() {
      if (queue.done) {
        final completed = queue.results
            .where((r) => r.stage == Stage.completed)
            .map((r) => r.id)
            .toList();
        // Repeated rounds appear newest first. Keep A before B in time.
        _compare.addAll(
          widget.repeat != null && completed.length > 2
              ? completed.skip(completed.length - 2)
              : completed.take(2),
        );
      }
    });
  }

  @override
  void dispose() {
    _tasks.detach(queue);
    queue.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final records = queue.results.where((r) => r.id.isNotEmpty).toList();
    final count = queue.targets.length;
    final n = queue.results.length;
    final done = queue.done;
    final elapsed = queue.current?.samples.lastOrNull?.end ?? 0;
    final fraction = (elapsed / queue.config.seconds).clamp(0.0, 1.0);
    final c = context.colors;
    final light = c.brightness == Brightness.light;
    return PopScope(
      canPop: done,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: done,
          title: Text(
            done
                ? l.lanSummary
                : widget.repeat != null
                ? l.continuous
                : l.lanQueue,
          ),
          actions: [
            if (done && records.isNotEmpty)
              IconButton(
                icon: const Icon(Symbols.ios_share_rounded),
                tooltip: l.exportRecords,
                onPressed: () => showReport(context, records, exportOnly: true),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                children: [
                  ValueListenableBuilder<bool>(
                    valueListenable: _tasks.unavailable,
                    builder: (context, failed, _) => failed
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              l.backgroundFailed,
                              style: TextStyle(color: c.error),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Expanded(
                    child: widget.repeat != null
                        ? _rounds(context, widget.repeat!, records.length >= 2)
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                            children: [
                              Text(
                                l.testSummary(queue.config),
                                style: context.type.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              if (!done && n < count) ...[
                                LinearProgressIndicator(
                                  value: (n + fraction) / count,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  '${n + 1} / $count  ·  ${queue.targets[n].name}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ] else ...[
                                if (queue.stopped)
                                  Text(
                                    l.lanStopped,
                                    style: context.type.titleMedium,
                                  ),
                                if (records.length >= 2) Text(l.lanCompare),
                              ],
                              const SizedBox(height: 12),
                              for (var i = 0; i < count; i++)
                                _row(context, i, records.length >= 2),
                            ],
                          ),
                  ),
                  if (!done || records.length >= 2)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: SizedBox(
                        width: double.infinity,
                        child: done
                            ? FilledButton.icon(
                                onPressed: _compare.length == 2
                                    ? () => openComparison(
                                        context,
                                        _compare.first,
                                        _compare.last,
                                        records: records,
                                      )
                                    : null,
                                icon: const Icon(
                                  Symbols.compare_arrows_rounded,
                                ),
                                label: Text(l.compareRecords),
                              )
                            : FilledButton.icon(
                                onPressed: queue.stopped ? null : queue.stop,
                                style: FilledButton.styleFrom(
                                  backgroundColor: light
                                      ? c.error
                                      : c.errorContainer,
                                  foregroundColor: light
                                      ? c.onError
                                      : c.onErrorContainer,
                                ),
                                icon: const Icon(FilledSymbols.stop_rounded),
                                label: Text(
                                  queue.stopped
                                      ? l.stopping
                                      : widget.repeat != null
                                      ? l.stopTest
                                      : l.lanStop,
                                ),
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rounds(BuildContext context, RepeatPlan plan, bool compare) {
    final l = context.l10n;
    final target = widget.targets.single;
    final waiting = queue.remaining > 0;
    final last = queue.results.lastOrNull;
    final number = queue.finishedCount + (waiting ? 0 : 1);
    final current = waiting ? last : queue.current;
    final muted = context.type.bodyMedium?.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return ListView.builder(
      key: ValueKey(queue.done),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: queue.results.length + 1,
      itemBuilder: (context, i) {
        if (i > 0) return _row(context, queue.results.length - i, compare);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              if (queue.done) ...[
                Text(target.name, style: context.type.titleLarge),
                Text(
                  '${target.address}\n${l.testSummary(widget.config)} · ${l.repeatGap} ${l.seconds(plan.gap)}',
                  style: muted,
                ),
                if (last != null && !last.saved && last.id.isNotEmpty)
                  Text(
                    l.repeatSavedError,
                    style: TextStyle(color: context.colors.error),
                  )
                else if (queue.stopped)
                  Text(l.repeatStopped, style: context.type.titleMedium),
                if (compare) Text(l.lanCompare, style: muted),
              ] else ...[
                TestHeader(
                  current?.stage ?? Stage.starting,
                  roundTitle: plan.untilStopped
                      ? l.repeatRound(number)
                      : '${l.repeatRound(number)} / ${plan.rounds}',
                ),
                if (waiting)
                  Text(
                    l.repeatWait(queue.remaining),
                    style: context.type.titleMedium?.copyWith(
                      color: context.colors.primary,
                      fontFeatures: numbers,
                    ),
                  ),
                if (current != null)
                  Measurement(
                    current,
                    key: ValueKey(current.id),
                    compact: true,
                    live: !waiting,
                  ),
              ],
              if (queue.firstRound > 1) Text(l.repeatLimit, style: muted),
              if (queue.results.isNotEmpty)
                Text(l.repeatResults, style: context.type.titleMedium),
            ],
          ),
        );
      },
    );
  }

  void _details(Snapshot record, String title) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(title), actions: [ShareButton(record)]),
          body: SafeArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [Measurement(record, compact: true)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, int index, bool compare) {
    final l = context.l10n;
    final repeated = widget.repeat != null;
    final target = repeated ? queue.targets.single : queue.targets[index];
    final name = repeated
        ? l.repeatRound(queue.firstRound + index)
        : target.name;
    final n = queue.results.length;
    final active = !queue.done && index == n;
    final result = index < n
        ? queue.results[index]
        : active
        ? queue.current
        : null;
    final status = result != null
        ? l.stageLabel(result.stage)
        : active
        ? l.connecting
        : queue.done
        ? l.lanSkipped
        : l.lanPending;
    final record = queue.done && result != null && result.id.isNotEmpty;
    final selected = record && _compare.contains(result.id);
    final c = context.colors;
    final type = context.type;
    final value = result == null ? '' : _rates(l, result);
    final success = Theme.of(context).extension<SuccessColors>()!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: active
            ? c.primaryContainer
            : selected
            ? c.secondaryContainer
            : c.surfaceContainerLow,
        borderRadius: groupRadius,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: type.titleMedium,
                        ),
                        if (!repeated)
                          Text(target.address, style: type.bodyMedium)
                        else if (result != null && result.time > 0)
                          Text(
                            DateFormat('yyyy-MM-dd HH:mm:ss').format(
                              DateTime.fromMillisecondsSinceEpoch(result.time),
                            ),
                            style: type.bodyMedium?.copyWith(
                              fontFeatures: numbers,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (record && repeated)
                    IconButton(
                      tooltip: l.testDetails,
                      icon: const Icon(Symbols.info_rounded),
                      onPressed: () => _details(result, name),
                    ),
                  if (record && compare)
                    Checkbox(
                      value: selected,
                      semanticLabel: name,
                      onChanged: selected || _compare.length < 2
                          ? (v) => setState(() {
                              if (v == true) {
                                _compare.add(result.id);
                              } else {
                                _compare.remove(result.id);
                              }
                            })
                          : null,
                    ),
                  if (record && !compare && !repeated)
                    IconButton(
                      onPressed: () => showReport(context, [result]),
                      tooltip: l.shareResults,
                      icon: const Icon(Symbols.share_rounded),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SpringTransition(
                    spring: MotionSpring.effectsFast,
                    trigger: status,
                    builder: (_, v, child) =>
                        Opacity(opacity: v.clamp(0, 1), child: child),
                    child: Container(
                      decoration: ShapeDecoration(
                        color: switch (result?.stage) {
                          Stage.completed => success.container,
                          Stage.failed => c.errorContainer,
                          _ => c.surfaceContainerHighest,
                        },
                        shape: const StadiumBorder(),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: Text(
                        status,
                        style: type.labelLarge?.copyWith(
                          color: switch (result?.stage) {
                            Stage.completed => success.onContainer,
                            Stage.failed => c.onErrorContainer,
                            _ => c.onSurfaceVariant,
                          },
                        ),
                      ),
                    ),
                  ),
                  if (value.isNotEmpty)
                    Text(
                      value,
                      style: type.titleMedium?.copyWith(
                        color: c.primary,
                        fontFeatures: numbers,
                      ),
                    ),
                ],
              ),
              if (result != null && result.stage == Stage.failed)
                Text(
                  result.id.isEmpty ? l.operationFailed : l.testError(result),
                ),
              if (result?.stage == Stage.completed &&
                  (result!.incomplete || result.download?.incomplete == true))
                Text(l.lanPartial),
              if (record && !result.saved)
                Text(l.lanNotSaved, style: TextStyle(color: c.error)),
            ],
          ),
        ),
      ),
    );
  }

  String _rates(AppLocalizations l, Snapshot s) {
    final live = s.stage.active;
    final up = live ? s.rate : HistoryFlow.of(s).average;
    final down = live
        ? s.download?.samples.lastOrNull?.bps
        : HistoryFlow.of(s, download: true).average;
    if (up == null && (!s.config.bidirectional || down == null)) return '';
    if (s.config.bidirectional) {
      return '${l.upload} ${reportRate(up)}  ·  ${l.download} ${reportRate(down)}';
    }
    return live ? reportRate(up) : '${l.averageRate} ${reportRate(up)}';
  }
}
