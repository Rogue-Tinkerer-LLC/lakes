import 'package:shared_preferences/shared_preferences.dart';

import 'level.dart';

const _key = 'level';
const _gaugeKey = 'gauge_level';

/// The level the user set.
Future<SavedLevel?> loadLevel() => _load(_key);

Future<void> saveLevel(SavedLevel? level) =>
    level == null ? SharedPreferencesAsync().remove(_key) : _save(_key, level);

/// The last level from the state gauge, dated by the reading.
Future<SavedLevel?> loadGaugeLevel() => _load(_gaugeKey);

Future<void> saveGaugeLevel(SavedLevel level) => _save(_gaugeKey, level);

Future<SavedLevel?> _load(String key) async {
  final json = await SharedPreferencesAsync().getString(key);
  return json == null ? null : SavedLevel.fromJson(json);
}

Future<void> _save(String key, SavedLevel level) =>
    SharedPreferencesAsync().setString(key, level.toJson());
