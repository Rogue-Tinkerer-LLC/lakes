import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'level.dart';

const _key = 'level';
const _gaugeKey = 'gauge_level';

/// The level the user set.
Future<SavedLevel?> loadLevel() => _load(_key);

Future<void> saveLevel(SavedLevel? level) =>
    level == null ? SharedPreferencesAsync().remove(_key) : _save(_key, level);

/// The last level from the lake gauge, dated by the reading.
Future<SavedLevel?> loadGaugeLevel() => _load(_gaugeKey);

Future<void> saveGaugeLevel(SavedLevel level) => _save(_gaugeKey, level);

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
