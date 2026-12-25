part of 'history.dart';

class _DetailHeader extends StatelessWidget {
  const _DetailHeader(
    this.record, {
    required this.pushed,
    required this.selecting,
    required this.onReuse,
  });

  final Snapshot record;
  final bool pushed, selecting;
  final VoidCallback? onReuse;

  @override
  Widget build(BuildContext context) {
    final cfg = record.config;
    final l = context.l10n;
    final c = context.colors;
    final style = context.type.bodyMedium?.copyWith(color: c.onSurfaceVariant);
    final route = TransferRoute(cfg, prominent: true);
    final badge = StageBadge(record.stage);
    final title = Wrap(
      spacing: 13,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [route, badge],
    );
    final actions = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // On a pushed page the app bar keeps these actions in reach.
        if (!pushed && !selecting) ...[
          if (record.saved) _NoteAction(record, iconOnly: true),
          ShareButton(record),
          const SizedBox(width: 8),
        ],
        FilledButton.icon(
          onPressed: onReuse,
          icon: const Icon(Symbols.tune_rounded, size: 18),
          label: Text(l.reuseParameters),
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 40),
            tapTargetSize: MaterialTapTargetSize.padded,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            textStyle: context.type.labelLarge,
          ),
        ),
      ],
    );
    final address = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Tooltip(
            message: l.viewAndCopyAddress,
            child: InkWell(
              onTap: () => showTransferAddress(
                context,
                cfg,
                command: record.cooperative ? null : cfg.command,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    cfg.target!.address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: style?.copyWith(fontFeatures: numbers),
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButtonTheme(
          data: IconButtonThemeData(
            style: IconButton.styleFrom(
              iconSize: 18,
              foregroundColor: c.primary,
              minimumSize: const Size.square(48),
            ),
          ),
          child: CopyButton(text: cfg.target!.address, label: l.copyAddress),
        ),
      ],
    );
    final summary = Text(
      l.testSummary(cfg),
      semanticsLabel: l.testSummary(cfg, spoken: true),
      style: style,
    );

    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final width = box.maxWidth / scale;
        final wide = width >= (pushed ? 460 : 520);
        if (pushed && !wide) {
          // Let the actual localized controls decide whether to share a line.
          // Long device names and addresses should not move the reuse button.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              route,
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [badge, actions],
              ),
              address,
              summary,
            ],
          );
        }
        final ownRow = width < 420 || cfg.target!.address.length > 24;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (wide)
              Row(
                spacing: 8,
                children: [
                  Expanded(child: title),
                  actions,
                ],
              )
            else
              title,
            if (ownRow) ...[
              address,
              summary,
              if (!wide) ...[
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: actions),
              ],
            ] else if (!wide) ...[
              Row(
                spacing: 8,
                children: [
                  Expanded(child: address),
                  actions,
                ],
              ),
              summary,
            ] else
              Row(
                children: [
                  Flexible(child: address),
                  Container(width: 1, height: 14, color: c.outlineVariant),
                  const SizedBox(width: 16),
                  Expanded(child: summary),
                ],
              ),
          ],
        );
      },
    );
  }
}
