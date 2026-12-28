import 'dart:math';

import 'level.dart';

/// Above this the heading is the direction of travel. Slower, that is mostly
/// GPS noise.
const courseMinMph = 2.0;

/// Below this it is where the phone points again. The gap keeps a boat near one
/// speed from swinging the arrowhead with every fix.
const courseKeepMph = 1.5;

/// Whether the boat goes fast enough to tell from GPS noise, given whether it
/// [was].
bool isMoving({required bool was, required double? speedMps}) {
  if (speedMps == null) return false;
  final mph = speedMps * mphPerMps;
  return was ? mph >= courseKeepMph : mph > courseMinMph;
}

/// Whether the heading is the direction of travel, given whether it [was].
bool followsCourse({
  required bool was,
  required double? speedMps,
  required double? courseDeg,
}) => courseDeg != null && isMoving(was: was, speedMps: speedMps);

/// [declinationDeg] is how far magnetic north is east of true north.
double magneticFromTrue(double trueDeg, double declinationDeg) =>
    (trueDeg - declinationDeg) % 360;

/// The short way around from one direction to another, from -180 up to 180.
/// Clockwise is positive.
double turnBetween(double from, double to) => (to - from + 180) % 360 - 180;

/// Where a phone points, from its axes in east and north components.
///
/// The top edge gives the direction up to 45 degrees from flat, whatever the
/// roll. Within 30 degrees of vertical the back gives it, whatever the sideways
/// lean. Between those it moves gradually from one to the other.
double compassDegrees({
  required double topEast,
  required double topNorth,
  required double screenEast,
  required double screenNorth,
}) {
  // The horizontal length of the top edge is the cosine of its elevation.
  final length = sqrt(topEast * topEast + topNorth * topNorth);
  final top = ((length - 0.5) / (sqrt1_2 - 0.5)).clamp(0.0, 1.0);
  final back = 1 - top;
  final degrees =
      atan2(
        top * topEast - back * screenEast,
        top * topNorth - back * screenNorth,
      ) *
      180 /
      pi;
  return (degrees + 360) % 360;
}
