import 'level.dart';

const _compassPoints = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];

String compassPoint(double degrees) =>
    _compassPoints[(degrees / 45).round() % _compassPoints.length];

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

/// A GPS level in feet, such as `~4,859`. It rounds down, since a level that is too
/// high reads too deep.
String formatGpsLevel(double feet) {
  final whole = '${feet.floor()}'.replaceFirstMapped(
    RegExp(r'^(\d+)(\d{3})$'),
    (match) => '${match[1]},${match[2]}',
  );
  return '~$whole';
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

/// Rounded up to ten seconds, since it is only an estimate.
String formatTimeLeft(Duration left) =>
    '${(left.inSeconds / 10).ceil() * 10} seconds';

String _ago(int count, String unit) =>
    '$count $unit${count == 1 ? '' : 's'} ago';
