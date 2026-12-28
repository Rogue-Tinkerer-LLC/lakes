import 'package:flutter_test/flutter_test.dart';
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
}
