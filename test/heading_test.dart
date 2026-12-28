import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/heading.dart';
import 'package:sonar/level.dart';

void main() {
  group('chooseHeading', () {
    double? choose({double? speedMph, double? course, double? compass = 10}) =>
        chooseHeading(
          speedMps: speedMph == null ? null : speedMph / mphPerMps,
          courseDeg: course,
          compassDeg: compass,
          declinationDeg: 7.24,
        );

    test('follows the GPS course above 2 mph, from magnetic north', () {
      expect(choose(speedMph: 3, course: 90), closeTo(82.76, 1e-9));
      expect(
        choose(speedMph: 3, course: 90, compass: null),
        closeTo(82.76, 1e-9),
      );
    });

    test('follows the compass as it is when slow, still, or no speed', () {
      for (final speed in [1.0, 0.0, null]) {
        expect(choose(speedMph: speed, course: 90), 10);
      }
    });

    test('follows the compass when moving without a course', () {
      expect(choose(speedMph: 20), 10);
    });

    test('is null when still with no compass', () {
      expect(choose(speedMph: 0, course: 90, compass: null), isNull);
    });

    test('does not jump between sources that agree', () {
      // At the lake, a compass needle points along 7.24 degrees true.
      expect(choose(speedMph: 3, course: 7.24), closeTo(0, 1e-9));
      expect(choose(speedMph: 1, course: 7.24, compass: 0), 0);
    });
  });

  group('magneticFromTrue', () {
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
