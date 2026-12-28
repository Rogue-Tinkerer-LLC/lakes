import 'dart:convert';
import 'dart:math';

import 'height.dart';
import 'lake.dart';

const feetPerMile = 5280;
const mphPerMps = feetPerMetre * 3600 / feetPerMile;

// Provisional: every number in this block is a first guess to be tuned on the
// water.
const maxLevelAge = Duration(days: 7);
const maxNearbyRadiusM = 30.0;
const steepBankFt = 2.0;
const overWaterFt = 15.0;
const afloatMph = 10.0;
const afloatMinDepthFt = 2.0;
const afloatHold = Duration(seconds: 5);

/// One GPS fix. Anything the phone did not report is null.
class Fix {
  const Fix({
    required this.time,
    required this.lat,
    required this.lon,
    this.accuracyM,
    this.height,
    this.heightAccuracyM,
    this.speedMps,
    this.courseDeg,
  });

  final DateTime time;
  final double lat;
  final double lon;
  final double? accuracyM;
  final Height? height;
  final double? heightAccuracyM;
  final double? speedMps;

  /// Direction of travel, clockwise from true north.
  final double? courseDeg;

  /// The radius the true position is likely within, capped so that a poor fix
  /// does not sweep in half the lake.
  double get nearbyRadiusM =>
      min(accuracyM ?? maxNearbyRadiusM, maxNearbyRadiusM);
}

/// How a level was set. Saved levels store these names, so they cannot change.
enum LevelSource {
  typed,

  /// Set at the water's edge.
  detected,

  /// The gauge, from the U.S. Geological Survey.
  usgs,

  /// The same gauge, from the State of Colorado.
  state,
}

/// A water level that lasts [maxLevelAge], and when it was set or read.
class SavedLevel {
  const SavedLevel(this.feet, this.source, this.setAt);

  /// Null when the source is one this app does not know.
  static SavedLevel? fromJson(String json) {
    final saved = jsonDecode(json) as Map<String, Object?>;
    final source = switch (saved['source']) {
      null => LevelSource.typed,
      // The state was once the only source.
      'gauge' => LevelSource.state,
      final name => LevelSource.values.asNameMap()[name],
    };
    if (source == null) return null;
    return SavedLevel(
      (saved['feet'] as num).toDouble(),
      source,
      DateTime.parse(saved['set_at'] as String),
    );
  }

  final double feet;
  final LevelSource source;
  final DateTime setAt;

  /// The age counts in either direction: a date far ahead was set by a wrong
  /// clock, and a small clock correction must not drop a level.
  bool isFresh(DateTime now) => now.difference(setAt).abs() <= maxLevelAge;

  String toJson() => jsonEncode({
    'feet': feet,
    'source': source.name,
    'set_at': setAt.toUtc().toIso8601String(),
  });
}

/// Sorts [values] in place.
double median(List<double> values) {
  values.sort();
  final middle = values.length ~/ 2;
  return values.length.isOdd
      ? values[middle]
      : (values[middle - 1] + values[middle]) / 2;
}

/// Reads typed feet, or null when it is not a number from [min] to [max].
double? parseFeet(String text, double min, double max) {
  final feet = double.tryParse(text.trim().replaceAll(',', ''));
  return feet != null && feet >= min && feet <= max ? feet : null;
}

/// A water level worked out from GPS heights.
typedef LevelEstimate = ({double feet, int minutes});

/// The level depths are computed from. [source] and [age] are null for the GPS
/// estimate, which nobody set.
typedef LevelInUse = ({double feet, LevelSource? source, Duration? age});

/// The level the user set wins, then the [gauge], then the GPS estimate.
LevelInUse? levelInUse(
  SavedLevel? saved,
  LevelEstimate? estimate,
  DateTime now, {
  SavedLevel? gauge,
}) {
  for (final level in [saved, gauge]) {
    if (level != null && level.isFresh(now)) {
      return (
        feet: level.feet,
        source: level.source,
        age: now.difference(level.setAt),
      );
    }
  }
  if (estimate == null) return null;
  return (feet: estimate.feet, source: null, age: null);
}

sealed class Depth {
  const Depth();
}

class NoReading extends Depth {
  const NoReading();
}

class DryOrVeryShallow extends Depth {
  const DryOrVeryShallow();
}

/// Whole feet, rounded down so the screen never shows more water than there
/// is. Zero means less than a foot.
class DepthFeet extends Depth {
  const DepthFeet(this.feet);

  final int feet;
}

/// Null when there is no level to measure from.
Depth? depthOver(double? floorFt, double? levelFt) {
  if (floorFt == null) return const NoReading();
  if (levelFt == null) return null;
  final depthFt = levelFt - floorFt;
  if (depthFt <= 0) return const DryOrVeryShallow();
  return DepthFeet(depthFt.floor());
}

/// The water level at the water's edge, which is the elevation of the ground
/// there, and how much that ground varies within the GPS accuracy.
typedef DetectedLevel = ({double feet, double spreadFt});

DetectedLevel? detectLevel(FloorGrid floor, Fix fix) {
  final here = floor.floorFt(fix.lat, fix.lon);
  final range = floor.floorRangeFt(fix.lat, fix.lon, fix.nearbyRadiusM);
  if (here == null || range == null) return null;
  return (feet: here, spreadFt: range.max - range.min);
}

/// Whether the ground here is too far under the GPS level to be the water's
/// edge.
bool looksOverWater(double groundFt, LevelEstimate? estimate) =>
    estimate != null && estimate.feet - groundFt > overWaterFt;

/// Follows how long a boat that must be afloat has been over ground that reads
/// as too shallow. Give it the previous result with each fix; null means it is
/// not happening.
DateTime? tooShallowSince(
  DateTime? since, {
  required DateTime time,
  required double? speedMps,
  required double? floorFt,
  required double? levelFt,
}) {
  if (speedMps == null || floorFt == null || levelFt == null) return null;
  final suspect =
      speedMps * mphPerMps > afloatMph && levelFt - floorFt < afloatMinDepthFt;
  return suspect ? since ?? time : null;
}

/// Whether [tooShallowSince] has held long enough to say the level is too low.
bool levelLooksTooLow(DateTime? since, DateTime time) =>
    since != null && time.difference(since) >= afloatHold;
