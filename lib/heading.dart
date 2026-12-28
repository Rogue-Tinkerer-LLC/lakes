import 'dart:math';

import 'level.dart';

/// Below this the direction of travel is mostly GPS noise.
const courseMinMph = 2.0;

/// [fromCourse] is the direction of travel from true north. Otherwise it is
/// where the phone points, from magnetic north.
typedef Heading = ({double degrees, bool fromCourse});

Heading? chooseHeading({
  required double? speedMps,
  required double? courseDeg,
  required double? compassDeg,
}) {
  final moving = speedMps != null && speedMps * mphPerMps > courseMinMph;
  if (moving && courseDeg != null) {
    return (degrees: courseDeg, fromCourse: true);
  }
  if (compassDeg != null) return (degrees: compassDeg, fromCourse: false);
  return null;
}

/// The short way around from one direction to another, from -180 up to 180.
/// Clockwise is positive.
double turnBetween(double from, double to) => (to - from + 180) % 360 - 180;

/// Where a phone points, from its axes in east and north components.
///
/// The top edge gives the direction for a phone lying flat, and the back gives
/// it for one standing upright. Adding the two works at any tilt between.
double compassDegrees({
  required double topEast,
  required double topNorth,
  required double screenEast,
  required double screenNorth,
}) {
  final degrees =
      atan2(topEast - screenEast, topNorth - screenNorth) * 180 / pi;
  return (degrees + 360) % 360;
}
