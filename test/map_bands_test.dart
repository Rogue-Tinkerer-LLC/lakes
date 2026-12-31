import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/level.dart';
import 'package:lakes/map_bands.dart';
import 'package:lakes/map_floor.dart';
import 'package:lakes/map_view.dart';

import 'fixtures.dart';

void main() {
  test('a wide band has three steps of a whole foot or more', () {
    expect(stippleSteps(23, 57), [23, 34, 45]);
    expect(stippleSteps(6, 10), [6, 7, 8]);
    expect(stippleSteps(104, 107), [104]);
    for (final quarters in [0, 1, 2, 3]) {
      final on = [
        for (final x in [0, 1])
          for (final y in [0, 1])
            if (onStipple(x, y, quarters)) (x, y),
      ];
      expect(on, hasLength(quarters));
    }
  });

  test('no stipple with most of the lake in view', () {
    expect(
      [
        for (var zoom = MapView.minZoom; zoom <= MapView.maxZoom; zoom++)
          if (!isStippled(zoom)) zoom,
      ],
      [-5, -4],
    );
  });

  const deepest = 147;

  DepthBands covering(int from, int to, [int? shallowest, int? lowest]) =>
      DepthBands.covering(
        near: (from: from, to: to),
        view: (from: shallowest ?? from, to: lowest ?? to),
        deepest: deepest,
      );

  void expectSound(DepthBands bands, String reason) {
    expect(bands.count, lessThanOrEqualTo(DepthBands.most), reason: reason);
    // Water under 10 ft looks the same in every view.
    expect(bands.starts.take(3), [0, 6, 10], reason: reason);
    for (var i = 1; i < bands.count; i++) {
      expect(
        bands.starts[i],
        greaterThan(bands.starts[i - 1]),
        reason: '$reason: $bands',
      );
    }
    expect(bands.starts.last, lessThanOrEqualTo(bands.deepest));
  }

  for (final (near, view, text) in [
    // A flat floor, with a bank in view and without.
    ((57, 58), (3, 61), '0, 6, 10, 20, 30, 40, 56, 57, 58, 59, 60 to 147 ft'),
    ((57, 58), (50, 61), '0, 6, 10, 56, 57, 58, 59, 60 to 147 ft'),
    // A bank from the shore down.
    ((0, 58), (0, 58), '0, 6, 10, 20, 30, 40, 50, 60 to 147 ft'),
    // A steep place in deep water.
    (
      (84, 107),
      (0, 112),
      '0, 6, 10, 30, 60, 80, 85, 90, 95, 100, 105, 110 to 147 ft',
    ),
    // All of the lake.
    ((0, 147), (0, 147), '0, 6, 10, 30, 60, 90, 120 to 147 ft'),
    // Shallow all around.
    ((2, 8), (0, 35), '0, 6, 10, 20, 30 to 147 ft'),
  ]) {
    test('$near in the middle of $view gives $text', () {
      expect('${covering(near.$1, near.$2, view.$1, view.$2)}', text);
    });
  }

  test('there is a band for any depths, and none too many', () {
    for (var from = 0; from <= deepest; from += 3) {
      for (var to = from; to <= deepest; to++) {
        for (final (shallowest, lowest) in [
          (from, to),
          (0, to),
          (from, deepest),
          (0, deepest),
        ]) {
          expectSound(
            covering(from, to, shallowest, lowest),
            '$from to $to in $shallowest to $lowest',
          );
        }
      }
    }
  });

  test('a lake of any depth has bands', () {
    for (var deepest = 0; deepest <= 147; deepest++) {
      for (var from = 0; from <= deepest; from++) {
        for (final to in {from, (from + deepest) ~/ 2, deepest}) {
          final bands = DepthBands.covering(
            near: (from: from, to: to),
            view: (from: 0, to: deepest),
            deepest: deepest,
          );
          final reason = '$from to $to: $bands';
          expect(bands.count, lessThanOrEqualTo(DepthBands.most));
          expect(bands.starts.first, 0, reason: reason);
          expect(bands.deepest, deepest);
          // Water of less than a foot is all one depth, so its band is empty.
          final edges = [...bands.starts, if (deepest > 0) deepest];
          for (var i = 1; i < edges.length; i++) {
            expect(edges[i], greaterThan(edges[i - 1]), reason: reason);
          }
        }
      }
    }
  });

  group('deep water', () {
    /// The bands with this in the middle, once with the rest of the lake in view
    /// and once without.
    void expectBands(int from, int to, int deepest) {
      for (final view in [(from: from, to: to), (from: 0, to: deepest)]) {
        final reason = '$from to $to in $view of $deepest';
        late DepthBands bands;
        expect(
          () => bands = DepthBands.covering(
            near: (from: from, to: to),
            view: view,
            deepest: deepest,
          ),
          returnsNormally,
          reason: reason,
        );
        expectSound(bands, reason);
        expect(bands.starts.last, lessThan(deepest), reason: reason);
        expect(bands.deepest, deepest, reason: reason);
      }
    }

    test('has bands from 148 to 1,000 ft', () {
      for (var deepest = 148; deepest <= 1000; deepest++) {
        expectBands(0, deepest, deepest);
        for (var from = 0; from <= deepest; from += 37) {
          for (var to = from; to < deepest; to += 41) {
            expectBands(from, to, deepest);
          }
          expectBands(from, deepest, deepest);
        }
      }
    });

    test('has bands down to the deepest that a grid can hold', () {
      const most = 6553;
      for (var from = 0; from <= most; from += 97) {
        for (var to = from; to <= most; to += 101) {
          expectBands(from, to, most);
        }
        expectBands(from, most, most);
      }
    });

    test('has bands in every bundled lake at its highest level', () {
      for (final folder in Directory('assets/lakes').listSync()) {
        final lake = bundledLake(
          folder.uri.pathSegments.lastWhere((part) => part.isNotEmpty),
        );
        final lowest = lake.floor.elevationFt(lowestValue(lake.floor));
        final depth = depthOver(lowest, lake.maxLevelFt)! as DepthFeet;
        for (var from = 0; from <= depth.feet; from++) {
          for (var to = from; to <= depth.feet; to += 3) {
            expectBands(from, to, depth.feet);
          }
          expectBands(from, depth.feet, depth.feet);
        }
      }
    });

    for (final (near, deepest, text) in [
      // The most that 30 ft steps can do.
      (
        (0, 300),
        300,
        '0, 6, 10, 30, 60, 90, 120, 150, 180, 210, 240, 270 to 300 ft',
      ),
      // All of Blue Mesa when it is full.
      ((0, 326), 326, '0, 6, 10, 50, 100, 150, 200, 250, 300 to 326 ft'),
      (
        (0, 1000),
        1000,
        '0, 6, 10, 100, 200, 300, 400, 500, 600, 700, 800, 900 '
            'to 1000 ft',
      ),
    ]) {
      test('$near in the middle of $deepest ft gives $text', () {
        final bands = DepthBands.covering(
          near: (from: near.$1, to: near.$2),
          view: (from: near.$1, to: near.$2),
          deepest: deepest,
        );
        expect('$bands', text);
      });
    }
  });

  test('the last band is not of the deepest foot alone', () {
    final bands = DepthBands.covering(
      near: (from: 84, to: 107),
      view: (from: 0, to: 110),
      deepest: 110,
    );
    expect(bands.starts.last, 105);
    expect(bands.bandOf(110), bands.count - 1);
  });

  test('an edge belongs to the deeper band', () {
    final bands = covering(57, 58, 3, 61);
    expect(bands.bandOf(0), 0);
    expect(bands.bandOf(5), 0);
    expect(bands.bandOf(6), 1);
    expect(bands.bandOf(9), 1);
    expect(bands.bandOf(10), 2);
    expect(bands.bandOf(57), 7);
    expect(bands.bandOf(147), 10);
  });

  group('the next view', () {
    DepthBands next(DepthBands bands, int from, int to) => bands.next(
      near: (from: from, to: to),
      view: (from: from, to: to),
      deepest: deepest,
    );

    test('grows at once, and settles', () {
      var bands = covering(0, 9);
      for (var i = 0; i < 5000; i++) {
        final from = i * 37 % 120;
        final to = from + i * 53 % 28;
        bands = next(bands, from, to);
        expectSound(bands, '$from to $to');
        expect(bands.near.from, lessThanOrEqualTo(from));
        expect(bands.near.to, greaterThanOrEqualTo(to));
        expect(next(bands, from, to), bands, reason: 'settled');
      }
    });

    test('does not flip the bands as a boat goes back and forth', () {
      // Any pair of views a foot apart at either end or both.
      for (var from = 1; from < 100; from += 2) {
        for (var to = from; to < 146; to++) {
          for (final (top, bottom) in [(1, 0), (0, 1), (1, 1), (-1, 1)]) {
            final settled = next(
              next(covering(from, to), from + top, to + bottom),
              from,
              to,
            );
            final there = next(settled, from + top, to + bottom);
            expect(there, settled, reason: '$from to $to');
            expect(next(there, from, to), settled);
          }
        }
      }
    });

    test('gets finer bands once they fit with room to spare', () {
      final bands = covering(50, 60);
      expect(next(bands, 51, 59), bands);
      expect(next(bands, 57, 58).starts, containsAllInOrder([57, 58, 59]));
    });

    test('keeps the fine bands with no water near the middle', () {
      final bands = covering(57, 58);
      final then = bands.next(
        near: null,
        view: (from: 0, to: 20),
        deepest: deepest,
      );
      expect(then.near, bands.near);
      expect(then.starts, containsAllInOrder([10, 20, 57, 58]));
    });

    test('ends at the deepest water after the level falls', () {
      final then = covering(90, 140).next(
        near: (from: 90, to: 135),
        view: (from: 90, to: 135),
        deepest: 135,
      );
      expect(then.starts.last, lessThanOrEqualTo(135));
      expect(then.deepest, 135);
    });

    test('brings the fine bands up with the deepest water', () {
      final then = DepthBands.covering(
        near: (from: 104, to: 109),
        view: (from: 0, to: 110),
        deepest: 110,
      ).next(near: null, view: (from: 0, to: 103), deepest: 103);
      expect('$then', '0, 6, 10, 20, 40, 60, 80, 101, 102 to 103 ft');
    });

    test('has no edge past the deepest water after the level falls', () {
      for (var from = 0; from <= 110; from += 3) {
        for (var to = from; to <= 110; to += 2) {
          final bands = DepthBands.covering(
            near: (from: from, to: to),
            view: (from: 0, to: 110),
            deepest: 110,
          );
          for (var deepest = 109; deepest > 10; deepest -= 3) {
            for (final near in [null, (from: deepest, to: deepest)]) {
              final then = bands.next(
                near: near,
                view: (from: 0, to: deepest),
                deepest: deepest,
              );
              final reason = '$from to $to, then $near of $deepest';
              expectSound(then, reason);
              expect(then.starts.last, lessThan(deepest), reason: reason);
            }
          }
        }
      }
    });
  });
}
