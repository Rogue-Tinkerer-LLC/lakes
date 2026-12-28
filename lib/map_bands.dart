import 'dart:math';

/// Water shallower than this is hatched.
///
/// Provisional: a first guess to be tuned on the water.
const dangerousFt = 3;

const _steps = [1, 2, 5, 10, 20];

/// How many bands a view is divided in.
enum BandStyle {
  /// For the depths near the middle of the view. The first band also holds
  /// everything shallower, and the last everything deeper.
  near(6, 10),

  /// For all of the depths in view.
  wide(6, 10),

  /// Like [wide], with a line at each edge, since the shades are closer to each other.
  fine(10, 16);

  const BandStyle(this.least, this.most);

  final int least;
  final int most;
}

const _style = String.fromEnvironment('MAP_BANDS');
const bandStyle = _style == 'fine'
    ? BandStyle.fine
    : _style == 'wide'
    ? BandStyle.wide
    : BandStyle.near;

/// How the map's shades divide the depths in view: [count] bands, each [step]
/// feet deep, from the lightest at the shallowest.
class DepthBands {
  const DepthBands({
    required this.step,
    required this.first,
    required this.count,
    this.style = bandStyle,
  });

  /// The finest bands that cover whole-foot depths from [shallowest] to
  /// [deepest]. A flat floor gets spare bands, so that it looks flat. They are
  /// at the deep end, or for [BandStyle.near] at both, so that a hump or a hole
  /// farther off shows.
  factory DepthBands.covering(
    int shallowest,
    int deepest, [
    BandStyle style = bandStyle,
  ]) {
    final step = _steps.firstWhere(
      (step) => _spanned(step, shallowest, deepest) <= style.most,
      orElse: () => _steps.last,
    );
    final spanned = _spanned(step, shallowest, deepest);
    final spare = max(style.least - spanned, 0);
    final above = style == BandStyle.near ? (spare + 1) ~/ 2 : 0;
    return DepthBands(
      step: step,
      first: max(shallowest ~/ step - above, 0),
      count: max(spanned, style.least),
      style: style,
    );
  }

  /// How many bands of [step] feet it takes to hold these depths.
  static int _spanned(int step, int shallowest, int deepest) =>
      deepest ~/ step - shallowest ~/ step + 1;

  final int step;

  /// How many steps down the first band starts.
  final int first;
  final int count;
  final BandStyle style;

  int get fromFt => first * step;
  int get toFt => (first + count) * step;

  /// The band a whole-foot depth is in. An edge belongs to the deeper band, as
  /// depths are rounded down. A depth past either end is in the last band there.
  int bandOf(int depthFt) => (depthFt ~/ step - first).clamp(0, count - 1);

  /// The bands for a new view, given that this was the last one. They grow as
  /// soon as a depth is outside them, but do not shrink for a small change, so
  /// that a boat going back and forth does not change the shades each time.
  DepthBands next(int shallowest, int deepest) {
    final grown = shallowest >= fromFt && deepest < toFt
        ? this
        : DepthBands.covering(
            min(shallowest, fromFt),
            max(deepest, toFt - 1),
            style,
          );
    return grown._isLoose(shallowest, deepest)
        ? DepthBands.covering(shallowest, deepest, style)
        : grown;
  }

  /// Whether more than two bands are spare past the least there can be, or a
  /// finer step would now fit with two bands to spare.
  bool _isLoose(int shallowest, int deepest) {
    if (count > max(_spanned(step, shallowest, deepest), style.least) + 2) {
      return true;
    }
    final finer = _steps.indexOf(step) - 1;
    return finer >= 0 &&
        _spanned(_steps[finer], shallowest, deepest) <= style.most - 2;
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
