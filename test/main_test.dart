import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/agreement.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/level.dart';
import 'package:lakes/level_store.dart';
import 'package:lakes/main.dart' as app;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fixtures.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle(this._files);

  final Map<String, List<int>> _files;

  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(Uint8List.fromList(_files[key]!));
}

class _Offline extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw const SocketException('offline');
}

void main() {
  test('loadLake reads the grid named by lake.json', () async {
    // Not the fixtures' name, so a name written into the loader fails here.
    final json = lakeJson(cols: 2).replaceFirst('floor.gz', 'depths.bin');
    final bundle = _Bundle({
      'somewhere/lake.json': utf8.encode(json),
      'somewhere/depths.bin': gzipGrid([
        [100, 200],
      ]),
    });

    final lake = await app.loadLake(bundle, 'somewhere');

    expect(lake.floor.floorFt(latOf(0), lonOf(1)), closeTo(4720, 0.001));
  });

  group('at startup, a stored level', () {
    setUp(() {
      final before = HttpOverrides.current;
      HttpOverrides.global = _Offline();
      addTearDown(() => HttpOverrides.global = before);
    });

    // The range in the bundled lake.json.
    const min = 4751.4;
    const max = 4898.7;

    setUp(() async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      await saveAgreement(Agreement(termsVersion, termsSha256, DateTime.now()));
    });

    /// Runs the real app, with location off and no network, and returns the
    /// screen it shows.
    Future<DepthScreen> launch(
      WidgetTester tester, {
      double? entered,
      double? gauge,
    }) async {
      final now = DateTime.now();
      if (entered != null) {
        await saveLevel('pueblo', SavedLevel(entered, LevelSource.typed, now));
      }
      if (gauge != null) {
        await saveGaugeLevel(
          'pueblo',
          SavedLevel(gauge, LevelSource.usgs, now),
        );
      }
      addTearDown(LicenseRegistry.reset);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.allMessagesHandler = (channel, handler, message) {
        const codec = StandardMethodCodec();
        if (channel.contains('geolocator')) {
          return Future.value(codec.encodeSuccessEnvelope(false));
        }
        if (channel.contains(RegExp('rotation_sensor|orientation'))) {
          return Future.value(codec.encodeSuccessEnvelope(null));
        }
        if (channel.contains('wakelock')) {
          return Future.value(
            const StandardMessageCodec().encodeMessage([null]),
          );
        }
        return handler?.call(message);
      };
      addTearDown(() => messenger.allMessagesHandler = null);
      await tester.runAsync(app.main);
      await tester.pump();
      final screen = tester.widget<DepthScreen>(find.byType(DepthScreen));
      // Close the app and let its retry timer run out.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      return screen;
    }

    testWidgets('from an earlier version of the app is used', (tester) async {
      final at = DateTime.now().toUtc().toIso8601String();
      final preferences = SharedPreferencesAsync();
      await preferences.setString(
        'level',
        '{"feet":4861.7,"source":"typed","set_at":"$at"}',
      );
      await preferences.setString(
        'gauge_level',
        '{"feet":4860.2,"source":"usgs","set_at":"$at"}',
      );
      final screen = await launch(tester);

      expect(screen.savedLevel?.feet, 4861.7);
      expect(screen.savedGaugeLevel?.feet, 4860.2);
    });

    testWidgets('that changes is stored for the lake shown', (tester) async {
      final screen = await launch(tester);
      final now = DateTime.now();
      screen.onLevelChanged(SavedLevel(4870, LevelSource.typed, now));
      screen.onGaugeLevelChanged(SavedLevel(4871, LevelSource.usgs, now));
      await tester.pump();

      expect((await loadLevel(screen.lake.id))?.feet, 4870);
      expect((await loadGaugeLevel(screen.lake.id))?.feet, 4871);
    });

    testWidgets('entered outside the lake gives way to the gauge', (
      tester,
    ) async {
      final screen = await launch(tester, entered: 9999, gauge: 4860);

      expect(screen.savedLevel, isNull);
      expect(screen.savedGaugeLevel?.feet, 4860);
    });

    testWidgets('from the gauge outside the lake is not used', (tester) async {
      final screen = await launch(tester, gauge: 9999);

      expect(screen.savedGaugeLevel, isNull);
    });

    testWidgets('just past either end is not used', (tester) async {
      final screen = await launch(tester, entered: min - 0.1, gauge: max + 0.1);

      expect(screen.savedLevel, isNull);
      expect(screen.savedGaugeLevel, isNull);
    });

    testWidgets('entered outside the lake is removed from storage', (
      tester,
    ) async {
      await launch(tester, entered: 9999);

      expect(await loadLevel('pueblo'), isNull);
    });

    testWidgets('entered inside the lake stays in storage', (tester) async {
      await launch(tester, entered: 4860);

      expect((await loadLevel('pueblo'))?.feet, 4860);
    });

    testWidgets('from the gauge outside the lake is left in storage', (
      tester,
    ) async {
      final screen = await launch(tester, gauge: 9999);

      expect(screen.savedGaugeLevel, isNull);
      expect((await loadGaugeLevel('pueblo'))?.feet, 9999);
    });

    testWidgets('at either end of the range is kept', (tester) async {
      final screen = await launch(tester, entered: min, gauge: max);

      expect(screen.savedLevel?.feet, min);
      expect(screen.savedGaugeLevel?.feet, max);
    });
  });
}
