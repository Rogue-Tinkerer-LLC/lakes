import 'dart:math';

import 'level.dart';

/// Below this the direction of travel is mostly GPS noise.
const courseMinMph = 2.0;

/// Degrees from magnetic north, or null when nothing gives a direction.
///
/// The direction of travel while moving, and otherwise where the phone points.
/// [courseDeg] is from true north, and [compassDeg] from magnetic north.
double? chooseHeading({
  required double? speedMps,
  required double? courseDeg,
  required double? compassDeg,
  required double declinationDeg,
}) {
  final moving = speedMps != null && speedMps * mphPerMps > courseMinMph;
  return moving && courseDeg != null
      ? magneticFromTrue(courseDeg, declinationDeg)
      : compassDeg;
}

/// [declinationDeg] is how far magnetic north is east of true north.
double magneticFromTrue(double trueDeg, double declinationDeg) =>
    (trueDeg - declinationDeg) % 360;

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
