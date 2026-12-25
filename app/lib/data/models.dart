import 'dart:io';
import 'package:flutter/material.dart';
import 'options.dart';

typedef Json = Map<String, dynamic>;

class ServerStatus {
  final String status, host, protocol;
  final int port;
  final String? peer;
  final bool reverse, bidir;
  final double? bps, sendBps;
  ServerStatus.from(Json j)
    : status = j['status'],
      host = j['host'],
      port = j['port'],
      peer = j['peer'],
      reverse = j['reverse'],
      bidir = j['bidir'] ?? false,
      protocol = j['protocol'] ?? '',
      bps = j['bps']?.toDouble(),
      sendBps = j['sendBps']?.toDouble();
  bool get active =>
      const {'starting', 'running', 'listening', 'stopping'}.contains(status);
}

enum Stage {
  idle,
  starting,
  running,
  finishing,
  cancelling,
  completed,
  cancelled,
  failed,
  interrupted;

  bool get active => index >= starting.index && index <= cancelling.index;
  bool get partial => index >= cancelled.index;
}

bool validHost(String input) {
  if (InternetAddress.tryParse(input) != null) return true;
  if (input.length > 253 || RegExp(r'^[0-9.]+$').hasMatch(input)) return false;
  final label = RegExp(r'^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$');
  return input.split('.').every(label.hasMatch);
}

class Target {
  final String name, host;
  final int port;
  final bool temporary;
  const Target(this.name, this.host, this.port, {this.temporary = false});
  // Invitation ports are single-use and belong to the responder. Display,
  // filter and compare those records by device, never by ephemeral port.
  String get address =>
      temporary ? host : '${host.contains(':') ? '[$host]' : host}:$port';
  Target.from(Json j, {bool temporary = false})
    : this(j['name'], j['host'], j['port'], temporary: temporary);
  Json toJson() => {'name': name, 'host': host, 'port': port};
}

class Config {
  final Target? target;
  final TestDirection mode;
  final int seconds;
  final TestOptions options;
  const Config({
    this.target,
    bool reverse = false,
    TestDirection? mode,
    this.seconds = 10,
    this.options = const TestOptions(),
  }) : mode = mode ?? (reverse ? TestDirection.download : TestDirection.upload);
  Config.from(Json j, {bool cooperative = false})
    : this(
        target: j['host'] == null
            ? null
            : Target.from(j, temporary: cooperative),
        mode: j['options']?['bidir'] == true
            ? TestDirection.bidirectional
            : j['reverse'] == true
            ? TestDirection.download
            : TestDirection.upload,
        seconds: j['seconds'],
        options: TestOptions.from(j['options'] ?? const {}),
      );
  Json toJson() => {
    ...?target?.toJson(),
    'reverse': reverse,
    'seconds': seconds,
    'options': {...options.toJson(), 'bidir': bidirectional},
  };
  Config copy({
    Target? target,
    TestDirection? mode,
    bool? reverse,
    int? seconds,
    TestOptions? options,
  }) => Config(
    target: target ?? this.target,
    mode:
        mode ??
        (reverse == null
            ? this.mode
            : reverse
            ? TestDirection.download
            : TestDirection.upload),
    seconds: seconds ?? this.seconds,
    options: options ?? this.options,
  );
  Config withTarget(Target? value) =>
      Config(target: value, mode: mode, seconds: seconds, options: options);
  bool get reverse => mode == TestDirection.download;
  bool get bidirectional => mode == TestDirection.bidirectional;
  ConnectionError? get connectionError =>
      options.connectionError(target?.host, mode);
  String get command => [
    'iperf3',
    '-c',
    target!.host,
    '-p',
    '${target!.port}',
    '-t',
    '$seconds',
    '-i',
    (options.intervalMs / 1000).toStringAsFixed(3),
    '--connect-timeout',
    '${options.connectMs}',
    '--json-stream',
    '--forceflush',
    ...options.args(mode),
  ].join(' ');
}

enum AppLanguage {
  zh('简体中文'),
  en('English');

  const AppLanguage(this.nativeName);
  final String nativeName;
  Locale get locale => Locale(name);
}

