import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:intl/intl.dart';

import '../branding.dart';
import '../l10n/strings.dart';
import 'history.dart';
import 'models.dart';
import 'options.dart';

enum ReportFormat {
  summary('txt', 'text/plain'),
  image('png', 'image/png'),
  csv('csv', 'text/csv'),
  json('json', 'application/json');

  const ReportFormat(this.extension, this.mime);
  final String extension, mime;
}

bool differentConditions(Config a, Config b) =>
    a.target!.address != b.target!.address ||
    a.mode != b.mode ||
    a.seconds != b.seconds ||
    !mapEquals(a.options.toJson(), b.options.toJson());

bool comparisonDownload(Config a, Config b, bool selected) =>
    a.bidirectional && b.bidirectional ? selected : a.reverse || b.reverse;

class ReportFlow {
  ReportFlow(this.record, bool secondary)
    : values = HistoryFlow.of(record, download: secondary),
      direction = secondary || record.config.reverse
          ? TestDirection.download
          : TestDirection.upload,
      sent = secondary ? record.download?.sent : record.sent,
      received = secondary ? record.download?.received : record.received,
      quality = secondary
          ? record.download?.quality ?? const FlowQuality()
          : record.quality;

  final Snapshot record;
  final HistoryFlow values;
  final TestDirection direction;
  final FlowQuality quality;
  final double? sent, received;

  Map<String, Object?> get stats => {
    'direction': direction.name,
    'incomplete': values.incomplete,
    'average_bps': values.average,
    'minimum_bps': values.minimum,
    'peak_bps': values.peak,
    'sent_bps': sent,
    'received_bps': received,
    'bytes': values.bytes,
    'retransmits': quality.retransmits,
    'jitter_ms': quality.jitter,
    'lost_packets': quality.lost,
    'packets': quality.packets,
    'interval_count': values.samples.length,
  };

  String qualityText(AppLocalizations l) => [
    if (quality.retransmits case final n?) '${l.tcpRetransmits} $n',
    if (quality.jitter case final jitter?)
      '${l.udpJitter} ${jitter.toStringAsFixed(3)} ms',
    if (quality.lost case final lost?)
      '${l.udpLoss} ${quality.packets != null && quality.packets! > 0 ? l.packetLoss(lost, quality.packets!, (lost * 100 / quality.packets!).toStringAsFixed(2)) : l.lostPackets(lost)}',
  ].join(' · ');
}

String reportRate(double? rate) {
  if (rate == null) return '—';
  final unit = rate >= 1e9 ? RateUnit.giga : RateUnit.mega;
  return '${unit.number(rate)} ${unit.label}';
}

String reportChange(num? x, num? y) {
  final change = changePercent(x, y);
  if (change == null) return '—';
  if (change.abs() < .05) return '0.0%';
  return '${change > 0 ? '+' : ''}${change.toStringAsFixed(1)}%';
}

/// Build every output from the same immutable selection. No commands, raw
/// error strings or internal ids are exported. Target and note are opt-in.
class ResultReport {
  ResultReport(
    List<Snapshot> records, {
    this.compareDown,
    this.includeTarget = false,
    this.includeNotes = false,
  }) : assert(records.isNotEmpty),
       assert(compareDown == null || records.length == 2),
       records = List.unmodifiable(records);

  final List<Snapshot> records;
  final bool includeTarget, includeNotes;
  // Only the comparison screen supplies a direction. Data files always contain both.
  final bool? compareDown;
  bool get comparing => compareDown != null;

  List<ReportFlow> _flows(Snapshot s) => [
    ReportFlow(s, false),
    if (s.config.bidirectional) ReportFlow(s, true),
  ];

  late final List<ReportFlow> series = comparing
      ? [
          for (final s in records)
            ReportFlow(s, s.config.bidirectional && compareDown!),
        ]
      : _flows(records.first);

  bool get mismatch =>
      comparing &&
      differentConditions(records.first.config, records.last.config);
  bool get partial => series.any((f) => f.values.incomplete);

  String label(AppLocalizations l, int index) {
    final direction = l.directionLabel(series[index].direction);
    return comparing ? '${index == 0 ? 'A' : 'B'} · $direction' : direction;
  }

