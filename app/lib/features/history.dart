import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:iperf_gui/design/symbols.dart';
import '../data/history.dart';
import '../data/models.dart';
import '../data/options.dart';
import '../data/report.dart';
import '../data/session.dart';
import '../design/chart.dart';
import '../design/copy_button.dart';
import '../design/motion.dart';
import '../design/result.dart';
import '../design/theme.dart';
import '../l10n/strings.dart';
import 'sharing.dart';

part 'history_compare.dart';
part 'history_filters.dart';
part 'history_header.dart';
part 'history_note.dart';
part 'history_selection.dart';

const _pageSize = 20;
const _savedLimit = 100;

void openComparison(
  BuildContext context,
  String first,
  String second, {
  List<Snapshot> records = const [],
}) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _Comparison(first, second, records),
    ),
  );
}

// Keep the current view across navigation, without saving searches to disk.
final _lastQuery = StateProvider<HistoryQuery>((_) => const HistoryQuery());

final _history = FutureProvider.autoDispose.family<List<Snapshot>, int?>((
  ref,
  count,
) async {
  ref.watch(currentProvider.select((s) => s.stage.active));
  final engine = ref.watch(engineProvider);
  if (engine == null) return [];
  final entries = <String, Snapshot>{};
  // A null limit requests every page, including unsaved results.
  for (int i = 0; count == null || i < count; i += _pageSize) {
    final page = await engine.listHistory(i);
    final before = entries.length;
    for (final entry in page) {
      entries[entry.id] = entry;
    }
    if (page.length < _pageSize || entries.length == before) break;
  }
  return entries.values.toList();
});
final _details = FutureProvider.autoDispose.family<Snapshot, String>(
  (ref, id) => ref.watch(engineProvider)!.result(id),
);

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});
  // A visited tab stays mounted. Re-read records only when navigating back
  // to it, without replacing its scroll position, detail or selection.
  static void refresh(WidgetRef ref) => ref.invalidate(_history);

  @override
  ConsumerState<HistoryPage> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<HistoryPage>
    with TickerProviderStateMixin {
  String? _detail;
  late HistoryQuery _query = ref.read(_lastQuery);
  late int? _limit = _query.isDefault ? _pageSize : null;
  final _focus = FocusNode();
  Set<String>? _checked;
  bool _reading = false;
  bool get _selecting => _checked != null;
  late final _motion = _SelectionMotion(this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.enabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    _motion.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _select(Set<String>? ids) {
    if (_selecting != (ids != null)) {
      _motion.move(ids != null);
      _focus.requestFocus();
    }
    setState(() => _checked = ids);
  }

  void _cancel() {
    _reading = false;
    _select(null);
  }

  void _toggle(String id) {
    if (_reading) return;
    _detail = id;
    final ids = _checked ?? <String>{};
    if (!ids.add(id)) ids.remove(id);
    _select(ids);
  }

  Future<List<Snapshot>?> _loadAll(List<Snapshot> items) async {
    if (_reading) return null;
    if (items.length == _limit) {
      final previous = _limit;
      setState(() {
        _reading = true;
        _limit = null;
      });
      try {
        items = await ref.read(_history(null).future);
      } catch (_) {
        if (!mounted || !_reading) return null;
        setState(() {
          _limit = previous;
          _reading = false;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.historyReadFailed)));
        return null;
      }
      if (!mounted || !_reading) return null;
      setState(() => _reading = false);
    }
    return items;
  }

  Future<void> _all(List<Snapshot> raw, {bool clear = false}) async {
    if (clear && _query.filtered) return;
    final all = await _loadAll(raw);
    if (all == null || !mounted) return;
    final ids = _query.apply(all).map((s) => s.id).toSet();
    if (ids.isEmpty) return;
    if (clear) {
      await _delete(ids, clear: true);
    } else {
      _select(ids);
    }
  }

  Future<void> _export(List<Snapshot> raw) async {
    final selected = _checked?.toSet();
    final records = selected == null ? await _loadAll(raw) : raw;
    if (!mounted || records == null) return;
    final matches = _query.apply(records);
    await showReport(context, [
      for (final s in matches)
        if (selected == null || selected.contains(s.id)) s,
    ], exportOnly: true);
  }

  void _apply(HistoryQuery query) {
    ref.read(_lastQuery.notifier).state = query;
    setState(() {
      _query = query;
      _detail = null;
      _limit = query.isDefault ? _pageSize : null;
    });
  }

  Future<void> _configure(List<Snapshot> raw) async {
    final records = await _loadAll(raw);
    if (!mounted || records == null || _selecting) return;
    final query = await showDialog<HistoryQuery>(
      context: context,
      animationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (_) => _Filters(_query, records),
    );
    if (mounted && query != null) _apply(query);
  }

  void _compare() {
    final ids = _checked!.toList();
    if (ids.length != 2) return;
    openComparison(context, ids.first, ids.last);
  }

  Future<void> _delete(Set<String> ids, {bool clear = false}) async {
    if (ids.isEmpty || _reading) return;
    final engine = ref.read(engineProvider)!;
    final confirmedIds = Set<String>.unmodifiable(ids);
    final failures = await showDialog<Set<String>>(
      context: context,
      animationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      builder: (_) => _DeleteDialog(engine, confirmedIds, clear: clear),
    );
    if (failures == null || !mounted) return;
    if (failures.isNotEmpty) {
      _select(failures);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.deleteIncomplete(failures.length))),
      );
    } else {
      _select(null);
    }
    ref.invalidate(_history);
  }

  void _open(String id, bool wide) {
    if (_selecting) return _toggle(id);
    setState(() => _detail = id);
    if (!wide) {
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (ctx) => Scaffold(
            appBar: AppBar(
              title: Text(ctx.l10n.testDetails),
              actions: [
                Consumer(
                  builder: (context, ref, _) {
                    final record = ref.watch(_details(id)).valueOrNull;
                    if (record == null) return const SizedBox.shrink();
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (record.saved) _NoteAction(record, iconOnly: true),
                        ShareButton(record),
                      ],
                    );
                  },
                ),
              ],
            ),
            body: SafeArea(child: _Detail(id, pushed: true)),
          ),
        ),
      );
    }
  }

  Widget _records(List<Snapshot> records) {
    if (records.isEmpty) {
      return Center(
        child: Text(
          _query.filtered
              ? context.l10n.historyNoMatches
              : context.l10n.historyEmpty,
        ),
      );
    }
    final wide = MediaQuery.sizeOf(context).width >= 980 && !context.largeText;
    final id = records.any((s) => s.id == _detail)
        ? _detail!
        : records.first.id;
    final more = records.length == _limit;
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: ListView.separated(
            separatorBuilder: (_, _) => const SizedBox(height: 4),
            key: _query.isDefault
                ? const PageStorageKey('records')
                : ValueKey(_query),
            itemCount: records.length + (more ? 1 : 0),
            itemBuilder: (context, i) {
              if (i == records.length) {
                return TextButton(
                  onPressed: () => setState(() {
                    final next = _limit! + _pageSize;
                    _limit = next >= _savedLimit ? null : next;
                  }),
                  child: Text(context.l10n.loadMore),
                );
              }
              final s = records[i];
              return _Record(
                key: ValueKey(s.id),
                snapshot: s,
                showVolume: _query.sort == HistorySort.transferred,
                motion: _motion,
                highlighted: _checked?.contains(s.id) ?? (wide && id == s.id),
                selecting: _selecting,
                onToggle: () => _toggle(s.id),
                onTap: () => _open(s.id, wide),
              );
            },
          ),
        ),
        if (wide) ...[
          const SizedBox(width: 24),
          Expanded(flex: 3, child: _Detail(id, selecting: _selecting)),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = _history(_limit);
    final history = ref.watch(provider);
    ref.listen(provider, (_, next) {
      if (!_selecting || next.isLoading || !next.hasValue) return;
      final ids = _query.apply(next.requireValue).map((e) => e.id).toSet();
      if (ids.isEmpty) {
        _cancel();
      } else {
        setState(() => _checked!.retainAll(ids));
      }
    });
    final raw = history.valueOrNull ?? const <Snapshot>[];
    final items = _query.apply(raw);
    final more = items.length == _limit;
    final enabled =
        !_reading &&
        !history.isLoading &&
        !history.hasError &&
        items.isNotEmpty;
    final allSelected =
        !more && items.isNotEmpty && _checked?.length == items.length;
    final toolbar = _HistoryToolbar(
      selectedCount: _checked?.length,
      enabled: enabled,
      allSelected: allSelected,
      canCompare: items.length >= 2,
      filtered: _query.filtered,
      onFilters: enabled || (_query.filtered && !_reading && history.hasValue)
          ? () => _configure(raw)
          : null,
      onCompare: _compare,
      onExport: () => _export(raw),
      onCancel: _cancel,
      onSelect: () => _select({}),
      onSelectAll: () => allSelected ? _select({}) : _all(raw),
      onClear: () => _all(raw, clear: true),
      onDelete: () => _delete(_checked!),
    );
    // A fading history page must not consume Back on the new destination.
    final handleBack = _selecting && TickerMode.valuesOf(context).enabled;
    return PopScope(
      canPop: !handleBack,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && handleBack) _cancel();
      },
      child: CallbackShortcuts(
        bindings: {
          if (enabled)
            const SingleActivator(
              LogicalKeyboardKey.keyA,
              control: true,
              includeRepeats: false,
            ): () =>
                _all(raw),
          if (_selecting) ...{
            const SingleActivator(
              LogicalKeyboardKey.escape,
              includeRepeats: false,
            ): _cancel,
            if (enabled && _checked!.isNotEmpty)
              const SingleActivator(
                LogicalKeyboardKey.delete,
                includeRepeats: false,
              ): () =>
                  _delete(_checked!),
          },
        },
        child: Focus(
          autofocus: true,
          focusNode: _focus,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              AnimatedBuilder(
                animation: _motion.effects,
                child: toolbar,
                builder: (_, child) => Opacity(
                  alwaysIncludeSemantics: true,
                  opacity: _selecting
                      ? _motion.effects.value
                      : 1 - _motion.effects.value,
                  child: child,
                ),
              ),
              if (!_query.isDefault && !_selecting)
                _QuerySummary(
                  _query,
                  items.length,
                  onTap: () => _configure(raw),
                  onReset: () => _apply(const HistoryQuery()),
                ),
              Expanded(
                child: history.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) =>
                      Center(child: Text(context.l10n.historyReadFailed)),
                  data: (_) => _records(items),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Record extends StatefulWidget {
  const _Record({
    super.key,
    required this.snapshot,
    required this.showVolume,
    required this.motion,
    required this.highlighted,
    required this.selecting,
    required this.onToggle,
    required this.onTap,
  });
  final Snapshot snapshot;
  final bool showVolume;
  final _SelectionMotion motion;
  final bool highlighted, selecting;
  final VoidCallback onToggle, onTap;

  @override
  State<_Record> createState() => _RecordState();
}

class _RecordState extends State<_Record> with SingleTickerProviderStateMixin {
  double get _target => widget.highlighted ? 1 : 0;
  late final _tint = AnimationController(vsync: this, value: _target);
  late final _changes = Listenable.merge([
    widget.motion.spatial,
    widget.motion.effects,
    _tint,
  ]);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _tint.value = _target;
    }
  }

  @override
  void didUpdateWidget(_Record oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.highlighted != widget.highlighted) {
      widget.motion.run(_tint, _SelectionMotion.highlight, _target);
    }
  }

  @override
  void dispose() {
    _tint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final selecting = widget.selecting;
    final highlighted = widget.highlighted;
    final motion = widget.motion;
    final time = DateFormat.yMd(
      context.l10n.localeName,
    ).add_Hm().format(DateTime.fromMillisecondsSinceEpoch(s.time));
    String value(HistoryFlow flow) {
      if (widget.showVolume) {
        return flow.bytes == null ? '—' : volume(flow.bytes!);
      }
      final rate = flow.average;
      if (rate == null) return '—';
      final unit = rate >= 1e9 ? RateUnit.giga : RateUnit.mega;
      return '${unit.number(rate)} ${unit.label}';
    }

    final main = value(HistoryFlow.of(s));
    final rateText = s.config.bidirectional
        ? '${context.l10n.upload} $main · ${context.l10n.download} ${value(HistoryFlow.of(s, download: true))}'
        : main;
    final title = Text(
      '${s.config.target!.name} · ${s.config.options.protocol} · ${context.l10n.directionLabel(s.config.mode)}',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final subtitle = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$time\n${context.l10n.stageLabel(s.stage)}  $rateText'),
        if (s.note.isNotEmpty)
          Text(
            s.note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.type.bodyMedium?.copyWith(
              color: context.colors.primary,
            ),
          ),
      ],
    );
    return GestureDetector(
      onSecondaryTap: widget.onToggle,
      child: Semantics(
        checked: selecting ? highlighted : null,
        child: AnimatedBuilder(
          animation: _changes,
          builder: (context, _) {
            final offset = 44 * motion.spatial.value;
            final background = context.colors.secondaryContainer.withValues(
              alpha: _tint.value,
            );
            return Stack(
              children: [
                ListTile(
                  contentPadding: EdgeInsetsDirectional.only(
                    start: 16 + offset,
                    end: 16,
                  ),
                  shape: const RoundedRectangleBorder(
                    borderRadius: groupRadius,
                  ),
                  selected: highlighted,
                  tileColor: background,
                  selectedTileColor: background,
                  selectedColor: context.colors.onSecondaryContainer,
                  title: title,
                  subtitle: subtitle,
                  onTap: widget.onTap,
                  onLongPress: widget.onToggle,
                ),
                if (selecting || motion.effects.value > 0)
                  PositionedDirectional(
                    top: 0,
                    bottom: 0,
                    start: offset - 36,
                    child: IgnorePointer(
                      ignoring: !selecting,
                      child: ExcludeSemantics(
                        child: ExcludeFocus(
                          child: Opacity(
                            opacity: motion.effects.value,
                            child: Checkbox(
                              value: selecting && highlighted,
                              onChanged: (_) => widget.onToggle(),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail(this.id, {this.pushed = false, this.selecting = false});
  final String id;
  final bool pushed, selecting;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(_details(id));
    return Material(
      color: context.colors.surfaceContainerLow,
      borderRadius: panelRadius,
      child: SpringTransition(
        // One transition per selection. Resolving the query cannot restart it.
        trigger: id,
        spring: MotionSpring.effects,
        builder: (_, value, child) => Opacity(
          opacity: selecting || pushed || details.hasError
              ? 1
              : value.clamp(0.0, 1.0),
          alwaysIncludeSemantics: true,
          child: child,
        ),
        child: details.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(child: Text(context.l10n.detailsReadFailed)),
          data: (s) => ListView(
            key: ValueKey(('detail', s.id)),
            padding: pushed
                ? const EdgeInsets.all(16)
                : const EdgeInsets.fromLTRB(22, 18, 22, 12),
            children: [
              _DetailHeader(
                s,
                pushed: pushed,
                selecting: selecting,
                onReuse:
                    ref.watch(currentProvider.select((v) => v.stage.active))
                    ? null
                    : () {
                        changePrefs(
                          ref,
                          ref
                              .read(prefsProvider)
                              .copy(
                                draft: s.cooperative
                                    ? s.config.withTarget(null)
                                    : s.config,
                              ),
                        );
                        ref.read(editingProvider.notifier).state = true;
                        ref.read(pageProvider.notifier).state = 0;
                        if (pushed) Navigator.pop(context);
                      },
              ),
              if (s.saved && s.note.isNotEmpty)
                _NoteAction(s, selecting: selecting),
              SizedBox(height: pushed ? 16 : 10),
              Measurement.history(s),
              const SizedBox(height: 12),
              if (!s.saved)
                TextButton(
                  onPressed: () async {
                    try {
                      await ref.read(engineProvider)!.retrySave(id);
                      if (context.mounted) {
                        ref.invalidate(_details(id));
                        ref.invalidate(_history);
                      }
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(context.l10n.saveFailed)),
                        );
                      }
                    }
                  },
                  child: Text(context.l10n.retrySave),
                ),
              if (!selecting)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.error,
                  ),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(context.l10n.deleteRecordPrompt),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: Text(context.l10n.cancel),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: Text(context.l10n.delete),
                          ),
                        ],
                      ),
                    );
                    if (ok != true || !context.mounted) return;
                    try {
                      await ref.read(engineProvider)!.deleteResult(id);
                      if (!context.mounted) return;
                      ref.invalidate(_history);
                      if (pushed) Navigator.pop(context);
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(context.l10n.deleteFailed)),
                        );
                      }
                    }
                  },
                  child: Text(context.l10n.deleteRecord),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
