import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sonar/level.dart';
import 'package:sonar/level_store.dart';

import 'fixtures.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('has no level at first', () async {
    expect(await loadLevel(), isNull);
  });

  test('keeps a level with its source and time', () async {
    await saveLevel(SavedLevel(4861.7, LevelSource.detected, noon));
    final loaded = (await loadLevel())!;

    expect(loaded.feet, 4861.7);
    expect(loaded.source, LevelSource.detected);
    expect(loaded.setAt, noon);
  });

  test('forgets a cleared level', () async {
    await saveLevel(SavedLevel(4861.7, LevelSource.typed, noon));
    await saveLevel(null);

    expect(await loadLevel(), isNull);
  });

  test('keeps a gauge level apart from the one the user set', () async {
    await saveGaugeLevel(SavedLevel(4861.7, LevelSource.usgs, noon));
    expect(await loadLevel(), isNull);

    await saveLevel(SavedLevel(4850, LevelSource.typed, noon));
    final loaded = (await loadGaugeLevel())!;

    expect(loaded.feet, 4861.7);
    expect(loaded.source, LevelSource.usgs);
    expect(loaded.setAt, noon);

    await saveLevel(null);
    expect(await loadGaugeLevel(), isNotNull);
  });

  test('keeps which source gave the gauge level', () async {
    for (final source in [LevelSource.usgs, LevelSource.state]) {
      await saveGaugeLevel(SavedLevel(4861.7, source, noon));
      expect((await loadGaugeLevel())!.source, source);
    }
  });

  test('replaces an older gauge level', () async {
    expect(await loadGaugeLevel(), isNull);
    await saveGaugeLevel(SavedLevel(4861.7, LevelSource.usgs, noon));
    final later = noon.add(const Duration(days: 1));
    await saveGaugeLevel(SavedLevel(4862.1, LevelSource.usgs, later));

    expect((await loadGaugeLevel())!.feet, 4862.1);
    expect((await loadGaugeLevel())!.setAt, later);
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
        for (final key in ['level', 'gauge_level']) {
          final preferences = SharedPreferencesAsync();
          if (stored is String) {
            await preferences.setString(key, stored);
          } else {
            await preferences.setInt(key, stored as int);
          }
        }

        expect(await loadLevel(), isNull);
        expect(await loadGaugeLevel(), isNull);
      });
    }
  });
}
