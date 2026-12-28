import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/height.dart';
import 'package:sonar/level.dart';
import 'package:sonar/level_estimator.dart';

import 'fixtures.dart';

const phoneAboveWaterFt = 3.0;

void main() {
  final lake = lakeOf([
    [1000],
  ]);

  /// The ellipsoidal height of a phone held above water at [levelFt].
  Height phoneOver(double levelFt) =>
      Height.ellipsoidal((levelFt + phoneAboveWaterFt - 60.98) / feetPerMetre);

  /// Feeds one fix a second from [from] up to but not including [to].
  void feed(
    LevelEstimator estimator, {
    required int from,
    required int to,
    Height? Function(int second)? height,
    double? heightAccuracyM,
    double col = 0,
  }) {
    for (var second = from; second < to; second++) {
      estimator.add(
        Fix(
          time: noon.add(Duration(seconds: second)),
          lat: latOf(0),
          lon: lonOf(col),
          height: height == null ? phoneOver(4861.7) : height(second),
          heightAccuracyM: heightAccuracyM,
        ),
        phoneAboveWaterFt,
      );
    }
  }

  group('LevelEstimator', () {
    test('gives nothing before 2 minutes of data', () {
      final estimator = LevelEstimator(lake);

      feed(estimator, from: 0, to: 120);
      expect(estimator.estimate(phoneAboveWaterFt), isNull);

      feed(estimator, from: 120, to: 121);
      expect(estimator.estimate(phoneAboveWaterFt)!.minutes, 2);
    });

    test('counts down to the first estimate', () {
      final estimator = LevelEstimator(lake);
      expect(estimator.timeLeft, isNull);

      feed(estimator, from: 0, to: 31);
      expect(estimator.timeLeft, const Duration(seconds: 90));

      feed(estimator, from: 31, to: 101);
      expect(estimator.timeLeft, const Duration(seconds: 20));

      feed(estimator, from: 101, to: 121);
      expect(estimator.timeLeft, Duration.zero);
    });

    test('takes the phone height above the water back off', () {
      final estimator = LevelEstimator(lake);
      feed(estimator, from: 0, to: 121);

      expect(
        estimator.estimate(phoneAboveWaterFt)!.feet,
        closeTo(4861.7, 0.001),
      );
    });

    test('shifts with the phone height and keeps its minutes', () {
      final estimator = LevelEstimator(lake);
      feed(estimator, from: 0, to: 301);

      final low = estimator.estimate(0)!;
      final high = estimator.estimate(10)!;
      expect(low.feet, closeTo(4864.7, 0.001));
      expect(high.feet, closeTo(4854.7, 0.001));
      expect(high.minutes, 5);
      expect(high.spreadFt, low.spreadFt);
    });

    test('converts each kind of height by its own rule', () {
      final estimator = LevelEstimator(lake);
      feed(
        estimator,
        from: 0,
        to: 121,
        height: (_) => Height.meanSeaLevel(
          (4861.7 + phoneAboveWaterFt + 0.6) / feetPerMetre,
        ),
      );

      expect(
        estimator.estimate(phoneAboveWaterFt)!.feet,
        closeTo(4861.7, 0.001),
      );
    });

    test('is not dragged by one bad minute', () {
      final estimator = LevelEstimator(lake);
      feed(
        estimator,
        from: 0,
        to: 301,
        height: (second) =>
            phoneOver(second >= 60 && second < 120 ? 4961.7 : 4861.7),
      );

      expect(
        estimator.estimate(phoneAboveWaterFt)!.feet,
        closeTo(4861.7, 0.001),
      );
    });

    test('never claims better than 4 ft', () {
      final estimator = LevelEstimator(lake);
      feed(estimator, from: 0, to: 601);

      expect(estimator.estimate(phoneAboveWaterFt)!.spreadFt, 4);
    });

    test('widens the spread when the minutes disagree', () {
      final estimator = LevelEstimator(lake);
      feed(
        estimator,
        from: 0,
        to: 301,
        height: (second) => phoneOver(4850 + 5.0 * (second ~/ 60)),
      );

      expect(estimator.estimate(phoneAboveWaterFt)!.feet, closeTo(4860, 0.001));
      expect(
        estimator.estimate(phoneAboveWaterFt)!.spreadFt,
        closeTo(14.826, 0.001),
      );
    });

    group('over land and water', () {
      // Floors of 4800, 4856.7, and 4880 ft. The lake is at 4861.7 ft.
      final shore = lakeOf([
        [1000, 1567, 1800],
      ]);
      const deep = 0.0;
      const fiveFeet = 1.0;
      const land = 2.0;

      test('gives nothing for a session all on land', () {
        final estimator = LevelEstimator(shore);
        feed(
          estimator,
          from: 0,
          to: 1200,
          col: land,
          height: (_) => phoneOver(4880),
        );

        expect(estimator.estimate(phoneAboveWaterFt), isNull);
        expect(estimator.timeLeft, isNull);
      });

      test('takes the water level after time on land', () {
        final estimator = LevelEstimator(shore);
        feed(
          estimator,
          from: 0,
          to: 180,
          col: land,
          height: (_) => phoneOver(4880),
        );
        feed(estimator, from: 180, to: 781, col: deep);

        final estimate = estimator.estimate(phoneAboveWaterFt)!;
        expect(estimate.feet, closeTo(4861.7, 0.001));
        expect(estimate.minutes, 10);
      });

      test('leaves out fixes over 5 ft of water', () {
        final estimator = LevelEstimator(shore);
        feed(
          estimator,
          from: 0,
          to: 600,
          col: fiveFeet,
          height: (_) => phoneOver(4863),
        );
        expect(estimator.estimate(phoneAboveWaterFt), isNull);

        feed(estimator, from: 600, to: 721, col: deep);
        final estimate = estimator.estimate(phoneAboveWaterFt)!;
        expect(estimate.feet, closeTo(4861.7, 0.001));
        expect(estimate.minutes, 2);
      });

      test('counts fixes from 10 ft of water up', () {
        for (final (waterFt, counts) in [(9.9, false), (10.1, true)]) {
          final estimator = LevelEstimator(shore);
          feed(
            estimator,
            from: 0,
            to: 121,
            height: (_) => phoneOver(4800 + waterFt),
          );

          expect(estimator.estimate(phoneAboveWaterFt) != null, counts);
        }
      });
    });

    test('ignores fixes off the grid', () {
      final estimator = LevelEstimator(lake);
      feed(estimator, from: 0, to: 600, col: 5);

      expect(estimator.estimate(phoneAboveWaterFt), isNull);
    });

    test('ignores fixes with no height or a very poor one', () {
      final estimator = LevelEstimator(lake);
      feed(estimator, from: 0, to: 600, height: (_) => null);
      feed(estimator, from: 600, to: 1200, heightAccuracyM: 50);

      expect(estimator.estimate(phoneAboveWaterFt), isNull);
    });

    test('ignores a repeated fix', () {
      final estimator = LevelEstimator(lake);
      for (var i = 0; i < 50; i++) {
        feed(estimator, from: 0, to: 1);
      }
      feed(estimator, from: 60, to: 61);
      feed(estimator, from: 120, to: 121);

      expect(estimator.estimate(phoneAboveWaterFt), isNull);
    });

    test('throws out a minute with only a few fixes', () {
      final estimator = LevelEstimator(lake);
      feed(estimator, from: 0, to: 5);
      feed(estimator, from: 100, to: 105);
      feed(estimator, from: 200, to: 205);

      expect(estimator.estimate(phoneAboveWaterFt), isNull);
    });

    test('forgets minutes over a day old', () {
      const day = 24 * 60 * 60;
      final estimator = LevelEstimator(lake);
      feed(estimator, from: 0, to: 601, height: (_) => phoneOver(4840));
      feed(estimator, from: day + 700, to: day + 821);

      expect(estimator.estimate(phoneAboveWaterFt)!.minutes, 2);
      expect(
        estimator.estimate(phoneAboveWaterFt)!.feet,
        closeTo(4861.7, 0.001),
      );
    });
  });
}
