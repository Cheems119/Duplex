import 'package:flutter_test/flutter_test.dart';
import 'package:iperf_gui/design/navigation_motion.dart';

void main() {
  test('linear clock, 240/270/300 ms timing and exact resting geometry', () {
    for (final (distance, ms) in [
      (0, 0),
      (1, 240),
      (2, 270),
      (3, 300),
      (4, 300),
    ]) {
      expect(
        NavigationMotion.travelTime(-distance.toDouble()),
        Duration(milliseconds: ms),
      );
    }
    for (final direction in [-1.0, 1.0]) {
      final travel = CapsuleTravel(const CapsuleFrame(1), 1 + direction, 4);
      for (final (ms, width, height) in [
        (0, 64, 32),
        (80, 80, 30),
        (240, 64, 32),
      ]) {
        final frame = travel.at(ms / 240);
        final center = Offset(100 * frame.position, 42);
        final rect = NavigationMotion.capsule(center, frame.shape, rail: false);
        expect(rect.width, closeTo(width, 1e-6));
        expect(rect.height, closeTo(height, 1e-6));
        expect(rect.tlRadiusX, height / 2);
        expect(rect.brRadiusY, height / 2);
        expect(rect.center.dy, 42);
        expect(
          rect.center.dx,
          closeTo(
            100 * (1 + direction * (ms == 80 ? 11 / 27 : ms / 240)),
            1e-5,
          ),
        );
      }
      expect(travel.at(0).velocity, 0);
      expect(travel.at(1).velocity, 0);
      expect(travel.at(1 / 3).velocity.sign, direction);
    }
  });

  test(
    'turns preserve the pose and velocity, brake briefly and never overshoot',
    () {
      final first = CapsuleTravel(const CapsuleFrame(0), 3, 4);
      final start = first.at(1 / 3);
      final turn = CapsuleTravel(start, 1, 4);
      expect(turn.duration, const Duration(milliseconds: 217));
      expect(turn.at(0).position, start.position);
      expect(turn.at(0).shape, start.shape);
      expect(turn.at(0).velocity, closeTo(start.velocity, 1e-6));
      expect(turn.at(.02).position, greaterThan(start.position));
      expect(turn.at(.10).velocity, lessThan(0));
      final aligned = CapsuleTravel(
        const CapsuleFrame(1, shape: .8, velocity: 5),
        1,
        4,
      );
      expect(aligned.duration, isNot(Duration.zero));
      expect(aligned.at(.5).position, 1);
      expect(aligned.at(.5).shape, inExclusiveRange(0, .8));
      expect(aligned.at(1).shape, 0);
      final short = CapsuleTravel(const CapsuleFrame(1.1), 1, 4);
      expect(short.at(1 / 3).shape, closeTo(.1, .0001));
      final forward = CapsuleTravel(first.at(.2), 2, 4);
      expect(forward.at(0).velocity, closeTo(first.at(.2).velocity, 1e-6));
      for (final trip in [
        first,
        turn,
        forward,
        short,
        CapsuleTravel(const CapsuleFrame(2.99, velocity: 20, shape: .95), 0, 4),
        CapsuleTravel(const CapsuleFrame(.01, velocity: -20, shape: .95), 3, 4),
        CapsuleTravel(const CapsuleFrame(.99, velocity: 20), 1, 4),
      ]) {
        final direction = (trip.target - trip.start.position).sign;
        for (var i = 0; i <= 200; i++) {
          final frame = trip.at(i / 200);
          expect(frame.shape, inInclusiveRange(0, 1));
          expect(frame.position, inInclusiveRange(0, 3));
          expect(
            (frame.position - trip.target) * direction,
            lessThanOrEqualTo(1e-9),
          );
        }
        expect(trip.at(1).position, trip.target);
        expect(trip.at(1).shape, 0);
        expect(trip.at(1).velocity, 0);
      }
    },
  );
}
