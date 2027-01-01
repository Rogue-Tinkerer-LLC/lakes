import 'dart:convert';
import 'dart:math';

/// US survey feet per metre, the foot the survey's elevations are in.
const feetPerMetre = 3937 / 1200;
const feetPerMile = 5280;
const mphPerMps = feetPerMetre * 3600 / feetPerMile;

// Provisional: every number in this block is a first guess to be tuned on the
// water.
const maxNearbyRadiusM = 30.0;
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
    this.speedMps,
    this.courseDeg,
  });

  final DateTime time;
  final double lat;
  final double lon;
  final double? accuracyM;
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

  /// The gauge, from the U.S. Geological Survey.
  usgs,

  /// The gauge, from the State of Colorado.
  state,

  /// The gauge, from the U.S. Army Corps of Engineers.
  usace,
}

/// A water level, and when it was set or read.
class SavedLevel {
  const SavedLevel(this.feet, this.source, this.setAt, {this.useUntil});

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
      useUntil: switch (saved['use_until']) {
        final String time => DateTime.parse(time),
        _ => null,
      },
    );
  }

  final double feet;
  final LevelSource source;
  final DateTime setAt;

  /// The server's own end for a gauge level. Null for a typed one, and for one
  /// saved by version 1.1.0 or earlier.
  final DateTime? useUntil;

  /// The last moment it is good for.
  DateTime endsAt(Duration maxAge) {
    final end = setAt.add(maxAge);
    final useUntil = this.useUntil;
    return useUntil != null && useUntil.isBefore(end) ? useUntil : end;
  }

  /// The age counts in either direction: a date far ahead was set by a wrong
  /// clock, and a small clock correction must not drop a level.
  bool isFresh(DateTime now, Duration maxAge) =>
      setAt.difference(now) <= maxAge && !endsAt(maxAge).isBefore(now);

  /// Its times by a clock that is [behind]. By that clock's own time, an old
  /// level would pass for current.
  SavedLevel byClock(Duration behind) => SavedLevel(
    feet,
    source,
    setAt.subtract(behind),
    useUntil: useUntil?.subtract(behind),
  );

  String toJson() => jsonEncode({
    'feet': feet,
    'source': source.name,
    'set_at': setAt.toUtc().toIso8601String(),
    'use_until': ?useUntil?.toUtc().toIso8601String(),
  });
}

final _thousands = RegExp(r'^\d{1,3}(,\d{3})+(\.\d*)?$');

/// Null for a comma that does not part thousands. Some keypads give one for the
/// decimal point, and without it 4,8 would be 48.
double? _number(String text) {
  final typed = text.trim();
  if (typed.contains(',') && !_thousands.hasMatch(typed)) return null;
  return double.tryParse(typed.replaceAll(',', ''));
}

/// Reads typed feet, rounded down to a tenth, or null when it is not a number
/// from [min] to [max].
double? parseFeet(String text, double min, double max) {
  final feet = _number(text);
  if (feet == null || !(feet >= min && feet <= max)) return null;
  // Not a plain floor, since 4861.7 * 10 can come out just under 48617.
  final tenths = (feet * 10).round();
  return (tenths / 10 > feet ? tenths - 1 : tenths) / 10;
}

/// Reads a typed level as [parseFeet] does. Where the gauge reads from a zero of
/// its own, at [zeroFt], its number will do too. Both give the elevation.
double? parseLevel(String text, double min, double max, double? zeroFt) {
  final feet = parseFeet(text, min, max);
  if (feet != null || zeroFt == null) return feet;
  // Rounded down before the sum, which can come out just past an end, or just
  // under a tenth.
  const residue = 1e-6;
  final onGauge = parseFeet(
    text,
    min - zeroFt - residue,
    max - zeroFt + residue,
  );
  if (onGauge == null) return null;
  return parseFeet((onGauge + zeroFt).toStringAsFixed(6), min, max);
}

/// The level depths are computed from, and the last moment that it is.
typedef LevelInUse = ({
  double feet,
  LevelSource source,
  Duration age,
  DateTime until,
});

/// The level the user set wins, then the [gauge].
LevelInUse? levelInUse(
  SavedLevel? saved,
  SavedLevel? gauge,
  DateTime now,
  Duration maxAge,
) {
  for (final level in [saved, gauge]) {
    if (level != null && level.isFresh(now, maxAge)) {
      return (
        feet: level.feet,
        source: level.source,
        age: now.difference(level.setAt),
        until: level.endsAt(maxAge),
      );
    }
  }
  return null;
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
