part of 'history.dart';

extension on HistorySort {
  String label(AppLocalizations l) => switch (this) {
    HistorySort.time => l.testTime,
    HistorySort.average => l.averageRate,
    HistorySort.transferred => l.historyVolume,
  };
}

class _QuerySummary extends StatelessWidget {
  const _QuerySummary(
    this.query,
    this.count, {
    required this.onTap,
    required this.onReset,
  });
  final HistoryQuery query;
  final int count;
  final VoidCallback onTap, onReset;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final color = context.colors.onSecondaryContainer;
    final order = '${l.historyCount(count)} · ${query.sort.label(l)}';
    final filters = [
      ?query.protocol,
      if (query.direction != null) l.directionLabel(query.direction!),
      ?query.address,
      if (query.search.isNotEmpty) query.search,
    ];
    return Material(
      color: context.colors.secondaryContainer,
      borderRadius: groupRadius,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: groupRadius,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Text.rich(
                  TextSpan(
                    text: order,
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Icon(
                          query.ascending
                              ? Symbols.north_rounded
                              : Symbols.south_rounded,
                          size: 16,
                          color: color,
                        ),
                      ),
                      if (filters.isNotEmpty)
                        TextSpan(text: ' · ${filters.join(' · ')}'),
                    ],
                  ),
                  semanticsLabel: [
                    order,
                    query.ascending ? l.historyAsc : l.historyDesc,
                    ...filters,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.type.labelLarge?.copyWith(color: color),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: l.historyReset,
            onPressed: onReset,
            icon: const Icon(Symbols.close_rounded),
          ),
        ],
      ),
    );
  }
}

class _Filters extends StatefulWidget {
  const _Filters(this.initial, this.records);
  final HistoryQuery initial;
  final List<Snapshot> records;
  @override
  State<_Filters> createState() => _FiltersState();
}

class _FiltersState extends State<_Filters> {
  late var sort = widget.initial.sort;
  late var ascending = widget.initial.ascending;
  late var protocol = widget.initial.protocol;
  late var direction = widget.initial.direction;
  late var address = widget.initial.address;
  late final search = TextEditingController(text: widget.initial.search);

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void apply() => Navigator.pop(
    context,
    HistoryQuery(
      sort: sort,
      ascending: ascending,
      address: address,
      protocol: protocol,
      direction: direction,
      search: search.text.trim(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final targets = <String, String>{};
    for (final s in widget.records) {
      final target = s.config.target!;
      targets.putIfAbsent(
        target.address,
        () => '${target.name} · ${target.address}',
      );
    }
    // The last matching record may have been deleted since applying the filter.
    if (address != null) targets.putIfAbsent(address!, () => address!);
    Widget choices<T>(
      String title,
      Map<T, String> labels,
      T? selected,
      ValueChanged<T?> change,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: context.type.labelLarge),
        Wrap(
          spacing: 8,
          children: [
            for (final entry in labels.entries)
              ChoiceChip(
                shape: const StadiumBorder(),
                label: Text(entry.value),
                selected: entry.key == selected,
                showCheckmark: false,
                onSelected: (v) => setState(() => change(v ? entry.key : null)),
              ),
          ],
        ),
      ],
    );
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      scrollable: true,
      title: Text(l.sortFilter),
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            choices(
              l.historyOrder,
              {for (final key in HistorySort.values) key: key.label(l)},
              sort,
              (v) => sort = v ?? sort,
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final up in [false, true])
                  ChoiceChip(
                    shape: const StadiumBorder(),
                    avatar: Icon(
                      up ? Symbols.north_rounded : Symbols.south_rounded,
                      size: 18,
                    ),
                    label: Text(up ? l.historyAsc : l.historyDesc),
                    selected: ascending == up,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => ascending = up),
                  ),
              ],
            ),
            if (sort != HistorySort.time &&
                widget.records.any((s) => s.config.bidirectional))
              Text(l.historyBothHint, style: context.type.bodySmall),
            const Divider(height: 1),
            TextField(
              controller: search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => apply(),
              decoration: InputDecoration(
                hintText: l.historySearch,
                hintMaxLines: 2,
                prefixIcon: const Icon(Symbols.search_rounded),
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: address ?? '',
              isExpanded: true,
              menuMaxHeight: 360,
              itemHeight: null,
              decoration: InputDecoration(labelText: l.testTarget),
              items: [
                DropdownMenuItem(value: '', child: Text(l.allTargets)),
                for (final entry in targets.entries)
                  DropdownMenuItem(
                    value: entry.key,
                    child: Text(
                      entry.value,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => address = v == '' ? null : v),
            ),
            choices(
              l.historyProtocol,
              const {'TCP': 'TCP', 'UDP': 'UDP'},
              protocol,
              (v) => protocol = v,
            ),
            choices(
              l.transferDirection,
              {for (final d in TestDirection.values) d: l.directionLabel(d)},
              direction,
              (v) => direction = v,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, const HistoryQuery()),
          child: Text(l.historyReset),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        FilledButton(onPressed: apply, child: Text(l.historyApply)),
      ],
    );
  }
}
