import 'dart:math';

import 'package:flutter/foundation.dart';

/// Where the shallowest band ends. It has the shade of the next one, and is told
/// apart by a hatch.
const hatchedFt = 3;

/// Where the steps within a band start. One that is less than 4 ft wide has
/// only one step. More than three would start so close to the band before that
/// the edge looks blurred.
List<int> stippleSteps(int from, int to) => to - from < 4
    ? [from]
    : [for (var i = 0; i < 3; i++) from + i * (to - from) ~/ 3];

/// Whether a pixel has the shade of the next shallower band, where [quarters] of 4
/// have it.
bool onStipple(int x, int y, int quarters) =>
    const [0, 2, 3, 1][(y & 1) * 2 + (x & 1)] < quarters;

/// Whether the wide bands are stippled at a zoom level. Where a pixel is more
/// than 8 survey cells across, most steps are only a few dots wide, and look
/// like noise.
bool isStippled(int zoom) => zoom >= -3;

/// Whole-foot depths, both ends included.
typedef DepthRange = ({int from, int to});

/// How the map's shades divide all of the lake's depths.
///
/// Up to 10 ft the bands are the same in every view, so that shallow water
/// always looks the same. Past that they are fine for the depths near the
/// middle of the view, and coarse for the others in it.
class DepthBands {
  const DepthBands._({
    required this.starts,
    required this.fine,
    required this.deepest,
    required this.near,
    required this.view,
    required this.trimmed,
  });

  /// The bands for the depths [near] the middle and in all of the [view], out
  /// of water that is [deepest] feet at most.
  factory DepthBands.covering({
    required DepthRange near,
    required DepthRange view,
    required int deepest,
    bool trimmed = false,
  }) {
    // After the level falls, the last bands' depths can be past the deepest.
    near = (from: min(near.from, deepest), to: min(near.to, deepest));
    // Where the fine bands start and end. Without any, all of it is coarse.
    final (fine, to) = _fineBands(near, deepest);
    final from = fine.firstOrNull ?? _shallow.last;

    /// The coarse bands up to the fine ones, where the last is [least] at the
    /// least.
    List<int> above(int step, int least) => [
      if (from > _shallow.last) _shallow.last,
      for (var at = step; at <= from - least; at += step)
        if (at > _shallow.last && at > view.from) at,
    ];
    List<int> below(int step) => [
      // A band of the deepest foot alone would only confuse.
      if (to < deepest) to,
      for (var at = step; at <= view.to && at < deepest; at += step)
        if (at >= to + step ~/ 2) at,
    ];
    final left = most - _shallow.length + 1 - fine.length;
    // No more than 5 beside fine ones, which need the contrast more.
    final room = fine.isEmpty ? left : min(left, 5);
    // Detail in the shallower water comes first.
    final (shallower, deeper) = [
      for (final up in _coarseSteps)
        for (final least in [up ~/ 2, up])
          for (final down in _coarseSteps) (above(up, least), below(down)),
    ].firstWhere((sides) => sides.$1.length + sides.$2.length <= room);
    return DepthBands._(
      starts: [
        for (final start in _shallow.take(_shallow.length - 1))
          if (start == 0 || start < deepest) start,
        ...shallower,
        ...fine,
        ...deeper,
      ],
      fine: (
        from: _shallow.length - 1 + shallower.length,
        to: _shallow.length - 2 + shallower.length + fine.length,
      ),
      deepest: deepest,
      near: near,
      view: view,
      trimmed: trimmed,
    );
  }

  /// Where the bands that never change start, and then all of the others. The
  /// first one is hatched up to [hatchedFt].
  static const _shallow = [0, 6, 10];

  /// More would leave too little contrast between two of them.
  static const most = 12;
  static const _fineSteps = [1, 2, 5, 10, 20];

  /// For when even the widest of the [_fineSteps] gives too many bands.
  static const _wideSteps = [30, 50, 100, 200, 500, 1000];

  /// The last is past any depth, so that there is always a way to have no more
  /// than one coarse band on either side.
  static const _coarseSteps = [10, 20, 30, 50, 1000, 10000];

