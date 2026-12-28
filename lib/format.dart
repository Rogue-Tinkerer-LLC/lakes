import 'level.dart';

const _compassPoints = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];

String compassPoint(double degrees) =>
    _compassPoints[(degrees / 45).round() % _compassPoints.length];

String formatHeading(double degrees) =>
    '${degrees.round() % 360}° ${compassPoint(degrees)}';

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