  String details(AppLocalizations l, Snapshot s, {bool card = false}) {
    final time = DateFormat.yMd(
      l.localeName,
    ).add_Hms().format(DateTime.fromMillisecondsSinceEpoch(s.time));
    final gap = card ? ' · ' : '\n';
    return [
      '$time · ${l.stageLabel(s.stage)}$gap${l.testSummary(s.config)}',
      if (includeTarget)
        '${s.config.target!.name} · ${s.config.target!.address}',
      if (includeNotes && s.note.isNotEmpty)
        card ? s.note.replaceAll(RegExp(r'\s+'), ' ') : s.note,
    ].join('\n');
  }

  String summary(AppLocalizations l) {
    final lines = <String>[appName];
    for (final (i, entry) in series.indexed) {
      final f = entry.values;
      if (comparing || i == 0) {
        if (i > 0) lines.add('');
        lines.add(details(l, entry.record));
      }
      lines.add('${label(l, i)} · ${l.averageRate} ${reportRate(f.average)}');
      lines.add(
        '${l.historyPeak} ${reportRate(f.peak)}\n${l.historyMinimum} ${reportRate(f.minimum)}\n${l.historyVolume} ${f.bytes == null ? '—' : volume(f.bytes!)}',
      );
      final quality = entry.qualityText(l);
      if (quality.isNotEmpty) lines.add(quality);
    }
    if (comparing) {
      final a = series.first.values, b = series.last.values;
      lines.add(
        '${l.comparisonChange} · ${l.averageRate} ${reportChange(a.average, b.average)}',
      );
    }
    if (mismatch) lines.add(l.comparisonMismatch);
    if (partial) lines.add(l.comparisonPartial);
    return lines.join('\n');
  }

  Map<String, dynamic> _settings(Snapshot s) {
    final options = s.config.options.toJson();
    if (!includeTarget) {
      options.remove('bind');
      options.remove('localPort');
    }
    return options;
  }

  Map<String, Object?> _base(int index, Snapshot s) => {
    'record': index + 1,
    'time_utc': DateTime.fromMillisecondsSinceEpoch(
      s.time,
      isUtc: true,
    ).toIso8601String(),
    'status': s.stage.name,
    'protocol': s.config.options.protocol,
    'mode': s.config.mode.name,
    'duration_requested_s': s.config.seconds,
    'streams': s.config.options.parallel,
    'interval_ms': s.config.options.intervalMs,
    'warmup_s': s.config.options.omit,
    'target_bps': s.config.options.bitrate,
    if (includeTarget) ...{
      ...s.config.target!.toJson(),
      if (s.cooperative) 'port': null,
    },
    if (includeNotes) 'note': s.note,
  };

  Uint8List jsonBytes() => utf8.encode(
    jsonEncode({
      'format': 'iperf3-gui-v1',
      'records': [
        for (final (i, s) in records.indexed)
          {
            ..._base(i, s),
            'options': _settings(s),
            'flows': [
              for (final f in _flows(s))
                {
                  ...f.stats,
                  'intervals': [
                    for (final p in f.values.samples)
                      {
                        'start_s': p.start,
                        'end_s': p.end,
                        'bps': p.bps,
                        'bytes': p.bytes,
                      },
                  ],
                },
            ],
          },
      ],
    }),
  );

  Uint8List csvBytes() {
    final buffer = StringBuffer('\ufeff');
    bool header = true;
    for (final (i, s) in records.indexed) {
      for (final flow in _flows(s)) {
        final row = {..._base(i, s), ...flow.stats};
        if (header) buffer.write('${row.keys.join(',')}\r\n');
        header = false;
        buffer.write('${row.values.map(_cell).join(',')}\r\n');
      }
    }
    return utf8.encode(buffer.toString());
  }

  static String _cell(Object? v) {
    if (v == null) return '';
    if (v is! String) return v.toString();
    // Quoting alone does not stop spreadsheets evaluating a user-entered formula.
    final safe = RegExp(r'^[\s\uFEFF]*[=+@\-＝＋－＠]|^[\r\n\t]').hasMatch(v)
        ? "'$v"
        : v;
    return '"${safe.replaceAll('"', '""')}"';
  }
}
