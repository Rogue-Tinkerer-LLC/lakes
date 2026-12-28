import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'agreement.dart';
import 'depth_screen.dart';
import 'lake.dart';
import 'level_store.dart';
import 'licenses.dart';
import 'location.dart';
import 'phone_height.dart';
import 'strings.dart' as strings;

const _lakeFolder = 'assets/lakes/pueblo';

Future<void> main() async {
  registerLicenses();
  WidgetsFlutterBinding.ensureInitialized();
  final (lake, savedLevel, phoneHeightFt, agreement) = await (
    loadLake(rootBundle, _lakeFolder),
    loadLevel(),
    loadPhoneHeight(),
    loadAgreement(),
  ).wait;
  runApp(
    MaterialApp(
      title: strings.appName,
      theme: ThemeData(colorScheme: _blackOnWhite),
      darkTheme: ThemeData(colorScheme: _whiteOnBlack),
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

const _blackOnWhite = ColorScheme.light(
  primary: Colors.black,
  surface: Colors.white,
  onSurface: Colors.black,
  onSurfaceVariant: Colors.black,
  outline: Colors.black,
);

const _whiteOnBlack = ColorScheme.dark(
  primary: Colors.white,
  surface: Colors.black,
  onSurface: Colors.white,
  onSurfaceVariant: Colors.white,
  outline: Colors.white,
  // A menu or dialog must stand out from the black behind it.
  surfaceContainerLow: _nearBlack,
  surfaceContainerHigh: _nearBlack,
);

const _nearBlack = Color(0xFF262626);
