import 'dart:io';

enum TestDirection { upload, download, bidirectional }

enum ConnectionError {
  addressFamily,
  portRange,
  missingUdpRate,
  rateTooLow,
  rateTooHigh,
}

class TestOptions {
  const TestOptions({
    this.udp = false,
    this.parallel = 1,
    this.omit = 0,
    this.intervalMs = 1000,
    this.bitrate,
    this.family = 0,
    this.bind,
    this.localPort,
    this.connectMs = 5000,
    this.length,
    this.window,
    this.mss,
    this.noDelay = false,
    this.dscp,
    this.pacingUs,
    this.udpCounters64 = false,
    this.repeatingPayload = false,
  });

  final bool udp, noDelay, udpCounters64, repeatingPayload;
  final int parallel, omit, intervalMs, family, connectMs;
  final int? bitrate, localPort, length, window, mss, dscp, pacingUs;
  final String? bind;

  TestOptions.from(Map<String, dynamic> json)
    : this(
        udp: json['udp'] ?? false,
        parallel: json['parallel'] ?? 1,
        omit: json['omit'] ?? 0,
        intervalMs: json['intervalMs'] ?? 1000,
        bitrate: json['bitrate'],
        family: json['family'] ?? 0,
        bind: json['bind'],
        localPort: json['localPort'],
        connectMs: json['connectMs'] ?? 5000,
        length: json['length'],
        window: json['window'],
        mss: json['mss'],
        noDelay: json['noDelay'] ?? false,
        dscp: json['dscp'],
        pacingUs: json['pacingUs'],
        udpCounters64: json['udpCounters64'] ?? false,
        repeatingPayload: json['repeatingPayload'] ?? false,
      );

  Map<String, dynamic> toJson() => {
    'udp': udp,
    'parallel': parallel,
    'omit': omit,
    'intervalMs': intervalMs,
    'bitrate': bitrate,
    'family': family,
    'bind': bind,
    'localPort': localPort,
    'connectMs': connectMs,
    'length': length,
    'window': window,
    'mss': mss,
    'noDelay': noDelay,
    'dscp': dscp,
    'pacingUs': pacingUs,
    'udpCounters64': udpCounters64,
    'repeatingPayload': repeatingPayload,
  };

  String get protocol => udp ? 'UDP' : 'TCP';
  int? get perStream => bitrate == null ? null : bitrate! ~/ parallel;
  int? get effectiveBitrate => perStream == null ? null : perStream! * parallel;

  ConnectionError? connectionError(String? host, TestDirection direction) {
    InternetAddressType? type(String? input) =>
        input == null ? null : InternetAddress.tryParse(input)?.type;
    final source = type(bind);
    final destination = type(host);
    final forced = switch (family) {
      4 => InternetAddressType.IPv4,
      6 => InternetAddressType.IPv6,
      _ => null,
    };
    if (forced != null &&
            [source, destination].nonNulls.any((ip) => ip != forced) ||
        source != null && destination != null && source != destination) {
      return ConnectionError.addressFamily;
    }
    final directions = direction == TestDirection.bidirectional ? 2 : 1;
    if (localPort != null && localPort! + parallel * directions - 1 > 65535) {
      return ConnectionError.portRange;
    }
    if (udp && bitrate == null) return ConnectionError.missingUdpRate;
    if (bitrate != null && bitrate! < parallel) {
      return ConnectionError.rateTooLow;
    }
    if (bitrate != null && bitrate! * directions > 10000000000) {
      return ConnectionError.rateTooHigh;
    }
    return null;
  }

  List<String> args(TestDirection direction) => [
    if (direction == TestDirection.download) '-R',
    if (direction == TestDirection.bidirectional) '--bidir',
    if (udp) '-u',
    if (family != 0) '-$family',
    if (noDelay) '-N',
    if (udpCounters64) '--udp-counters-64bit',
    if (repeatingPayload) '--repeating-payload',
    if (parallel > 1) ...['-P', '$parallel'],
    if (omit > 0) ...['-O', '$omit'],
    if (perStream case final rate?) ...['-b', '$rate'],
    if (bind case final address?) ...['-B', address],
    if (localPort case final port?) ...['--cport', '$port'],
    if (length case final size?) ...['-l', '$size'],
    if (window case final size?) ...['-w', '$size'],
    if (mss case final size?) ...['-M', '$size'],
    if (dscp case final value?) ...['--dscp', '$value'],
    if (pacingUs case final delay?) ...['--pacing-timer', '$delay'],
  ];
}
