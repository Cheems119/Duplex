import 'dart:math' as math;

import 'models.dart';
import 'options.dart';

enum HistorySort { time, average, transferred }

class HistoryQuery {
  const HistoryQuery({
    this.sort = HistorySort.time,
    this.ascending = false,
    this.address,
    this.protocol,
    this.direction,
    this.search = '',
  });

  final HistorySort sort;
  final bool ascending;
  final String? address, protocol;
  final TestDirection? direction;
  final String search;

  bool get filtered =>
      address != null ||
      protocol != null ||
      direction != null ||
      search.isNotEmpty;
  bool get isDefault => !filtered && sort == HistorySort.time && !ascending;

  List<Snapshot> apply(List<Snapshot> records) {
    if (isDefault) return records;
    final term = search.toLowerCase();
    final matches = records.where((s) {
      final target = s.config.target!;
      return (address == null || address == target.address) &&
          (protocol == null || protocol == s.config.options.protocol) &&
          (direction == null || direction == s.config.mode) &&
          (term.isEmpty ||
              target.name.toLowerCase().contains(term) ||
              target.address.toLowerCase().contains(term) ||
              s.note.toLowerCase().contains(term));
    }).toList();
    final values = {for (final s in matches) s: _value(s)};
    matches.sort((a, b) {
      final x = values[a], y = values[b];
      if (x != null && y != null) {
        final order = ascending ? x.compareTo(y) : y.compareTo(x);
        if (order != 0) return order;
      } else if (x != null || y != null) {
        return x == null ? 1 : -1;
      }
      final time = b.time.compareTo(a.time);
      return time != 0 ? time : b.id.compareTo(a.id);
    });
    return matches;
  }

  num? _value(Snapshot s) {
    if (sort == HistorySort.time) return s.time;
    num? metric(HistoryFlow f) =>
        sort == HistorySort.average ? f.average : f.bytes;
    final main = metric(HistoryFlow.of(s));
    if (!s.config.bidirectional) return main;
    final down = metric(HistoryFlow.of(s, download: true));
    return main == null || down == null ? null : main + down;
  }
}

/// Single-direction tests always store their only flow in the primary fields.
/// A summary can have an average and bytes without any interval samples.
class HistoryFlow {
  const HistoryFlow._(this.average, this.bytes, this.samples, this.incomplete);
  final double? average;
  final int? bytes;
  final List<Sample> samples;
  final bool incomplete;

  factory HistoryFlow.of(Snapshot s, {bool download = false}) {
    final separate = s.config.bidirectional && download;
    final d = s.download;
    if (separate && d == null) return const HistoryFlow._(null, null, [], true);
    final mean = separate ? d!.mean : s.mean;
    final average = s.stage.partial
        ? mean
        : (separate ? d!.received ?? d.sent : s.received ?? s.sent) ?? mean;
    final samples = separate ? d!.samples : s.samples;
    final bytes = separate ? d!.bytes : s.bytes;
    return HistoryFlow._(
      average,
      bytes > 0 || average != null || samples.isNotEmpty ? bytes : null,
      samples,
      s.stage.partial || (separate ? d!.incomplete : s.incomplete),
    );
  }

  double? get minimum =>
      samples.isEmpty ? null : samples.map((s) => s.bps).reduce(math.min);
  double? get peak =>
      samples.isEmpty ? null : samples.map((s) => s.bps).reduce(math.max);
}

double? changePercent(num? baseline, num? result) {
  if (baseline == null || baseline == 0 || result == null) return null;
  final value = (result - baseline) / baseline * 100;
  return value.isFinite ? value : null;
}