class Preferences {
  final ThemeMode theme;
  final AppLanguage language;
  final List<Target> targets;
  final Config draft;
  final int port, seconds;
  final bool keepScreenOn, backgroundTasks, minimizeToTray;
  final bool nearbyVisible;
  final String nearbyName, nearbyIcon;
  const Preferences({
    this.nearbyVisible = true,
    this.nearbyName = '',
    this.nearbyIcon = 'auto',
    this.keepScreenOn = false,
    this.backgroundTasks = false,
    this.minimizeToTray = false,
    this.theme = ThemeMode.system,
    this.language = AppLanguage.zh,
    this.targets = const [],
    this.draft = const Config(),
    this.port = 5201,
    this.seconds = 10,
  });
  Preferences.from(Json j)
    : this(
        nearbyVisible: j['nearbyVisible'] != false,
        nearbyName: j['nearbyName'] ?? '',
        nearbyIcon: j['nearbyIcon'] ?? 'auto',
        keepScreenOn: j['keepScreenOn'] == true,
        backgroundTasks: j['backgroundTasks'] == true,
        minimizeToTray: j['minimizeToTray'] == true,
        theme: ThemeMode.values.byName(j['theme']),
        language: j['language'] == 'en' ? AppLanguage.en : AppLanguage.zh,
        targets: [for (final t in j['targets']) Target.from(t)],
        draft: Config.from(j['draft']),
        port: j['port'],
        seconds: j['seconds'],
      );
  Json toJson() => {
    'theme': theme.name,
    'nearbyVisible': nearbyVisible,
    'nearbyName': nearbyName,
    'nearbyIcon': nearbyIcon,
    'keepScreenOn': keepScreenOn,
    'backgroundTasks': backgroundTasks,
    'minimizeToTray': minimizeToTray,
    'language': language.name,
    'targets': targets,
    'draft': draft,
    'port': port,
    'seconds': seconds,
  };
  Preferences copy({
    bool? nearbyVisible,
    String? nearbyName,
    String? nearbyIcon,
    bool? keepScreenOn,
    bool? backgroundTasks,
    bool? minimizeToTray,
    ThemeMode? theme,
    AppLanguage? language,
    List<Target>? targets,
    Config? draft,
    int? port,
    int? seconds,
  }) => Preferences(
    nearbyVisible: nearbyVisible ?? this.nearbyVisible,
    nearbyName: nearbyName ?? this.nearbyName,
    nearbyIcon: nearbyIcon ?? this.nearbyIcon,
    keepScreenOn: keepScreenOn ?? this.keepScreenOn,
    backgroundTasks: backgroundTasks ?? this.backgroundTasks,
    minimizeToTray: minimizeToTray ?? this.minimizeToTray,
    theme: theme ?? this.theme,
    language: language ?? this.language,
    targets: targets ?? this.targets,
    draft: draft ?? this.draft,
    port: port ?? this.port,
    seconds: seconds ?? this.seconds,
  );
}

class Sample {
  final double start, end, bps;
  final int bytes;
  const Sample(this.start, this.end, this.bps, this.bytes);
  Sample.from(Json j)
    : this(
        j['start'].toDouble(),
        j['end'].toDouble(),
        j['bps'].toDouble(),
        j['bytes'],
      );
}

class FlowQuality {
  const FlowQuality({this.retransmits, this.jitter, this.lost, this.packets});
  final int? retransmits, lost, packets;
  final double? jitter;
  FlowQuality.from(Json j)
    : this(
        retransmits: j['retransmits'],
        jitter: j['jitter']?.toDouble(),
        lost: j['lost'],
        packets: j['packets'],
      );
}

class DownloadFlow {
  final int bytes;
  final List<Sample> samples;
  final double? sent, received, mean;
  final bool incomplete;
  final FlowQuality quality;
  DownloadFlow.from(Json j)
    : bytes = j['bytes'],
      samples = [for (final s in j['samples'] ?? []) Sample.from(s)],
      sent = j['sent']?.toDouble(),
      received = j['received']?.toDouble(),
      mean = j['mean']?.toDouble(),
      incomplete = j['incomplete'],
      quality = FlowQuality.from(j);
}

class Snapshot {
  final String id;
  final String note;
  final int revision, time, bytes;
  final Config config;
  final Stage stage;
  final List<Sample> samples;
  final double? sent, received, mean;
  final String? error;
  final bool saved, incomplete;
  final bool cooperative, ready;
  final FlowQuality quality;
  final DownloadFlow? download;
  const Snapshot({
    this.cooperative = false,
    this.ready = false,
    this.id = '',
    this.note = '',
    this.revision = 0,
    this.time = 0,
    this.bytes = 0,
    this.config = const Config(),
    this.stage = Stage.idle,
    this.samples = const [],
    this.sent,
    this.received,
    this.mean,
    this.error,
    this.saved = true,
    this.incomplete = false,
    this.quality = const FlowQuality(),
    this.download,
  });
  Snapshot.from(Json j)
    : this(
        cooperative: j['cooperative'] == true,
        ready: j['ready'] == true,
        id: j['id'],
        note: j['note'] ?? '',
        revision: j['revision'],
        time: j['time'],
        bytes: j['bytes'],
        config: Config.from(j['config'], cooperative: j['cooperative'] == true),
        stage: Stage.values.byName(j['stage']),
        samples: [for (final s in j['samples'] ?? []) Sample.from(s)],
        sent: j['sent']?.toDouble(),
        received: j['received']?.toDouble(),
        mean: j['mean']?.toDouble(),
        error: j['error'],
        saved: j['saved'],
        incomplete: j['incomplete'],
        quality: FlowQuality.from(j),
        download: j['download'] == null
            ? null
            : DownloadFlow.from(j['download']),
      );
  double? get rate =>
      stage == Stage.completed ? received ?? sent : samples.lastOrNull?.bps;
}

enum RateUnit {
  mega('Mbps', 1e6),
  giga('Gbps', 1e9);

  const RateUnit(this.label, this.factor);
  final String label;
  final double factor;
  static RateUnit forSnapshot(Snapshot s) =>
      (s.samples.firstOrNull?.bps ?? s.rate ?? 0) >= 1e9 ? giga : mega;
  String number(double? bps) => bps == null
      ? '—'
      : (bps / factor).toStringAsFixed(bps >= factor * 100 ? 1 : 2);
}

String volume(int bytes) => bytes >= 1e9
    ? '${(bytes / 1e9).toStringAsFixed(2)} GB'
    : bytes >= 1e6
    ? '${(bytes / 1e6).toStringAsFixed(1)} MB'
    : '${(bytes / 1e3).toStringAsFixed(1)} kB';
