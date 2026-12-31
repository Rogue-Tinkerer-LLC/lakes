import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/level.dart';
import 'package:lakes/level_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fixtures.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('has no level at first', () async {
    expect(await loadLevel('pueblo'), isNull);
  });

  test('keeps a level with its source and time', () async {
    await saveLevel('pueblo', SavedLevel(4861.7, LevelSource.typed, noon));
    final loaded = (await loadLevel('pueblo'))!;

    expect(loaded.feet, 4861.7);
    expect(loaded.source, LevelSource.typed);
    expect(loaded.setAt, noon);
  });

  test('forgets a cleared level', () async {
    await saveLevel('pueblo', SavedLevel(4861.7, LevelSource.typed, noon));
    await saveLevel('pueblo', null);

    expect(await loadLevel('pueblo'), isNull);
  });

  test('keeps a gauge level apart from the one the user set', () async {
    await saveGaugeLevel('pueblo', SavedLevel(4861.7, LevelSource.usgs, noon));
    expect(await loadLevel('pueblo'), isNull);

    await saveLevel('pueblo', SavedLevel(4850, LevelSource.typed, noon));
    final loaded = (await loadGaugeLevel('pueblo'))!;

    expect(loaded.feet, 4861.7);
    expect(loaded.source, LevelSource.usgs);
    expect(loaded.setAt, noon);

    await saveLevel('pueblo', null);
    expect(await loadGaugeLevel('pueblo'), isNotNull);
  });

  test('keeps which source gave the gauge level', () async {
    for (final source in [LevelSource.usgs, LevelSource.state]) {
      await saveGaugeLevel('pueblo', SavedLevel(4861.7, source, noon));
      expect((await loadGaugeLevel('pueblo'))!.source, source);
    }
  });

  test('replaces an older gauge level', () async {
    expect(await loadGaugeLevel('pueblo'), isNull);
    await saveGaugeLevel('pueblo', SavedLevel(4861.7, LevelSource.usgs, noon));
    final later = noon.add(const Duration(days: 1));
    await saveGaugeLevel('pueblo', SavedLevel(4862.1, LevelSource.usgs, later));

    expect((await loadGaugeLevel('pueblo'))!.feet, 4862.1);
    expect((await loadGaugeLevel('pueblo'))!.setAt, later);
  });

  group('a level from before there were other lakes', () {
    const typed =
        '{"feet":4861.7,"source":"typed","set_at":"2027-06-01T12:00:00.000Z"}';
    const gauge =
        '{"feet":4860.2,"source":"usgs","set_at":"2027-06-01T12:00:00.000Z"}';

    setUp(() async {
      await SharedPreferencesAsync().setString('level', typed);
      await SharedPreferencesAsync().setString('gauge_level', gauge);
    });

    test("is Pueblo's", () async {
      expect((await loadLevel('pueblo'))!.toJson(), typed);
      expect((await loadGaugeLevel('pueblo'))!.toJson(), gauge);
    });

    test("is not another lake's", () async {
      expect(await loadLevel('shadow-mountain'), isNull);
      expect(await loadGaugeLevel('shadow-mountain'), isNull);
    });

    test('stays removed', () async {
      await saveLevel('pueblo', null);

      expect(await loadLevel('pueblo'), isNull);
      expect(await loadGaugeLevel('pueblo'), isNotNull);
    });

    test('gives way to a new one', () async {
      await saveLevel('pueblo', SavedLevel(4870, LevelSource.typed, noon));
      await saveGaugeLevel('pueblo', SavedLevel(4871, LevelSource.usgs, noon));

      expect((await loadLevel('pueblo'))!.feet, 4870);
      expect((await loadGaugeLevel('pueblo'))!.feet, 4871);
    });
  });

  test('keeps each lake its own levels', () async {
    const lakes = ['pueblo', 'shadow-mountain', 'another'];
    for (final (i, lake) in lakes.indexed) {
      await saveLevel(lake, SavedLevel(100.0 + i, LevelSource.typed, noon));
      await saveGaugeLevel(
        lake,
        SavedLevel(200.0 + i, LevelSource.state, noon),
      );
    }

    for (final (i, lake) in lakes.indexed) {
      expect((await loadLevel(lake))!.feet, 100 + i);
      expect((await loadGaugeLevel(lake))!.feet, 200 + i);
    }

    await saveLevel('shadow-mountain', null);
    expect(await loadLevel('shadow-mountain'), isNull);
    expect((await loadLevel('pueblo'))!.feet, 100);
    expect((await loadLevel('another'))!.feet, 102);
    expect((await loadGaugeLevel('shadow-mountain'))!.feet, 201);
  });

  group('an unreadable saved level', () {
    const at = '"set_at":"2027-06-01T12:00:00.000Z"';
    for (final (name, stored) in <(String, Object)>[
      ('has no time', '{"feet":4860}'),
      ('has no height', '{"source":"usgs",$at}'),
      ('has text for a height', '{"feet":"4860",$at}'),
      ('has a number for a time', '{"feet":4860,"set_at":5}'),
      ('has a time that is not one', '{"feet":4860,"set_at":"noon"}'),
      ('is not an object', '[4860]'),
      ('is not JSON', 'garbage'),
      ('is not a string', 4860),
    ]) {
      test('is no level when it $name', () async {
        for (final key in [
          'level',
          'gauge_level',
          'level.shadow-mountain',
          'gauge_level.shadow-mountain',
        ]) {
          final preferences = SharedPreferencesAsync();
          if (stored is String) {
            await preferences.setString(key, stored);
          } else {
            await preferences.setInt(key, stored as int);
          }
        }

        for (final lake in ['pueblo', 'shadow-mountain']) {
          expect(await loadLevel(lake), isNull);
          expect(await loadGaugeLevel(lake), isNull);
        }
      });
    }
  });

  group('how far the clock is behind', () {
    test('is nothing at first', () async {
      expect(await loadClockBehind(), Duration.zero);
    });

    test('is what was saved last', () async {
      await saveClockBehind(const Duration(days: 3));
      await saveClockBehind(const Duration(hours: 40));

      expect(await loadClockBehind(), const Duration(hours: 40));
    });

    test('is nothing when it is not a number', () async {
      await SharedPreferencesAsync().setString('clock_behind_ms', 'far');

      expect(await loadClockBehind(), Duration.zero);
    });
  });

  group('the last lake', () {
    test('is none at first', () async {
      expect(await loadLastLake(), isNull);
    });

    test('is the one saved last', () async {
      await saveLastLake('pueblo');
      await saveLastLake('shadow-mountain');

      expect(await loadLastLake(), 'shadow-mountain');
    });

    test('is none when it is not a string', () async {
      await saveLastLake('pueblo');
      await SharedPreferencesAsync().setInt('last_lake', 5);

      expect(await loadLastLake(), isNull);
    });
  });
}
