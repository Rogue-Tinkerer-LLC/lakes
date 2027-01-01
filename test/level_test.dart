import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/level.dart';

import 'fixtures.dart';

Fix fixAt(num row, num col, {double? accuracyM = 1}) =>
    Fix(time: noon, lat: latOf(row), lon: lonOf(col), accuracyM: accuracyM);

const week = Duration(days: 7);

void main() {
  group('levelInUse', () {
    final saved = SavedLevel(4861.7, LevelSource.typed, noon);

    test('prefers the saved level and says how old it is', () {
      final level = levelInUse(
        saved,
        null,
        noon.add(const Duration(days: 2)),
        week,
      )!;

      expect(level.feet, 4861.7);
      expect(level.source, LevelSource.typed);
      expect(level.age, const Duration(days: 2));
    });

    test('uses a saved level for 7 days and no longer', () {
      const second = Duration(seconds: 1);

      expect(levelInUse(saved, null, noon.add(week), week)!.feet, 4861.7);
      expect(levelInUse(saved, null, noon.add(week + second), week), isNull);
    });

    test('is null with neither', () {
      expect(levelInUse(null, null, noon, week), isNull);
    });
  });

  group('a level dated in the future', () {
    const second = Duration(seconds: 1);
    final saved = SavedLevel(4870, LevelSource.typed, noon);
    DateTime ahead(Duration by) => noon.subtract(by);

    test('is fresh up to 7 days ahead and no further', () {
      expect(saved.isFresh(noon.add(week), week), isTrue);
      expect(saved.isFresh(noon.add(week + second), week), isFalse);
      expect(saved.isFresh(ahead(week), week), isTrue);
      expect(saved.isFresh(ahead(week + second), week), isFalse);
    });

    test('is not used when over 7 days ahead', () {
      const year = Duration(days: 365);

      expect(levelInUse(saved, null, ahead(year), week), isNull);
      expect(levelInUse(null, saved, ahead(year), week), isNull);
    });
  });

  group('levelInUse with a gauge level', () {
    final gauge = SavedLevel(4860.2, LevelSource.usgs, noon);
    final entered = SavedLevel(4861.7, LevelSource.typed, noon);

    test('prefers an entered level', () {
      expect(levelInUse(entered, gauge, noon, week)!.source, LevelSource.typed);
    });

    test('says how old the reading is', () {
      final now = noon.add(const Duration(days: 2));
      final level = levelInUse(null, gauge, now, week)!;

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

      expect(levelInUse(old, gauge, noon, week)!.source, LevelSource.usgs);
    });

    test('is good for 7 days from the reading', () {
      const second = Duration(seconds: 1);

      expect(
        levelInUse(null, gauge, noon.add(week - second), week)!.feet,
        4860.2,
      );
      expect(levelInUse(null, gauge, noon.add(week + second), week), isNull);
    });
  });

  group('the end the server gives', () {
    const second = Duration(seconds: 1);
    SavedLevel until(Duration end) =>
        SavedLevel(4860.2, LevelSource.usgs, noon, useUntil: noon.add(end));

    test('holds when it comes before the limit of the lake', () {
      const end = Duration(hours: 5);

      expect(until(end).isFresh(noon.add(end), week), isTrue);
      expect(until(end).isFresh(noon.add(end + second), week), isFalse);
    });

    test('does not stretch the limit of the lake', () {
      final level = until(week * 2);

      expect(level.isFresh(noon.add(week), week), isTrue);
      expect(level.isFresh(noon.add(week + second), week), isFalse);
    });
  });

  group('the end of a level in use', () {
    DateTime endOf(SavedLevel level) =>
        levelInUse(null, level, noon, week)!.until;
    SavedLevel until(Duration end) =>
        SavedLevel(4860.2, LevelSource.usgs, noon, useUntil: noon.add(end));

    test('is the limit of the lake after it was typed', () {
      final typed = SavedLevel(4861.7, LevelSource.typed, noon);

      expect(endOf(typed), noon.add(week));
    });

    test('is that of the server or the limit, whichever is first', () {
      const end = Duration(hours: 5);

      expect(endOf(until(end)), noon.add(end));
      expect(endOf(until(week * 2)), noon.add(week));
    });

    test('moves with a clock that is behind', () {
      const behind = Duration(hours: 2);
      const end = Duration(hours: 5);

      expect(endOf(until(end).byClock(behind)), noon.add(end - behind));
    });
  });

  test('a limit of 24 hours holds for every kind of level', () {
    const day = Duration(hours: 24);
    const second = Duration(seconds: 1);
    for (final source in LevelSource.values) {
      final level = SavedLevel(4861.7, source, noon);

      expect(level.isFresh(noon.add(day), day), isTrue);
      expect(level.isFresh(noon.add(day + second), day), isFalse);
      expect(levelInUse(level, null, noon.add(day), day), isNotNull);
      expect(levelInUse(level, null, noon.add(day + second), day), isNull);
      expect(levelInUse(null, level, noon.add(day), day), isNotNull);
      expect(levelInUse(null, level, noon.add(day + second), day), isNull);
    }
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

    test('keeps until when the server lets it be used', () {
      final until = noon.add(const Duration(hours: 5));
      final loaded = SavedLevel.fromJson(
        SavedLevel(4861.7, LevelSource.usgs, noon, useUntil: until).toJson(),
      )!;

      expect(loaded.useUntil, until);
    });

    test('from version 1.1.0 is good for as long as the lake says', () {
      final loaded = SavedLevel.fromJson(
        '{"feet":4861.7,"source":"usgs","set_at":"2027-06-01T12:00:00.000Z"}',
      )!;

      expect(loaded.useUntil, isNull);
      expect(loaded.isFresh(noon.add(week), week), isTrue);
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

  // "gps" and "detected" were sources once.
  for (final source in ['gps', 'detected', 'sonar']) {
    test('SavedLevel from the source "$source" is no level', () {
      expect(
        SavedLevel.fromJson(
          '{"feet":4861.7,"source":"$source",'
          '"set_at":"2027-06-01T12:00:00.000Z"}',
        ),
        isNull,
      );
    });
  }

  group('parseFeet', () {
    double? parse(String text) => parseFeet(text, 4751.7, 4898.7);

    test('reads a number, with or without a comma', () {
      expect(parse(' 4861.7 '), 4861.7);
      expect(parse('4,861.7'), 4861.7);
    });

    test('rounds down to a tenth', () {
      expect(parse('4861.745'), 4861.7);
      expect(parse('4861.79'), 4861.7);
      expect(parse('4861.6999'), 4861.6);
      expect(parse('4861'), 4861);
      expect(parse('4898.79'), isNull);
      // A tenth has no exact binary form, and must still not lose one.
      for (var tenths = 47517; tenths <= 48987; tenths++) {
        expect(parse('${tenths ~/ 10}.${tenths % 10}'), tenths / 10);
      }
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

  group('parseLevel', () {
    for (final (name, zero, min, max, low, high, number, feet) in [
      ('Clear Creek', 8831.2, 8839.2, 8883.0, '8.0', '51.8', '30.24', 8861.4),
      ('Lake Isabel', 8403.5, 8453.5, 8477.5, '50.0', '74.0', '72.89', 8476.3),
    ]) {
      test('takes both scales at $name', () {
        double? parse(String text) => parseLevel(text, min, max, zero);

        expect(parse(number), feet);
        expect(parse('$feet'), feet);
        for (final (text, end) in [(low, min), (high, max)]) {
          expect(parse(text), end);
          expect(parse('$end'), end);
        }
        for (final text in [
          '${double.parse(low) - 0.1}',
          '${double.parse(high) + 0.1}',
          '1000',
          '${min - 0.1}',
          '${max + 0.1}',
          '-5',
          '',
          'NaN',
          'Infinity',
          '1e300',
        ]) {
          expect(parse(text), isNull, reason: text);
        }
        // Each tenth of the gauge is one of the lake, without float residue.
        for (var i = 0; i <= ((max - min) * 10).round(); i++) {
          final typed = (double.parse(low) + i / 10).toStringAsFixed(1);
          expect(
            parse(typed)!.toStringAsFixed(1),
            (min + i / 10).toStringAsFixed(1),
          );
        }
      });
    }

    group('takes a comma only before each three digits', () {
      double? clearCreek(String text) =>
          parseLevel(text, 8839.2, 8883.0, 8831.2);
      double? isabel(String text) => parseLevel(text, 8453.5, 8477.5, 8403.5);

      test('at Clear Creek', () {
        for (var tenths = 8; tenths <= 51; tenths++) {
          final text = '${tenths ~/ 10},${tenths % 10}';
          expect(clearCreek(text), isNull, reason: text);
        }
        for (final text in ['4.8', '30,24', '1,2,3', '8,86', '8861,4']) {
          expect(clearCreek(text), isNull, reason: text);
        }
        for (final text in ['8,8614', '88,61', '30.2,400', '8,861,4']) {
          expect(clearCreek(text), isNull, reason: text);
        }
        expect(clearCreek('8,861'), 8861);
        expect(clearCreek('8,861.4'), 8861.4);
      });

      test('at Lake Isabel', () {
        for (var tenths = 50; tenths <= 74; tenths++) {
          final text = '${tenths ~/ 10},${tenths % 10}';
          expect(isabel(text), isNull, reason: text);
        }
        expect(isabel('8,476.3'), 8476.3);
      });

      test('at a lake with no zero', () {
        double? pueblo(String text) => parseLevel(text, 4751.7, 4898.7, null);

        expect(pueblo('4,862'), 4862);
        for (final text in ['4,86', '48,62', '4862,']) {
          expect(pueblo(text), isNull, reason: text);
        }
      });
    });

    for (final (name, zero, min, max) in [
      ('Clear Creek', 8831.2, 8839.2, 8883.0),
      ('Lake Isabel', 8403.5, 8453.5, 8477.5),
    ]) {
      test('never rounds a gauge number up at $name', () {
        // Each tenth of the scale, and just under it by ever less.
        final lowest = ((min - zero) * 10).round();
        final highest = ((max - zero) * 10).round();
        for (var tenths = lowest + 1; tenths <= highest; tenths++) {
          final under = tenths - 1;
          for (var nines = 1; nines <= 12; nines++) {
            final text = '${under ~/ 10}.${under % 10}${'9' * nines}';
            expect(
              parseLevel(text, min, max, zero)!.toStringAsFixed(1),
              (zero + under / 10).toStringAsFixed(1),
              reason: text,
            );
          }
        }
        // Past the end is still past it.
        final past = '${highest ~/ 10}.${highest % 10}5';
        expect(parseLevel(past, min, max, zero), isNull);
      });
    }

    test('takes elevations alone at a lake with no zero', () {
      expect(parseLevel('4861.7', 4751.7, 4898.7, null), 4861.7);
      expect(parseLevel('30.24', 4751.7, 4898.7, null), isNull);
    });
  });

  group('depthOver', () {
    test('keeps the foot when the level is just that far over the floor', () {
      // A floor as the grid computes it: 4860.3.
      const floor = 4700.0 + 1603 * 0.1;
      final depth = depthOver(floor, 4861.3);

      expect(depth, isA<DepthFeet>().having((d) => d.feet, 'feet', 1));
    });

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
