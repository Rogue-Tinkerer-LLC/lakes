import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/heading.dart';
import 'package:sonar/level.dart';

void main() {
  group('chooseHeading', () {
    test('follows the GPS course above 2 mph', () {
      final heading = chooseHeading(
        speedMps: 3 / mphPerMps,
        courseDeg: 90,
        compassDeg: 10,
      );

      expect(heading, (degrees: 90.0, fromCourse: true));
    });

    test('follows the compass when slow, still, or with no speed', () {
      for (final speed in [1 / mphPerMps, 0.0, null]) {
        final heading = chooseHeading(
          speedMps: speed,
          courseDeg: 90,
          compassDeg: 10,
        );

        expect(heading, (degrees: 10.0, fromCourse: false));
      }
    });

    test('follows the compass when moving without a course', () {
      final heading = chooseHeading(
        speedMps: 10,
        courseDeg: null,
        compassDeg: 10,
      );

      expect(heading, (degrees: 10.0, fromCourse: false));
    });

    test('is null when still with no compass', () {
      expect(
        chooseHeading(speedMps: 0, courseDeg: 90, compassDeg: null),
        isNull,
      );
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
