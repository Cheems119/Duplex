part of 'client.dart';

final _lastPlan = StateProvider((_) => const RepeatPlan());

Future<void> _startContinuous(BuildContext context, WidgetRef ref) async {
  final l = context.l10n;
  void explain(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  if (ref.read(prefsProvider).draft.target == null) {
    await chooseTarget(context, ref);
    if (!context.mounted) return;
  }
  final config = ref.read(prefsProvider).draft;
  final target = config.target;
  if (target == null) return;
  if (config.connectionError case final error?) {
    explain(l.connectionError(error));
    return;
  }
  if (ref.read(engineProvider) == null) {
    explain(l.operationFailed);
    return;
  }
  if (ref.read(serverActive)) {
    explain(l.lanStopFirst);
    return;
  }
  final previous = ref.read(_lastPlan);
  final plan = await showDialog<RepeatPlan>(
    context: context,
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (_) => _ContinuousDialog(config, previous),
  );
  if (plan == null || !context.mounted) return;
  if (ref.read(currentProvider).stage.active || ref.read(serverActive)) {
    explain(ref.read(serverActive) ? l.lanStopFirst : l.clientTestRunning);
    return;
  }
  ref.read(_lastPlan.notifier).state = plan;
  ref.read(editingProvider.notifier).state = true;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          DeviceTests(config: config, targets: [target], repeat: plan),
    ),
  );
}

class _ContinuousDialog extends StatefulWidget {
  const _ContinuousDialog(this.config, this.initial);
  final Config config;
  final RepeatPlan initial;
  @override
  State<_ContinuousDialog> createState() => _ContinuousDialogState();
}

class _ContinuousDialogState extends State<_ContinuousDialog> {
  late int rounds = widget.initial.rounds;
  late int gap = widget.initial.gap;
  late bool manual = widget.initial.untilStopped;

  Widget _picker({required bool interval}) {
    final l = context.l10n;
    final title = interval ? l.repeatGap : l.repeatRounds;
    final selected = interval ? gap : rounds;
    final presets = interval ? const [0, 5, 30] : const [3, 5, 10];
    void change(int n) => setState(() {
      if (interval) {
        gap = n;
      } else {
        rounds = n;
      }
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(title, style: context.type.labelLarge),
        Row(
          spacing: 4,
          children: [
            Expanded(
              child: _TestSegments<int>(
                values: [...presets, if (!presets.contains(selected)) selected],
                selected: selected,
                label: interval ? l.seconds : (v) => '$v',
                semanticLabel: interval ? l.spokenSeconds : (v) => '$title $v',
                onChanged: change,
              ),
            ),
            IconButton(
              tooltip: title,
              icon: const Icon(Symbols.edit_rounded, size: 20),
              onPressed: () async {
                final n = await numberDialog(
                  context,
                  title,
                  selected,
                  interval ? RepeatPlan.maxGap : RepeatPlan.limit,
                  min: interval ? 0 : 2,
                );
                if (n != null && mounted) change(n);
              },
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final target = widget.config.target!;
    final hint = context.type.bodyMedium?.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: SizedBox(
        width: 428,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      namesRoute: true,
                      header: true,
                      child: Text(
                        l.continuous,
                        style: context.type.headlineSmall,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(target.name, style: context.type.titleMedium),
                    Text(target.address, style: hint),
                    const SizedBox(height: 6),
                    Text(
                      l.testSummary(widget.config),
                      style: context.type.labelLarge?.copyWith(
                        color: context.colors.primary,
                        fontFeatures: numbers,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(l.repeatManual),
                      value: manual,
                      onChanged: (v) => setState(() => manual = v),
                    ),
                    MotionReveal(
                      open: !manual,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 16),
                        child: _picker(interval: false),
                      ),
                    ),
                    _picker(interval: true),
                    const SizedBox(height: 14),
                    Text(l.repeatHelp, style: hint),
                    if (manual) ...[
                      const SizedBox(height: 8),
                      Text(l.repeatLimit, style: hint),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(l.cancel),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(
                      context,
                      RepeatPlan(
                        rounds: rounds,
                        gap: gap,
                        untilStopped: manual,
                      ),
                    ),
                    child: Text(l.startTest),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
