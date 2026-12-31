import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'agreement.dart';
import 'gauge.dart';
import 'keep_screen_on.dart';
import 'lake_assets.dart';
import 'lake_home.dart';
import 'level.dart';
import 'level_store.dart';
import 'licenses.dart';
import 'location.dart';
import 'strings.dart' as strings;
import 'theme.dart';

/// Opens when no other lake has been.
const _firstLakeId = 'pueblo';

Future<void> main() async {
  registerLicenses();
  WidgetsFlutterBinding.ensureInitialized();
  final (lakes, lastLake, agreement, always, whileCharging) = await (
    loadLakes(rootBundle),
    loadLastLake(),
    loadAgreement(),
    loadKeepScreenOn(),
    loadKeepScreenOnCharging(),
  ).wait;
  runApp(
    MaterialApp(
      title: strings.appName,
      theme: lightTheme,
      darkTheme: darkTheme,
      home: TermsGate(
        agreement: agreement,
        start: () => LakeHome(
          lakes: lakes,
          first: lakes.any((lake) => lake.id == lastLake)
              ? lastLake!
              : _firstLakeId,
          openLake: _openLake,
          location: locationUpdates(),
          compass: compassUpdates(),
          fetchGaugeLevels: fetchGaugeLevels,
          keepScreenOn: KeepScreenOn(
            always: always,
            whileCharging: whileCharging,
            battery: Battery().onBatteryStateChanged,
            wakelock: WakelockPlus.toggle,
          ),
        ),
      ),
    ),
  );
}

Future<OpenedLake> _openLake(String id) async {
  final (lake, savedLevel, savedGaugeLevel) = await (
    loadLake(rootBundle, id),
    loadLevel(id),
    loadGaugeLevel(id),
  ).wait;
  // Storage can be damaged, or written by a version with a wider range.
  SavedLevel? inRange(SavedLevel? level) =>
      level != null &&
          level.feet >= lake.minLevelFt &&
          level.feet <= lake.maxLevelFt
      ? level
      : null;
  // The screen never sees it, so it could never expire it.
  if (savedLevel != null && inRange(savedLevel) == null) {
    unawaited(saveLevel(id, null));
  }
  return (
    lake: lake,
    savedLevel: inRange(savedLevel),
    savedGaugeLevel: inRange(savedGaugeLevel),
  );
}
