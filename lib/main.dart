import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'agreement.dart';
import 'depth_screen.dart';
import 'gauge.dart';
import 'lake.dart';
import 'level.dart';
import 'level_store.dart';
import 'licenses.dart';
import 'location.dart';
import 'strings.dart' as strings;
import 'theme.dart';

const _lakeId = 'pueblo';

Future<void> main() async {
  registerLicenses();
  WidgetsFlutterBinding.ensureInitialized();
  final (lake, savedLevel, savedGaugeLevel, agreement) = await (
    loadLake(rootBundle, 'assets/lakes/$_lakeId'),
    loadLevel(_lakeId),
    loadGaugeLevel(_lakeId),
    loadAgreement(),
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
    unawaited(saveLevel(lake.id, null));
  }
  runApp(
    MaterialApp(
      title: strings.appName,
      theme: lightTheme,
      darkTheme: darkTheme,
      home: TermsGate(
        agreement: agreement,
        start: () {
          unawaited(WakelockPlus.enable());
          return DepthScreen(
            lake: lake,
            location: locationUpdates(),
            compass: compassUpdates(),
            savedLevel: inRange(savedLevel),
            onLevelChanged: (level) => saveLevel(lake.id, level),
            savedGaugeLevel: inRange(savedGaugeLevel),
            fetchGaugeLevel: () => fetchGaugeLevel(lake),
            onGaugeLevelChanged: (level) => saveGaugeLevel(lake.id, level),
          );
        },
      ),
    ),
  );
}

/// Unpacking the grid takes long enough to stall the UI, so it runs apart.
Future<Lake> loadLake(AssetBundle bundle, String folder) async {
  final json = await bundle.loadString('$folder/lake.json');
  final grid = await bundle.load('$folder/${Lake.gridFile(json)}');
  final bytes = grid.buffer.asUint8List(grid.offsetInBytes, grid.lengthInBytes);
  return Isolate.run(() => Lake.decode(json, bytes));
}
