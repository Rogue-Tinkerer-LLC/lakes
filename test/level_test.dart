import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/level.dart';

import 'fixtures.dart';

Fix fixAt(num row, num col, {double? accuracyM = 1}) =>
    Fix(time: noon, lat: latOf(row), lon: lonOf(col), accuracyM: accuracyM);

void main() {
  group('levelInUse', () {
    const estimate = (feet: 4863.0, minutes: 5);
    final saved = SavedLevel(4861.7, LevelSource.typed, noon);

    test('prefers the saved level and says how old it is', () {
      final level = levelInUse(
        saved,
        estimate,
        noon.add(const Duration(days: 2)),
      )!;

      expect(level.feet, 4861.7);
      expect(level.source, LevelSource.typed);
      expect(level.age, const Duration(days: 2));
    });

    test('uses a saved level at exactly 7 days', () {
      final now = noon.add(const Duration(days: 7));

      expect(levelInUse(saved, estimate, now)!.source, LevelSource.typed);
    });

    test('falls back to GPS once the saved level is over 7 days old', () {
      final now = noon.add(const Duration(days: 7, seconds: 1));
      final level = levelInUse(saved, estimate, now)!;

      expect(level.feet, 4863.0);
      expect(level.source, isNull);
      expect(level.age, isNull);
    });

    test('is null with neither', () {
      expect(levelInUse(null, null, noon), isNull);
      expect(
        levelInUse(saved, null, noon.add(const Duration(days: 8))),
        isNull,
      );
    });
  });

  group('a level dated in the future', () {
    const life = Duration(days: 7);
    const second = Duration(seconds: 1);
    const estimate = (feet: 4863.0, minutes: 5);
    final saved = SavedLevel(4870, LevelSource.typed, noon);
    DateTime ahead(Duration by) => noon.subtract(by);

    test('is fresh up to 7 days ahead and no further', () {
      expect(saved.isFresh(noon.add(life)), isTrue);
      expect(saved.isFresh(noon.add(life + second)), isFalse);
      expect(saved.isFresh(ahead(life)), isTrue);
      expect(saved.isFresh(ahead(life + second)), isFalse);
    });

    test('gives way to GPS when over 7 days ahead', () {
      const year = Duration(days: 365);

      expect(levelInUse(saved, estimate, ahead(year))!.source, isNull);
      expect(levelInUse(null, null, ahead(year), gauge: saved), isNull);
    });
  });

  group('levelInUse with a gauge level', () {
    final gauge = SavedLevel(4860.2, LevelSource.usgs, noon);
    final entered = SavedLevel(4861.7, LevelSource.typed, noon);
    const estimate = (feet: 4863.0, minutes: 5);

    test('prefers an entered level', () {
      final level = levelInUse(entered, estimate, noon, gauge: gauge)!;

      expect(level.source, LevelSource.typed);
    });

    test('comes before GPS, with the age of the reading', () {
      final now = noon.add(const Duration(days: 2));
      final level = levelInUse(null, estimate, now, gauge: gauge)!;

      expect(level.feet, 4860.2);
      expect(level.source, LevelSource.usgs);
      expect(level.age, const Duration(days: 2));
    });

    test('takes over from an entered level that is too old', () {
      final old = SavedLevel(
        4861.7,
        LevelSource.typed,
        noon.subtract(const Duration(days: 8)),
      );

      expect(
        levelInUse(old, estimate, noon, gauge: gauge)!.source,
        LevelSource.usgs,
      );
    });

    test('is good for 7 days from the reading', () {
      const life = Duration(days: 7);
      const second = Duration(seconds: 1);
      LevelInUse? at(Duration age) =>
          levelInUse(null, null, noon.add(age), gauge: gauge);

      expect(at(life - second)!.feet, 4860.2);
      expect(at(life + second), isNull);
    });
  });

  group('SavedLevel', () {
    test('survives a round trip through storage however it was set', () {
      for (final source in LevelSource.values) {
        final saved = SavedLevel(4861.7, source, noon);
        final loaded = SavedLevel.fromJson(saved.toJson())!;

        expect(loaded.feet, 4861.7);
        expect(loaded.source, source);
        expect(loaded.setAt, noon);
      }
    });

    test('reads a level with no source as typed', () {
      final loaded = SavedLevel.fromJson(
        '{"feet":4861.7,"set_at":"2027-06-01T12:00:00.000Z"}',
      )!;

      expect(loaded.feet, 4861.7);
      expect(loaded.source, LevelSource.typed);
      expect(loaded.setAt, noon);
    });
  });

  test('SavedLevel reads an old gauge level as the state\'s', () {
    final loaded = SavedLevel.fromJson(
      '{"feet":4861.7,"source":"gauge","set_at":"2027-06-01T12:00:00.000Z"}',
    )!;

    expect(loaded.feet, 4861.7);
    expect(loaded.source, LevelSource.state);
    expect(loaded.setAt, noon);
  });

  group('SavedLevel with a source it does not know', () {
    test('is no level', () {
      expect(
        SavedLevel.fromJson(
          '{"feet":4861.7,"source":"gps","set_at":"2027-06-01T12:00:00.000Z"}',
        ),
        isNull,
      );
    });
  });

  group('looksOverWater', () {
    const estimate = (feet: 4863.0, minutes: 5);

    test('is true only when the ground is over 15 ft below GPS', () {
      expect(looksOverWater(4847.9, estimate), isTrue);
      expect(looksOverWater(4848, estimate), isFalse);
      expect(looksOverWater(4870, estimate), isFalse);
    });

    test('is false with no GPS level', () {
      expect(looksOverWater(4700, null), isFalse);
    });
  });

  group('parseFeet', () {
    double? parse(String text) => parseFeet(text, 4751.7, 4898.7);

    test('reads a number, with or without a comma', () {
      expect(parse(' 4861.7 '), 4861.7);
      expect(parse('4,861.7'), 4861.7);
    });

    test('accepts both ends of the range and nothing past them', () {
      expect(parse('4751.7'), 4751.7);
      expect(parse('4898.7'), 4898.7);
      expect(parse('4751.6'), isNull);
      expect(parse('4898.8'), isNull);
    });

    test('rejects anything that is not a number', () {
      expect(parse(''), isNull);
      expect(parse('full'), isNull);
      expect(parse('NaN'), isNull);
    });
  });

  group('depthOver', () {
    test('is whole feet, rounded down', () {
      final depth = depthOver(4850, 4861.7);

      expect(depth, isA<DepthFeet>().having((d) => d.feet, 'feet', 11));
    });

    test('is zero feet for less than a foot of water', () {
      final depth = depthOver(4861, 4861.7);

      expect(depth, isA<DepthFeet>().having((d) => d.feet, 'feet', 0));
    });

    test('is dry or very shallow at zero and below', () {
      expect(depthOver(4861.7, 4861.7), isA<DryOrVeryShallow>());
      expect(depthOver(4870, 4861.7), isA<DryOrVeryShallow>());
    });

    test('is no reading off the grid, with or without a level', () {
      expect(depthOver(null, 4861.7), isA<NoReading>());
      expect(depthOver(null, null), isA<NoReading>());
    });

    test('is null without a level', () {
      expect(depthOver(4850, null), isNull);
    });
  });

  group('Fix.nearbyRadiusM', () {
    test('is the GPS accuracy, capped at 30 m', () {
      expect(fixAt(0, 0, accuracyM: 5).nearbyRadiusM, 5);
      expect(fixAt(0, 0, accuracyM: 200).nearbyRadiusM, 30);
      expect(fixAt(0, 0, accuracyM: null).nearbyRadiusM, 30);
    });
  });

  group('detectLevel', () {
    final floor = lakeOf([
      [1600, 1617, 1650],
    ]).floor;

    test('is the floor here and its spread within GPS accuracy', () {
      final level = detectLevel(floor, fixAt(0, 1, accuracyM: 6))!;

      expect(level.feet, closeTo(4861.7, 0.001));
      expect(level.spreadFt, closeTo(5, 0.001));
    });

    test('is null off the grid', () {
      expect(detectLevel(floor, fixAt(0, 5)), isNull);
    });
  });

  group('the level looks too low', () {
    const tenMph = 10 / mphPerMps;
    const twelveMph = 12 / mphPerMps;
    const nineMph = 9 / mphPerMps;

    /// Whether the check reports after one fix a second at each depth.
    bool after(
      List<double?> depthsFt, {
      double? speedMps = twelveMph,
      double? levelFt = 4861,
    }) {
      DateTime? since;
      var time = noon;
      for (final (i, depthFt) in depthsFt.indexed) {
        time = noon.add(Duration(seconds: i));
        since = tooShallowSince(
          since,
          time: time,
          speedMps: speedMps,
          floorFt: depthFt == null ? null : 4861 - depthFt,
          levelFt: levelFt,
        );
      }
      return levelLooksTooLow(since, time);
    }

    test('after 5 s over ground that reads as dry', () {
      expect(after([-3, -3, -3, -3, -3]), isFalse);
      expect(after([-3, -3, -3, -3, -3, -3]), isTrue);
    });

    test('after 5 s over ground under 2 ft', () {
      expect(after(List.filled(6, 1.9)), isTrue);
      expect(after(List.filled(6, 2)), isFalse);
    });

    test('not at 9 mph, at exactly 10 mph, or with no speed', () {
      expect(after(List.filled(20, -3), speedMps: nineMph), isFalse);
      expect(after(List.filled(20, -3), speedMps: tenMph), isFalse);
      expect(after(List.filled(20, -3), speedMps: null), isFalse);
    });

    test('not for a single glitch fix', () {
      expect(after([20, 20, 20, -3, 20, 20, 20, 20, 20]), isFalse);
      expect(after([20, 20, 20, 20, 20, 20, -3]), isFalse);
    });

    test('starts over when the depth recovers partway', () {
      expect(after([-3, -3, -3, 20, -3, -3, -3, -3]), isFalse);
    });

    test('clears when the depth recovers', () {
      expect(after([-3, -3, -3, -3, -3, -3, -3, 20]), isFalse);
    });

    test('clears when the speed drops', () {
      final since = tooShallowSince(
        noon,
        time: noon.add(const Duration(seconds: 9)),
        speedMps: nineMph,
        floorFt: 4870,
        levelFt: 4861,
      );

      expect(since, isNull);
    });

    test('never off the grid', () {
      expect(after(List.filled(20, null)), isFalse);
    });

    test('never without a level', () {
      expect(after(List.filled(20, -3), levelFt: null), isFalse);
    });
  });
}
