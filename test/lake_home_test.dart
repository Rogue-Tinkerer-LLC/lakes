import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lakes/about_page.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/gauge.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/lake_home.dart';
import 'package:lakes/level.dart';
import 'package:lakes/level_store.dart';
import 'package:lakes/location.dart';
import 'package:lakes/map_painter.dart';
import 'package:lakes/map_readout.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:lakes/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fixtures.dart';

/// One row of three cells with a floor at 4840 ft, a degree of latitude north
/// of the last lake for each [place].
String _json(String id, String name, int place, {int hours = 168}) {
  final lake = jsonDecode(
    lakeJson(id: id, name: name, cols: 3, maxLevelAgeHours: hours),
  ) as Map<String, Object?>;
  final fit = (lake['grid'] as Map)['from_wgs84'] as Map;
  fit['lat0'] = north + place;
  return jsonEncode(lake);
}

/// A phone whose location is off until it is switched [on].
class _FakeGeolocator extends GeolocatorPlatform {
  bool on = false;
  LocationPermission permission = LocationPermission.whileInUse;
  int checks = 0;

  @override
  Future<bool> isLocationServiceEnabled() async {
    checks++;
    return on;
  }

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async => permission;
}

void main() {
  setUpAll(loadInter);

  final files = {
    'fern': _json('fern', 'Fern Lake', 0),
    'moss': _json('moss', 'Moss Lake', 1, hours: 24),
    'reed': _json('reed', 'Reed Lake', 2, hours: 3),
  };
  final lakes = [for (final json in files.values) LakeInfo.decode(json)];

  late StreamController<LocationUpdate> location;
  late StreamController<double> compass;

  /// Every load, in order.
  late List<String> loads;
  late Map<String, Completer<void>> held;
  late List<Lake> opened;
  late DateTime now;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    // As the real one is: with a single listener.
    location = StreamController();
    compass = StreamController.broadcast();
    loads = [];
    held = {};
    opened = [];
    now = noon;
  });

  Future<OpenedLake> open(String id) async {
    loads.add(id);
    final levels = await (loadLevel(id), loadGaugeLevel(id)).wait;
    await held[id]?.future;
    final lake = Lake.decode(
      files[id]!,
      gzipGrid([
        [1400, 1400, 1400],
      ]),
    );
    opened.add(lake);
    return (lake: lake, savedLevel: levels.$1, savedGaugeLevel: levels.$2);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    String first = 'fern',
    Stream<LocationUpdate>? updates,
    Future<GaugeAnswers?> Function(List<LakeInfo> lakes)? fetch,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // An alarm that goes on and on would never settle.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: darkTheme,
        home: LakeHome(
          keepScreenOn: screenLeftAlone(),
          lakes: lakes,
          first: first,
          openLake: open,
          location: updates ?? location.stream,
          compass: compass.stream,
          // On its way for good, unless the test is about it.
          fetchGaugeLevels: fetch ?? (_) => Completer<Never>().future,
          now: () => now,
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await settle(tester);
  }

  Future<void> pick(WidgetTester tester, String name) async {
    await openMenu(tester);
    await tester.tap(find.widgetWithText(ListTile, name));
    await settle(tester);
  }

  /// Puts the phone on one of the lakes, or [aside] of it.
  Future<void> phoneOn(
    WidgetTester tester,
    int place, {
    double aside = 0,
    double accuracyM = 5,
    Duration after = Duration.zero,
  }) async {
    location.add(
      GotFix(
        Fix(
          time: noon.add(after),
          lat: north + place,
          lon: lonOf(1 + aside),
          accuracyM: accuracyM,
        ),
      ),
    );
    await settle(tester);
  }

  void go(WidgetTester tester, List<AppLifecycleState> states) {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void leave(WidgetTester tester) => go(tester, [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]);

  void comeBack(WidgetTester tester) => go(tester, [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]);

  void expectOpen(WidgetTester tester, String name) {
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text(name)),
      findsOneWidget,
    );
    expect(
      tester.widget<DepthScreen>(find.byType(DepthScreen)).lake.name,
      name,
    );
  }

  SavedLevel level(double feet, [LevelSource source = LevelSource.typed]) =>
      SavedLevel(feet, source, noon);

  group('the menu', () {
    testWidgets('marks the open map with a check', (tester) async {
      final semantics = tester.ensureSemantics();
      await show(tester);
      await openMenu(tester);

      expect(find.text('Maps'), findsOneWidget);
      for (final (name, isOpen) in [
        ('Fern Lake', true),
        ('Moss Lake', false),
        ('Reed Lake', false),
      ]) {
        final tile = find.widgetWithText(ListTile, name);
        expect(
          find.descendant(of: tile, matching: find.byIcon(Icons.check)),
          isOpen ? findsOneWidget : findsNothing,
        );
        expect(tester.getSemantics(tile), isSemantics(isSelected: isOpen));
      }
      semantics.dispose();
    });

    testWidgets('closes and opens the map that is picked', (tester) async {
      await show(tester);
      await pick(tester, 'Moss Lake');

      expect(find.byType(Drawer), findsNothing);
      expectOpen(tester, 'Moss Lake');
      await openMenu(tester);
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Moss Lake'),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
    });

    testWidgets('only closes for the map that is open', (tester) async {
      await show(tester);
      final before = tester.state(find.byType(DepthScreen));
      await pick(tester, 'Fern Lake');

      expect(find.byType(Drawer), findsNothing);
      expect(tester.state(find.byType(DepthScreen)), same(before));
      expect(loads, ['fern']);
    });
  });

  testWidgets('every lake that opens is remembered', (tester) async {
    await show(tester);
    expect(await loadLastLake(), 'fern');
    await phoneOn(tester, 0, aside: 50);
    await pick(tester, 'Moss Lake');
    expect(await loadLastLake(), 'moss');
    await phoneOn(tester, 2);
    expect(await loadLastLake(), 'reed');
  });

  group('arriving on a lake', () {
    testWidgets('opens it, on a launch too', (tester) async {
      await show(tester);
      await phoneOn(tester, 1);

      expectOpen(tester, 'Moss Lake');
      expect(loads, ['fern', 'moss']);
    });

    testWidgets('opens it before the first lake has loaded', (tester) async {
      held['fern'] = Completer();
      await show(tester);
      expect(find.byType(DepthScreen), findsNothing);
      await phoneOn(tester, 1);
      expectOpen(tester, 'Moss Lake');

      held['fern']!.complete();
      await settle(tester);
      expectOpen(tester, 'Moss Lake');
      expect(await loadLastLake(), 'moss');
    });

    testWidgets('does not fight a map that is picked later', (tester) async {
      await show(tester);
      await phoneOn(tester, 1);
      await pick(tester, 'Reed Lake');
      for (final aside in [0.0, 0.4, -0.4]) {
        await phoneOn(tester, 1, aside: aside);
        expectOpen(tester, 'Reed Lake');
      }
      location.add(const NoFix(NoFixReason.waiting));
      await phoneOn(tester, 1);
      expectOpen(tester, 'Reed Lake');
      expect(loads, ['fern', 'moss', 'reed']);

      // It left, and came back.
      await phoneOn(tester, 1, aside: 50);
      expectOpen(tester, 'Reed Lake');
      await phoneOn(tester, 1);
      expectOpen(tester, 'Moss Lake');
    });

    testWidgets('does not undo a pick made before the first position', (
      tester,
    ) async {
      await show(tester);
      location.add(const NoFix(NoFixReason.waiting));
      await pick(tester, 'Moss Lake');
      await phoneOn(tester, 0);
      expectOpen(tester, 'Moss Lake');
      await phoneOn(tester, 0);
      expectOpen(tester, 'Moss Lake');
      expect(await loadLastLake(), 'moss');

      await phoneOn(tester, 2);
      expectOpen(tester, 'Reed Lake');
    });

    testWidgets('takes no notice of a delayed position', (tester) async {
      await show(tester);
      await phoneOn(tester, 0, after: const Duration(seconds: 10));
      await pick(tester, 'Moss Lake');
      // From before it came to the lake.
      await phoneOn(tester, 0, aside: 50, after: const Duration(seconds: 5));
      await phoneOn(tester, 0, after: const Duration(seconds: 11));
      expectOpen(tester, 'Moss Lake');
    });

    testWidgets('goes on after the clock is set back', (tester) async {
      await show(tester);
      await phoneOn(tester, 0);
      now = noon.subtract(const Duration(hours: 1));
      await phoneOn(tester, 1, after: const Duration(hours: -1));
      expectOpen(tester, 'Moss Lake');
    });

    testWidgets('takes 100 m past the edge to have left', (tester) async {
      await show(tester);
      // The cells are 5 m wide, and the edge is 1.5 of them from the middle.
      await phoneOn(tester, 0, aside: 1.4);
      await pick(tester, 'Moss Lake');
      for (final past in [0.1, 19.9]) {
        await phoneOn(tester, 0, aside: 1.5 + past);
        await phoneOn(tester, 0, aside: 1.4);
        expectOpen(tester, 'Moss Lake');
      }

      await phoneOn(tester, 0, aside: 1.5 + 20.1);
      // Back within the 100 m is not yet back on the lake.
      await phoneOn(tester, 0, aside: 1.5 + 19.9);
      expectOpen(tester, 'Moss Lake');
      await phoneOn(tester, 0, aside: 1.4);
      expectOpen(tester, 'Fern Lake');
    });

    testWidgets('does nothing to the lake that is open', (tester) async {
      await show(tester);
      final before = tester.state(find.byType(DepthScreen));
      await phoneOn(tester, 0);

      expect(tester.state(find.byType(DepthScreen)), same(before));
      expect(loads, ['fern']);
    });

    testWidgets('leaves the map alone on no lake', (tester) async {
      await show(tester, first: 'moss');
      await phoneOn(tester, 0, aside: 50);
      await pick(tester, 'Reed Lake');
      await phoneOn(tester, 0, aside: 60);

      expectOpen(tester, 'Reed Lake');
    });

    testWidgets('takes a good position', (tester) async {
      await show(tester);
      await phoneOn(tester, 1, accuracyM: worstAccuracyM + 1);
      expectOpen(tester, 'Fern Lake');
      await phoneOn(tester, 1, accuracyM: worstAccuracyM);
      expectOpen(tester, 'Moss Lake');
    });

    testWidgets('works with the menu open', (tester) async {
      await show(tester);
      await openMenu(tester);
      await phoneOn(tester, 1);

      expect(tester.takeException(), isNull);
      expect(find.byType(Drawer), findsNothing);
      expectOpen(tester, 'Moss Lake');
    });

    testWidgets('works with the level panel and its field in use', (
      tester,
    ) async {
      await show(tester);
      await tester.tap(find.byIcon(Icons.anchor));
      await settle(tester);
      await tester.enterText(find.byType(TextField), '4861');
      await phoneOn(tester, 1);
      await tester.pump(typingPause);

      expect(tester.takeException(), isNull);
      expectOpen(tester, 'Moss Lake');
      expect(await loadLevel('fern'), isNull);
      expect(await loadLevel('moss'), isNull);
    });

    testWidgets('works under another page', (tester) async {
      PackageInfo.setMockInitialValues(
        appName: '',
        packageName: '',
        version: '1',
        buildNumber: '1',
        buildSignature: '',
      );
      await show(tester);
      await pick(tester, strings.aboutTitle);
      expect(find.byType(AboutPage), findsOneWidget);
      await phoneOn(tester, 1);
      expect(find.byType(AboutPage), findsOneWidget);

      await tester.pageBack();
      await settle(tester);
      expect(tester.takeException(), isNull);
      expectOpen(tester, 'Moss Lake');
    });
  });

  group('a switch', () {
    testWidgets("shows the new lake's level and never the old one's", (
      tester,
    ) async {
      await saveLevel('fern', level(4861));
      await saveGaugeLevel('fern', level(4862, LevelSource.usgs));
      await saveLevel('moss', level(4871));
      await show(tester);
      await phoneOn(tester, 0);
      Finder readout(String text) => find.descendant(
        of: find.byType(MapReadout),
        matching: find.text(text),
      );
      expect(readout('21 ft'), findsOneWidget);
      Future<void> expectLevel(String text) async {
        await tester.tap(find.byIcon(Icons.anchor));
        await settle(tester);
        expect(find.widgetWithText(TextField, text), findsOneWidget);
      }

      await expectLevel('4861.0');

      held['moss'] = Completer();
      await openMenu(tester);
      await tester.tap(find.widgetWithText(ListTile, 'Moss Lake'));
      void expectNothingOfFern() {
        for (final gone in ['Fern Lake', '4861.0', '4862.0', '21 ft']) {
          expect(find.text(gone, skipOffstage: false), findsNothing);
        }
      }

      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expectNothingOfFern();
        expect(find.text('Moss Lake'), findsOneWidget);
      }
      held['moss']!.complete();
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expectNothingOfFern();
      }
      expectOpen(tester, 'Moss Lake');
      await expectLevel('4871.0');
    });

    testWidgets('leaves no level where the new lake has none', (tester) async {
      await saveLevel('fern', level(4861));
      await show(tester);
      await pick(tester, 'Moss Lake');

      final screen = tester.widget<DepthScreen>(find.byType(DepthScreen));
      expect(screen.savedLevel, isNull);
      expect(screen.savedGaugeLevel, isNull);
      // And takes none away from the old one.
      expect((await loadLevel('fern'))?.feet, 4861);
    });

    testWidgets('files a level under the lake it was entered for', (
      tester,
    ) async {
      await show(tester);
      await pick(tester, 'Moss Lake');
      await tester.tap(find.byIcon(Icons.anchor));
      await settle(tester);
      await tester.enterText(find.byType(TextField), '4855');
      await tester.pump(typingPause);

      expect((await loadLevel('moss'))?.feet, 4855);
      expect(await loadLevel('fern'), isNull);
    });

    testWidgets('there and back keeps the lake that was wanted last', (
      tester,
    ) async {
      await show(tester);
      await phoneOn(tester, 0, aside: 50);
      held['moss'] = Completer();
      await pick(tester, 'Moss Lake');
      await phoneOn(tester, 0);
      expectOpen(tester, 'Fern Lake');
      held['moss']!.complete();
      await settle(tester);

      expectOpen(tester, 'Fern Lake');
      expect(await loadLastLake(), 'fern');
    });

    testWidgets('gives the new lake the position and the compass', (
      tester,
    ) async {
      await show(tester);
      await phoneOn(tester, 0);
      compass.add(45);
      await pick(tester, 'Moss Lake');
      expect(find.text(strings.waitingForGps), findsOneWidget);

      compass.add(90);
      await phoneOn(tester, 0);
      expect(find.text(strings.noReading), findsOneWidget);
      expect(compass.hasListener, isTrue);
    });

    testWidgets('says at once why there is no position', (tester) async {
      await show(tester);
      location.add(const NoFix(NoFixReason.locationOff));
      await settle(tester);
      expect(find.text(strings.locationOff), findsOneWidget);
      // No more updates come.
      await pick(tester, 'Moss Lake');

      expectOpen(tester, 'Moss Lake');
      expect(find.text(strings.locationOff), findsOneWidget);
    });

    group('shows the new map', () {
      setUp(() async {
        await saveLevel('fern', level(4861));
        await saveLevel('moss', level(4861));
        await saveLevel('reed', level(4861));
      });

      final map = find.byKey(const ValueKey('scale bar'));

      testWidgets('at once when no position has come', (tester) async {
        await show(tester);
        location.add(const NoFix(NoFixReason.waiting));
        await settle(tester);
        expect(map, findsNothing);
        await tester.pump(firstFixWait);
        await tester.pump();
        expect(map, findsOneWidget);

        for (final name in ['Moss Lake', 'Fern Lake']) {
          await pick(tester, name);
          expectOpen(tester, name);
          expect(map, findsOneWidget);
        }
      });

      testWidgets('at once when the positions have stopped', (tester) async {
        await show(tester);
        await phoneOn(tester, 0);
        now = noon.add(maxFixAge + const Duration(seconds: 1));
        await pick(tester, 'Moss Lake');

        expect(map, findsOneWidget);
      });

      // Or the whole lake would flash before the boat.
      testWidgets('with the next position while they come', (tester) async {
        await show(tester);
        await phoneOn(tester, 0);
        await pick(tester, 'Moss Lake');
        expect(map, findsNothing);
        await phoneOn(tester, 0);
        expect(map, findsOneWidget);

        // By arriving, too.
        await phoneOn(tester, 2);
        expectOpen(tester, 'Reed Lake');
        expect(map, findsNothing);
        await phoneOn(tester, 2);
        expect(map, findsOneWidget);
      });
    });

    testWidgets('ends the painter of the old lake', (tester) async {
      await saveLevel('fern', level(4861));
      await show(tester);
      await phoneOn(tester, 0);
      final painter = MapPainter.of(opened.first.floor);
      await pick(tester, 'Moss Lake');

      expect(MapPainter.of(opened.first.floor), isNot(same(painter)));
      MapPainter.release(opened.first.floor);
    });
  });

  group('the gauges', () {
    late List<Completer<http.Response>> requests;
    setUp(() => requests = []);

    Future<void> start(WidgetTester tester, {String first = 'fern'}) => show(
      tester,
      first: first,
      fetch: (lakes) => fetchGaugeLevels(
        lakes,
        now: () => now,
        newClient: () => MockClient((request) {
          requests.add(Completer());
          return requests.last.future;
        }),
      ),
    );

    Future<void> answer(WidgetTester tester, Map<String, Object?> lakes) async {
      requests.last.complete(http.Response(gaugeBody(lakes), 200));
      await settle(tester);
    }

    Future<void> fail(WidgetTester tester) async {
      requests.last.complete(http.Response('', 503));
      await settle(tester);
    }

    /// Without leaving the screen for long enough to hide the app.
    Future<void> glance(WidgetTester tester) async {
      go(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await settle(tester);
    }

    Finder readout(String text) =>
        find.descendant(of: find.byType(MapReadout), matching: find.text(text));

    final fern = gaugeLevel(4861);
    final moss = gaugeLevel(4866, source: 'state');

    testWidgets('are all asked at once, and each lake gets its own', (
      tester,
    ) async {
      await start(tester);
      await phoneOn(tester, 0);
      await answer(tester, {'fern': fern, 'moss': moss});
      expect(readout('21 ft'), findsOneWidget);

      await phoneOn(tester, 1);
      expectOpen(tester, 'Moss Lake');
      // The new map waits for a position of its own.
      await phoneOn(tester, 1);
      expect(readout('26 ft'), findsOneWidget);
      expect(requests, hasLength(1));
    });

    testWidgets('have every level saved, for a lake with no signal', (
      tester,
    ) async {
      await start(tester);
      await answer(tester, {'fern': fern, 'moss': moss});

      final saved = (await loadGaugeLevel('moss'))!;
      expect(saved.feet, 4866);
      expect(saved.source, LevelSource.state);
      expect(saved.setAt, noon.subtract(const Duration(minutes: 20)));
      expect(saved.useUntil, noon.add(const Duration(days: 6)));
      expect((await loadGaugeLevel('fern'))?.feet, 4861);
      expect(await loadGaugeLevel('reed'), isNull);

      // The next run has no signal.
      await tester.pumpWidget(const SizedBox());
      location = StreamController();
      now = noon.add(const Duration(hours: 3));
      await start(tester, first: 'moss');
      await fail(tester);
      await phoneOn(tester, 1, after: const Duration(hours: 3));
      expect(readout('26 ft'), findsOneWidget);
    });

    Finder appliedUntil() =>
        find.textContaining('Applied until', skipOffstage: false);

    for (final (id, place, hours) in [('fern', 0, 168), ('reed', 2, 3)]) {
      group('with a level in use for $hours hours,', () {
        /// Takes a level, then is due to ask again.
        Future<void> useLevel(WidgetTester tester) async {
          await start(tester, first: id);
          await phoneOn(tester, place);
          await answer(tester, {id: fern, 'moss': moss});
          expect(readout('21 ft'), findsOneWidget);
          expect(find.byType(TextField), findsNothing);
          await tester.tap(find.byIcon(Icons.anchor));
          await settle(tester);
          expect(appliedUntil(), findsOneWidget);
          await tester.tap(find.byIcon(Icons.anchor));
          await settle(tester);
          expect(find.byType(TextField), findsNothing);

          now = noon.add(const Duration(minutes: 15));
          await glance(tester);
          expect(requests, hasLength(2));
          await phoneOn(tester, place, after: const Duration(minutes: 15));
          expect(readout('21 ft'), findsOneWidget);
        }

        for (final (name, lake) in [
          ('READINGS_NOT_TRUSTED', gaugeError('READINGS_NOT_TRUSTED')),
          // Also after the gauge took it back, once it is down.
          ('UPSTREAM_UNAVAILABLE', gaugeError('UPSTREAM_UNAVAILABLE')),
          // Either can hide that the gauge took it back.
          ('INTERNAL_ERROR', gaugeError('INTERNAL_ERROR')),
          ('no error', {'refresh_after': '2027-06-01T12:16:00Z'}),
          ('an error it does not know', gaugeError('NEW')),
          ('a level out of range', gaugeLevel(9999)),
          ('a source it does not know', gaugeLevel(4850, source: 'sonar')),
        ]) {
          testWidgets('drop it for no usable level and $name', (tester) async {
            await useLevel(tester);
            await answer(tester, {id: lake});

            expect(readout('21 ft'), findsNothing);
            expect(appliedUntil(), findsNothing);
            expect(await loadGaugeLevel(id), isNull);
            // As when a level ends.
            expect(find.byTooltip(strings.levelNeeded), findsOneWidget);
            expect(find.byType(TextField), findsOneWidget);
            expect((await loadGaugeLevel('moss'))?.feet, 4866);

            // There and back, and then a good one.
            await pick(tester, 'Moss Lake');
            await pick(tester, lakes.firstWhere((lake) => lake.id == id).name);
            await phoneOn(tester, place, after: const Duration(minutes: 15));
            expect(readout('21 ft'), findsNothing);
            now = noon.add(const Duration(hours: 2));
            await glance(tester);
            await answer(tester, {id: gaugeLevel(4862)});
            await phoneOn(tester, place, after: const Duration(hours: 2));
            expect(readout('22 ft'), findsOneWidget);
            expect(appliedUntil(), findsOneWidget);
            expect((await loadGaugeLevel(id))?.feet, 4862);
          });
        }

        testWidgets('take the one beside an error', (tester) async {
          await useLevel(tester);
          await answer(tester, {
            id: {...gaugeLevel(4862), ...gaugeError('READINGS_NOT_TRUSTED')},
          });

          expect(readout('22 ft'), findsOneWidget);
          expect((await loadGaugeLevel(id))?.feet, 4862);
        });

        for (final (name, respond) in [
          ('no connection', () => throw http.ClientException('offline')),
          ('a server error', () => http.Response('', 503)),
          ('an answer with no time', () => http.Response('{"lakes":{}}', 200)),
          (
            'an answer without the lake',
            () => http.Response(
              gaugeBody({'moss': gaugeError('UPSTREAM_UNAVAILABLE')}),
              200,
            ),
          ),
        ]) {
          testWidgets('keep it through $name', (tester) async {
            await useLevel(tester);
            requests.last.complete(Future.sync(respond));
            await settle(tester);

            expect(readout('21 ft'), findsOneWidget);
            expect(find.byType(TextField), findsNothing);
            expect((await loadGaugeLevel(id))?.feet, 4861);
          });
        }
      });
    }

    testWidgets("drop another lake's level and leave the open one's", (
      tester,
    ) async {
      await start(tester);
      await phoneOn(tester, 0);
      await answer(tester, {'fern': fern, 'moss': moss});
      now = noon.add(const Duration(minutes: 15));
      await glance(tester);
      await phoneOn(tester, 0, after: const Duration(minutes: 15));
      await answer(tester, {
        'fern': fern,
        'moss': gaugeError('READINGS_NOT_TRUSTED'),
      });

      expect(readout('21 ft'), findsOneWidget);
      expect((await loadGaugeLevel('fern'))?.feet, 4861);
      expect(await loadGaugeLevel('moss'), isNull);
      await pick(tester, 'Moss Lake');
      await phoneOn(tester, 0);
      expect(appliedUntil(), findsNothing);
      expect(find.byTooltip(strings.levelNeeded), findsOneWidget);
    });

    testWidgets('drop the level of a lake whose map was still loading', (
      tester,
    ) async {
      await saveGaugeLevel('moss', level(4866, LevelSource.state));
      await start(tester);
      held['moss'] = Completer();
      await pick(tester, 'Moss Lake');
      await answer(tester, {'moss': gaugeError('READINGS_NOT_TRUSTED')});
      held['moss']!.complete();
      await settle(tester);

      expectOpen(tester, 'Moss Lake');
      expect(appliedUntil(), findsNothing);
      expect(find.byTooltip(strings.levelNeeded), findsOneWidget);
    });

    testWidgets('leave a typed level alone when they drop their own', (
      tester,
    ) async {
      await saveLevel('fern', level(4871));
      await saveGaugeLevel('fern', level(4861, LevelSource.usgs));
      await start(tester);
      await phoneOn(tester, 0);
      await answer(tester, {'fern': gaugeError('READINGS_NOT_TRUSTED')});

      expect(readout('31 ft'), findsOneWidget);
      expect((await loadLevel('fern'))?.feet, 4871);
      expect(await loadGaugeLevel('fern'), isNull);
      expect(find.byTooltip(strings.levelNeeded), findsNothing);
    });

    testWidgets('are asked again only when the open lake is due', (
      tester,
    ) async {
      await start(tester);
      // Fern is due after 15 minutes, and Moss after an hour.
      final trouble = gaugeError('READINGS_NOT_TRUSTED');
      await answer(tester, {'fern': fern, 'moss': trouble});

      now = noon.add(const Duration(minutes: 14, seconds: 59));
      await glance(tester);
      expect(requests, hasLength(1));

      await pick(tester, 'Moss Lake');
      now = noon.add(const Duration(minutes: 59, seconds: 59));
      await glance(tester);
      expect(requests, hasLength(1));

      await pick(tester, 'Fern Lake');
      expect(requests, hasLength(2));
      await answer(tester, {'fern': fern, 'moss': trouble});

      // Moss counts from that answer, which also told of it.
      now = noon.add(const Duration(minutes: 60));
      await pick(tester, 'Moss Lake');
      expect(requests, hasLength(2));
    });

    for (final (name, lakes) in [
      ('a failure', null),
      ('an answer without the lake', <String, Object?>{}),
    ]) {
      testWidgets('are asked again 5 minutes after $name', (tester) async {
        await start(tester);
        await (lakes == null ? fail(tester) : answer(tester, lakes));
        // Nothing is on its way, so the panel comes out by itself.
        expect(find.byType(TextField), findsOneWidget);

        now = noon.add(gaugeInterval - const Duration(seconds: 1));
        await glance(tester);
        expect(requests, hasLength(1));
        now = noon.add(gaugeInterval);
        await glance(tester);
        expect(requests, hasLength(2));
        await answer(tester, {'fern': fern});
        expect(find.text('USGS gauge, 25 minutes ago'), findsOneWidget);
      });
    }

    testWidgets('are asked again after the clock is set back', (tester) async {
      await start(tester);
      await answer(tester, {'fern': fern});

      now = noon.subtract(const Duration(days: 1));
      await glance(tester);
      expect(requests, hasLength(2));
      await fail(tester);
    });

    testWidgets('are asked once while the answer is on its way', (
      tester,
    ) async {
      await start(tester);
      now = noon.add(const Duration(seconds: 15));
      await glance(tester);
      await pick(tester, 'Moss Lake');
      // It may still bring a level, so it is too soon to ask for one.
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.byType(TextField), findsNothing);
      expect(requests, hasLength(1));

      await answer(tester, {'fern': gaugeLevel(4888), 'moss': moss});
      await phoneOn(tester, 1);
      expect(find.textContaining('4888', skipOffstage: false), findsNothing);
      expect(readout('26 ft'), findsOneWidget);
      expect((await loadGaugeLevel('fern'))?.feet, 4888);
    });

    testWidgets('reach a lake whose map was still loading', (tester) async {
      await start(tester);
      held['moss'] = Completer();
      await pick(tester, 'Moss Lake');
      await answer(tester, {'moss': moss});
      held['moss']!.complete();
      await settle(tester);
      await phoneOn(tester, 1);

      expect(readout('26 ft'), findsOneWidget);
    });

    testWidgets('are asked even with a typed level in use', (tester) async {
      await saveLevel('fern', level(4871));
      await start(tester);
      await phoneOn(tester, 0);
      await answer(tester, {'fern': fern});

      expect(requests, hasLength(1));
      expect(readout('31 ft'), findsOneWidget);
      expect((await loadLevel('fern'))?.source, LevelSource.typed);
    });

    testWidgets('have their answer saved after the app closes', (tester) async {
      await start(tester);
      await tester.pumpWidget(const SizedBox());
      await answer(tester, {'fern': fern});

      expect(tester.takeException(), isNull);
      expect((await loadGaugeLevel('fern'))?.feet, 4861);
    });

    testWidgets('are asked anew by the next run', (tester) async {
      await start(tester);
      await answer(tester, {'fern': fern});
      await tester.pumpWidget(const SizedBox());
      location = StreamController();
      await start(tester);
      expect(requests, hasLength(2));
      await fail(tester);
    });

    testWidgets('drop a level when theirs has ended', (tester) async {
      await saveGaugeLevel(
        'fern',
        SavedLevel(
          4861,
          LevelSource.usgs,
          noon.subtract(const Duration(minutes: 20)),
          useUntil: noon.add(const Duration(days: 6)),
        ),
      );
      await start(tester);
      await phoneOn(tester, 0);
      expect(readout('21 ft'), findsOneWidget);
      await answer(tester, {
        'fern': {
          ...gaugeLevel(4862),
          'read_at': '2027-05-24T12:00:00Z',
          'use_until': '2027-05-31T12:00:00Z',
        },
      });

      // The server has gone back to an older one.
      expect(readout('21 ft'), findsNothing);
      expect(await loadGaugeLevel('fern'), isNull);
    });

    testWidgets("keep another lake's wait through a failure", (tester) async {
      await start(tester);
      // Fern is due at 12:15, and Moss at 13:00.
      await answer(tester, {
        'fern': fern,
        'moss': gaugeError('UPSTREAM_UNAVAILABLE'),
      });
      now = noon.add(const Duration(minutes: 15));
      await glance(tester);
      expect(requests, hasLength(2));
      await fail(tester);

      await pick(tester, 'Moss Lake');
      now = noon.add(const Duration(minutes: 20));
      await glance(tester);
      expect(requests, hasLength(2));
    });

    testWidgets('end a saved level by the time in an answer without it', (
      tester,
    ) async {
      // Saved under a right clock: read at 11:40, good for 24 hours.
      await start(tester, first: 'moss');
      await answer(tester, {
        'moss': {...moss, 'use_until': '2027-06-02T11:40:00Z'},
      });
      await tester.pumpWidget(const SizedBox());
      location = StreamController();

      // 48 hours on, by a clock that has gone 40 hours slow.
      now = noon.add(const Duration(hours: 8));
      await start(tester, first: 'moss');
      requests.last.complete(
        http.Response(
          jsonEncode({
            'now': noon.add(const Duration(hours: 48)).toIso8601String(),
            'lakes': <String, Object?>{},
          }),
          200,
        ),
      );
      await settle(tester);
      await phoneOn(tester, 1, after: const Duration(hours: 8));

      expect(readout('26 ft'), findsNothing);
    });

    group('with the screen left open', () {
      const minute = Duration(minutes: 1);

      /// A level read just now, with the next one in 15 minutes.
      Map<String, Object?> fresh({Duration good = const Duration(hours: 3)}) =>
          {
            ...gaugeLevel(4861),
            'read_at': now.toIso8601String(),
            'use_until': now.add(good).toIso8601String(),
            'refresh_after': now.add(minute * 15).toIso8601String(),
          };

      Future<void> say(WidgetTester tester, Map<String, Object?> lake) async {
        requests.last.complete(
          http.Response(
            jsonEncode({
              'now': now.toIso8601String(),
              'lakes': {'reed': lake},
            }),
            200,
          ),
        );
        await settle(tester);
      }

      Future<void> openPanel(WidgetTester tester) async {
        await tester.tap(find.byIcon(Icons.anchor));
        await settle(tester);
      }

      /// Lets the time go by, and answers each request with [respond].
      Future<void> wait(
        WidgetTester tester,
        Duration time,
        Future<void> Function() respond, {
        void Function()? check,
        Duration step = minute,
      }) async {
        final end = now.add(time);
        while (now.isBefore(end)) {
          now = now.add(step);
          final before = requests.length;
          await tester.pump(const Duration(seconds: 1));
          expect(requests.length, lessThanOrEqualTo(before + 1));
          if (requests.length > before) await respond();
          check?.call();
        }
      }

      testWidgets('have a level for as long as the server does', (
        tester,
      ) async {
        await start(tester, first: 'reed');
        await say(tester, fresh());
        await openPanel(tester);
        await wait(
          tester,
          const Duration(hours: 4),
          () => say(tester, fresh()),
          check: () => expect(appliedUntil(), findsOneWidget),
        );

        // The first, and one each 15 minutes, which is what it gave.
        expect(requests, hasLength(1 + 16));
        await phoneOn(tester, 2, after: const Duration(hours: 4));
        expect(readout('21 ft'), findsOneWidget);
        expect((await loadGaugeLevel('reed'))?.setAt, now);
      });

      testWidgets('drop a level at the next answer without one', (
        tester,
      ) async {
        await start(tester, first: 'reed');
        await say(tester, fresh());
        await openPanel(tester);
        await wait(tester, minute * 14, () async => fail(tester));
        expect(requests, hasLength(1));
        expect(appliedUntil(), findsOneWidget);

        await wait(
          tester,
          minute,
          () => say(tester, {
            'error': 'READINGS_NOT_TRUSTED',
            'try_again_after': now.add(minute * 60).toIso8601String(),
          }),
        );
        expect(requests, hasLength(2));
        expect(appliedUntil(), findsNothing);
        expect(find.byTooltip(strings.levelNeeded), findsOneWidget);
        expect(await loadGaugeLevel('reed'), isNull);

        await wait(tester, minute * 59, () async => fail(tester));
        expect(requests, hasLength(2));
        await wait(tester, minute, () => say(tester, fresh()));
        expect(requests, hasLength(3));
        expect(appliedUntil(), findsOneWidget);
      });

      testWidgets('are asked every 5 minutes while the server fails', (
        tester,
      ) async {
        await start(tester, first: 'reed');
        await fail(tester);
        await wait(tester, minute * 60, () => fail(tester));

        expect(requests, hasLength(1 + 12));
      });

      testWidgets('are asked every 5 minutes through an error in the code', (
        tester,
      ) async {
        var asks = 0;
        await show(
          tester,
          first: 'reed',
          fetch: (_) async {
            asks++;
            throw StateError('broken');
          },
        );
        // Nothing is on its way, so the panel comes out by itself.
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(TextField), findsOneWidget);
        await wait(tester, minute * 60, () async {});

        expect(asks, 1 + 12);
        expect(tester.takeException(), isNull);
      });

      testWidgets('are asked as the level ends, if that is sooner', (
        tester,
      ) async {
        await start(tester, first: 'reed');
        await say(tester, fresh(good: minute * 10));
        await openPanel(tester);
        now = now.add(minute * 10);
        await tester.pump(const Duration(seconds: 1));
        expect(requests, hasLength(1));
        expect(appliedUntil(), findsOneWidget);

        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(requests, hasLength(2));
        await say(tester, fresh());
        expect(appliedUntil(), findsOneWidget);
      });

      group('for an hour', () {
        const tick = Duration(seconds: 10);

        /// Lets an hour go by. Gives the times of the requests, and for how
        /// long there was no level.
        Future<(List<Duration>, Duration)> anHour(
          WidgetTester tester,
          Future<void> Function() respond,
        ) async {
          final start = now;
          final asks = [Duration.zero];
          var without = Duration.zero;
          await wait(
            tester,
            const Duration(hours: 1),
            () {
              asks.add(now.difference(start));
              return respond();
            },
            check: () {
              if (appliedUntil().evaluate().isEmpty) without += tick;
            },
            step: tick,
          );
          return (asks, without);
        }

        /// Ends 2 minutes after the next one is due.
        Map<String, Object?> endsAfter12() => {
          ...fresh(good: minute * 12),
          'refresh_after': now.add(minute * 10).toIso8601String(),
        };

        testWidgets('are asked as the level ends, after a failure too', (
          tester,
        ) async {
          await start(tester, first: 'reed');
          await say(tester, endsAfter12());
          await openPanel(tester);
          final back = now.add(minute * 11);
          final (asks, without) = await anHour(
            tester,
            () => now.isBefore(back) ? fail(tester) : say(tester, fresh()),
          );

          expect(asks.take(3), [
            Duration.zero,
            minute * 10,
            minute * 12 + tick,
          ]);
          expect(without, Duration.zero);
        });

        testWidgets('are asked as the level ends by a clock that is ahead', (
          tester,
        ) async {
          const ahead = Duration(minutes: 10);
          Future<void> sayRight(
            Duration age, [
            Map<String, Object?> more = const {},
          ]) async {
            final right = now.subtract(ahead);
            final readAt = right.subtract(age);
            requests.last.complete(
              http.Response(
                jsonEncode({
                  'now': right.toIso8601String(),
                  'lakes': {
                    'reed': {
                      ...gaugeLevel(4861),
                      'read_at': readAt.toIso8601String(),
                      'use_until': readAt
                          .add(const Duration(hours: 3))
                          .toIso8601String(),
                      'refresh_after': right.add(minute * 15).toIso8601String(),
                      ...more,
                    },
                  },
                }),
                200,
              ),
            );
            await settle(tester);
          }

          await start(tester, first: 'reed');
          await sayRight(const Duration(hours: 2, minutes: 15), {
            'error': 'UPSTREAM_UNAVAILABLE',
            'try_again_after': now
                .subtract(ahead)
                .add(const Duration(hours: 1))
                .toIso8601String(),
          });
          await openPanel(tester);
          final (asks, without) = await anHour(
            tester,
            () => sayRight(Duration.zero),
          );

          expect(asks.take(2), [Duration.zero, minute * 35 + tick]);
          expect(without, Duration.zero);
        });

        testWidgets('are asked once more as the level ends, and then every 5 '
            'minutes, while the server fails', (tester) async {
          await start(tester, first: 'reed');
          await say(tester, endsAfter12());
          await openPanel(tester);
          final (asks, _) = await anHour(tester, () => fail(tester));

          expect(asks, [
            Duration.zero,
            minute * 10,
            for (var at = 12; at < 60; at += 5) minute * at + tick,
          ]);
          expect(asks, hasLength(12));
        });

        testWidgets('are left alone for a minute as the level ends', (
          tester,
        ) async {
          await start(tester, first: 'reed');
          await say(tester, {
            ...fresh(good: minute * 10 + tick * 2),
            'refresh_after': now.add(minute * 10).toIso8601String(),
          });
          await openPanel(tester);
          final (asks, _) = await anHour(tester, () => fail(tester));

          expect(asks.take(4), [
            Duration.zero,
            minute * 10,
            minute * 11,
            minute * 16,
          ]);
        });
      });

      testWidgets('are asked at most once a minute, whatever the server says', (
        tester,
      ) async {
        await start(tester, first: 'reed');
        Map<String, Object?> atOnce() => {
          ...fresh(),
          'refresh_after': now.toIso8601String(),
        };
        await say(tester, atOnce());
        now = now.add(const Duration(seconds: 59));
        await tester.pump(const Duration(seconds: 5));
        expect(requests, hasLength(1));
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(requests, hasLength(2));
        await fail(tester);
      });

      testWidgets('are not asked in the background, and once on return', (
        tester,
      ) async {
        await start(tester, first: 'reed');
        await say(tester, fresh());
        leave(tester);
        now = now.add(const Duration(hours: 2));
        await tester.pump(minute);
        await tester.pump(minute);
        expect(requests, hasLength(1));

        comeBack(tester);
        await settle(tester);
        await tester.pump(const Duration(seconds: 5));
        expect(requests, hasLength(2));
        await say(tester, fresh());
      });

      testWidgets('are not asked after the app closes', (tester) async {
        await start(tester, first: 'reed');
        await say(tester, fresh());
        await tester.pumpWidget(const SizedBox());
        now = now.add(const Duration(hours: 2));
        await tester.pump(minute);

        expect(requests, hasLength(1));
      });
    });

    group('by a clock that has gone 40 hours slow', () {
      final right = noon.add(const Duration(hours: 48));

      /// Shows a level that ended a day ago, though not by the phone's clock.
      Future<void> startSlow(WidgetTester tester) async {
        await saveGaugeLevel(
          'moss',
          SavedLevel(
            4866,
            LevelSource.state,
            noon,
            useUntil: noon.add(const Duration(hours: 24)),
          ),
        );
        now = right.subtract(const Duration(hours: 40));
        await start(tester, first: 'moss');
        await phoneOn(tester, 1, after: const Duration(hours: 8));
        expect(readout('26 ft'), findsOneWidget);
      }

      /// Answers with the right time, and nothing of the lake.
      Future<void> answerAtRight(WidgetTester tester) async {
        requests.last.complete(
          http.Response(
            jsonEncode({
              'now': right.toIso8601String(),
              'lakes': <String, Object?>{},
            }),
            200,
          ),
        );
        await settle(tester);
      }

      for (final (name, lakes) in [
        ('leaves the lake out', <String, Object?>{'fern': fern}),
        ('has no lakes', null),
      ]) {
        testWidgets('end a saved level when the answer $name', (tester) async {
          await startSlow(tester);
          requests.last.complete(
            http.Response(
              jsonEncode({'now': right.toIso8601String(), 'lakes': ?lakes}),
              200,
            ),
          );
          await settle(tester);

          expect(readout('26 ft'), findsNothing);
        });
      }

      testWidgets('keep a good level through a failure', (tester) async {
        await startSlow(tester);
        Future<void> say(Map<String, Object?> lake) async {
          requests.last.complete(
            http.Response(
              jsonEncode({
                'now': right.toIso8601String(),
                'lakes': {'moss': lake},
              }),
              200,
            ),
          );
          await settle(tester);
        }

        await say({
          ...moss,
          'read_at': right.subtract(const Duration(hours: 1)).toIso8601String(),
          'use_until': right.add(const Duration(hours: 23)).toIso8601String(),
          'refresh_after': right.toIso8601String(),
        });
        expect(readout('26 ft'), findsOneWidget);
        now = now.add(shortestWait);
        await glance(tester);
        expect(requests, hasLength(2));
        await phoneOn(tester, 1, after: const Duration(hours: 9));
        await fail(tester);
        expect(readout('26 ft'), findsOneWidget);
      });

      testWidgets('say when a level ends by that clock', (tester) async {
        await startSlow(tester);
        requests.last.complete(
          http.Response(
            jsonEncode({
              'now': right.toIso8601String(),
              'lakes': {
                'moss': {
                  ...moss,
                  'read_at': right.toIso8601String(),
                  'use_until': right
                      .add(const Duration(hours: 5))
                      .toIso8601String(),
                },
              },
            }),
            200,
          ),
        );
        await settle(tester);
        await tester.tap(find.byIcon(Icons.anchor));
        await settle(tester);

        final end = now.add(const Duration(hours: 5)).toLocal();
        final time = const DefaultMaterialLocalizations().formatTimeOfDay(
          TimeOfDay.fromDateTime(end),
        );
        expect(
          tester.widget<Text>(find.textContaining('Applied until')).data,
          endsWith(time),
        );
      });

      testWidgets('trust it on a cold start until the first answer', (
        tester,
      ) async {
        await startSlow(tester);
        await answerAtRight(tester);
        expect(readout('26 ft'), findsNothing);

        await tester.pumpWidget(const SizedBox());
        location = StreamController();
        await start(tester, first: 'moss');
        await phoneOn(tester, 1, after: const Duration(hours: 8));
        expect(readout('26 ft'), findsOneWidget);
        await fail(tester);
        expect(readout('26 ft'), findsOneWidget);

        now = now.add(gaugeInterval);
        await glance(tester);
        await answerAtRight(tester);
        expect(readout('26 ft'), findsNothing);
      });
    });

    group('with the app hidden', () {
      /// Hides the app before it has asked.
      Future<void> startHidden(WidgetTester tester) async {
        held['fern'] = Completer();
        await start(tester);
        leave(tester);
        held['fern']!.complete();
        // A hidden app draws no frame of its own.
        for (var i = 0; i < 5; i++) {
          await tester.pump();
          tester.binding.scheduleForcedFrame();
        }
        await tester.pump(const Duration(minutes: 1));
        expect(find.byType(DepthScreen), findsOneWidget);
        expect(requests, isEmpty);
      }

      testWidgets('are asked once it is back in view', (tester) async {
        await startHidden(tester);
        comeBack(tester);
        await settle(tester);

        expect(requests, hasLength(1));
        await answer(tester, {'fern': fern});
        expect((await loadGaugeLevel('fern'))?.feet, 4861);
      });

      testWidgets('are not asked when it closes', (tester) async {
        await startHidden(tester);
        await tester.pumpWidget(const SizedBox());
        tester.binding.scheduleForcedFrame();
        await tester.pump();
        expect(find.byType(LakeHome), findsNothing);
        comeBack(tester);
        await settle(tester);

        expect(requests, isEmpty);
      });
    });
  });

  group('while there is no location to read', () {
    late _FakeGeolocator phone;
    setUp(() => GeolocatorPlatform.instance = phone = _FakeGeolocator());

    /// Lets the last wait run out.
    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 3));
    }

    for (final (name, on, reason) in [
      ('off', false, strings.locationOff),
      ('denied', true, strings.permissionDenied),
    ]) {
      testWidgets('it is looked for only with the app in view, when $name', (
        tester,
      ) async {
        phone
          ..on = on
          ..permission = LocationPermission.deniedForever;
        await show(tester, updates: locationUpdates());
        expect(find.text(reason), findsOneWidget);
        // The lake's own screen listens anew.
        await pick(tester, 'Moss Lake');
        expect(find.text(reason), findsOneWidget);
        final before = phone.checks;
        await tester.pump(const Duration(seconds: 2));
        expect(phone.checks, before + 1);

        leave(tester);
        // One that is under way runs out.
        await tester.pump(const Duration(seconds: 2));
        final left = phone.checks;
        await tester.pump(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
        expect(phone.checks, left);

        // Switched the other way meanwhile, in the phone's settings.
        phone.on = !on;
        comeBack(tester);
        await tester.pump();
        await tester.pump();
        expect(phone.checks, left + 1);
        expect(
          find.text(on ? strings.locationOff : strings.permissionDenied),
          findsOneWidget,
        );

        await pick(tester, 'Fern Lake');
        final after = phone.checks;
        await tester.pump(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        expect(phone.checks, after + 2);
        await close(tester);
      });
    }
  });

  testWidgets('closing the app lets go of the sensors', (tester) async {
    await show(tester);
    await pick(tester, 'Moss Lake');
    expect(location.hasListener, isTrue);
    await tester.pumpWidget(const SizedBox());

    expect(location.hasListener, isFalse);
    expect(compass.hasListener, isFalse);
  });

  for (final width in [320.0, 360.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('a long name is whole at width $width and scale $scale', (
        tester,
      ) async {
        await show(tester);
        tester.view.physicalSize = Size(width, 740);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              appBar: AppBar(
                leading: const Icon(Icons.menu),
                title: const LakeTitle('Shadow Mountain Lake'),
                actions: const [SizedBox(width: 64)],
              ),
            ),
          ),
        );

        final title = tester.getRect(find.text('Shadow Mountain Lake'));
        expect(title.left, greaterThanOrEqualTo(56));
        expect(title.right, lessThanOrEqualTo(width - 64));
      });
    }
  }
}
