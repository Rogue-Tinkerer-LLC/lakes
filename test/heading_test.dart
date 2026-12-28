import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/heading.dart';
import 'package:lakes/level.dart';

/// The phone's right, top, and screen directions, each as east, north, and up.
typedef Pose = ({List<double> right, List<double> top, List<double> screen});

/// Turns [from] by [degrees] toward [to], a quarter turn away from it.
List<double> _toward(List<double> from, List<double> to, double degrees) {
  final angle = degrees * pi / 180;
  return [
    for (var i = 0; i < 3; i++) from[i] * cos(angle) + to[i] * sin(angle),
  ];
}

/// A phone flat on its back with its top edge toward [heading], then pitched
/// up about its short axis, rolled about its long axis so that its right edge
/// drops, and leaned about the line out of its screen so that its top goes
/// left. Each turn is about the phone's own axes, as the turns before left
/// them.
Pose _pose({
  double heading = 0,
  double pitch = 0,
  double roll = 0,
  double lean = 0,
}) {
  final angle = heading * pi / 180;
  var right = [cos(angle), -sin(angle), 0.0];
  var top = [sin(angle), cos(angle), 0.0];
  var screen = [0.0, 0.0, 1.0];
  (top, screen) = (_toward(top, screen, pitch), _toward(screen, top, -pitch));
  (screen, right) = (
    _toward(screen, right, roll),
    _toward(right, screen, -roll),
  );
  (right, top) = (_toward(right, top, lean), _toward(top, right, -lean));
  return (right: right, top: top, screen: screen);
}

double _compass(Pose pose) => compassDegrees(
  topEast: pose.top[0],
  topNorth: pose.top[1],
  screenEast: pose.screen[0],
  screenNorth: pose.screen[1],
);

void main() {
  group('followsCourse', () {
    bool follows(double? mph, {required bool was, double? courseDeg = 90}) =>
        followsCourse(
          was: was,
          speedMps: mph == null ? null : mph / mphPerMps,
          courseDeg: courseDeg,
        );

    test('starts above 2 mph', () {
      expect(follows(1.99, was: false), isFalse);
      expect(follows(2, was: false), isFalse);
      expect(follows(2.01, was: false), isTrue);
    });

    test('goes on down to 1.5 mph', () {
      expect(follows(1.51, was: true), isTrue);
      expect(follows(1.5, was: true), isTrue);
      expect(follows(1.49, was: true), isFalse);
    });

    test('needs a speed and a course', () {
      expect(isMoving(was: false, speedMps: 1), isTrue);
      for (final was in [true, false]) {
        expect(isMoving(was: was, speedMps: null), isFalse);
        expect(follows(null, was: was), isFalse);
        expect(follows(20, was: was, courseDeg: null), isFalse);
      }
    });
  });

  group('magneticFromTrue', () {
    test('agrees with a compass needle at the lake', () {
      // There it points along 7.24 degrees true.
      expect(magneticFromTrue(7.24, 7.24), 0);
    });

    test('takes away an east declination, and adds a west one', () {
      expect(magneticFromTrue(100, 10), 90);
      expect(magneticFromTrue(100, -10), 110);
    });

    test('wraps through north', () {
      expect(magneticFromTrue(3, 10), 353);
      expect(magneticFromTrue(355, -10), 5);
    });
  });

  test('turnBetween goes the short way around', () {
    expect(turnBetween(359, 1), 2);
    expect(turnBetween(1, 359), -2);
    expect(turnBetween(90, 180), 90);
    expect(turnBetween(721, 359), -2);
  });

  group('compassDegrees', () {
    /// A phone facing [degrees], tipped up by [tilt] from flat on its back.
    double facing(double degrees, double tilt) {
      final direction = degrees * pi / 180;
      final up = tilt * pi / 180;
      return compassDegrees(
        topEast: sin(direction) * cos(up),
        topNorth: cos(direction) * cos(up),
        screenEast: -sin(direction) * sin(up),
        screenNorth: -cos(direction) * sin(up),
      );
    }

    test('gives the same answer flat, tilted, and upright', () {
      for (final tilt in [0.0, 45.0, 90.0]) {
        for (final degrees in [30.0, 120.0, 210.0, 300.0]) {
          expect(facing(degrees, tilt), closeTo(degrees, 0.001));
        }
      }
    });

    void expectHeading(Pose pose, double heading, String reason) {
      expect(
        turnBetween(heading, _compass(pose)),
        closeTo(0, 0.5),
        reason: reason,
      );
    }

    test('ignores a roll while flat', () {
      for (var heading = 0.0; heading < 360; heading += 45) {
        for (final roll in [-60.0, -30.0, 0.0, 30.0, 60.0]) {
          expectHeading(
            _pose(heading: heading, roll: roll),
            heading,
            'toward $heading, rolled $roll',
          );
        }
      }
    });

    test('ignores a roll while pitched up', () {
      for (var heading = 0.0; heading < 360; heading += 45) {
        for (final pitch in [30.0, 45.0]) {
          for (final roll in [-30.0, 30.0]) {
            expectHeading(
              _pose(heading: heading, pitch: pitch, roll: roll),
              heading,
              'toward $heading, pitched $pitch, rolled $roll',
            );
          }
        }
      }
    });

    test('ignores a sideways lean while upright', () {
      for (var heading = 0.0; heading < 360; heading += 90) {
        for (final lean in [-30.0, 30.0]) {
          expectHeading(
            _pose(heading: heading, pitch: 90, lean: lean),
            heading,
            'toward $heading, leaned $lean',
          );
        }
      }
    });

    test('holds still while tilted from flat to upright', () {
      for (final heading in [0.0, 75.0, 180.0, 290.0]) {
        for (var pitch = 0.0; pitch <= 90; pitch++) {
          expectHeading(
            _pose(heading: heading, pitch: pitch),
            heading,
            'toward $heading, pitched $pitch',
          );
        }
      }
    });

    test('does not jump while a rolled phone is tilted upright', () {
      for (final roll in [-20.0, 20.0]) {
        var last = _compass(_pose(roll: roll));
        for (var pitch = 1.0; pitch <= 90; pitch++) {
          final next = _compass(_pose(pitch: pitch, roll: roll));
          expect(
            turnBetween(last, next).abs(),
            lessThan(3),
            reason: 'pitched $pitch, rolled $roll',
          );
          last = next;
        }
      }
    });

    test('follows the top edge of a phone lying face down', () {
      for (final heading in [0.0, 90.0]) {
        expectHeading(
          _pose(heading: heading, roll: 180),
          heading,
          'toward $heading',
        );
      }
    });

    test('is always from 0 up to 360', () {
      for (var heading = 0.0; heading < 360; heading += 45) {
        for (var pitch = 0.0; pitch <= 90; pitch += 5) {
          for (var roll = -180.0; roll <= 180; roll += 30) {
            for (final lean in [-30.0, 0.0, 30.0]) {
              expect(
                _compass(
                  _pose(heading: heading, pitch: pitch, roll: roll, lean: lean),
                ),
                allOf(greaterThanOrEqualTo(0), lessThan(360)),
                reason: '$heading, $pitch, $roll, $lean',
              );
            }
          }
        }
      }
    });
  });
}
