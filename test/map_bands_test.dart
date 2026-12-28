import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/map_bands.dart';

void main() {
  const wide = BandStyle.wide;

  test('there are 6 to 10 bands, on round numbers, for any depths', () {
    for (var shallowest = 0; shallowest <= 147; shallowest++) {
      for (var deepest = shallowest; deepest <= 147; deepest++) {
        final bands = DepthBands.covering(shallowest, deepest, wide);
        final reason = '$shallowest to $deepest: $bands';
        expect(bands.count, inInclusiveRange(6, 10), reason: reason);
        expect([1, 2, 5, 10, 20], contains(bands.step), reason: reason);
        expect(bands.fromFt % bands.step, 0, reason: reason);
        expect(bands.fromFt, lessThanOrEqualTo(shallowest), reason: reason);
        expect(bands.toFt, greaterThan(deepest), reason: reason);
        expect(bands.bandOf(shallowest), 0, reason: reason);
        expect(bands.bandOf(deepest), lessThan(bands.count), reason: reason);
      }
    }
  });

  for (final (shallowest, deepest, text) in [
    (12, 12, '12 to 18 ft by 1'),
    (0, 9, '0 to 10 ft by 1'),
    (0, 10, '0 to 12 ft by 2'),
    (23, 41, '22 to 42 ft by 2'),
    (0, 58, '0 to 60 ft by 10'),
    (0, 147, '0 to 160 ft by 20'),
  ]) {
    test('$shallowest to $deepest ft gives $text', () {
      expect('${DepthBands.covering(shallowest, deepest, wide)}', text);
    });
  }

  test('an edge belongs to the deeper band', () {
    final bands = DepthBands.covering(0, 58, wide);
    expect(bands.bandOf(9), 0);
    expect(bands.bandOf(10), 1);
  });

  group('the next view', () {
    test('never has a depth outside of the bands', () {
      var bands = DepthBands.covering(0, 9, wide);
      for (var i = 0; i < 5000; i++) {
        final shallowest = i * 37 % 120;
        final deepest = shallowest + i * 53 % 28;
        bands = bands.next(shallowest, deepest);
        expect(bands.fromFt, lessThanOrEqualTo(shallowest));
        expect(bands.toFt, greaterThan(deepest));
        expect(bands.count, inInclusiveRange(6, 10));
        expect(bands.next(shallowest, deepest), bands, reason: 'settled');
      }
    });

    test('does not flip the bands as a boat goes back and forth', () {
      // Any pair of views a foot apart at either end or both.
      for (var shallowest = 1; shallowest < 100; shallowest++) {
        for (var deepest = shallowest; deepest < 147; deepest++) {
          for (final (top, bottom) in [(1, 0), (0, 1), (1, 1), (-1, 1)]) {
            var bands = DepthBands.covering(shallowest, deepest, wide);
            bands = bands.next(shallowest + top, deepest + bottom);
            bands = bands.next(shallowest, deepest);
            final settled = bands;
            for (var i = 0; i < 3; i++) {
              bands = bands.next(shallowest + top, deepest + bottom);
              expect(bands, settled, reason: '$shallowest to $deepest');
              bands = bands.next(shallowest, deepest);
              expect(bands, settled, reason: '$shallowest to $deepest');
            }
          }
        }
      }
    });

    test('gets finer bands once they fit with room to spare', () {
      final deep = DepthBands.covering(0, 50, wide);
      expect(deep.step, 10);
      expect(deep.next(0, 45).step, 10);
      expect(deep.next(0, 39).step, 5);
    });
  });

  group('fine bands', () {
    const fine = BandStyle.fine;

    test('are 10 to 16 for any depths', () {
      for (var shallowest = 0; shallowest <= 147; shallowest++) {
        for (var deepest = shallowest; deepest <= 147; deepest++) {
          final bands = DepthBands.covering(shallowest, deepest, fine);
          expect(bands.count, inInclusiveRange(10, 16), reason: '$bands');
          expect(bands.fromFt, lessThanOrEqualTo(shallowest));
          expect(bands.toFt, greaterThan(deepest));
        }
      }
      expect('${DepthBands.covering(0, 69, fine)}', '0 to 70 ft by 5');
    });

    test('do not flip as a boat goes back and forth', () {
      for (var shallowest = 1; shallowest < 100; shallowest++) {
        for (var deepest = shallowest; deepest < 147; deepest++) {
          for (final (top, bottom) in [(1, 0), (0, 1), (1, 1), (-1, 1)]) {
            final settled = DepthBands.covering(shallowest, deepest, fine)
                .next(shallowest + top, deepest + bottom)
                .next(shallowest, deepest);
            final there = settled.next(shallowest + top, deepest + bottom);
            expect(there, settled, reason: '$shallowest to $deepest');
            expect(there.next(shallowest, deepest), settled);
          }
        }
      }
    });
  });

  group('bands for the depths near the middle', () {
    const near = BandStyle.near;

    test('are 6 to 10, down to 1 ft each', () {
      for (var shallowest = 0; shallowest <= 147; shallowest++) {
        for (var deepest = shallowest; deepest <= 147; deepest++) {
          final bands = DepthBands.covering(shallowest, deepest, near);
          expect(bands.count, inInclusiveRange(6, 10), reason: '$bands');
          expect(bands.fromFt, lessThanOrEqualTo(shallowest));
          expect(bands.toFt, greaterThan(deepest));
        }
      }
    });

    test('leave room for a hump and a hole on a flat floor', () {
      expect('${DepthBands.covering(57, 58, near)}', '55 to 61 ft by 1');
      expect('${DepthBands.covering(1, 1, near)}', '0 to 6 ft by 1');
    });

    test('hold everything past their ends in the first and the last', () {
      final bands = DepthBands.covering(57, 58, near);
      expect(bands.bandOf(3), 0);
      expect(bands.bandOf(55), 0);
      expect(bands.bandOf(56), 1);
      expect(bands.bandOf(60), 5);
      expect(bands.bandOf(140), 5);
    });

    test('do not flip as a boat goes back and forth', () {
      for (var shallowest = 1; shallowest < 100; shallowest++) {
        for (var deepest = shallowest; deepest < 147; deepest++) {
          for (final (top, bottom) in [(1, 0), (0, 1), (1, 1), (-1, 1)]) {
            final settled = DepthBands.covering(shallowest, deepest, near)
                .next(shallowest + top, deepest + bottom)
                .next(shallowest, deepest);
            final there = settled.next(shallowest + top, deepest + bottom);
            expect(there, settled, reason: '$shallowest to $deepest');
            expect(there.next(shallowest, deepest), settled);
          }
        }
      }
    });
  });
}
