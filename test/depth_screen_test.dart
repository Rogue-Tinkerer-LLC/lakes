import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/about_page.dart';
import 'package:lakes/depth_map.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/heading.dart';
import 'package:lakes/help_page.dart';
import 'package:lakes/info_button.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/level.dart';
import 'package:lakes/licenses.dart';
import 'package:lakes/location.dart';
import 'package:lakes/map_readout.dart';
import 'package:lakes/settings_page.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:lakes/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'fixtures.dart';

void main() {
  setUpAll(loadInter);

  // Floors of 4840, 4850, 4860, 4900 ft, then a hole.
  final lake = lakeOf([
    [1400, 1500, 1600, 2000, null],
  ]);

  Finder row(String label) => find.widgetWithText(LabeledRow, label);
  Finder fieldIn(String label) =>
      find.descendant(of: row(label), matching: find.byType(TextField));

  late StreamController<LocationUpdate> location;
  late StreamController<double> compass;
  late DateTime now;
  late List<SavedLevel?> stored;

  /// Each lookup of the gauge, for the test to answer.
  late List<Completer<SavedLevel?>> lookups;

  setUp(() {
    location = StreamController();
    compass = StreamController.broadcast();
    now = noon;
    stored = [];
    lookups = [];
  });

  Future<void> openPanel(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.anchor));
    await tester.pump();
    await tester.pump();
  }

  /// With the panel out.
  Future<void> show(
    WidgetTester tester, {
    SavedLevel? savedLevel,
    SavedLevel? savedGaugeLevel,
    Future<SavedLevel?> Function()? fetch,
    ThemeData? theme,
    Lake? onLake,
    List<LakeInfo> lakes = const [],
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
        theme: theme ?? darkTheme,
        home: DepthScreen(
          keepScreenOn: screenLeftAlone(),
          lake: onLake ?? lake,
          lakes: lakes,
          onOpenLake: (_) {},
          location: location.stream,
          compass: compass.stream,
          savedLevel: savedLevel,
          onLevelChanged: stored.add,
          savedGaugeLevel: savedGaugeLevel,
          fetchGaugeLevel:
              fetch ??
              () {
                lookups.add(Completer());
                return lookups.last.future;
              },
          now: () => now,
        ),
      ),
    );
    await openPanel(tester);
  }

  Future<void> fixAt(
    WidgetTester tester,
    double col, {
    double? accuracyM = 1,
    double? speedMps,
    double? courseDeg,
  }) async {
    location.add(
      GotFix(
        Fix(
          time: now,
          lat: latOf(0),
          lon: lonOf(col),
          accuracyM: accuracyM,
          speedMps: speedMps,
          courseDeg: courseDeg,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> openFromMenu(WidgetTester tester, String title) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, title));
    await tester.pumpAndSettle();
  }

  /// In the corner of the map.
  Finder readout(String text) =>
      find.descendant(of: find.byType(MapReadout), matching: find.text(text));

  final asksForLevel = find.text('Enter the water level.');

  void expectRow(String label, String value) => expect(
    find.descendant(of: row(label), matching: find.text(value)),
    findsOneWidget,
    reason: label,
  );

  /// What the arrowhead on the map gets, in degrees from magnetic north.
  ValueListenable<double?> headingOf(WidgetTester tester) =>
      tester.widget<DepthMap>(find.byType(DepthMap)).heading;

  void expectHeading(WidgetTester tester, double? degrees) => expect(
    headingOf(tester).value,
    degrees == null ? isNull : closeTo(degrees, 0.01),
  );

  final levelField = fieldIn(strings.levelLabel);
  final typed = SavedLevel(4861.7, LevelSource.typed, noon);

  testWidgets('always shows the name of the lake and a caution', (
    tester,
  ) async {
    await show(tester);

    expect(find.text('Test Lake'), findsOneWidget);
    expect(
      find.text('Estimate only. Not for navigation.').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('shows every reading for a moving boat', (tester) async {
    await show(tester, savedLevel: typed);
    now = noon.add(const Duration(days: 2));
    await fixAt(tester, 0, accuracyM: 6, speedMps: 8.94, courseDeg: 274);

    expect(readout('21 ft'), findsOneWidget);
    expect(readout('Shallow: 11 ft within a 20 ft radius'), findsOneWidget);
    expect(find.textContaining('GPS accuracy is poor'), findsNothing);
    expect(find.widgetWithText(TextField, '4861.7'), findsOneWidget);
    expect(find.text('Entered 2 days ago'), findsOneWidget);
    expectHeading(tester, 266.76);
    expect(find.byType(LabeledRow), findsOneWidget);
    for (final gone in ['Speed', 'Position', 'Accuracy', 'Heading']) {
      expect(find.textContaining(gone), findsNothing);
    }
    expect(find.textContaining('°'), findsNothing);
    expect(find.textContaining('Lake floor'), findsNothing);
  });

  testWidgets('says when a spot nearby is dry', (tester) async {
    await show(tester, savedLevel: SavedLevel(4849, LevelSource.typed, noon));
    await fixAt(tester, 0, accuracyM: 6);

    expect(readout('9 ft'), findsOneWidget);
    expect(readout('Shallow: Dry within a 20 ft radius'), findsOneWidget);
  });

  // The search always counts the cell the boat is in.
  for (final (accuracyM, feet) in [(0.0, 0), (1.0, 3), (2.0, 7)]) {
    testWidgets('shows Shallow with a fix good to $accuracyM m', (
      tester,
    ) async {
      await show(tester, savedLevel: typed);
      await fixAt(tester, 0, accuracyM: accuracyM);

      expect(readout('21 ft'), findsOneWidget);
      expect(
        readout('Shallow: 21 ft within a $feet ft radius'),
        findsOneWidget,
      );
    });
  }

  testWidgets('says when GPS accuracy is past the search', (tester) async {
    await show(tester, savedLevel: typed);
    const warning =
        'GPS accuracy is poor: 197 ft. The boat could be outside the 98 ft '
        'searched for the shallowest spot.';

    await fixAt(tester, 0, accuracyM: 30);
    expect(find.textContaining('within a 98 ft radius'), findsOneWidget);
    expect(find.textContaining('GPS accuracy is poor'), findsNothing);

    await fixAt(tester, 0, accuracyM: 60);
    expect(find.textContaining('within a 98 ft radius'), findsOneWidget);
    expect(readout(warning), findsOneWidget);
  });

  testWidgets('the heading is the compass when still', (tester) async {
    await show(tester, savedLevel: typed);
    compass.add(45);
    await tester.pump();
    await fixAt(tester, 0, speedMps: 0, courseDeg: 274);

    expectHeading(tester, 45);
  });

  testWidgets('the heading follows the phone without waiting', (tester) async {
    await show(tester);
    expectHeading(tester, null);

    compass.add(45);
    await tester.pump();
    await tester.pump();
    expectHeading(tester, 45);

    compass.addError(Exception('no sensor'));
    await tester.pump();
    await tester.pump();
    expectHeading(tester, null);
  });

  testWidgets('the heading holds still as the boat sets off', (tester) async {
    await show(tester);
    compass.add(82.76);
    await fixAt(tester, 0, speedMps: 0, courseDeg: 90);
    expectHeading(tester, 82.76);
    await tester.pumpAndSettle();

    await fixAt(tester, 0, speedMps: 8.94, courseDeg: 90);
    await tester.pumpAndSettle();
    expectHeading(tester, 82.76);
  });

  group('the source of the heading', () {
    // The phone points north, and the boat goes east.
    const phone = 0.0;
    const course = 82.76;

    Future<void> goAt(
      WidgetTester tester,
      double? mph, {
      double? courseDeg = 90,
    }) => fixAt(
      tester,
      0,
      speedMps: mph == null ? null : mph / mphPerMps,
      courseDeg: courseDeg,
    );

    testWidgets('holds at trolling speed', (tester) async {
      await show(tester);
      compass.add(0);
      await goAt(tester, 1.9);
      expectHeading(tester, phone);

      for (final mph in [2.1, 1.9, 2.1, 1.9, 1.6, 2.1, 1.5]) {
        await goAt(tester, mph);
        expectHeading(tester, course);
      }
      for (final mph in [1.4, 1.9, 1.5, 2.0, 1.9]) {
        await goAt(tester, mph);
        expectHeading(tester, phone);
      }
      await goAt(tester, 2.01);
      expectHeading(tester, course);
    });

    for (final (name, lose) in [
      (
        'a lost fix',
        (WidgetTester tester) async {
          location.add(const NoFix(NoFixReason.locationOff));
          await tester.pump();
          await tester.pump();
        },
      ),
      ('no course', (WidgetTester tester) => goAt(tester, 9, courseDeg: null)),
      ('no speed', (WidgetTester tester) => goAt(tester, null)),
    ]) {
      testWidgets('is the phone again after $name', (tester) async {
        await show(tester);
        compass.add(0);
        await goAt(tester, 9);
        expectHeading(tester, course);

        await lose(tester);
        expectHeading(tester, phone);
        await goAt(tester, 1.9);
        expectHeading(tester, phone);
      });
    }
  });

  group('in the background', () {
    const away = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    const back = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];

    Future<void> go(WidgetTester tester, List<AppLifecycleState> states) async {
      for (final state in states) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      await tester.pump();
    }

    testWidgets('the compass sensor is off', (tester) async {
      await show(tester);
      compass.add(45);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(compass.hasListener, isTrue);

      await go(tester, away.skip(1).toList());
      expect(compass.hasListener, isFalse);

      await go(tester, back);
      expect(compass.hasListener, isTrue);
      expectHeading(tester, null);

      compass.add(200);
      await tester.pump();
      await tester.pump();
      expectHeading(tester, 200);

      await tester.pumpWidget(const SizedBox());
      expect(compass.hasListener, isFalse);
    });

    for (final state in [AppLifecycleState.hidden, AppLifecycleState.paused]) {
      testWidgets('a screen built while ${state.name} leaves the compass off '
          'until the app is back', (tester) async {
        final hide = away.sublist(0, away.indexOf(state) + 1);
        addTearDown(() {
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
        });
        await go(tester, hide);
        await show(tester);
        expect(compass.hasListener, isFalse);

        await go(tester, back.sublist(back.length - hide.length));
        expect(compass.hasListener, isTrue);
      });
    }

    testWidgets('a screen built in view listens to the compass at once', (
      tester,
    ) async {
      await show(tester);

      expect(compass.hasListener, isTrue);
    });

    testWidgets('nothing is checked until the app is back', (tester) async {
      await show(tester, savedLevel: typed);
      lookups.last.complete(null);
      await fixAt(tester, 0);
      expect(readout('21 ft'), findsOneWidget);
      await go(tester, away);
      now = noon.add(const Duration(days: 8));
      await tester.pump(const Duration(seconds: 5));
      expect(stored, isEmpty);
      expect(lookups, hasLength(1));

      // At once, with no second gone by.
      await go(tester, back);
      expect(stored, [null]);
      expect(find.textContaining('Entered'), findsNothing);
      expect(readout('21 ft'), findsNothing);
      expect(lookups, hasLength(2));
    });

    testWidgets(
      'a level is as old as its typing, when the app is left at once',
      (tester) async {
        await show(tester);
        await tester.enterText(levelField, '4861');
        await go(tester, away);
        now = noon.add(const Duration(hours: 4));
        await go(tester, back);
        await tester.pump(typingPause);

        expect(
          [for (final level in stored) (level?.feet, level?.setAt)],
          [(4861, noon)],
        );
      },
    );

    for (final (name, text) in [
      ('nothing typed', null),
      ('a number that is refused', '12'),
    ]) {
      testWidgets('leaving with $name stores nothing', (tester) async {
        await show(tester, savedLevel: typed);
        if (text != null) await tester.enterText(levelField, text);
        await go(tester, away);
        now = noon.add(const Duration(hours: 4));
        await go(tester, back);
        await tester.pump(typingPause);

        expect(stored, isEmpty);
        expect(
          find.text('Enter 4751.7 to 4898.7 ft.'),
          text == null ? findsNothing : findsOneWidget,
        );
      });
    }

    testWidgets('the checks go on once the app is back', (tester) async {
      await show(tester, savedLevel: typed);
      await go(tester, away);
      await go(tester, back);
      expect(stored, isEmpty);

      now = noon.add(const Duration(days: 8));
      await tester.pump(const Duration(seconds: 1));
      expect(stored, [null]);
    });

    testWidgets('a position that got old is gone at once', (tester) async {
      await show(tester, savedLevel: typed);
      await fixAt(tester, 0);
      await go(tester, away);
      now = noon.add(const Duration(seconds: 16));
      await go(tester, back);

      expect(
        readout(
          'No recent GPS position, so there is no depth. The last one was 16 '
          'seconds ago.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a moving boat keeps its heading', (tester) async {
      await show(tester);
      compass.add(45);
      await fixAt(tester, 0, speedMps: 8.94, courseDeg: 274);
      await go(tester, away);
      await go(tester, back);

      expectHeading(tester, 266.76);
    });
  });

  testWidgets('the heading rests when the phone does', (tester) async {
    await show(tester);
    compass.add(359.99);
    await tester.pump();
    var changes = 0;
    headingOf(tester).addListener(() => changes++);

    for (var sample = 0; sample < 25; sample++) {
      compass.add(sample.isEven ? 0.01 : 359.99);
      await tester.pump(const Duration(milliseconds: 200));
    }
    for (var sample = 0; sample < 30; sample++) {
      compass.add(sample.isEven ? 0.4 : 359.6);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(changes, 0);

    compass.add(1.5);
    await tester.pump();
    expect(changes, 1);
    expectHeading(tester, 1.5);
  });

  testWidgets('the heading keeps up with a slow turn', (tester) async {
    await show(tester);
    compass.add(355);
    await tester.pump();

    for (var turned = 0.5; turned <= 20; turned += 0.5) {
      final heading = (355 + turned) % 360;
      compass.add(heading);
      await tester.pump();
      expect(turnBetween(headingOf(tester).value!, heading).abs(), lessThan(1));
    }
  });

  testWidgets('the heading is the compass again when fixes stop', (
    tester,
  ) async {
    await show(tester);
    compass.add(45);
    await fixAt(tester, 0, speedMps: 8.94, courseDeg: 274);
    expectHeading(tester, 266.76);

    now = now.add(const Duration(seconds: 16));
    await tester.pump(const Duration(seconds: 1));
    expectHeading(tester, 45);
  });

  testWidgets('says why there is no fix', (tester) async {
    await show(tester, savedLevel: typed);
    expect(readout('Waiting for GPS.'), findsOneWidget);

    for (final (reason, text) in [
      (NoFixReason.locationOff, strings.locationOff),
      (NoFixReason.permissionDenied, strings.permissionDenied),
      (NoFixReason.approximateOnly, strings.approximateOnly),
    ]) {
      location.add(NoFix(reason));
      await tester.pump();
      await tester.pump();
      expect(readout(text), findsOneWidget);
    }
  });

  testWidgets('drops an old depth when fixes stop', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 0);
    expect(readout('21 ft'), findsOneWidget);

    now = now.add(const Duration(seconds: 16));
    await tester.pump(const Duration(seconds: 1));

    expect(readout('21 ft'), findsNothing);
    expect(
      readout(
        'No recent GPS position, so there is no depth. The last one was 16 '
        'seconds ago.',
      ),
      findsOneWidget,
    );

    now = now.add(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('was 2 minutes ago.'), findsOneWidget);
  });

  testWidgets('drops an old depth after the clock is set back', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 0, speedMps: 8.94);
    now = noon.add(const Duration(seconds: 20));
    await tester.pump(const Duration(seconds: 1));
    now = noon.subtract(const Duration(hours: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('was 0 seconds ago.'), findsOneWidget);

    // Set back while the depth is still up.
    await fixAt(tester, 0, speedMps: 8.94);
    expect(readout('21 ft'), findsOneWidget);
    now = now.subtract(const Duration(hours: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(readout('21 ft'), findsNothing);
    expect(find.byType(LabeledRow), findsOneWidget);
    expect(find.textContaining('was 0 seconds ago.'), findsOneWidget);
  });

  testWidgets('ignores a position older than the one held', (tester) async {
    await show(tester, savedLevel: typed);
    Future<void> stamped(int second, double col) async {
      location.add(
        GotFix(
          Fix(
            time: noon.add(Duration(seconds: second)),
            lat: latOf(0),
            lon: lonOf(col),
            accuracyM: 1,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    now = noon.add(const Duration(seconds: 14));
    await stamped(14, 0);
    now = noon.add(const Duration(seconds: 15));
    await stamped(1, 1);
    expect(readout('21 ft'), findsOneWidget);
    expect(readout('11 ft'), findsNothing);

    // The ignored one did not count as hearing from the GPS.
    now = noon.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('was 16 seconds ago.'), findsOneWidget);

    // With nothing held, an earlier stamp is all there is.
    await stamped(1, 1);
    expect(readout('11 ft'), findsOneWidget);
  });

  testWidgets('shows no depth without a level', (tester) async {
    await show(tester);
    await fixAt(tester, 0);

    expect(asksForLevel, findsOneWidget);
  });

  testWidgets('never shows a negative depth', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 3);

    expect(readout('Dry or very shallow'), findsOneWidget);
  });

  testWidgets('shows no reading off the grid', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 4);

    expect(
      readout(
        'The app has no lake floor data for this location, so there is no depth '
        'reading available.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows no depth for a very rough position', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 0, accuracyM: 500);

    expect(
      readout(
        'GPS is too rough here to give a depth. The phone puts its error at '
        '1641 ft.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('asks for a level when the old one ends', (tester) async {
    await show(tester, savedLevel: typed);
    now = noon.add(const Duration(days: 9));
    await fixAt(tester, 0);

    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('days ago'), findsNothing);
    expect(find.text('4861.7'), findsNothing);
    expect(asksForLevel, findsOneWidget);
  });

  testWidgets('forgets a level that ends while open, once', (tester) async {
    await show(
      tester,
      savedLevel: SavedLevel(4870, LevelSource.typed, noon),
      savedGaugeLevel: SavedLevel(
        4860,
        LevelSource.usgs,
        noon.add(const Duration(days: 6)),
      ),
    );
    now = noon.add(const Duration(days: 7));
    await tester.pump(const Duration(seconds: 1));
    expect(stored, isEmpty);

    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(stored, [null]);

    // A clock set back does not bring it back.
    now = now.subtract(const Duration(seconds: 2));
    await fixAt(tester, 0);
    expect(readout('20 ft'), findsOneWidget);
    expect(find.textContaining('Entered'), findsNothing);
  });

  testWidgets('forgets a level that ended while closed', (tester) async {
    now = noon.add(const Duration(days: 8));
    final gauge = SavedLevel(4860.2, LevelSource.usgs, now);
    await show(tester, savedLevel: typed, savedGaugeLevel: gauge);

    expect(stored, [null]);
    // The gauge level stays, and is in use.
    expect(find.text('4860.2'), findsOneWidget);
  });

  testWidgets('leaves typing alone when the old level ends', (tester) async {
    await show(tester, savedLevel: typed);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.enterText(levelField, '48');
    now = noon.add(const Duration(days: 8));
    // A tick, but not yet the pause that ends the typing.
    await tester.pump(const Duration(milliseconds: 550));

    expect(find.widgetWithText(TextField, '48'), findsOneWidget);
    expect(stored, isEmpty);

    await tester.enterText(levelField, '4870');
    await tester.pump(typingPause);
    expect(stored.single!.feet, 4870);
  });

  group('typing a level', () {
    const range = 'Enter 4751.7 to 4898.7 ft.';

    testWidgets('uses it after a pause', (tester) async {
      await show(tester);
      await fixAt(tester, 0);
      await tester.enterText(levelField, '4,870.5');
      await tester.pump(typingPause - const Duration(milliseconds: 1));
      expect(stored, isEmpty);
      expect(asksForLevel, findsOneWidget);

      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('Entered just now'), findsOneWidget);
      expect(readout('30 ft'), findsOneWidget);
      expect(find.widgetWithText(TextField, '4,870.5'), findsOneWidget);
      expect(stored.single!.feet, 4870.5);
      expect(stored.single!.source, LevelSource.typed);
      expect(stored.single!.setAt, noon);
    });

    testWidgets('ignores the half-typed numbers', (tester) async {
      await show(tester);
      for (final text in ['4', '48', '487', '4870']) {
        await tester.enterText(levelField, text);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text(range), findsNothing);
        expect(stored, isEmpty);
      }
      await tester.pump(typingPause);

      expect(find.text(range), findsNothing);
      expect(stored.single!.feet, 4870);
    });

    testWidgets('uses it at once when done', (tester) async {
      await show(tester);
      await tester.enterText(levelField, '4870');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(find.text('Entered just now'), findsOneWidget);
      expect(stored, hasLength(1));
      await tester.pump(typingPause);
      expect(stored, hasLength(1));
    });

    testWidgets('uses it at once when the field is left', (tester) async {
      await show(tester);
      await tester.enterText(levelField, '4870');
      await tester.tap(find.text('Test Lake'));
      await tester.pump();

      expect(find.text('Entered just now'), findsOneWidget);
      expect(stored, hasLength(1));
    });

    for (final (text, feet, shown) in [
      ('4861.745', 4861.7, '4861.7'),
      ('4,861.7', 4861.7, '4861.7'),
      ('4861.79', 4861.7, '4861.7'),
      ('4861', 4861.0, '4861.0'),
    ]) {
      Future<void> leave(WidgetTester tester) async {
        await tester.tap(find.text('Test Lake'));
        await tester.pump();
      }

      Future<void> done(WidgetTester tester) async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }

      for (final (name, finish) in [('left', leave), ('done', done)]) {
        for (final paused in [false, true]) {
          testWidgets('"$text" becomes $shown when $name, '
              '${paused ? 'after' : 'before'} a pause', (tester) async {
            await show(tester);
            await tester.enterText(levelField, text);
            if (paused) {
              await tester.pump(typingPause);
              expect(stored.single!.feet, feet);
            }
            await finish(tester);

            expect(find.widgetWithText(TextField, shown), findsOneWidget);
            expect(stored.single!.feet, feet);
            await tester.pump(typingPause);
            expect(stored, hasLength(1));
          });
        }
      }
    }

    testWidgets('leaves the text and the caret alone while typing', (
      tester,
    ) async {
      await show(tester);
      const typing = TextEditingValue(
        text: '4,861.745',
        selection: TextSelection.collapsed(offset: 3),
      );
      await tester.showKeyboard(levelField);
      tester.testTextInput.updateEditingValue(typing);
      await tester.pump(typingPause);
      await tester.pump(const Duration(seconds: 2));

      expect(stored.single!.feet, 4861.7);
      expect(tester.widget<TextField>(levelField).controller!.value, typing);
    });

    testWidgets('leaves a bad one as it was typed', (tester) async {
      await show(tester);
      await tester.enterText(levelField, '9,999.99');
      await tester.tap(find.text('Test Lake'));
      await tester.pump();

      expect(find.widgetWithText(TextField, '9,999.99'), findsOneWidget);
      expect(find.text(range), findsOneWidget);
    });

    testWidgets('leaves a level alone when nothing was typed', (tester) async {
      await show(
        tester,
        savedLevel: SavedLevel(4859.7, LevelSource.typed, noon),
      );
      now = noon.add(const Duration(days: 2));
      await tester.tap(levelField);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.tap(find.text('Test Lake'));
      // The next tick shows the new age.
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Entered 2 days ago'), findsOneWidget);
      expect(stored, isEmpty);
    });

    testWidgets('keeps the saved level through a bad one', (tester) async {
      await show(tester, savedLevel: typed);
      await fixAt(tester, 0);
      for (final text in ['48', '486', '4899', '48.61.7']) {
        await tester.enterText(levelField, text);
        await tester.pump(typingPause);

        expect(find.text(range), findsOneWidget);
        expect(find.text('Entered just now'), findsOneWidget);
        expect(readout('21 ft'), findsOneWidget);
        expect(find.widgetWithText(TextField, text), findsOneWidget);
        expect(stored, isEmpty);
      }

      await tester.enterText(levelField, '4850.2');
      await tester.pump(typingPause);
      expect(find.text(range), findsNothing);
      expect(readout('10 ft'), findsOneWidget);
      expect(stored.single!.feet, 4850.2);
    });

    for (final (name, finish) in [
      (
        'done',
        (WidgetTester tester) =>
            tester.testTextInput.receiveAction(TextInputAction.done),
      ),
      ('left', (WidgetTester tester) => tester.tap(find.text('Test Lake'))),
    ]) {
      for (final paused in [false, true]) {
        testWidgets('puts the saved level back over a bad one when $name, '
            '${paused ? 'after' : 'before'} a pause', (tester) async {
          await show(tester, savedLevel: typed);
          await tester.enterText(levelField, '48');
          if (paused) await tester.pump(typingPause);
          await finish(tester);
          await tester.pump();

          expect(find.widgetWithText(TextField, '4861.7'), findsOneWidget);
          // Says why the typing went.
          expect(find.text(range), findsOneWidget);
          await tester.pump(typingPause);
          expect(stored, isEmpty);
        });
      }
    }

    testWidgets('keeps the gauge in use through a bad one', (tester) async {
      final gauge = SavedLevel(4861.7, LevelSource.usgs, noon);
      await show(tester, savedGaugeLevel: gauge);
      await fixAt(tester, 0);
      await tester.enterText(levelField, '48');
      await tester.pump(typingPause);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(find.widgetWithText(TextField, '48'), findsOneWidget);
      expect(find.text(range), findsOneWidget);
      expect(find.text('USGS gauge, just now'), findsOneWidget);
      expect(readout('21 ft'), findsOneWidget);
      expect(stored, isEmpty);
    });

    testWidgets('drops a saved level that ends under a bad one', (
      tester,
    ) async {
      await show(tester, savedLevel: typed);
      await tester.enterText(levelField, '48');
      await tester.pump(typingPause);
      now = noon.add(const Duration(days: 8));
      await tester.pump(const Duration(seconds: 1));

      expect(stored, [null]);
      expect(find.widgetWithText(TextField, '48'), findsNothing);
      expect(find.text(range), findsNothing);
    });

    final gauge = SavedLevel(4860.2, LevelSource.usgs, noon);
    String text(WidgetTester tester) =>
        tester.widget<TextField>(levelField).controller!.text;
    String? hint(WidgetTester tester) =>
        tester.widget<TextField>(levelField).decoration!.hintText;

    for (final (way, empty) in [
      ('deleted', (WidgetTester tester) => tester.enterText(levelField, '')),
      (
        'cleared',
        (WidgetTester tester) async {
          await tester.enterText(levelField, '48');
          await tester.pump();
          await tester.tap(find.byTooltip('Clear the field'));
        },
      ),
    ]) {
      testWidgets('keeps the saved level when the text is $way', (
        tester,
      ) async {
        await show(tester, savedLevel: typed, savedGaugeLevel: gauge);
        await fixAt(tester, 0);
        await empty(tester);
        await tester.pump(typingPause);

        expect(text(tester), isEmpty);
        expect(hint(tester), '4861.7');
        expect(find.text('Entered just now'), findsOneWidget);
        expect(find.text(range), findsNothing);
        expect(readout('21 ft'), findsOneWidget);
        expect(stored, isEmpty);

        await tester.enterText(levelField, '4850.2');
        await tester.pump(typingPause);
        expect(readout('10 ft'), findsOneWidget);
        expect(stored.single!.feet, 4850.2);
      });

      for (final (name, finish) in [
        (
          'done',
          (WidgetTester tester) =>
              tester.testTextInput.receiveAction(TextInputAction.done),
        ),
        ('left', (WidgetTester tester) => tester.tap(find.text('Test Lake'))),
      ]) {
        testWidgets('puts the saved level back when the text is $way, '
            'then $name', (tester) async {
          await show(tester, savedLevel: typed);
          await tester.showKeyboard(levelField);
          await empty(tester);
          await finish(tester);
          await tester.pump();

          expect(text(tester), '4861.7');
          expect(find.byTooltip('Clear the field'), findsOneWidget);
          await tester.pump(typingPause);
          expect(stored, isEmpty);
        });
      }
    }

    for (final last in ['', '48']) {
      for (final paused in [false, true]) {
        testWidgets('brings back no level that ended under "$last", '
            '${paused ? 'after' : 'before'} a pause', (tester) async {
          await show(tester, savedLevel: typed, savedGaugeLevel: gauge);
          await tester.enterText(levelField, last);
          if (paused) await tester.pump(typingPause);
          now = noon.add(const Duration(days: 8));
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump(const Duration(seconds: 1));

          expect(text(tester), isEmpty);
          expect(stored, [null]);
          expect(find.textContaining('Entered'), findsNothing);
        });
      }
    }

    testWidgets('leaves the gauge in use when emptied with no level', (
      tester,
    ) async {
      await show(tester, savedGaugeLevel: gauge);
      await tester.enterText(levelField, '48');
      await tester.pump(typingPause);
      await tester.tap(find.byTooltip('Clear the field'));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(text(tester), isEmpty);
      expect(hint(tester), '4860.2');
      expect(find.text(range), findsNothing);
      expect(stored, isEmpty);
    });

    for (final (name, end) in [
      (
        'the field is cleared',
        (WidgetTester tester) async {
          await tester.tap(find.byTooltip('Clear the field'));
          await tester.pump();
        },
      ),
      (
        'the saved level ends',
        (WidgetTester tester) async {
          now = noon.add(const Duration(days: 8));
          await tester.pump(const Duration(seconds: 1));
        },
      ),
    ]) {
      testWidgets('closes at once after $name takes the reason away', (
        tester,
      ) async {
        await show(tester, savedLevel: typed);
        await tester.enterText(levelField, '48');
        await tester.pump(typingPause);
        expect(find.text(range), findsOneWidget);
        await end(tester);
        expect(find.text(range), findsNothing);

        await openPanel(tester);
        expect(find.byType(TextField), findsNothing);
      });
    }
  });

  group('the hint', () {
    String hint(WidgetTester tester) =>
        tester.widget<TextField>(levelField).decoration!.hintText!;

    testWidgets('shows the entered level once the field is cleared', (
      tester,
    ) async {
      final gauge = SavedLevel(4860.2, LevelSource.usgs, noon);
      await show(tester, savedGaugeLevel: gauge);
      await tester.enterText(levelField, '4861');
      await tester.pump(typingPause);
      expect(find.widgetWithText(TextField, '4861'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear the field'));
      await tester.pump();
      expect(find.widgetWithText(TextField, '4861'), findsNothing);
      expect(find.text('Entered just now'), findsOneWidget);
      expect(hint(tester), '4861.0');
    });

    for (final (feet, shown) in [
      (4861.77, '4861.7'),
      (4861.70, '4861.7'),
      (4861.799, '4861.7'),
    ]) {
      testWidgets('rounds a gauge level of $feet down to $shown', (
        tester,
      ) async {
        final gauge = SavedLevel(feet, LevelSource.usgs, noon);
        await show(tester, savedGaugeLevel: gauge);
        expect(hint(tester), shown);
      });
    }

    testWidgets('shows every tenth in the lake range as itself', (
      tester,
    ) async {
      await show(tester);
      final wrong = <String>[];
      for (var tenths = 47514; tenths <= 48987; tenths++) {
        // Each return to the app looks it up again.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        lookups.last.complete(SavedLevel(tenths / 10, LevelSource.usgs, now));
        // One for the answer to arrive, and one to draw it.
        await tester.pump();
        await tester.pump();
        final expected = '${tenths ~/ 10}.${tenths % 10}';
        if (hint(tester) != expected) wrong.add(expected);
      }
      expect(wrong, isEmpty);
    });
  });

  group('the line for the end of the level', () {
    // By the phone's own clock, wherever the test runs.
    final midday = DateTime(2027, 6, 1, 12);
    final shortLived = lakeOf([
      [1400],
    ], maxLevelAgeHours: 3);
    final line = find.textContaining('Applied until');

    SavedLevel gauge(DateTime useUntil) =>
        SavedLevel(4861.7, LevelSource.state, midday, useUntil: useUntil);

    setUp(() => now = midday);

    testWidgets('has the time alone for a typed level that ends today', (
      tester,
    ) async {
      await show(
        tester,
        onLake: shortLived,
        savedLevel: SavedLevel(4861.7, LevelSource.typed, midday),
      );

      expectRow('Water level', 'Entered just now');
      expectRow('Water level', 'Applied until 3:00 PM');
    });

    testWidgets('has the date for a typed level that ends another day', (
      tester,
    ) async {
      await show(
        tester,
        savedLevel: SavedLevel(4861.7, LevelSource.typed, midday),
      );

      expectRow('Water level', 'Applied until Jun 8, 12:00 PM');
    });

    testWidgets('has the end the server gives for a gauge level', (
      tester,
    ) async {
      await show(tester, savedGaugeLevel: gauge(DateTime(2027, 6, 1, 23, 59)));
      expectRow('Water level', 'Applied until 11:59 PM');

      lookups.last.complete(gauge(DateTime(2027, 6, 2)));
      await tester.pump();
      await tester.pump();
      expectRow('Water level', 'Applied until Jun 2, 12:00 AM');
      expect(line, findsOneWidget);
    });

    testWidgets('has the limit of the lake when that comes first', (
      tester,
    ) async {
      await show(
        tester,
        onLake: shortLived,
        savedGaugeLevel: gauge(DateTime(2027, 6, 2)),
      );

      expectRow('Water level', 'Applied until 3:00 PM');
    });

    testWidgets('leaves out the date once it is that day', (tester) async {
      await show(tester, savedGaugeLevel: gauge(DateTime(2027, 6, 2, 9)));
      expectRow('Water level', 'Applied until Jun 2, 9:00 AM');

      now = DateTime(2027, 6, 2, 0, 1);
      await tester.pump(const Duration(seconds: 1));
      expectRow('Water level', 'Applied until 9:00 AM');
    });

    testWidgets('has 24 hours on a phone that is set to them', (tester) async {
      tester.platformDispatcher.alwaysUse24HourFormatTestValue = true;
      addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
      await show(tester, savedGaugeLevel: gauge(DateTime(2027, 6, 1, 17, 5)));

      expectRow('Water level', 'Applied until 17:05');
    });

    testWidgets('changes as a level is typed', (tester) async {
      await show(tester, savedGaugeLevel: gauge(DateTime(2027, 6, 1, 17)));
      expectRow('Water level', 'Applied until 5:00 PM');

      await tester.enterText(levelField, '4860');
      await tester.pump(typingPause);
      expectRow('Water level', 'Applied until Jun 8, 12:00 PM');
      expect(line, findsOneWidget);
    });

    testWidgets('is not there without a level', (tester) async {
      await show(tester);

      expect(line, findsNothing);
    });

    testWidgets('goes when the level ends', (tester) async {
      final end = DateTime(2027, 6, 1, 15);
      await show(tester, savedGaugeLevel: gauge(end));
      now = end;
      await tester.pump(const Duration(seconds: 1));
      expectRow('Water level', 'Applied until 3:00 PM');

      now = end.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(line, findsNothing);
    });
  });

  group('the clear icon', () {
    final clear = find.byTooltip('Clear the field');

    testWidgets('shows only with text in the field', (tester) async {
      await show(tester);
      expect(clear, findsNothing);

      await tester.enterText(levelField, '4');
      await tester.pump();
      expect(clear, findsOneWidget);
      expect(
        find.descendant(
          of: levelField,
          matching: find.byIcon(Icons.cancel_outlined),
        ),
        findsOneWidget,
      );
      await tester.enterText(levelField, '');
      await tester.pump();
      expect(clear, findsNothing);
    });

    for (final (name, theme) in [('light', lightTheme), ('dark', darkTheme)]) {
      testWidgets('stands out in the $name theme', (tester) async {
        await show(tester, savedLevel: typed, theme: theme);

        final icon = find.byIcon(Icons.cancel_outlined);
        final drawn = tester.widget<RichText>(
          find.descendant(of: icon, matching: find.byType(RichText)),
        );
        final surface = Theme.of(tester.element(icon)).colorScheme.surface;
        final a = drawn.text.style!.color!.computeLuminance();
        final b = surface.computeLuminance();
        expect(
          (max(a, b) + 0.05) / (min(a, b) + 0.05),
          greaterThanOrEqualTo(4.5),
        );
      });
    }

    testWidgets('empties the field and opens no keyboard', (tester) async {
      await show(tester, savedLevel: typed);
      await tester.tap(clear);
      await tester.pump();

      expect(find.widgetWithText(TextField, '4861.7'), findsOneWidget);
      expect(tester.widget<TextField>(levelField).controller!.text, isEmpty);
      expect(find.text('Entered just now'), findsOneWidget);
      expect(clear, findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.pump(typingPause);
      expect(stored, isEmpty);
    });

    testWidgets('keeps the saved level when tapped mid-typing', (tester) async {
      final gauge = SavedLevel(4860.2, LevelSource.usgs, noon);
      await show(tester, savedLevel: typed, savedGaugeLevel: gauge);
      await tester.enterText(levelField, '48');
      await tester.pump();
      await tester.tap(clear);
      await tester.pump(typingPause);

      expect(stored, isEmpty);
      final field = tester.widget<TextField>(levelField);
      expect(field.controller!.text, isEmpty);
      expect(field.decoration!.hintText, '4861.7');
      expect(find.text('Entered just now'), findsOneWidget);
    });

    testWidgets('keeps the keyboard open while typing', (tester) async {
      await show(tester);
      await tester.enterText(levelField, '48');
      await tester.pump();
      await tester.tap(clear);
      await tester.pump(typingPause);

      expect(tester.testTextInput.isVisible, isTrue);
      expect(find.textContaining('Enter 47'), findsNothing);
      expect(stored, everyElement(isNull));
    });
  });

  group("the gauge's own number", () {
    /// A lake with the range and the gauge of a real one.
    Lake lakeLike(String id) {
      final real = bundledInfo(id);
      final lake = jsonDecode(lakeJson(cols: 1)) as Map<String, Object?>;
      (lake['grid'] as Map)['base_ft'] = real.minLevelFt;
      lake['level_ft'] = {'min': real.minLevelFt, 'max': real.maxLevelFt};
      lake['gauge'] = {
        ...hourlyGauge,
        'sources': [
          {'kind': 'state', 'station': 'LOCAL', 'zero_ft': real.gaugeZeroFt},
        ],
      };
      return Lake.decode(
        jsonEncode(lake),
        gzipGrid([
          [0],
        ]),
      );
    }

    for (final (id, feet, number, typedLine, gaugeLine, depth, refusal) in [
      (
        'clear-creek',
        8861.44,
        '30.24',
        '8861.4 ft (gauge 30.2)',
        '8861.44 ft (gauge 30.24)',
        '22 ft',
        'Enter 8839.2 to 8883.0 ft, or 8.0 to 51.8 on the gauge.',
      ),
      (
        'lake-isabel',
        8476.39,
        '72.89',
        '8476.3 ft (gauge 72.8)',
        '8476.39 ft (gauge 72.89)',
        '22 ft',
        'Enter 8453.5 to 8477.5 ft, or 50.0 to 74.0 on the gauge.',
      ),
    ]) {
      testWidgets('is taken at $id, and so is the elevation', (tester) async {
        final onLake = lakeLike(id);
        await show(tester, onLake: onLake);
        await fixAt(tester, 0);
        await tester.enterText(levelField, number);
        await tester.pump(typingPause);

        expect(readout(depth), findsOneWidget);
        expectRow('Water level', typedLine);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        final typed = tester.widget<TextField>(levelField).controller!.text;
        expect(typed, typedLine.split(' ').first);

        await tester.enterText(levelField, '$feet');
        await tester.pump(typingPause);
        expect(readout(depth), findsOneWidget);
        expectRow('Water level', typedLine);

        // Between the scales.
        await tester.enterText(levelField, '1000');
        await tester.pump(typingPause);
        expect(find.text(refusal), findsOneWidget);
        expectRow('Water level', typedLine);
        expect(stored, hasLength(2));
      });

      testWidgets(
        'is stored as an elevation at $id, and back after a restart',
        (tester) async {
          final onLake = lakeLike(id);
          await show(tester, onLake: onLake);
          await tester.enterText(levelField, number);
          await tester.pump(typingPause);
          final kept = stored.single!;
          expect('${kept.feet}', typedLine.split(' ').first);
          expect(kept.source, LevelSource.typed);

          await tester.pumpWidget(const SizedBox());
          location = StreamController();
          final read = SavedLevel.fromJson(kept.toJson());
          await show(tester, onLake: onLake, savedLevel: read);
          expectRow('Water level', typedLine);
          expect(stored, hasLength(1));
        },
      );

      testWidgets('is beside the level of the gauge at $id', (tester) async {
        await show(
          tester,
          onLake: lakeLike(id),
          savedGaugeLevel: SavedLevel(feet, LevelSource.state, noon),
        );
        expectRow('Water level', gaugeLine);
      });
    }

    testWidgets('is not taken or shown where there is no zero', (tester) async {
      await show(tester, savedLevel: typed);
      expect(find.textContaining('(gauge'), findsNothing);
      await tester.enterText(levelField, '30.24');
      await tester.pump(typingPause);

      expect(find.text('Enter 4751.7 to 4898.7 ft.'), findsOneWidget);
      expect(stored, isEmpty);
    });
  });

  group('the lake gauge', () {
    final read = SavedLevel(4861.74, LevelSource.usgs, noon);

    String hint(WidgetTester tester) =>
        tester.widget<TextField>(levelField).decoration!.hintText!;

    Future<void> answer(WidgetTester tester, SavedLevel? level) async {
      lookups.last.complete(level);
      await tester.pump();
      await tester.pump();
    }

    Future<void> comeBack(WidgetTester tester) async {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
    }

    /// The row of the water level, and whatever is under it.
    List<Widget> levelRows(WidgetTester tester) {
      final column = tester.widget<Column>(
        find
            .ancestor(of: row('Water level'), matching: find.byType(Column))
            .first,
      );
      return column.children;
    }

    /// No hint and no line, but still the unit.
    void expectAnEmptyRow(WidgetTester tester) {
      expect(levelRows(tester), [tester.widget(row('Water level'))]);
      final field = tester.widget<TextField>(levelField);
      expect(field.decoration!.hintText, isNull);
      expect(field.controller!.text, isEmpty);
      expect(
        find.descendant(of: levelField, matching: find.text('ft')),
        findsOneWidget,
      );
    }

    void expectTheRowAndLine(WidgetTester tester, String line) {
      expect(levelRows(tester), [tester.widget(row('Water level'))]);
      expectRow('Water level', line);
    }

    /// The gauge's level in the empty field, and where it came from.
    void expectTheGauge(WidgetTester tester, String level, String line) {
      expectTheRowAndLine(tester, line);
      expect(hint(tester), level);
      expect(find.text(level), findsOneWidget);
      expect(tester.widget<TextField>(levelField).controller!.text, isEmpty);
      expect(find.textContaining(' gauge, '), findsOneWidget);
    }

    testWidgets('shows its level, with its source and age', (tester) async {
      await show(tester);
      await fixAt(tester, 0);
      expectAnEmptyRow(tester);
      expect(asksForLevel, findsOneWidget);

      await answer(tester, read);

      expectTheGauge(tester, '4861.7', 'USGS gauge, just now');
      expect(asksForLevel, findsNothing);
      expect(readout('21 ft'), findsOneWidget);
      expect(stored, isEmpty);
    });

    testWidgets('shows a saved level as its own until the lookup ends', (
      tester,
    ) async {
      now = noon.add(const Duration(days: 6));
      await show(tester, savedGaugeLevel: read);
      await fixAt(tester, 0);
      expectTheGauge(tester, '4861.7', 'USGS gauge, 6 days ago');
      expect(readout('21 ft'), findsOneWidget);
      final before = tester.getRect(row('Water level'));

      final newer = SavedLevel(4862.7, LevelSource.state, now);
      await answer(tester, newer);

      expectTheGauge(tester, '4862.7', 'State gauge, just now');
      expect(readout('22 ft'), findsOneWidget);
      expect(tester.getRect(row('Water level')), before);
    });

    testWidgets('stays in the line until what is typed is used', (
      tester,
    ) async {
      await show(tester, savedGaugeLevel: read);
      await tester.enterText(levelField, '4870');
      await tester.pump();
      expect(find.text('USGS gauge, just now'), findsOneWidget);

      await tester.pump(typingPause);
      expect(find.text('USGS gauge, just now'), findsNothing);
      expect(find.text('Entered just now'), findsOneWidget);
    });

    testWidgets('a failure moves nothing', (tester) async {
      await show(tester, savedGaugeLevel: read);
      await fixAt(tester, 0);
      final before = tester.getRect(row('Water level'));
      await answer(tester, read);

      expectTheGauge(tester, '4861.7', 'USGS gauge, just now');
      expect(tester.getRect(row('Water level')), before);
    });

    for (final (age, line) in [
      (Duration.zero, 'USGS gauge, just now'),
      (const Duration(minutes: 40), 'USGS gauge, 40 minutes ago'),
      (const Duration(hours: 3), 'USGS gauge, 3 hours ago'),
      (const Duration(days: 2), 'USGS gauge, 2 days ago'),
      (const Duration(days: 7), 'USGS gauge, 7 days ago'),
    ]) {
      testWidgets('a failure leaves a saved level with "$line"', (
        tester,
      ) async {
        now = noon.add(age);
        await show(tester, savedGaugeLevel: read);
        await fixAt(tester, 0);
        await answer(tester, read);

        expectTheRowAndLine(tester, line);
        expect(hint(tester), '4861.7');
        expect(readout('21 ft'), findsOneWidget);
      });
    }

    testWidgets("names the state for the state's level", (tester) async {
      now = noon.add(const Duration(hours: 3));
      final level = SavedLevel(4861.7, LevelSource.state, noon);
      await show(tester, savedGaugeLevel: level);
      await answer(tester, level);

      expectTheRowAndLine(tester, 'State gauge, 3 hours ago');
    });

    testWidgets('a saved level goes when the lookup ends with none', (
      tester,
    ) async {
      await show(tester, savedGaugeLevel: read);
      await fixAt(tester, 0);
      await answer(tester, null);

      expectAnEmptyRow(tester);
      expect(asksForLevel, findsOneWidget);
    });

    testWidgets('a failure with nothing saved changes nothing', (tester) async {
      await show(tester);
      await fixAt(tester, 0);
      await answer(tester, null);

      expectAnEmptyRow(tester);
      expect(asksForLevel, findsOneWidget);
    });

    testWidgets('a saved level over 7 days old is not shown', (tester) async {
      now = noon.add(const Duration(days: 7, seconds: 1));
      await show(tester, savedGaugeLevel: read);
      await fixAt(tester, 0);

      expectAnEmptyRow(tester);
      expect(asksForLevel, findsOneWidget);
    });

    testWidgets('a level goes after 7 days with the app open', (tester) async {
      await show(tester);
      await answer(tester, read);
      now = noon.add(const Duration(days: 7));
      await tester.pump(const Duration(seconds: 1));
      expectTheGauge(tester, '4861.7', 'USGS gauge, 7 days ago');

      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expectAnEmptyRow(tester);
    });

    testWidgets('gives way to an entered level, with its line', (tester) async {
      await show(
        tester,
        savedLevel: SavedLevel(4850.5, LevelSource.typed, noon),
      );
      now = noon.add(const Duration(days: 2));
      await fixAt(tester, 0);
      await answer(tester, SavedLevel(4861.7, LevelSource.usgs, now));

      expect(find.widgetWithText(TextField, '4850.5'), findsOneWidget);
      expect(find.text('Entered 2 days ago'), findsOneWidget);
      expect(readout('10 ft'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear the field'));
      await tester.pump();
      expectTheRowAndLine(tester, 'Entered 2 days ago');
      expect(readout('10 ft'), findsOneWidget);
      expect(stored, isEmpty);
    });

    testWidgets('can be typed over', (tester) async {
      await show(tester);
      await fixAt(tester, 0);
      await answer(tester, read);
      await tester.enterText(levelField, '4870');
      await tester.pump(typingPause);

      expect(find.text('Entered just now'), findsOneWidget);
      expect(readout('30 ft'), findsOneWidget);
      expect(stored.single!.feet, 4870);

      await tester.enterText(levelField, '9');
      await tester.pump(typingPause);
      expect(find.text('Enter 4751.7 to 4898.7 ft.'), findsOneWidget);
      expect(find.text('Entered just now'), findsOneWidget);
      expect(readout('30 ft'), findsOneWidget);
      expect(stored, hasLength(1));

      await tester.enterText(levelField, '');
      await tester.pump(typingPause);
      expectTheRowAndLine(tester, 'Entered just now');
      expect(stored, hasLength(1));
    });

    testWidgets('leaves half-typed text alone', (tester) async {
      await show(tester);
      await tester.enterText(levelField, '48');
      await answer(tester, read);

      expect(find.widgetWithText(TextField, '48'), findsOneWidget);
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(levelField, '4870');
      await tester.pump(typingPause);
      expect(stored.single!.feet, 4870);
    });

    testWidgets('is asked again on each return', (tester) async {
      await show(tester);
      expect(lookups, hasLength(1));
      await answer(tester, null);
      expectAnEmptyRow(tester);

      now = noon.add(const Duration(minutes: 5));
      await comeBack(tester);
      expect(lookups, hasLength(2));
      await answer(tester, read);
      expectTheGauge(tester, '4861.7', 'USGS gauge, 5 minutes ago');
    });

    testWidgets('can take its level back for an older one', (tester) async {
      now = noon.add(const Duration(hours: 1));
      await show(tester, savedGaugeLevel: SavedLevel(4870, read.source, now));
      await answer(tester, read);

      expectTheGauge(tester, '4861.7', 'USGS gauge, 1 hour ago');
    });

    testWidgets('has a level only until the end the server gives', (
      tester,
    ) async {
      await show(tester);
      final end = noon.add(const Duration(hours: 5));
      await answer(
        tester,
        SavedLevel(4861.7, LevelSource.usgs, noon, useUntil: end),
      );
      now = end;
      await tester.pump(const Duration(seconds: 1));
      expectTheGauge(tester, '4861.7', 'USGS gauge, 5 hours ago');

      now = end.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expectAnEmptyRow(tester);
    });

    testWidgets('takes a reading older than one too far ahead to use', (
      tester,
    ) async {
      final ahead = noon.add(const Duration(days: 8));
      await show(
        tester,
        savedGaugeLevel: SavedLevel(4861.7, LevelSource.usgs, ahead),
      );
      await answer(tester, read);

      expectTheGauge(tester, '4861.7', 'USGS gauge, just now');
    });

    testWidgets('is asked each second, but for one answer at a time', (
      tester,
    ) async {
      await show(tester);
      await tester.pump(const Duration(seconds: 1));
      await comeBack(tester);
      expect(lookups, hasLength(1));

      await answer(tester, null);
      await tester.pump(const Duration(seconds: 1));
      expect(lookups, hasLength(2));
      await answer(tester, read);
      expectTheGauge(tester, '4861.7', 'USGS gauge, just now');
    });

    testWidgets('is asked again after an error in the code', (tester) async {
      final errors = <Object>[];
      await runZonedGuarded(() => show(tester), (e, _) => errors.add(e));
      lookups.last.completeError(StateError('broken'));
      await tester.pump();
      expect(errors, [isStateError]);

      await tester.pump(const Duration(seconds: 1));
      expect(lookups, hasLength(2));
      await answer(tester, read);
      expectTheGauge(tester, '4861.7', 'USGS gauge, just now');
    });

    testWidgets('keeps the age when a later lookup fails', (tester) async {
      await show(tester);
      await answer(tester, read);
      now = noon.add(const Duration(hours: 3));
      await comeBack(tester);
      await tester.pump(const Duration(seconds: 1));
      expectTheGauge(tester, '4861.7', 'USGS gauge, 3 hours ago');

      await answer(tester, read);
      expectTheRowAndLine(tester, 'USGS gauge, 3 hours ago');
      expect(hint(tester), '4861.7');
    });

    testWidgets('can answer after the screen closes', (tester) async {
      await show(tester);
      await tester.pumpWidget(const SizedBox());
      await answer(tester, read);

      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('has no button that sets a level', (tester) async {
    await show(tester);
    await fixAt(tester, 0);

    expect(find.textContaining('Set from GPS'), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('says the level is too low for a fast boat', (tester) async {
    await show(tester, savedLevel: typed);
    for (var second = 0; second <= 5; second++) {
      now = noon.add(Duration(seconds: second));
      expect(find.text(strings.levelTooLow), findsNothing);
      await fixAt(tester, 3, speedMps: 10);
    }
    // In place of the map.
    expect(
      find.text(
        'No depth: the level in use looks too low. Check the water level.',
      ),
      findsOneWidget,
    );
    expect(readout('Dry or very shallow'), findsNothing);
    expect(stored, isEmpty);

    now = now.add(const Duration(seconds: 1));
    await fixAt(tester, 0, speedMps: 10);
    expect(find.text(strings.levelTooLow), findsNothing);
    expect(readout('21 ft'), findsOneWidget);
  });

  group('a level typed while the level looks too low', () {
    /// Ends with the level refused: 10 mph over ground 1.7 ft deep.
    Future<void> refuse(WidgetTester tester) async {
      await show(tester, savedLevel: typed);
      for (var second = 0; second <= 5; second++) {
        now = noon.add(Duration(seconds: second));
        await fixAt(tester, 2, speedMps: 10);
      }
      expect(find.text(strings.levelTooLow), findsOneWidget);
    }

    Future<void> enter(WidgetTester tester, String level) async {
      await tester.tap(find.byTooltip('Clear the field'));
      await tester.pump();
      await tester.enterText(levelField, level);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }

    testWidgets('brings no depth back when it is the same level', (
      tester,
    ) async {
      await refuse(tester);
      await enter(tester, '4861.7');

      expect(stored.single!.feet, 4861.7);
      expect(find.text(strings.levelTooLow), findsOneWidget);
      expect(readout('1 ft'), findsNothing);
      now = now.add(const Duration(seconds: 1));
      await fixAt(tester, 2, speedMps: 10);
      expect(find.text(strings.levelTooLow), findsOneWidget);
      expect(readout('1 ft'), findsNothing);
    });

    testWidgets('ends the warning when it is clearly higher', (tester) async {
      await refuse(tester);
      await enter(tester, '4870');

      expect(find.text(strings.levelTooLow), findsNothing);
      expect(readout('10 ft'), findsOneWidget);
    });
  });

  testWidgets('drops every level at the age the lake gives', (tester) async {
    await show(
      tester,
      onLake: lakeOf([
        [1400],
      ], maxLevelAgeHours: 24),
      savedLevel: SavedLevel(4861.7, LevelSource.typed, noon),
      savedGaugeLevel: SavedLevel(
        4860.2,
        LevelSource.state,
        noon.add(const Duration(hours: 1)),
      ),
    );

    now = noon.add(const Duration(hours: 24));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Entered 1 day ago'), findsOneWidget);
    expect(stored, isEmpty);

    now = noon.add(const Duration(hours: 24, seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('State gauge, 23 hours ago'), findsOneWidget);
    expect(stored, [null]);

    now = noon.add(const Duration(hours: 25, seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('gauge, '), findsNothing);
  });

  // With a gauge level 10 ft over the floor, and with none.
  for (final (name, gauge, after) in [
    ('the gauge takes over', 4870.0, readout('10 ft')),
    ('there is none', null, asksForLevel),
  ]) {
    testWidgets('drops the too low warning when its level ends and $name', (
      tester,
    ) async {
      await show(
        tester,
        savedLevel: SavedLevel(
          4861,
          LevelSource.typed,
          noon.subtract(lake.maxLevelAge - const Duration(seconds: 5)),
        ),
        savedGaugeLevel: gauge == null
            ? null
            : SavedLevel(gauge, LevelSource.usgs, noon),
      );
      for (var second = 0; second <= 5; second++) {
        now = noon.add(Duration(seconds: second));
        await fixAt(tester, 2, speedMps: 10);
      }
      expect(find.text(strings.levelTooLow), findsOneWidget);

      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(strings.levelTooLow), findsNothing);
      expect(after, findsOneWidget);
    });
  }

  testWidgets('does not count rough fixes toward the too low warning', (
    tester,
  ) async {
    await show(tester, savedLevel: typed);
    Future<void> fix(int second, double accuracyM) async {
      now = noon.add(Duration(seconds: second));
      await fixAt(tester, 3, accuracyM: accuracyM, speedMps: 10);
    }

    for (var second = 0; second < 5; second++) {
      await fix(second, 500);
    }
    await fix(5, 5);
    expect(find.text(strings.levelTooLow), findsNothing);
    expect(readout('Dry or very shallow'), findsOneWidget);

    await fix(10, 5);
    expect(find.text(strings.levelTooLow), findsOneWidget);
  });

  group('the menu', () {
    setUp(
      () => PackageInfo.setMockInitialValues(
        appName: 'Colorado Lake Depths',
        packageName: 'com.roguetinkerer.lakes',
        version: '1.2.3',
        buildNumber: '45',
        buildSignature: '',
      ),
    );

    testWidgets('lists its pages in order', (tester) async {
      await show(
        tester,
        lakes: [bundledInfo('pueblo'), bundledInfo('shadow-mountain')],
      );
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      expect(
        tester
            .widgetList<ListTile>(
              find.descendant(
                of: find.byType(Drawer),
                matching: find.byType(ListTile),
              ),
            )
            .map((tile) => (tile.title! as Text).data),
        [
          'Pueblo Reservoir',
          'Shadow Mountain Lake',
          'Settings',
          'About',
          'Help',
          'Terms of service',
          'Privacy policy',
          'Licenses',
        ],
      );
    });

    for (final (title, page) in [
      ('Settings', find.byType(SettingsPage)),
      ('About', find.byType(AboutPage)),
      ('Help', find.byType(HelpPage)),
      ('Terms of service', find.text('Colorado Lake Depths: Terms of Service')),
      ('Privacy policy', find.text('Colorado Lake Depths: Privacy Policy')),
      ('Licenses', find.byType(LicensePage)),
    ]) {
      testWidgets('opens $title and comes back', (tester) async {
        await show(tester);
        await openFromMenu(tester, title);
        expect(page, findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(page, findsNothing);
        expect(find.byType(Drawer), findsNothing);
        expect(find.byIcon(Icons.anchor).hitTestable(), findsOneWidget);
      });
    }

    testWidgets('has the licenses, with our own and the survey\'s', (
      tester,
    ) async {
      registerLicenses();
      addTearDown(LicenseRegistry.reset);
      // Or the next test would wait forever on the copy that this one cached.
      addTearDown(rootBundle.clear);
      await show(tester);
      await openFromMenu(tester, 'Licenses');

      expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'Colorado Lake Depths'));
      await tester.pumpAndSettle();
      // Tall enough that the list builds all of ours at once.
      tester.view.physicalSize = const Size(360, 3000);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Pueblo Reservoir (Colorado)'),
        findsOneWidget,
      );
      for (final text in [
        strings.usgsCredit('USGS-07099350'),
        strings.usgsNote,
        strings.stateCredit('PUERESCO', fromUsgs: 'USGS-07099350'),
        strings.stateCredit('SHARESCO'),
        strings.stateDisclaimer,
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      await tester.scrollUntilVisible(
        find.textContaining('Mozilla Public License Version 2.0'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
    });

    testWidgets('has the license of the font', (tester) async {
      registerLicenses();
      addTearDown(LicenseRegistry.reset);
      // Or the next test would wait forever on the copy that this one cached.
      addTearDown(rootBundle.clear);
      await show(tester);
      await openFromMenu(tester, 'Licenses');

      final font = find.widgetWithText(ListTile, 'Inter');
      await tester.scrollUntilVisible(
        font,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(font);
      await tester.pumpAndSettle();
      expect(find.textContaining('The Inter Project Authors'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('SIL OPEN FONT LICENSE Version 1.1'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
    });
  });

  group('the keyboard stays away', () {
    final title = find.text('Test Lake');
    final info = find.byTooltip('Explain ${strings.levelLabel}');

    bool fieldFocused(WidgetTester tester) => tester
        .widget<EditableText>(
          find.descendant(of: levelField, matching: find.byType(EditableText)),
        )
        .focusNode
        .hasFocus;

    void expectNoKeyboard(WidgetTester tester) {
      expect(fieldFocused(tester), isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
    }

    Future<void> tapField(WidgetTester tester) async {
      await tester.ensureVisible(levelField);
      await tester.pumpAndSettle();
      await tester.tap(levelField);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
    }

    /// Opens a circled i and closes it again.
    Future<void> read(WidgetTester tester, Finder icon) async {
      await tester.ensureVisible(icon);
      await tester.pumpAndSettle();
      await tester.tap(icon);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }

    testWidgets('after a circled i, once the field is left', (tester) async {
      await show(tester, savedLevel: typed);
      compass.add(45);
      await fixAt(tester, 0, accuracyM: 6);
      await tester.pumpAndSettle();

      await tapField(tester);
      await tester.tap(title);
      await tester.pumpAndSettle();
      await read(tester, info);
      expectNoKeyboard(tester);
    });

    testWidgets('after a circled i on a fresh screen', (tester) async {
      await show(tester, savedLevel: typed);
      await fixAt(tester, 0, accuracyM: 6);
      await tester.pumpAndSettle();

      await read(tester, info);
      expectNoKeyboard(tester);
    });

    testWidgets('after a circled i tapped while typing', (tester) async {
      await show(tester, savedLevel: typed);
      await fixAt(tester, 0, accuracyM: 6);
      await tapField(tester);
      await tester.enterText(levelField, '4870');
      await read(tester, info);

      expectNoKeyboard(tester);
      expect(stored.single!.feet, 4870);
    });

    for (final page in ['Help', 'About']) {
      testWidgets('after $page, once the field is left', (tester) async {
        await show(tester);
        await tapField(tester);
        await tester.tap(title);
        await tester.pumpAndSettle();
        await openFromMenu(tester, page);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await openPanel(tester);

        expectNoKeyboard(tester);
      });
    }

    testWidgets('after the menu is opened and closed', (tester) async {
      await show(tester);
      await tapField(tester);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(350, 400));
      await tester.pumpAndSettle();

      expect(find.byType(Drawer), findsNothing);
      await openPanel(tester);
      expectNoKeyboard(tester);
    });
  });

  testWidgets('the circled i explains the level', (tester) async {
    await show(tester, savedLevel: typed);
    expect(find.byType(InfoButton), findsOneWidget);
    expect(find.text(strings.levelInfo('7 days')), findsNothing);
    await tester.tap(find.byTooltip('Explain ${strings.levelLabel}'));
    await tester.pumpAndSettle();
    expect(find.text(strings.levelInfo('7 days')), findsOneWidget);
  });

  testWidgets('buttons and fields are large and labeled', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, savedLevel: typed);
    await fixAt(tester, 0);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(
      tester.getSemantics(levelField),
      isSemantics(isTextField: true, label: strings.levelLabel),
    );
    semantics.dispose();
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('fits a narrow phone at text scale $scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester);
      compass.add(45);
      await fixAt(tester, 0);
      expect(tester.takeException(), isNull);
      lookups.last.complete(SavedLevel(4861.7, LevelSource.usgs, noon));
      await fixAt(tester, 0, accuracyM: 60, speedMps: 8.94, courseDeg: 274);
      expect(tester.takeException(), isNull);
    });
  }
}
