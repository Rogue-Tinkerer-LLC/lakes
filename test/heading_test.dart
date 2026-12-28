import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/heading.dart';
import 'package:sonar/level.dart';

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
      for (final was in [true, false]) {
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
  });
}
