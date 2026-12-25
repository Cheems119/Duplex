part of 'history.dart';

class _Comparison extends ConsumerStatefulWidget {
  const _Comparison(this.first, this.second, this.records);
  final String first, second;
  final List<Snapshot> records;
  @override
  ConsumerState<_Comparison> createState() => _ComparisonState();
}

class _ComparisonState extends ConsumerState<_Comparison> {
  bool swapped = false, download = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // Queue results already include intervals, even if a long queue has
    // pushed the first run out of the bounded on-disk history.
    AsyncValue<Snapshot> details(String id) {
      final record = widget.records.where((s) => s.id == id).firstOrNull;
      return record == null ? ref.watch(_details(id)) : AsyncData(record);
    }

    final a = details(swapped ? widget.second : widget.first);
    final b = details(swapped ? widget.first : widget.second);
    return Scaffold(
      appBar: AppBar(
        title: Text(l.compareRecords),
        actions: [
          if (a.hasValue && b.hasValue)
            IconButton(
              tooltip: l.shareResults,
              icon: const Icon(Symbols.share_rounded),
              onPressed: () => showReport(
                context,
                [a.requireValue, b.requireValue],
                compareDown: comparisonDownload(
                  a.requireValue.config,
                  b.requireValue.config,
                  download,
                ),
              ),
            ),
          IconButton(
            tooltip: l.swapRecords,
            icon: const Icon(Symbols.swap_horiz_rounded),
            onPressed: () => setState(() => swapped = !swapped),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: a.hasError || b.hasError
                ? Text(l.detailsReadFailed)
                : a.hasValue && b.hasValue
                ? _content(context, a.requireValue, b.requireValue)
                : const CircularProgressIndicator(),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Snapshot a, Snapshot b) {
    final l = context.l10n;
    final c = context.colors;
    final cfgA = a.config, cfgB = b.config;
    final both = cfgA.bidirectional && cfgB.bidirectional;
    final mixed = cfgA.bidirectional != cfgB.bidirectional;
    final mismatch = differentConditions(cfgA, cfgB);
    // With one bidirectional test only the other test's direction is comparable.
    final down = comparisonDownload(cfgA, cfgB, download);
    final first = HistoryFlow.of(a, download: down);
    final second = HistoryFlow.of(b, download: down);
    final unit = (first.peak ?? 0) >= 4e9 || (second.peak ?? 0) >= 4e9
        ? RateUnit.giga
        : RateUnit.mega;
    final cardA = _SummaryCard('A', a, c.seriesA, showConfig: mismatch);
    final cardB = _SummaryCard('B', b, c.seriesB, showConfig: mismatch);
    final warning = [
      if (mismatch) l.comparisonMismatch,
      if (first.incomplete || second.incomplete) l.comparisonPartial,
      if (mixed) '${l.comparisonCommon} · ${down ? l.download : l.upload}',
    ].join(' ');
    final legend = Wrap(
      spacing: 20,
      runSpacing: 4,
      children: [
        ChartKey(
          first.samples.isEmpty ? 'A · ${l.comparisonMissing}' : 'A',
          second: false,
        ),
        ChartKey(
          second.samples.isEmpty ? 'B · ${l.comparisonMissing}' : 'B',
          second: true,
        ),
      ],
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth < MediaQuery.textScalerOf(context).scale(600)
              ? Column(spacing: 8, children: [cardA, cardB])
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Expanded(child: cardA),
                    Expanded(child: cardB),
                  ],
                ),
        ),
        if (!mismatch)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _SettingsSummary(cfgA),
          ),
        if (warning.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Icon(Symbols.info_rounded, size: 18, color: c.onSurfaceVariant),
                Expanded(
                  child: Text(
                    warning,
                    style: context.type.bodyMedium?.copyWith(
                      color: c.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (both)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 8,
              children: [
                for (final isDown in [false, true])
                  ChoiceChip(
                    shape: const StadiumBorder(),
                    label: Text(isDown ? l.download : l.upload),
                    selected: download == isDown,
                    onSelected: (_) => setState(() => download = isDown),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        _Metrics(first, second),
        const SizedBox(height: 24),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              '${l.throughput} · ${unit.label}',
              style: context.type.titleMedium,
            ),
            if (first.samples.isNotEmpty || second.samples.isNotEmpty) legend,
          ],
        ),
        const SizedBox(height: 8),
        if (first.samples.isEmpty && second.samples.isEmpty)
          Text(l.noIntervalData)
        else ...[
          ComparisonChart(
            a: first.samples,
            b: second.samples,
            unit: unit,
            seconds: cfgA.seconds > cfgB.seconds ? cfgA.seconds : cfgB.seconds,
          ),
        ],
      ],
    );
  }
}

class _SettingsSummary extends StatelessWidget {
  const _SettingsSummary(this.config);
  final Config config;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final style = context.type.bodySmall?.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        Text(config.target!.address, style: style),
        Text(l.testSummary(config), style: style),
        Text(l.sampleInterval(config.options.intervalMs), style: style),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard(
    this.label,
    this.record,
    this.color, {
    required this.showConfig,
  });
  final String label;
  final Snapshot record;
  final Color color;
  final bool showConfig;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cfg = record.config;
    final target = cfg.target!;
    final time = DateFormat.yMd(
      l.localeName,
    ).add_Hms().format(DateTime.fromMillisecondsSinceEpoch(record.time));
    return Material(
      color: context.colors.surfaceContainerLow,
      borderRadius: groupRadius,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Text(
              [
                label,
                target.name,
                if (record.note.isNotEmpty) record.note,
              ].join(' · '),
              style: context.type.titleMedium?.copyWith(color: color),
            ),
            Text(
              '$time · ${l.stageLabel(record.stage)}',
              style: context.type.bodySmall,
            ),
            if (showConfig) _SettingsSummary(cfg),
          ],
        ),
      ),
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics(this.a, this.b);
  final HistoryFlow a, b;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final style = context.type.bodyMedium?.copyWith(fontFeatures: numbers);
    Widget metric(String label, num? x, num? y, {bool bytes = false}) {
      final unit = (x ?? 0) >= 1e9 || (y ?? 0) >= 1e9
          ? RateUnit.giga
          : RateUnit.mega;
      String value(num? n) {
        if (n == null) return '—';
        if (bytes) return volume(n.toInt());
        return '${unit.number(n.toDouble())} ${unit.label}';
      }

      final delta = reportChange(x, y);
      final title = Text(label, style: context.type.titleSmall);
      final difference = Text(
        delta,
        style: context.type.titleSmall?.copyWith(fontFeatures: numbers),
        textAlign: TextAlign.end,
      );
      final left = Text(
        'A  ${value(x)}',
        style: style?.copyWith(color: c.seriesA),
      );
      final right = Text(
        'B  ${value(y)}',
        style: style?.copyWith(color: c.seriesB),
      );
      return LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth >= MediaQuery.textScalerOf(context).scale(570)) {
            return Row(
              children: [
                Expanded(child: title),
                Expanded(child: left),
                Expanded(child: right),
                Expanded(child: difference),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [title, difference],
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [left, right],
              ),
            ],
          );
        },
      );
    }

    return Material(
      color: c.surfaceContainerLow,
      borderRadius: panelRadius,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(l.comparisonChange, style: context.type.titleMedium),
            metric(l.averageRate, a.average, b.average),
            const Divider(height: 1),
            metric(l.historyPeak, a.peak, b.peak),
            const Divider(height: 1),
            metric(l.historyMinimum, a.minimum, b.minimum),
            const Divider(height: 1),
            metric(l.historyVolume, a.bytes, b.bytes, bytes: true),
          ],
        ),
      ),
    );
  }
}
