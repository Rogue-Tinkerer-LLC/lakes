import 'level.dart';
import 'strings.dart' as strings;

String describeDepth(Depth depth, {String dry = strings.dryOrVeryShallow}) =>
    switch (depth) {
      NoReading() => strings.noReading,
      DryOrVeryShallow() => dry,
      DepthFeet(feet: 0) => strings.underOneFoot,
      DepthFeet(:final feet) => strings.feet(feet),
    };

int wholeMph(double metresPerSecond) => (metresPerSecond * mphPerMps).round();

String formatAge(Duration age) {
  if (age.inMinutes < 1) return 'just now';
  if (age.inHours < 1) return _ago(age.inMinutes, 'minute');
  if (age.inDays < 1) return _ago(age.inHours, 'hour');
  return _ago(age.inDays, 'day');
}

/// How long a level is good for.
String formatLimit(Duration limit) =>
    limit.inDays > 1 && limit == Duration(days: limit.inDays)
    ? '${limit.inDays} days'
    : '${limit.inHours} hours';

/// Like [formatAge], but counts the seconds too.
String formatFixAge(Duration age) =>
    age.inMinutes < 1 ? _ago(age.inSeconds, 'second') : formatAge(age);

String _ago(int count, String unit) =>
    '$count $unit${count == 1 ? '' : 's'} ago';
