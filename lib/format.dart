import 'level.dart';
import 'strings.dart' as strings;

String describeDepth(Depth depth, {String dry = strings.dryOrVeryShallow}) =>
    switch (depth) {
      NoReading() => strings.noReading,
      DryOrVeryShallow() => dry,
      DepthFeet(feet: 0) => strings.underOneFoot,
      DepthFeet(:final feet) => strings.feet(feet),
    };

const _compassPoints = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];

String compassPoint(double degrees) =>
    _compassPoints[(degrees / 45).round() % _compassPoints.length];

const _pointNames = {
  'N': 'north',
  'NE': 'northeast',
  'E': 'east',
  'SE': 'southeast',
  'S': 'south',
  'SW': 'southwest',
  'W': 'west',
  'NW': 'northwest',
};

/// For a screen reader, such as `257 degrees, west`.
String spokenHeading(double degrees) =>
    '${degrees.round() % 360} degrees, ${_pointNames[compassPoint(degrees)]}';

String formatHeading(double degrees) =>
    '${degrees.round() % 360}° ${compassPoint(degrees)}';

/// Degrees, minutes, and seconds, such as `38°16'12.0"N`.
String formatLatitude(double degrees) => _dms(degrees, 'N', 'S');

String formatLongitude(double degrees) => _dms(degrees, 'E', 'W');

String _dms(double degrees, String positive, String negative) {
  // Rounded once, up front, so that 59.96 seconds carries into the minutes.
  final tenths = (degrees.abs() * 36000).round();
  final minutes = '${tenths ~/ 600 % 60}'.padLeft(2, '0');
  final seconds = (tenths % 600 / 10).toStringAsFixed(1).padLeft(4, '0');
  final hemisphere = degrees < 0 ? negative : positive;
  return '${tenths ~/ 36000}°$minutes\'$seconds"$hemisphere';
}

int wholeMph(double metresPerSecond) => (metresPerSecond * mphPerMps).round();

String formatAge(Duration age) {
  if (age.inMinutes < 1) return 'just now';
  if (age.inHours < 1) return _ago(age.inMinutes, 'minute');
  if (age.inDays < 1) return _ago(age.inHours, 'hour');
  return _ago(age.inDays, 'day');
}

/// Like [formatAge], but counts the seconds too.
String formatFixAge(Duration age) =>
    age.inMinutes < 1 ? _ago(age.inSeconds, 'second') : formatAge(age);

String _ago(int count, String unit) =>
    '$count $unit${count == 1 ? '' : 's'} ago';
