part of 'history.dart';

enum _HistoryAction { select, compare, export, clear }

// One pair of springs drives the visible rows and toolbar together.
class _SelectionMotion with WidgetsBindingObserver {
  _SelectionMotion(TickerProvider vsync)
    : spatial = AnimationController.unbounded(vsync: vsync),
      effects = AnimationController(vsync: vsync) {
    WidgetsBinding.instance.addObserver(this);
  }

  final AnimationController spatial, effects;
  static final _position = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 380,
    ratio: .8,
  );
  static final _opacity = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 1600,
  );
  static final highlight = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 3800,
  );
  bool _enabled = true;
  double _target = 0;

  set enabled(bool value) {
    _enabled = value;
    if (!value) _finish();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _finish();
    }
  }

  void _finish() {
    spatial.value = effects.value = _target;
  }

  void move(bool selecting) {
    _target = selecting ? 1 : 0;
    run(spatial, _position, _target);
    run(effects, _opacity, _target);
  }

  void run(
    AnimationController controller,
    SpringDescription spring,
    double target,
  ) {
    if (!_enabled) {
      controller.value = target;
      return;
    }
    controller.animateWith(
      SpringSimulation(
        spring,
        controller.value,
        target,
        controller.velocity,
        tolerance: const Tolerance(distance: .001, velocity: .01),
        snapToEnd: true,
      ),
    );
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    spatial.dispose();
    effects.dispose();
  }
}

class _HistoryToolbar extends StatelessWidget {
  const _HistoryToolbar({
    required this.selectedCount,
    required this.allSelected,
    required this.enabled,
    required this.canCompare,
    required this.filtered,
    required this.onFilters,
    required this.onCompare,
    required this.onExport,
    required this.onCancel,
    required this.onSelect,
    required this.onSelectAll,
    required this.onClear,
    required this.onDelete,
  });

  final int? selectedCount;
  final bool allSelected, enabled, canCompare, filtered;
  final VoidCallback? onFilters;
  final VoidCallback onCompare, onExport;
  final VoidCallback onCancel, onSelect, onSelectAll, onClear, onDelete;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final count = selectedCount;
    final error = context.colors.error;
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (count == null) {
      return Row(
        children: [
          Expanded(child: Text(l.history, style: context.type.headlineSmall)),
          IconButton(
            tooltip: l.sortFilter,
            icon: const Icon(Symbols.tune_rounded),
            onPressed: onFilters,
          ),
          PopupMenuButton<_HistoryAction>(
            enabled: enabled,
            tooltip: l.historyMenu,
            icon: const Icon(Symbols.more_vert_rounded),
            position: PopupMenuPosition.under,
            offset: const Offset(0, 8),
            shape: const RoundedRectangleBorder(borderRadius: groupRadius),
            popUpAnimationStyle: reduced ? AnimationStyle.noAnimation : null,
            onSelected: (action) {
              if (action == _HistoryAction.clear) return onClear();
              if (action == _HistoryAction.export) return onExport();
              onSelect();
              if (action == _HistoryAction.compare) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(l.selectForComparison)));
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _HistoryAction.select,
                child: Row(
                  spacing: 12,
                  children: [
                    const Icon(Symbols.checklist_rounded),
                    Flexible(child: Text(l.selectRecords)),
                  ],
                ),
              ),
              if (canCompare)
                PopupMenuItem(
                  value: _HistoryAction.compare,
                  child: Row(
                    spacing: 12,
                    children: [
                      const Icon(Symbols.compare_arrows_rounded),
                      Flexible(child: Text(l.compareRecords)),
                    ],
                  ),
                ),
              PopupMenuItem(
                value: _HistoryAction.export,
                child: Row(
                  spacing: 12,
                  children: [
                    const Icon(Symbols.ios_share_rounded),
                    Flexible(
                      child: Text(filtered ? l.exportMatches : l.exportRecords),
                    ),
                  ],
                ),
              ),
              if (!filtered)
                PopupMenuItem(
                  value: _HistoryAction.clear,
                  child: Row(
                    spacing: 12,
                    children: [
                      Icon(Symbols.delete_sweep_rounded, color: error),
                      Flexible(
                        child: Text(
                          l.clearHistory,
                          style: TextStyle(color: error),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      );
    }
    final cancel = IconButton(
      tooltip: l.cancel,
      icon: const Icon(Symbols.close_rounded),
      onPressed: onCancel,
    );
    final title = Text(
      l.selectedCount(count),
      style: context.type.titleMedium?.copyWith(fontFeatures: numbers),
    );
    final all = TextButton(
      onPressed: enabled ? onSelectAll : null,
      child: Text(allSelected ? l.deselectAll : l.selectAll),
    );
    final compare = IconButton.filledTonal(
      tooltip: count == 2 ? l.compareRecords : l.selectForComparison,
      onPressed: enabled && count == 2 ? onCompare : null,
      icon: const Icon(Symbols.compare_arrows_rounded),
    );
    final export = IconButton(
      tooltip: l.exportSelected,
      icon: const Icon(Symbols.ios_share_rounded),
      onPressed: enabled && count > 0 ? onExport : null,
    );
    final delete = IconButton(
      tooltip: l.delete,
      icon: const Icon(Symbols.delete_rounded),
      color: error,
      onPressed: enabled && count > 0 ? onDelete : null,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(190) + 192) {
          return Column(
            children: [
              Row(
                children: [
                  cancel,
                  Expanded(child: title),
                  export,
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(child: all),
                  compare,
                  delete,
                ],
              ),
            ],
          );
        }
        return Row(
          children: [
            cancel,
            Expanded(child: title),
            all,
            export,
            compare,
            delete,
          ],
        );
      },
    );
  }
}

// Keep the confirmed IDs fixed even if a running test finishes behind the dialog.
class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog(this.engine, this.ids, {required this.clear});

  final IperfEngine engine;
  final Set<String> ids;
  final bool clear;

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  bool deleting = false;

  Future<void> _confirm() async {
    if (deleting) return;
    setState(() => deleting = true);
    final failures = <String>{};
    // Use the same active-test protection and disk lock as single deletion.
    for (final id in widget.ids) {
      try {
        await widget.engine.deleteResult(id);
      } catch (_) {
        failures.add(id);
      }
    }
    if (mounted) Navigator.pop(context, failures);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final n = widget.ids.length;
    return PopScope(
      canPop: !deleting,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          widget.clear ? l.clearHistoryPrompt : l.deleteRecordsPrompt(n),
        ),
        content: Text(widget.clear ? l.clearHistoryWarning(n) : l.cannotUndo),
        actions: [
          TextButton(
            onPressed: deleting ? null : () => Navigator.pop(context),
            child: Text(l.cancel),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: context.colors.error),
            onPressed: deleting ? null : _confirm,
            child: Text(
              deleting
                  ? l.deleting
                  : widget.clear
                  ? l.clearHistory
                  : l.delete,
            ),
          ),
        ],
      ),
    );
  }
}
