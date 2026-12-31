import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'keep_screen_on';

/// Off unless it was turned on.
Future<bool> loadKeepScreenOn() async {
  // Startup waits for this, so a value it cannot read must not throw. A wrong
  // type throws an Error, not only an Exception.
  try {
    return await SharedPreferencesAsync().getBool(_key) ?? false;
  } on Object catch (e) {
    debugPrint('Unreadable $_key: $e');
    return false;
  }
}

Future<void> saveKeepScreenOn(bool on) => on
    ? SharedPreferencesAsync().setBool(_key, true)
    : SharedPreferencesAsync().remove(_key);

/// The setting, starting from the [saved] one. Each change is stored and
/// reaches the [wakelock] at once.
ValueNotifier<bool> keepScreenOnSetting(
  bool saved, {
  required Future<void> Function({required bool enable}) wakelock,
}) {
  if (saved) unawaited(wakelock(enable: true));
  final setting = ValueNotifier(saved);
  setting.addListener(() {
    unawaited(wakelock(enable: setting.value));
    unawaited(saveKeepScreenOn(setting.value));
  });
  return setting;
}
