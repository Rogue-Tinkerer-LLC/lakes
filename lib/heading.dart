import 'dart:math';

import 'level.dart';

/// Above this the heading is the direction of travel. Slower, that is mostly
/// GPS noise.
const courseMinMph = 2.0;

/// Below this it is where the phone points again. The gap keeps a boat near one
/// speed from swinging the dial with every fix.
const courseKeepMph = 1.5;

/// Whether the heading is the direction of travel, given whether it [was].
bool followsCourse({
  required bool was,
  required double? speedMps,
  required double? courseDeg,
}) {
  if (speedMps == null || courseDeg == null) return false;
  final mph = speedMps * mphPerMps;
  return was ? mph >= courseKeepMph : mph > courseMinMph;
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
