import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Positions are in destination spacings. The painter maps them to the actual
/// icon centers after layout, including text direction, safe areas and scroll.
abstract final class NavigationMotion {
  static const barSize = Size(64, 32);
  static const railSize = Size(56, 32);
  static const stretch = .25;
  static const narrow = .0625;
  static const emphasis = Duration(milliseconds: 140);
  static const page = Duration(milliseconds: 180);
  static const exitFraction = .4;
  static const enterFraction = .3;

  static Duration travelTime(double distance) {
    if (distance.abs() < .001) return Duration.zero;
    return Duration(
      milliseconds: (210 + 30 * distance.abs().clamp(0, 3)).round(),
    );
  }

  static RRect capsule(Offset center, double shape, {required bool rail}) {
    final size = rail ? railSize : barSize;
    final length = 1 + stretch * shape;
    final thickness = 1 - narrow * shape;
    final rect = Rect.fromCenter(
      center: center,
      width: size.width * (rail ? thickness : length),
      height: size.height * (rail ? length : thickness),
    );
    return RRect.fromRectAndRadius(
      rect,
      Radius.circular(rect.shortestSide / 2),
    );
  }
}

class CapsuleFrame {
  const CapsuleFrame(this.position, {this.velocity = 0, this.shape = 0});

  final double position;

  /// Signed spacings per second, including any braking on a previous turn.
  final double velocity;
  final double shape;
}

/// One interruptible segment. Time is linear, the polynomial supplies all
/// easing. The additional tangent vanishes at the destination.
class CapsuleTravel {
  CapsuleTravel(this.start, this.target, int count) {
    final travel = NavigationMotion.travelTime(_delta);
    duration = travel == Duration.zero && start.shape > 0
        ? NavigationMotion.emphasis
        : travel;
    final slope = start.velocity * _seconds;
    if (_delta == 0 || duration == Duration.zero) {
      _tangent = 0;
    } else if (slope * _delta < 0) {
      // A reversal coasts briefly. The maximum of u(1-u)^3 is 27/256.
      // Limit this excursion to the available space before the last icon.
      final room = slope > 0 ? count - 1 - start.position : start.position;
      _window = .22;
      _tangent =
          slope.sign * math.min(slope.abs(), room * 256 / (27 * _window));
    } else {
      // Keep the derivative pointing at the new target even on a short hop.
      _tangent = slope.sign * math.min(slope.abs(), 3 * _delta.abs());
    }
  }

  final CapsuleFrame start;
  final double target;
  late final Duration duration;
  late final double _tangent;
  double _window = 1;
  double get _delta => target - start.position;
  double get _seconds =>
      duration.inMicroseconds / Duration.microsecondsPerSecond;

  CapsuleFrame at(double t) {
    if (t >= 1 || duration == Duration.zero) return CapsuleFrame(target);
    final q = 1 - t;
    final progress = 1 - q * q * q * (1 + 3 * t);
    final speed = 6.75 * t * q * q;
    final deform = speed * speed * math.min(1.0, _delta.abs());
    final carried = start.shape * (1 - progress);
    final u = math.min(1.0, t / _window);
    final r = 1 - u;
    return CapsuleFrame(
      start.position + _delta * progress + _tangent * t * r * r * r,
      velocity:
          (12 * t * q * q * _delta + _tangent * r * r * (1 - 4 * u)) / _seconds,
      shape: (carried + (1 - carried) * deform).clamp(0, 1),
    );
  }
}
