import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stored only while the screen is always kept on. Absent means off.
const _alwaysKey = 'keep_screen_on';

/// Stored, as false, only once the user turns this off. Absent means on.
const _chargingKey = 'keep_screen_on_while_charging';

Future<bool> loadKeepScreenOn() => _load(_alwaysKey, orElse: false);

Future<void> saveKeepScreenOn(bool on) => on
    ? SharedPreferencesAsync().setBool(_alwaysKey, true)
    : SharedPreferencesAsync().remove(_alwaysKey);

Future<bool> loadKeepScreenOnCharging() => _load(_chargingKey, orElse: true);

Future<void> saveKeepScreenOnCharging(bool on) => on
    ? SharedPreferencesAsync().remove(_chargingKey)
    : SharedPreferencesAsync().setBool(_chargingKey, false);

Future<bool> _load(String key, {required bool orElse}) async {
  // Startup waits for this, so a value it cannot read must not throw. A wrong
  // type throws an Error, not only an Exception.
  try {
    return await SharedPreferencesAsync().getBool(key) ?? orElse;
  } on Object catch (e) {
    debugPrint('Unreadable $key: $e');
    return orElse;
  }
}

/// Whether the screen is to stay on. A null [battery] is one that could not be
/// read, which counts as not plugged in.
bool screenStaysOn({
  required bool always,
  required bool whileCharging,
  required BatteryState? battery,
}) =>
    always ||
    whileCharging &&
        switch (battery) {
          BatteryState.charging ||
          BatteryState.full ||
          BatteryState.connectedNotCharging => true,
          BatteryState.discharging || BatteryState.unknown || null => false,
        };

/// Keeps the screen on by the two settings and the battery, until [dispose].
/// Each change of a setting is stored.
class KeepScreenOn {
  KeepScreenOn({
    required bool always,
    required bool whileCharging,
    required Stream<BatteryState> battery,
    required this.wakelock,
  }) : always = ValueNotifier(always),
       whileCharging = ValueNotifier(whileCharging) {
    this.always.addListener(() {
      unawaited(saveKeepScreenOn(this.always.value));
      unawaited(_apply());
    });
    this.whileCharging.addListener(() {
      unawaited(saveKeepScreenOnCharging(this.whileCharging.value));
      unawaited(_apply());
    });
    _subscription = battery.listen(
      _onBattery,
      onError: (_) => _onBattery(null),
    );
    unawaited(_apply());
  }

  final ValueNotifier<bool> always;
  final ValueNotifier<bool> whileCharging;
  final Future<void> Function({required bool enable}) wakelock;

  late final StreamSubscription<BatteryState> _subscription;
  BatteryState? _battery;

  /// What the wakelock was last set to. Null after a failure, so that the next
  /// change of any kind tries again.
  bool? _on = false;

  void _onBattery(BatteryState? battery) {
    _battery = battery;
    unawaited(_apply());
  }

  Future<void> _apply() async {
    final on = screenStaysOn(
      always: always.value,
      whileCharging: whileCharging.value,
      battery: _battery,
    );
    // Android reports the battery often, mostly with nothing new.
    if (on == _on) return;
    _on = on;
    try {
      await wakelock(enable: on);
    } on Exception catch (e) {
      debugPrint('The wakelock could not be set to $on: $e');
      // Unless a later call has set it since.
      if (_on == on) _on = null;
    }
  }

  void dispose() {
    _subscription.cancel();
    always.dispose();
    whileCharging.dispose();
  }
}
