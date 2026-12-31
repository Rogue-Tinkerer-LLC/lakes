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
    'reed': _json('reed', 'Reed Lake', 2),
  };
  final lakes = [for (final json in files.values) LakeInfo.decode(json)];

  late StreamController<LocationUpdate> location;
  late StreamController<double> compass;

  /// Every load, in order, and each lookup of the gauge for the test to answer.
  late List<String> loads;
  late List<(String, Completer<SavedLevel?>)> lookups;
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
    lookups = [];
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
    Future<SavedLevel?> Function(
      Lake lake, {
      required Future<bool> Function() inView,
    })?
    fetch,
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
          fetchGaugeLevel:
              fetch ??
              (lake, {required inView}) {
                lookups.add((lake.id, Completer()));
                return lookups.last.$2.future;
              },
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

    testWidgets('asks the gauge only for the open lake', (tester) async {
      await show(tester);
      expect([for (final (id, _) in lookups) id], ['fern']);

      await pick(tester, 'Moss Lake');
      expect([for (final (id, _) in lookups) id], ['fern', 'moss']);

      // The timers of the old lake are gone.
      await tester.pump(const Duration(minutes: 10));
      expect([for (final (id, _) in lookups) id], ['fern', 'moss']);
    });

    testWidgets('files a late answer under the old lake only', (tester) async {
      await show(tester);
      await pick(tester, 'Moss Lake');
      lookups.first.$2.complete(level(4888, LevelSource.usgs));
      await settle(tester);
      await phoneOn(tester, 1);

      expect(find.textContaining('4888', skipOffstage: false), findsNothing);
      // The depth that level would give here.
      expect(find.text('48 ft'), findsNothing);
      expect((await loadGaugeLevel('fern'))?.feet, 4888);
      expect(await loadGaugeLevel('moss'), isNull);

      lookups.last.$2.complete(level(4866, LevelSource.state));
      await settle(tester);
      expect(find.text('26 ft'), findsOneWidget);
      expect((await loadGaugeLevel('moss'))?.feet, 4866);
      expect((await loadGaugeLevel('fern'))?.feet, 4888);
    });

    testWidgets('files an answer that comes as the new lake loads', (
      tester,
    ) async {
      await show(tester);
      held['moss'] = Completer();
      await pick(tester, 'Moss Lake');
      lookups.single.$2.complete(level(4888, LevelSource.usgs));
      await settle(tester);
      held['moss']!.complete();
      await settle(tester);

      expect(find.textContaining('4888', skipOffstage: false), findsNothing);
      expect((await loadGaugeLevel('fern'))?.feet, 4888);
      expect(await loadGaugeLevel('moss'), isNull);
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

  group('the limit on asking a gauge', () {
    List<String> asked() => [for (final (id, _) in lookups) id];

    Future<void> comeBack(WidgetTester tester) async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await settle(tester);
    }

    testWidgets('holds for each lake across switches', (tester) async {
      await show(tester);
      await phoneOn(tester, 0, aside: 50);
      expect(asked(), ['fern']);
      await pick(tester, 'Moss Lake');
      expect(asked(), ['fern', 'moss']);
      await pick(tester, 'Fern Lake');
      await pick(tester, 'Moss Lake');
      await phoneOn(tester, 0);
      expectOpen(tester, 'Fern Lake');
      expect(asked(), ['fern', 'moss']);
    });

    testWidgets('counts from the last ask, not from the switch', (
      tester,
    ) async {
      await show(tester);
      now = noon.add(const Duration(minutes: 2));
      await pick(tester, 'Moss Lake');
      now = noon.add(const Duration(minutes: 4));
      await pick(tester, 'Fern Lake');
      now = noon.add(gaugeInterval - const Duration(seconds: 1));
      await comeBack(tester);
      expect(asked(), ['fern', 'moss']);

      now = noon.add(gaugeInterval);
      await comeBack(tester);
      expect(asked(), ['fern', 'moss', 'fern']);

      // That one counts for the next switch in turn.
      now = noon.add(const Duration(minutes: 7));
      await pick(tester, 'Moss Lake');
      expect(asked(), ['fern', 'moss', 'fern', 'moss']);
      now = noon.add(const Duration(minutes: 9));
      await pick(tester, 'Fern Lake');
      expect(asked(), ['fern', 'moss', 'fern', 'moss']);
    });

    testWidgets('lets a lake opened after the interval ask', (tester) async {
      await show(tester);
      await pick(tester, 'Moss Lake');
      now = noon.add(gaugeInterval);
      await pick(tester, 'Fern Lake');
      expect(asked(), ['fern', 'moss', 'fern']);
    });

    testWidgets('shows the saved gauge level meanwhile', (tester) async {
      await show(tester);
      lookups.single.$2.complete(level(4861, LevelSource.usgs));
      await settle(tester);
      await pick(tester, 'Moss Lake');
      await pick(tester, 'Fern Lake');
      await phoneOn(tester, 0);

      expect(asked(), ['fern', 'moss']);
      expect(
        find.descendant(
          of: find.byType(MapReadout),
          matching: find.text('21 ft'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('counts a failed ask, and still asks for a level', (
      tester,
    ) async {
      await show(tester);
      lookups.single.$2.complete(null);
      await settle(tester);
      await pick(tester, 'Moss Lake');
      await pick(tester, 'Fern Lake');
      expect(asked(), ['fern', 'moss']);

      // Nothing is on its way, so the panel comes out by itself.
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.byType(TextField), findsOneWidget);
    });

    Finder readout(String text) =>
        find.descendant(of: find.byType(MapReadout), matching: find.text(text));

    for (final (name, wait, asks) in [
      ('within the interval', Duration.zero, ['fern', 'moss']),
      ('after it', gaugeInterval, ['fern', 'moss', 'fern']),
    ]) {
      testWidgets('shows a late answer on the way back $name', (tester) async {
        await show(tester);
        await pick(tester, 'Moss Lake');
        lookups.first.$2.complete(level(4861, LevelSource.usgs));
        await settle(tester);
        now = noon.add(wait);
        await pick(tester, 'Fern Lake');
        await phoneOn(tester, 0);

        expect(asked(), asks);
        expect(readout('21 ft'), findsOneWidget);
      });
    }

    testWidgets('shows an answer that comes after the way back', (
      tester,
    ) async {
      await show(tester);
      await pick(tester, 'Moss Lake');
      await pick(tester, 'Fern Lake');
      await phoneOn(tester, 0);
      // The lookup still runs, so it is too soon to ask for a level.
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(find.byType(TextField), findsNothing);

      lookups.first.$2.complete(level(4861, LevelSource.usgs));
      await settle(tester);
      expect(asked(), ['fern', 'moss']);
      expect(readout('21 ft'), findsOneWidget);
      expect((await loadGaugeLevel('fern'))?.feet, 4861);
    });

    testWidgets('keeps a newer saved level over a late answer', (tester) async {
      await saveGaugeLevel('fern', level(4861, LevelSource.usgs));
      await show(tester);
      await pick(tester, 'Moss Lake');
      lookups.first.$2.complete(
        SavedLevel(
          4850,
          LevelSource.state,
          noon.subtract(const Duration(hours: 1)),
        ),
      );
      await settle(tester);

      expect((await loadGaugeLevel('fern'))?.feet, 4861);
    });

    for (final (name, closed) in [
      ('late', false),
      ('after the app closes', true),
    ]) {
      testWidgets('keeps a newer answer over one that comes $name', (
        tester,
      ) async {
        await show(tester);
        await pick(tester, 'Moss Lake');
        now = noon.add(gaugeInterval);
        await pick(tester, 'Fern Lake');
        expect(asked(), ['fern', 'moss', 'fern']);

        lookups.last.$2.complete(level(4862, LevelSource.usgs));
        await settle(tester);
        if (closed) await tester.pumpWidget(const SizedBox());
        // The first screen of the lake has closed, and never saw that one.
        lookups.first.$2.complete(
          SavedLevel(
            4861,
            LevelSource.state,
            noon.subtract(const Duration(hours: 1)),
          ),
        );
        await settle(tester);

        expect((await loadGaugeLevel('fern'))?.feet, 4862);
        expect(tester.takeException(), isNull);
      });
    }

    for (final feet in [4861.0, null]) {
      testWidgets('leaves the open lake alone when the old one gets '
          '${feet ?? 'nothing'}', (tester) async {
        await show(tester);
        await pick(tester, 'Moss Lake');
        lookups.first.$2.complete(
          feet == null ? null : level(feet, LevelSource.usgs),
        );
        await tester.pump(const Duration(seconds: 1));
        await settle(tester);

        expect(tester.takeException(), isNull);
        expectOpen(tester, 'Moss Lake');
        // Its own lookup still runs, so its panel stays in.
        expect(find.byType(TextField), findsNothing);
        expect(await loadGaugeLevel('moss'), isNull);
      });
    }

    testWidgets('ends with the run', (tester) async {
      await show(tester);
      await tester.pumpWidget(const SizedBox());
      location = StreamController();
      await show(tester);
      expect(asked(), ['fern', 'fern']);
    });
  });

  group('while the app is hidden, a gauge lookup', () {
    late List<(String, Completer<http.Response>)> requests;
    setUp(() => requests = []);

    Future<SavedLevel?> fetch(
      Lake lake, {
      required Future<bool> Function() inView,
    }) => fetchGaugeLevel(
      lake,
      inView: inView,
      now: () => now,
      newClient: () => MockClient((request) {
        requests.add((request.url.host, Completer()));
        return requests.last.$2.future;
      }),
    );

    List<String> hosts() => [for (final (host, _) in requests) host];
    const usgs = 'api.waterdata.usgs.gov';
    const state = 'dwr.state.co.us';

    /// Leaves the app in the middle of a lookup, whose first source then fails.
    Future<void> leaveAndFail(WidgetTester tester) async {
      await show(tester, fetch: fetch);
      leave(tester);
      requests.single.$2.complete(http.Response('', 500));
      await tester.pump(const Duration(minutes: 1));
    }

    testWidgets('asks the backup only once back in view', (tester) async {
      await leaveAndFail(tester);
      expect(hosts(), [usgs]);

      comeBack(tester);
      await settle(tester);
      expect(hosts(), [usgs, state]);

      final readings = [
        for (var i = 0; i < 288; i++)
          {
            'measDateTime': noon
                .subtract(Duration(minutes: 15 * i))
                .toIso8601String(),
            'measValue': 4861.7,
            'measUnit': 'ft',
          },
      ];
      requests.last.$2.complete(
        http.Response(jsonEncode({'ResultList': readings}), 200),
      );
      await settle(tester);
      expect((await loadGaugeLevel('fern'))?.feet, 4861.7);
    });

    testWidgets('ends with its map, which asks again when next open', (
      tester,
    ) async {
      await leaveAndFail(tester);
      await phoneOn(tester, 1);
      comeBack(tester);
      await settle(tester);
      expectOpen(tester, 'Moss Lake');
      // Nothing more for Fern Lake, and the first for Moss Lake.
      expect(hosts(), [usgs, usgs]);

      await pick(tester, 'Fern Lake');
      expect(hosts(), [usgs, usgs, usgs]);
      // Lets the requests time out.
      await tester.pump(gaugeTimeout);
      await tester.pump(gaugeTimeout);
    });

    testWidgets('ends with the app', (tester) async {
      await leaveAndFail(tester);
      await tester.pumpWidget(const SizedBox());
      // A hidden app draws no frame of its own.
      tester.binding.scheduleForcedFrame();
      await tester.pump();
      expect(find.byType(LakeHome), findsNothing);
      comeBack(tester);
      await settle(tester);
      expect(hosts(), [usgs]);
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
