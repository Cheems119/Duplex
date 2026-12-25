part of 'result.dart';

/// A static summary of the selected flow. Only live tests need a progress bar.
class _HistorySummary extends StatelessWidget {
  const _HistorySummary({
    required this.label,
    required this.value,
    required this.unit,
    required this.totals,
    required this.additional,
  });

  final String label, unit;
  final String? value;
  final List<Widget> totals, additional;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = context.type;
    final headline = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(label, style: t.bodyMedium?.copyWith(color: c.onSurfaceVariant)),
        if (value == null)
          Text(context.l10n.noSamples, style: t.headlineSmall)
        else
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              spacing: 8,
              children: [
                Text(
                  value!,
                  style: t.displayMedium?.copyWith(
                    color: c.primary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  unit,
                  style: t.titleMedium?.copyWith(color: c.onSurfaceVariant),
                ),
              ],
            ),
          ),
      ],
    );
    Widget metrics(List<Widget> items) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 16,
      runSpacing: 12,
      children: items,
    );

    return LayoutBuilder(
      builder: (context, box) {
        // A split pane on a landscape tablet can be narrower than a phone
        // in landscape. Use the card's own constraints and font scale.
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final inline = box.maxWidth >= 500 * scale;
        return Container(
          decoration: BoxDecoration(
            color: c.surfaceContainerHigh,
            borderRadius: groupRadius,
          ),
          padding: inline
              ? const EdgeInsets.symmetric(horizontal: 20, vertical: 18)
              : const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              if (inline)
                Row(
                  children: [
                    Expanded(child: headline),
                    Container(width: 1, height: 54, color: c.outlineVariant),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 24, right: 12),
                        child: metrics(totals),
                      ),
                    ),
                  ],
                )
              else ...[
                headline,
                metrics(totals),
              ],
              if (additional.isNotEmpty) ...[
                const Divider(),
                metrics(additional),
              ],
            ],
          ),
        );
      },
    );
  }
}
