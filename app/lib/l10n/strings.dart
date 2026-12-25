import 'package:flutter/widgets.dart';
import '../data/models.dart';
import '../data/options.dart';
import 'generated/app_localizations.dart';

export 'generated/app_localizations.dart';

extension LocalizedContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}

extension TestStrings on AppLocalizations {
  String stageLabel(Stage stage) => switch (stage) {
    Stage.idle => idle,
    Stage.starting => connecting,
    Stage.running => testing,
    Stage.finishing => summarizing,
    Stage.cancelling => stopping,
    Stage.completed => completed,
    Stage.cancelled => cancelled,
    Stage.failed => failed,
    Stage.interrupted => interrupted,
  };

  String directionLabel(TestDirection direction) => switch (direction) {
    TestDirection.upload => upload,
    TestDirection.download => download,
    TestDirection.bidirectional => bidir,
  };

  String sampleInterval(int milliseconds) {
    if (localeName == 'zh') return samplingSummary(milliseconds);
    const scale = Duration.millisecondsPerSecond;
    return samplingSummary(
      milliseconds % scale == 0 ? milliseconds ~/ scale : milliseconds / scale,
    );
  }

  String testSummary(Config config, {bool spoken = false}) => [
    config.options.protocol,
    directionLabel(config.mode),
    streamCount(config.options.parallel),
    spoken ? spokenSeconds(config.seconds) : seconds(config.seconds),
  ].join(' · ');

  String connectionError(ConnectionError error) => switch (error) {
    ConnectionError.addressFamily => addressFamilyMismatch,
    ConnectionError.portRange => notEnoughPorts,
    ConnectionError.missingUdpRate => udpRateRequired,
    ConnectionError.rateTooLow => rateTooLow,
    ConnectionError.rateTooHigh => rateTooHigh,
  };

  String testError(Snapshot snapshot) => switch (snapshot.error) {
    'busy' => serverBusy,
    'refused' => connectionRefused,
    'timeout' => connectionTimedOut,
    'network' => networkUnreachable,
    'engine' => engineStartFailed,
    'cleanup' => stopFailed,
    _ =>
      snapshot.stage == Stage.interrupted
          ? previousTestInterrupted
          : incompleteResults,
  };
}
