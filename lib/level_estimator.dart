import 'dart:math';

import 'lake.dart';
import 'level.dart';

/// Averages GPS heights over the whole outing into a rough water level.
///
/// The lake surface does not move, so averaging for longer only helps. The
/// median of per-minute means keeps a bad minute from dragging the result. The
/// phone's own elevation is what is kept, so its height above the water can
/// change without starting over.
class LevelEstimator {
  LevelEstimator(this._lake);

  static const minMinutes = 2;

  // Provisional: the numbers below are first guesses to be tuned on the water.
  static const minFixesPerMinute = 10;
  static const worstHeightAccuracyM = 30.0;

  /// The least water a fix must find under the phone to count. The survey
  /// covers dry ground too, where the phone would pass for a much higher lake.
  static const minWaterFt = 10.0;

  /// The steadiest to claim. Minutes that agree with each other can
  /// still share the same GPS error, which the spread between them cannot see.
  static const minSpreadFt = 4.0;

  static const _minute = Duration(minutes: 1);
  static const _memory = Duration(hours: 24);

  final Lake _lake;
  final List<({DateTime start, double meanFt})> _minutes = [];

  DateTime? _start;
  DateTime? _last;
  double _sumFt = 0;
  int _count = 0;

  void add(Fix fix, double phoneAboveWaterFt) {
    final height = fix.height;
    if (height == null) return;
    if ((fix.heightAccuracyM ?? 0) > worstHeightAccuracyM) return;
    final floorFt = _lake.floor.floorFt(fix.lat, fix.lon);
    if (floorFt == null) return;
    final phoneFt = _lake.heights.toDatumFt(height, fix.lat, fix.lon);
    if (phoneFt - phoneAboveWaterFt - floorFt < minWaterFt) return;
    final last = _last;
    if (last != null && !fix.time.isAfter(last)) return;
    _last = fix.time;

    final start = _start ??= fix.time;
    if (fix.time.difference(start) >= _minute) {
      if (_count >= minFixesPerMinute) {
        _minutes.add((start: start, meanFt: _sumFt / _count));
      }
      _start = fix.time;
      _sumFt = 0;
      _count = 0;
    }
    _minutes.removeWhere((m) => fix.time.difference(m.start) > _memory);

    _sumFt += phoneFt;
    _count++;
  }

  /// How much more data the first estimate needs, if every minute is good, or
  /// null when no fix has counted yet.
  Duration? get timeLeft {
    final start = _start;
    final last = _last;
    if (start == null || last == null) return null;
    if (_minutes.length >= minMinutes) return Duration.zero;
    return _minute * (minMinutes - _minutes.length) - last.difference(start);
  }

  LevelEstimate? estimate(double phoneAboveWaterFt) {
    if (_minutes.length < minMinutes) return null;
    final phoneFt = _median([for (final m in _minutes) m.meanFt]);
    final deviation = _median([
      for (final m in _minutes) (m.meanFt - phoneFt).abs(),
    ]);
    return (
      feet: phoneFt - phoneAboveWaterFt,
      // 1.4826 scales a median deviation to a standard deviation.
      spreadFt: max(2 * 1.4826 * deviation, minSpreadFt),
      minutes: _minutes.length,
    );
  }
}

double _median(List<double> values) {
  values.sort();
  final middle = values.length ~/ 2;
  return values.length.isOdd
      ? values[middle]
      : (values[middle - 1] + values[middle]) / 2;
}
