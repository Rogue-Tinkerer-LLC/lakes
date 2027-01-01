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

class _Offline extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw const SocketException('offline');
}

void main() {
  group('at startup, a stored level', () {
    setUp(() {
      final before = HttpOverrides.current;
      HttpOverrides.global = _Offline();
      addTearDown(() => HttpOverrides.global = before);
    });

    // The range in the bundled lake.json.
    const min = 4751.5;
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
      Future<void> Function()? use,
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
        if (channel.contains(
          RegExp('rotation_sensor|orientation|plus/charging'),
        )) {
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
      await untilLakeOpens(tester);
      await use?.call();
      final screen = tester.widget<DepthScreen>(find.byType(DepthScreen));
      // Close the app and let its retry timer run out.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      return screen;
    }

    for (final (name, last, opened, title) in [
      ('none before it', null, 'pueblo', 'Pueblo Reservoir'),
      (
        'the last one',
        'shadow-mountain',
        'shadow-mountain',
        'Shadow Mountain Lake',
      ),
      ('a last one that is gone', 'atlantis', 'pueblo', 'Pueblo Reservoir'),
    ]) {
      testWidgets('is for the lake that opens after $name', (tester) async {
        final at = DateTime.now();
        await saveLevel('pueblo', SavedLevel(4870, LevelSource.typed, at));
        await saveLevel(
          'shadow-mountain',
          SavedLevel(8366, LevelSource.typed, at),
        );
        if (last != null) await saveLastLake(last);

        final screen = await launch(tester);

        expect(screen.lake.id, opened);
        expect(screen.lake.name, title);
        expect(screen.savedLevel?.feet, opened == 'pueblo' ? 4870 : 8366);
        expect(
          [for (final lake in screen.lakes) lake.name],
          [
            'Blue Mesa Reservoir',
            'Clear Creek Reservoir',
            'Lake Isabel',
            'Navajo Reservoir',
            'Pinewood Reservoir',
            'Pueblo Reservoir',
            'Shadow Mountain Lake',
          ],
        );
        expect(await loadLastLake(), opened);
      });
    }

    testWidgets('is not needed to open any lake from the menu', (tester) async {
      await launch(
        tester,
        use: () async {
          // The alarm for a missing level goes on and on.
          Future<void> settle() async {
            for (var i = 0; i < 5; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
          }

          final screen = find.byType(DepthScreen);
          for (final lake in tester.widget<DepthScreen>(screen).lakes) {
            await tester.tap(find.byTooltip('Open navigation menu'));
            await settle();
            await tester.tap(find.widgetWithText(ListTile, lake.name));
            await settle();

            final waited = Stopwatch()..start();
            while (screen.evaluate().isEmpty ||
                tester.widget<DepthScreen>(screen).lake.id != lake.id) {
              if (waited.elapsed.inSeconds >= 10) fail('No ${lake.name}.');
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 20)),
              );
              await tester.pump();
            }
            expect(
              find.descendant(
                of: find.byType(AppBar),
                matching: find.text(lake.name),
              ),
              findsOneWidget,
            );
          }
        },
      );
    });

    testWidgets("from the gauge is the opened lake's own", (tester) async {
      final at = DateTime.now();
      await saveGaugeLevel('pueblo', SavedLevel(4860, LevelSource.usgs, at));
      await saveGaugeLevel(
        'shadow-mountain',
        SavedLevel(8366, LevelSource.state, at),
      );
      await saveLastLake('shadow-mountain');
      final screen = await launch(tester);

      expect(screen.lake.id, 'shadow-mountain');
      expect(screen.savedGaugeLevel?.feet, 8366);
    });

    testWidgets("must be in the opened lake's own range", (tester) async {
      await saveLastLake('shadow-mountain');
      // Fine for Pueblo.
      await saveLevel(
        'shadow-mountain',
        SavedLevel(4870, LevelSource.typed, DateTime.now()),
      );
      final screen = await launch(tester);

      expect(screen.savedLevel, isNull);
      expect(await loadLevel('shadow-mountain'), isNull);
    });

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
      await tester.pump();

      expect((await loadLevel(screen.lake.id))?.feet, 4870);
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
