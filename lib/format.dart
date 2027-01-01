import 'level.dart';
import 'strings.dart' as strings;

String describeDepth(Depth depth, {String dry = strings.dryOrVeryShallow}) =>
    switch (depth) {
      NoReading() => strings.noReading,
      DryOrVeryShallow() => dry,
      DepthFeet(feet: 0) => strings.underOneFoot,
      DepthFeet(:final feet) => strings.feet(feet),
    };

/// A level as an elevation and as the gauge's page gives it, from its zero at
/// [zeroFt]. To a hundredth, as that page is, and rounded down.
String describeOnGauge(double feet, double zeroFt) {
  // What comes out just under a hundredth is meant to be it.
  final hundredths = (feet * 100 + 1e-6).floor();
  final onGauge = hundredths - (zeroFt * 100).round();
  return strings.levelOnGauge(_hundredths(hundredths), _hundredths(onGauge));
}

/// With one decimal or two.
String _hundredths(int count) =>
    (count / 100).toStringAsFixed(count % 10 == 0 ? 1 : 2);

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