  /// Where the bands for the depths near the middle start, and where the last
  /// one ends: 4 to 6 of them, on round numbers, or more for a wide range of
  /// depths. A flat floor gets spare ones on both sides, so that a hump or a hole
  /// shows.
  static (List<int>, int) _fineBands(DepthRange near, int deepest) {
    final least = _shallow.last;
    if (near.to < least) return (const [], least);
    final shallowest = max(near.from, least);
    int spanned(int step) => near.to ~/ step - shallowest ~/ step + 1;
    (List<int>, int) bandsOf(int step) {
      final spare = max(4 - spanned(step), 0);
      final first = max(shallowest ~/ step - (spare + 1) ~/ 2, least ~/ step);
      final end = first + spanned(step) + spare;
      return (
        [
          for (var band = first; band < end; band++)
            if (band * step < deepest) max(band * step, least),
        ],
        end * step,
      );
    }

    /// Whether they leave room for a coarse band on each side that needs one.
    bool fits(int step) {
      final (fine, to) = bandsOf(step);
      final beside = (fine.first > least ? 1 : 0) + (to < deepest ? 1 : 0);
      return _shallow.length - 1 + fine.length + beside <= most;
    }

    return bandsOf(
      _fineSteps.firstWhere(
        (step) => spanned(step) <= 6,
        orElse: () => _wideSteps.firstWhere(fits),
      ),
    );
  }

  /// The shallowest depth of each band.
  final List<int> starts;

  /// The first and the last of the fine bands.
  final DepthRange fine;

  /// Where the last band ends.
  final int deepest;

  /// What the bands were made for.
  final DepthRange near;
  final DepthRange view;

  /// Whether [near] leaves out the shallowest and the deepest water near the
  /// middle. The next bands need it to not go back and forth between the two.
  final bool trimmed;

  int get count => starts.length;

  /// The band a whole-foot depth is in. An edge belongs to the deeper band, as
  /// depths are rounded down.
  int bandOf(int depthFt) => starts.lastIndexWhere((start) => start <= depthFt);

  /// Where the steps within a band start. The bands up to 10 ft have only one,
  /// as they look the same in every view, and so does the next one, or where
  /// 10 ft is would not show.
  List<int> stepsOf(int band) => band < _shallow.length
      ? [starts[band]]
      : stippleSteps(
          starts[band],
          band == count - 1 ? deepest : starts[band + 1],
        );

  /// How many quarters of the pixels at a depth have the shade of the band
  /// before it. Never that of the next one, as nothing on the map may look
  /// deeper than it is.
  int quartersOf(int depthFt) {
    final steps = stepsOf(bandOf(depthFt));
    return steps.length - 1 - steps.lastIndexWhere((from) => from <= depthFt);
  }

  /// The bands for a new view, given that this was the last one. They grow as
  /// soon as a depth is outside of what they were made for, but do not shrink
  /// for a small change, so that a boat going back and forth does not change
  /// the shades each time. With no water [near] the middle, the last will do.
  DepthBands next({
    required DepthRange? near,
    required DepthRange view,
    required int deepest,
    bool trimmed = false,
  }) => DepthBands.covering(
    near: near == null
        ? this.near
        : _hold(this.near, near, max(4, (this.near.to - this.near.from) ~/ 3)),
    view: _hold(this.view, view, 10),
    deepest: deepest,
    trimmed: trimmed,
  );

  static DepthRange _hold(DepthRange was, DepthRange now, int slack) => (
    from: now.from < was.from || now.from > was.from + slack
        ? now.from
        : was.from,
    to: now.to > was.to || now.to < was.to - slack ? now.to : was.to,
  );

  @override
  bool operator ==(Object other) =>
      other is DepthBands &&
      listEquals(other.starts, starts) &&
      other.fine == fine &&
      other.deepest == deepest &&
      other.near == near &&
      other.view == view &&
      other.trimmed == trimmed;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(starts), fine, deepest, near, view, trimmed);

  @override
  String toString() => '${starts.join(', ')} to $deepest ft';
}
