import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'agreement.dart';
import 'depth_screen.dart';
import 'gauge.dart';
import 'lake.dart';
import 'level_store.dart';
import 'licenses.dart';
import 'location.dart';
import 'phone_height.dart';
import 'strings.dart' as strings;
import 'theme.dart';

const _lakeFolder = 'assets/lakes/pueblo';

Future<void> main() async {
  registerLicenses();
  WidgetsFlutterBinding.ensureInitialized();
  final (lake, savedLevel, savedGaugeLevel, phoneHeightFt, agreement) = await (
    loadLake(rootBundle, _lakeFolder),
    loadLevel(),
    loadGaugeLevel(),
    loadPhoneHeight(),
    loadAgreement(),
  ).wait;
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
            savedLevel: savedLevel,
            onLevelChanged: saveLevel,
            savedGaugeLevel: savedGaugeLevel,
            fetchGaugeLevel: () => fetchGaugeLevel(lake),
            onGaugeLevelChanged: saveGaugeLevel,
            phoneHeightFt: phoneHeightFt,
            onPhoneHeightChanged: savePhoneHeight,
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
