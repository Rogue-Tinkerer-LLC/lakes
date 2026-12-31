import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'level.dart';

/// Before there were other lakes, Pueblo's levels had these names alone. They
/// keep them, so that an update of the app still finds them.
String _key(String name, String lakeId) =>
    lakeId == 'pueblo' ? name : '$name.$lakeId';

String _levelKey(String lakeId) => _key('level', lakeId);
String _gaugeKey(String lakeId) => _key('gauge_level', lakeId);

/// The level the user set.
Future<SavedLevel?> loadLevel(String lakeId) => _load(_levelKey(lakeId));

Future<void> saveLevel(String lakeId, SavedLevel? level) => level == null
    ? SharedPreferencesAsync().remove(_levelKey(lakeId))
    : _save(_levelKey(lakeId), level);

/// The last level from the lake gauge, with its times by the server's clock.
Future<SavedLevel?> loadGaugeLevel(String lakeId) => _load(_gaugeKey(lakeId));

Future<void> saveGaugeLevel(String lakeId, SavedLevel level) =>
    _save(_gaugeKey(lakeId), level);

Future<SavedLevel?> _load(String key) async {
  // Startup waits for this, so a value it cannot read must not throw. A wrong
  // type throws an Error, not only an Exception.
  try {
    final json = await SharedPreferencesAsync().getString(key);
    return json == null ? null : SavedLevel.fromJson(json);
  } on Object catch (e) {
    debugPrint('Unreadable $key: $e');
    return null;
  }
}

Future<void> _save(String key, SavedLevel level) =>
    SharedPreferencesAsync().setString(key, level.toJson());

const _clockBehindKey = 'clock_behind_ms';

/// How far the phone's clock was behind the server's when it last answered.
Future<Duration> loadClockBehind() async {
  // As with a level, startup must not stop here.
  try {
    final ms = await SharedPreferencesAsync().getInt(_clockBehindKey);
    return Duration(milliseconds: ms ?? 0);
  } on Object catch (e) {
    debugPrint('Unreadable $_clockBehindKey: $e');
    return Duration.zero;
  }
}

Future<void> saveClockBehind(Duration behind) =>
    SharedPreferencesAsync().setInt(_clockBehindKey, behind.inMilliseconds);

const _lastLakeKey = 'last_lake';

/// The id of the lake whose map was opened last.
Future<String?> loadLastLake() async {
  // As with a level, startup must not stop here.
  try {
    return await SharedPreferencesAsync().getString(_lastLakeKey);
  } on Object catch (e) {
    debugPrint('Unreadable $_lastLakeKey: $e');
    return null;
  }
}

Future<void> saveLastLake(String lakeId) =>
    SharedPreferencesAsync().setString(_lastLakeKey, lakeId);
