import 'package:flutter/material.dart';

import '../branding.dart';
import '../data/models.dart';
import '../data/report.dart';
import '../l10n/strings.dart';
import 'chart.dart';
import 'theme.dart';

/// Fixed logical size for the shared asset, independent of the preview scale.
class ReportCard extends StatelessWidget {
  const ReportCard(this.report, {super.key});
  final ResultReport report;
  static const logo = appLogo;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final t = context.type;
    final flows = report.series;
    final a = flows.first.values;
    final b = flows.length == 2 ? flows.last.values : null;
    final unit = (a.peak ?? 0) >= 4e9 || (b?.peak ?? 0) >= 4e9
        ? RateUnit.giga
        : RateUnit.mega;
    final seconds = report.records
        .map((s) => s.config.seconds)
        .reduce((x, y) => x > y ? x : y);
    Widget reading(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.labelMedium?.copyWith(color: c.onSurfaceVariant)),
        Text(value, style: t.titleSmall?.copyWith(fontFeatures: numbers)),
      ],
    );
    Widget flow(int index) {
      final entry = flows[index];
      final f = entry.values;
      final ink = index == 0 ? c.seriesA : c.seriesB;
      final quality = entry.qualityText(l);
      return DecoratedBox(
        decoration: BoxDecoration(
          color: c.surfaceContainer,
          borderRadius: groupRadius,
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (report.comparing)
                Text(
                  report.details(l, entry.record, card: true),
                  style: t.bodySmall,
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: ChartKey(
                      '${report.label(l, index)} · ${l.averageRate}',
                      second: index == 1,
                    ),
                  ),
                  Text(
                    reportRate(f.average),
                    style: t.headlineSmall?.copyWith(
                      fontFeatures: numbers,
                      color: ink,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(child: reading(l.historyPeak, reportRate(f.peak))),
                  Expanded(
                    child: reading(l.historyMinimum, reportRate(f.minimum)),
                  ),
                  Expanded(
                    child: reading(
                      l.historyVolume,
                      f.bytes == null ? '—' : volume(f.bytes!),
                    ),
                  ),
                ],
              ),
              if (quality.isNotEmpty) Text(quality, style: t.bodySmall),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      width: 432,
      child: ColoredBox(
        color: c.surface,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Row(
                spacing: 10,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: const Image(image: logo, width: 34, height: 34),
                  ),
                  Expanded(child: Text(appName, style: t.titleLarge)),
                  Text(
                    report.comparing ? l.compareRecords : l.testDetails,
                    style: t.labelLarge?.copyWith(color: c.primary),
                  ),
                ],
              ),
              if (!report.comparing)
                Text(
                  report.details(l, report.records.first, card: true),
                  style: t.bodyMedium,
                ),
              for (int i = 0; i < flows.length; i++) flow(i),
              if (report.comparing)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '${l.comparisonChange} · ${l.averageRate}',
                        style: t.titleSmall,
                      ),
                    ),
                    Text(
                      reportChange(a.average, b!.average),
                      style: t.titleMedium?.copyWith(fontFeatures: numbers),
                    ),
                  ],
                ),
              if (a.samples.isNotEmpty || b?.samples.isNotEmpty == true) ...[
                Text('${l.throughput} · ${unit.label}', style: t.titleSmall),
                ComparisonChart(
                  a: a.samples,
                  b: b?.samples ?? const [],
                  seconds: seconds,
                  unit: unit,
                ),
              ] else
                Text(l.noIntervalData),
              if (report.mismatch || report.partial)
                Text(
                  [
                    if (report.mismatch) l.comparisonMismatch,
                    if (report.partial) l.comparisonPartial,
                  ].join(' '),
                  style: t.bodySmall?.copyWith(color: c.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
