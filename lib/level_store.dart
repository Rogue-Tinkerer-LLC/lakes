import 'package:shared_preferences/shared_preferences.dart';

import 'level.dart';

const _key = 'level';

Future<SavedLevel?> loadLevel() async {
  final json = await SharedPreferencesAsync().getString(_key);
  return json == null ? null : SavedLevel.fromJson(json);
}

Future<void> saveLevel(SavedLevel? level) => level == null
    ? SharedPreferencesAsync().remove(_key)
    : SharedPreferencesAsync().setString(_key, level.toJson());
