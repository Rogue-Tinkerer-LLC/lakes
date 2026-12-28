import 'dart:math';

/// Water shallower than this is hatched.
///
/// Provisional: a first guess to be tuned on the water.
const dangerousFt = 3;

const _steps = [1, 2, 5, 10, 20];
const minBands = 6;
const maxBands = 10;

/// How the map's shades divide the depths in view: [count] bands, each [step]
/// feet deep, from the lightest at the shallowest.
class DepthBands {
  const DepthBands({
    required this.step,
    required this.first,
    required this.count,
  });

  /// The finest bands that cover whole-foot depths from [shallowest] to
  /// [deepest]. A flat floor gets spare bands at the deep end, so that it looks
  /// flat.
  factory DepthBands.covering(int shallowest, int deepest) {
    final step = _steps.firstWhere(
      (step) => _spanned(step, shallowest, deepest) <= maxBands,
      orElse: () => _steps.last,
    );
    return DepthBands(
      step: step,
      first: shallowest ~/ step,
      count: max(_spanned(step, shallowest, deepest), minBands),
    );
  }

  /// How many bands of [step] feet it takes to hold these depths.
  static int _spanned(int step, int shallowest, int deepest) =>
      deepest ~/ step - shallowest ~/ step + 1;

  final int step;

  /// How many steps down the first band starts.
  final int first;
  final int count;

  int get fromFt => first * step;
  int get toFt => (first + count) * step;

  /// The band a whole-foot depth is in. An edge belongs to the deeper band, as
  /// depths are rounded down.
  int bandOf(int depthFt) => depthFt ~/ step - first;

  /// The bands for a new view, given that this was the last one. They grow as
  /// soon as a depth is outside them, but do not shrink for a small change, so
  /// that a boat going back and forth does not change the shades each time.
  DepthBands next(int shallowest, int deepest) {
    final grown = shallowest >= fromFt && deepest < toFt
        ? this
        : DepthBands.covering(min(shallowest, fromFt), max(deepest, toFt - 1));
    return grown._isLoose(shallowest, deepest)
        ? DepthBands.covering(shallowest, deepest)
        : grown;
  }

  /// Whether more than two bands are spare past the least there can be, or a finer step would now fit with
  /// two bands to spare.
  bool _isLoose(int shallowest, int deepest) {
    if (count > max(_spanned(step, shallowest, deepest), minBands) + 2) {
      return true;
    }
    final finer = _steps.indexOf(step) - 1;
    return finer >= 0 &&
        _spanned(_steps[finer], shallowest, deepest) <= maxBands - 2;
  }

  @override
  bool operator ==(Object other) =>
      other is DepthBands &&
      other.step == step &&
      other.first == first &&
      other.count == count;

  @override
  int get hashCode => Object.hash(step, first, count);

  @override
  String toString() => '$fromFt to $toFt ft by $step';
}
