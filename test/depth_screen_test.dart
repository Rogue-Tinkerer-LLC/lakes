import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonar/about_page.dart';
import 'package:sonar/compass.dart';
import 'package:sonar/depth_map.dart';
import 'package:sonar/depth_screen.dart';
import 'package:sonar/format.dart';
import 'package:sonar/heading.dart';
import 'package:sonar/help_page.dart';
import 'package:sonar/info_button.dart';
import 'package:sonar/level.dart';
import 'package:sonar/location.dart';
import 'package:sonar/strings.dart' as strings;
import 'package:sonar/theme.dart';

import 'fixtures.dart';

void main() {
  setUpAll(loadRoboto);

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
  late List<SavedLevel> storedGauge;

  /// Each lookup of the gauge, for the test to answer.
  late List<Completer<SavedLevel?>> lookups;

  setUp(() {
    location = StreamController();
    compass = StreamController.broadcast();
    now = noon;
    stored = [];
    storedGauge = [];
    lookups = [];
  });

  Future<void> show(
    WidgetTester tester, {
    SavedLevel? savedLevel,
    SavedLevel? savedGaugeLevel,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: DepthScreen(
          lake: lake,
          location: location.stream,
          compass: compass.stream,
          savedLevel: savedLevel,
          onLevelChanged: stored.add,
          savedGaugeLevel: savedGaugeLevel,
          fetchGaugeLevel: () {
            lookups.add(Completer());
            return lookups.last.future;
          },
          onGaugeLevelChanged: storedGauge.add,
          now: () => now,
        ),
      ),
    );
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

  /// The large reading, not the same number in a row.
  Finder depth(String text) =>
      find.descendant(of: find.byType(FittedBox), matching: find.text(text));

  /// In place of the depth. The map asks for it too.
  final asksForLevel = find.byElementPredicate(
    (element) =>
        element.widget is Text &&
        (element.widget as Text).data == 'Enter the water level.' &&
        element.findAncestorWidgetOfExactType<DepthMap>() == null,
  );

  void expectRow(String label, String value) => expect(
    find.descendant(of: row(label), matching: find.text(value)),
    findsOneWidget,
    reason: label,
  );

  void expectHeading(String text) => expect(
    find.descendant(of: find.byType(Compass), matching: find.text(text)),
    findsOneWidget,
  );

  /// Where the dial is turned to.
  double dial(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<CompassPainter>()
      .single
      .heading!;

  final levelField = fieldIn(strings.levelLabel);
  final typed = SavedLevel(4861.7, LevelSource.typed, noon);

  testWidgets('always shows the name and a caution', (tester) async {
    await show(tester);

    expect(find.text('Lake Pueblo Map and Depth Finder'), findsOneWidget);
    expect(
      find.text('Estimate only. Not for navigation.').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('shows every reading for a moving boat', (tester) async {
    await show(tester, savedLevel: typed);
    now = noon.add(const Duration(days: 2));
    await fixAt(tester, 0, accuracyM: 6, speedMps: 8.94, courseDeg: 274);

    expect(depth('21 ft'), findsOneWidget);
    expectRow('Shallow', '11\u00a0ft within a 20\u00a0ft radius');
    expect(find.textContaining('GPS accuracy is poor'), findsNothing);
    expect(find.widgetWithText(TextField, '4861.7'), findsOneWidget);
    expect(find.text('Entered 2 days ago'), findsOneWidget);
    expectRow('Speed', '20 mph');
    expect(find.text('Heading'), findsNothing);
    expectHeading('267° W');
    expectRow('Position', '38°16\'12.0"N');
    expectRow('Position', '104°46\'48.0"W');
    expect(find.text('Accuracy'), findsNothing);
    final tops = [
      for (final label in ['Speed', 'Position'])
        tester.getTopLeft(row(label)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.textContaining('Lake floor'), findsNothing);
  });

  testWidgets('says when a spot nearby is dry', (tester) async {
    await show(tester, savedLevel: SavedLevel(4849, LevelSource.typed, noon));
    await fixAt(tester, 0, accuracyM: 6);

    expect(depth('9 ft'), findsOneWidget);
    expectRow('Shallow', 'Dry within a 20\u00a0ft radius');
  });

  // The search always counts the cell the boat is in.
  for (final (accuracyM, feet) in [(0.0, 0), (1.0, 3), (2.0, 7)]) {
    testWidgets('shows Shallow with a fix good to $accuracyM m', (
      tester,
    ) async {
      await show(tester, savedLevel: typed);
      await fixAt(tester, 0, accuracyM: accuracyM);

      expect(depth('21 ft'), findsOneWidget);
      expectRow('Shallow', '21\u00a0ft within a $feet\u00a0ft radius');
    });
  }

  testWidgets('says when GPS accuracy is past the search', (tester) async {
    await show(tester, savedLevel: typed);
    const warning =
        'GPS accuracy is poor: 197 ft. The boat could be outside the 98 ft '
        'searched for the shallowest spot.';

    await fixAt(tester, 0, accuracyM: 30);
    expect(find.textContaining('within a 98\u00a0ft radius'), findsOneWidget);
    expect(find.textContaining('GPS accuracy is poor'), findsNothing);

    await fixAt(tester, 0, accuracyM: 60);
    expect(find.textContaining('within a 98\u00a0ft radius'), findsOneWidget);
    expect(find.text(warning), findsOneWidget);
  });

  testWidgets('shows the compass when still', (tester) async {
    await show(tester, savedLevel: typed);
    compass.add(45);
    await tester.pump();
    await fixAt(tester, 0, speedMps: 0, courseDeg: 274);

    expectHeading('45° NE');
  });

  testWidgets('the compass follows the phone without waiting', (tester) async {
    await show(tester);
    expectHeading('No heading');

    compass.add(45);
    await tester.pump();
    await tester.pump();
    expectHeading('45° NE');

    compass.addError(Exception('no sensor'));
    await tester.pump();
    await tester.pump();
    expectHeading('No heading');
  });

  testWidgets('the compass holds still as the boat sets off', (tester) async {
    await show(tester);
    compass.add(82.76);
    await fixAt(tester, 0, speedMps: 0, courseDeg: 90);
    expectHeading('83° E');
    await tester.pumpAndSettle();
    final still = dial(tester);

    await fixAt(tester, 0, speedMps: 8.94, courseDeg: 90);
    await tester.pumpAndSettle();
    expectHeading('83° E');
    expect(dial(tester), closeTo(still, 1e-9));
  });

  group('the source of the heading', () {
    // The phone points north, and the boat goes east.
    const phone = '0° N';
    const course = '83° E';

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
      expectHeading(phone);

      for (final mph in [2.1, 1.9, 2.1, 1.9, 1.6, 2.1, 1.5]) {
        await goAt(tester, mph);
        expectHeading(course);
      }
      for (final mph in [1.4, 1.9, 1.5, 2.0, 1.9]) {
        await goAt(tester, mph);
        expectHeading(phone);
      }
      await goAt(tester, 2.01);
      expectHeading(course);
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
        expectHeading(course);

        await lose(tester);
        expectHeading(phone);
        await goAt(tester, 1.9);
        expectHeading(phone);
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
      expectHeading('No heading');
      await tester.pump(const Duration(seconds: 1));
      expect(find.bySemanticsLabel('No heading'), findsOneWidget);

      compass.add(200);
      await tester.pump();
      await tester.pump();
      expectHeading('200° S');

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

    testWidgets('a moving boat keeps its heading', (tester) async {
      await show(tester);
      compass.add(45);
      await fixAt(tester, 0, speedMps: 8.94, courseDeg: 274);
      await go(tester, away);
      await go(tester, back);

      expectHeading('267° W');
    });
  });

  testWidgets('the dial rests when the phone does', (tester) async {
    await show(tester);
    compass.add(359.99);
    await tester.pumpAndSettle();
    var paints = 0;
    debugOnProfilePaint = (object) {
      if (object is RenderCustomPaint && object.painter is CompassPainter) {
        paints++;
      }
    };
    addTearDown(() => debugOnProfilePaint = null);

    for (var sample = 0; sample < 25; sample++) {
      compass.add(sample.isEven ? 0.01 : 359.99);
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }
    debugOnProfilePaint = null;

    // One a second, along with the rest of the screen.
    expect(paints, lessThanOrEqualTo(5));
  });

  testWidgets('the dial ignores jitter under a degree', (tester) async {
    await show(tester);
    compass.add(90);
    await tester.pumpAndSettle();

    for (var sample = 0; sample < 30; sample++) {
      compass.add(sample.isEven ? 90.4 : 89.6);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(dial(tester), closeTo(90, 0.001));
    }

    compass.add(91.5);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(dial(tester), closeTo(91.5, 0.001));
  });

  testWidgets('the dial keeps up with a slow turn', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    compass.add(355);
    await tester.pumpAndSettle();

    for (var turned = 0.5; turned <= 20; turned += 0.5) {
      final heading = (355 + turned) % 360;
      compass.add(heading);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(turnBetween(dial(tester), heading).abs(), lessThan(1));
      expectHeading(formatHeading(dial(tester) % 360));
    }

    await tester.pump(const Duration(seconds: 1));
    final spoken = spokenHeading(dial(tester) % 360);
    expect(find.bySemanticsLabel('Heading $spoken'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the compass goes back to the phone when fixes stop', (
    tester,
  ) async {
    await show(tester);
    compass.add(45);
    await fixAt(tester, 0, speedMps: 8.94, courseDeg: 274);
    expectHeading('267° W');

    now = now.add(const Duration(seconds: 16));
    await tester.pump(const Duration(seconds: 1));
    expectHeading('45° NE');
  });

  testWidgets('the compass is one label for a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);
    expect(
      tester.getSemantics(find.byType(Compass)),
      isSemantics(label: 'No heading', isLiveRegion: false),
    );

    compass.add(257);
    await tester.pump(const Duration(seconds: 1));
    expect(
      tester.getSemantics(find.byType(Compass)),
      isSemantics(label: 'Heading 257 degrees, west', isLiveRegion: false),
    );
    expect(find.bySemanticsLabel(RegExp('°')), findsNWidgets(0));

    // The dial is live, but the words wait for the next second.
    compass.add(200);
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump(const Duration(milliseconds: 10));
    expectHeading('200° S');
    expect(find.bySemanticsLabel('Heading 257 degrees, west'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel('Heading 200 degrees, south'), findsOneWidget);
    semantics.dispose();
  });

  for (final (size, textScale, scrolls) in [
    (const Size(360, 740), 1.0, false),
    (const Size(740, 360), 1.0, true),
    (const Size(360, 740), 2.0, true),
  ]) {
    testWidgets('the compass ${scrolls ? 'scrolls' : 'stays in view'} at $size '
        'and text scale $textScale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester);
      tester.view.physicalSize = size;
      await fixAt(tester, 0, accuracyM: 6);

      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Compass),
        ),
        scrolls ? findsOneWidget : findsNothing,
      );
      await tester.ensureVisible(find.byType(Compass));
      await tester.pumpAndSettle();
      expect(find.text('No heading').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('says why there is no fix', (tester) async {
    await show(tester, savedLevel: typed);
    expect(find.text('Waiting for GPS.'), findsOneWidget);

    for (final (reason, text) in [
      (NoFixReason.locationOff, strings.locationOff),
      (NoFixReason.permissionDenied, strings.permissionDenied),
      (NoFixReason.approximateOnly, strings.approximateOnly),
    ]) {
      location.add(NoFix(reason));
      await tester.pump();
      await tester.pump();
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('drops an old depth when fixes stop', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 0);
    expect(depth('21 ft'), findsOneWidget);

    now = now.add(const Duration(seconds: 16));
    await tester.pump(const Duration(seconds: 1));

    expect(depth('21 ft'), findsNothing);
    expect(
      find.text(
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
    expect(depth('21 ft'), findsOneWidget);
    now = now.subtract(const Duration(hours: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(depth('21 ft'), findsNothing);
    expect(row(strings.speedLabel), findsNothing);
    expect(row(strings.positionLabel), findsNothing);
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
    expect(depth('21 ft'), findsOneWidget);
    expect(depth('11 ft'), findsNothing);

    // The ignored one did not count as hearing from the GPS.
    now = noon.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('was 16 seconds ago.'), findsOneWidget);

    // With nothing held, an earlier stamp is all there is.
    await stamped(1, 1);
    expect(depth('11 ft'), findsOneWidget);
  });

  testWidgets('shows no depth without a level', (tester) async {
    await show(tester);
    await fixAt(tester, 0);

    expect(asksForLevel, findsOneWidget);
    // No large reading.
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Text && widget.style?.fontSize == 112,
      ),
      findsNothing,
    );
    expect(row(strings.shallowestLabel), findsNothing);
  });

  testWidgets('never shows a negative depth', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 3);

    expect(depth('Dry or very shallow'), findsOneWidget);
  });

  testWidgets('shows no reading off the grid', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 4);

    expect(
      find.text(
        'The survey does not cover this spot, so there is no depth here.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows no depth for a very rough position', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 0, accuracyM: 500);

    expect(
      find.text(
        'GPS is too rough here to give a depth. It is only accurate to 1641 '
        'ft.',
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
    expect(depth('20 ft'), findsOneWidget);
    expect(find.textContaining('Entered'), findsNothing);
  });

  testWidgets('forgets a level that ended while closed', (tester) async {
    now = noon.add(const Duration(days: 8));
    final gauge = SavedLevel(4860.2, LevelSource.usgs, now);
    await show(tester, savedLevel: typed, savedGaugeLevel: gauge);

    expect(stored, [null]);
    // The gauge level stays, and is in use.
    expect(find.text('4860.2'), findsOneWidget);
    expect(storedGauge, isEmpty);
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
      expect(depth('30 ft'), findsOneWidget);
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
      await tester.tap(find.text('Lake Pueblo Map and Depth Finder'));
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
        await tester.tap(find.text('Lake Pueblo Map and Depth Finder'));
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
      await tester.tap(find.text('Lake Pueblo Map and Depth Finder'));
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
      await tester.tap(find.text('Lake Pueblo Map and Depth Finder'));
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
        expect(depth('21 ft'), findsOneWidget);
        expect(find.widgetWithText(TextField, text), findsOneWidget);
        expect(stored, isEmpty);
      }

      await tester.enterText(levelField, '4850.2');
      await tester.pump(typingPause);
      expect(find.text(range), findsNothing);
      expect(depth('10 ft'), findsOneWidget);
      expect(stored.single!.feet, 4850.2);
    });

    for (final (name, finish) in [
      (
        'done',
        (WidgetTester tester) =>
            tester.testTextInput.receiveAction(TextInputAction.done),
      ),
      (
        'left',
        (WidgetTester tester) =>
            tester.tap(find.text('Lake Pueblo Map and Depth Finder')),
      ),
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
      expect(depth('21 ft'), findsOneWidget);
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
        expect(depth('21 ft'), findsOneWidget);
        expect(stored, isEmpty);

        await tester.enterText(levelField, '4850.2');
        await tester.pump(typingPause);
        expect(depth('10 ft'), findsOneWidget);
        expect(stored.single!.feet, 4850.2);
      });

      for (final (name, finish) in [
        (
          'done',
          (WidgetTester tester) =>
              tester.testTextInput.receiveAction(TextInputAction.done),
        ),
        (
          'left',
          (WidgetTester tester) =>
              tester.tap(find.text('Lake Pueblo Map and Depth Finder')),
        ),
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
        // Each return to the app, once the interval is up, asks the gauge.
        now = now.add(gaugeInterval);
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

    /// Everything in the column between the map and the horizontal rule.
    List<Widget> aboveTheRule(WidgetTester tester) {
      final column = tester.widget<Column>(
        find
            .ancestor(of: row('Water level'), matching: find.byType(Column))
            .first,
      );
      final rule = column.children.indexWhere((child) => child is Divider);
      return column.children.sublist(0, rule);
    }

    void expectOnlyTheRow(WidgetTester tester, String level) {
      expect(aboveTheRule(tester), [tester.widget(row('Water level'))]);
      expect(hint(tester), level);
      expect(find.text(level), findsOneWidget);
      expect(tester.widget<TextField>(levelField).controller!.text, isEmpty);
      expect(find.textContaining(' gauge, '), findsNothing);
    }

    /// No hint and no line, but still the unit.
    void expectAnEmptyRow(WidgetTester tester) {
      expect(aboveTheRule(tester), [tester.widget(row('Water level'))]);
      final field = tester.widget<TextField>(levelField);
      expect(field.decoration!.hintText, isNull);
      expect(field.controller!.text, isEmpty);
      expect(
        find.descendant(of: levelField, matching: find.text('ft')),
        findsOneWidget,
      );
    }

    void expectTheRowAndLine(WidgetTester tester, String line) {
      expect(aboveTheRule(tester), [tester.widget(row('Water level'))]);
      expectRow('Water level', line);
    }

    testWidgets('leaves one row between the map and the rule', (tester) async {
      await show(tester);
      await fixAt(tester, 0);
      expectAnEmptyRow(tester);
      expect(asksForLevel, findsOneWidget);

      await answer(tester, read);

      expectOnlyTheRow(tester, '4861.7');
      expect(asksForLevel, findsNothing);
      expect(depth('21 ft'), findsOneWidget);
      expect(storedGauge, [read]);
      expect(stored, isEmpty);

      final gauge = tester.getRect(row('Water level'));
      expect(
        gauge.top,
        greaterThanOrEqualTo(tester.getRect(find.byType(DepthMap)).bottom),
      );
      expect(gauge.bottom, tester.getRect(find.byType(Divider)).top);
    });

    testWidgets('shows a saved level at once, and holds still', (tester) async {
      now = noon.add(const Duration(days: 2));
      await show(tester, savedGaugeLevel: read);
      await fixAt(tester, 0);
      expectOnlyTheRow(tester, '4861.7');
      expect(depth('21 ft'), findsOneWidget);
      final before = tester.getTopLeft(row('Position'));

      final newer = SavedLevel(4862.7, LevelSource.usgs, now);
      await answer(tester, newer);

      expectOnlyTheRow(tester, '4862.7');
      expect(depth('22 ft'), findsOneWidget);
      expect(storedGauge, [newer]);
      expect(tester.getTopLeft(row('Position')), before);
    });

    testWidgets('a failure moves the rows by its line alone', (tester) async {
      await show(tester, savedGaugeLevel: read);
      await fixAt(tester, 0);
      final before = tester.getTopLeft(row('Position')).dy;
      await answer(tester, null);

      final line = tester.getSize(find.text('USGS gauge, just now')).height;
      expect(tester.getTopLeft(row('Position')).dy, before + line);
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
        await answer(tester, null);

        expectTheRowAndLine(tester, line);
        expect(hint(tester), '4861.7');
        expect(depth('21 ft'), findsOneWidget);
        expect(storedGauge, isEmpty);
      });
    }

    testWidgets("names the state for the state's level", (tester) async {
      now = noon.add(const Duration(hours: 3));
      await show(
        tester,
        savedGaugeLevel: SavedLevel(4861.7, LevelSource.state, noon),
      );
      await answer(tester, null);

      expectTheRowAndLine(tester, 'State gauge, 3 hours ago');
    });

    testWidgets('a failure with nothing saved changes nothing', (tester) async {
      await show(tester);
      await fixAt(tester, 0);
      await answer(tester, null);

      expectAnEmptyRow(tester);
      expect(asksForLevel, findsOneWidget);
      expect(storedGauge, isEmpty);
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
      expectOnlyTheRow(tester, '4861.7');

      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expectAnEmptyRow(tester);
      expect(lookups, hasLength(1));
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
      expect(depth('10 ft'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear the field'));
      await tester.pump();
      expectTheRowAndLine(tester, 'Entered 2 days ago');
      expect(depth('10 ft'), findsOneWidget);
      expect(stored, isEmpty);
    });

    testWidgets('can be typed over', (tester) async {
      await show(tester);
      await fixAt(tester, 0);
      await answer(tester, read);
      await tester.enterText(levelField, '4870');
      await tester.pump(typingPause);

      expect(find.text('Entered just now'), findsOneWidget);
      expect(depth('30 ft'), findsOneWidget);
      expect(stored.single!.feet, 4870);

      await tester.enterText(levelField, '9');
      await tester.pump(typingPause);
      expect(find.text('Enter 4751.7 to 4898.7 ft.'), findsOneWidget);
      expect(find.text('Entered just now'), findsOneWidget);
      expect(depth('30 ft'), findsOneWidget);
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

    testWidgets('is asked again on return, after 5 minutes', (tester) async {
      await show(tester);
      expect(lookups, hasLength(1));
      await answer(tester, null);

      now = noon.add(const Duration(minutes: 4, seconds: 59));
      await comeBack(tester);
      expect(lookups, hasLength(1));

      now = noon.add(const Duration(minutes: 5));
      await comeBack(tester);
      expect(lookups, hasLength(2));
      expectAnEmptyRow(tester);
      await answer(tester, read);
      expectOnlyTheRow(tester, '4861.7');

      now = noon.add(const Duration(minutes: 9));
      await comeBack(tester);
      expect(lookups, hasLength(2));
    });

    group('a lookup overtaken by a later one', () {
      final newer = SavedLevel(
        4861.7,
        LevelSource.usgs,
        noon.add(const Duration(minutes: 5)),
      );

      /// Leaves the first lookup running, and the second one answered.
      Future<Completer<SavedLevel?>> overtake(WidgetTester tester) async {
        await show(tester);
        now = noon.add(const Duration(minutes: 6));
        await comeBack(tester);
        expect(lookups, hasLength(2));
        await answer(tester, newer);
        expectOnlyTheRow(tester, '4861.7');
        return lookups.first;
      }

      testWidgets('cannot fail it', (tester) async {
        final first = await overtake(tester);
        first.complete(null);
        await tester.pump();
        await tester.pump();

        expectOnlyTheRow(tester, '4861.7');
      });

      testWidgets('cannot replace its level', (tester) async {
        final first = await overtake(tester);
        first.complete(SavedLevel(4860, LevelSource.state, noon));
        await tester.pump();
        await tester.pump();

        expectOnlyTheRow(tester, '4861.7');
        expect(storedGauge, [newer]);
      });
    });

    testWidgets('is asked again on return after the clock is set back', (
      tester,
    ) async {
      await show(tester);
      await answer(tester, null);

      now = noon.subtract(const Duration(minutes: 4));
      await comeBack(tester);
      expect(lookups, hasLength(1));

      now = noon.subtract(const Duration(days: 1));
      await comeBack(tester);
      expect(lookups, hasLength(2));
    });

    testWidgets('is not asked again while the app stays open', (tester) async {
      await show(tester);
      await answer(tester, null);
      now = noon.add(const Duration(hours: 3));
      await tester.pump(const Duration(seconds: 1));

      expect(lookups, hasLength(1));
    });

    testWidgets('shows the age when a later lookup fails', (tester) async {
      await show(tester);
      await answer(tester, read);
      now = noon.add(const Duration(hours: 3));
      await comeBack(tester);
      expectOnlyTheRow(tester, '4861.7');

      await answer(tester, null);
      expectTheRowAndLine(tester, 'USGS gauge, 3 hours ago');
      expect(hint(tester), '4861.7');
    });

    testWidgets('an answer after the app closes is dropped', (tester) async {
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
    // In place of the depth, and in place of the map.
    expect(
      find.text(
        'No depth: the level in use looks too low. Check the water level.',
      ),
      findsNWidgets(2),
    );
    expect(depth('Dry or very shallow'), findsNothing);
    expect(stored, isEmpty);

    now = now.add(const Duration(seconds: 1));
    await fixAt(tester, 0, speedMps: 10);
    expect(find.text(strings.levelTooLow), findsNothing);
    expect(depth('21 ft'), findsOneWidget);
  });

  // With a gauge level 10 ft over the floor, and with none.
  for (final (name, gauge, after) in [
    ('the gauge takes over', 4870.0, find.text('10 ft')),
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
          noon.subtract(maxLevelAge - const Duration(seconds: 5)),
        ),
        savedGaugeLevel: gauge == null
            ? null
            : SavedLevel(gauge, LevelSource.usgs, noon),
      );
      for (var second = 0; second <= 5; second++) {
        now = noon.add(Duration(seconds: second));
        await fixAt(tester, 2, speedMps: 10);
      }
      expect(find.text(strings.levelTooLow), findsNWidgets(2));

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
    expect(depth('Dry or very shallow'), findsOneWidget);

    await fix(10, 5);
    expect(find.text(strings.levelTooLow), findsNWidgets(2));
  });

  for (final (title, page) in [('Help', HelpPage), ('About', AboutPage)]) {
    testWidgets('the menu opens $title and comes back', (tester) async {
      await show(tester);
      await openFromMenu(tester, title);
      expect(find.byType(page), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(page), findsNothing);
      expect(find.byType(Drawer), findsNothing);
    });
  }

  group('the keyboard stays away', () {
    final title = find.text('Lake Pueblo Map and Depth Finder');
    final shallow = find.byTooltip('Explain ${strings.shallowestLabel}');

    bool fieldFocused(WidgetTester tester) => tester
        .widget<EditableText>(
          find.descendant(of: levelField, matching: find.byType(EditableText)),
        )
        .focusNode
        .hasFocus;

    void expectNoKeyboard(WidgetTester tester, {String? reason}) {
      expect(fieldFocused(tester), isFalse, reason: reason);
      expect(tester.testTextInput.isVisible, isFalse, reason: reason);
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

    testWidgets('after every circled i, once the field is left', (
      tester,
    ) async {
      await show(tester, savedLevel: typed);
      compass.add(45);
      await fixAt(tester, 0, accuracyM: 6);
      await tester.pumpAndSettle();

      for (final label in [strings.shallowestLabel, strings.levelLabel]) {
        await tapField(tester);
        await tester.tap(title);
        await tester.pumpAndSettle();
        await read(tester, find.byTooltip('Explain $label'));
        expectNoKeyboard(tester, reason: label);
      }
    });

    testWidgets('after a circled i on a fresh screen', (tester) async {
      await show(tester, savedLevel: typed);
      await fixAt(tester, 0, accuracyM: 6);
      await tester.pumpAndSettle();

      await read(tester, shallow);
      expectNoKeyboard(tester);
    });

    testWidgets('after a circled i tapped while typing', (tester) async {
      await show(tester, savedLevel: typed);
      await fixAt(tester, 0, accuracyM: 6);
      await tapField(tester);
      await tester.enterText(levelField, '4870');
      await read(tester, shallow);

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
      expectNoKeyboard(tester);
    });
  });

  testWidgets('every circled i explains its label', (tester) async {
    await show(tester, savedLevel: typed);
    compass.add(45);
    await fixAt(tester, 0, accuracyM: 6);
    await tester.pumpAndSettle();

    final infos = {
      strings.shallowestLabel: strings.shallowestInfo,
      strings.levelLabel: strings.levelInfo,
    };
    expect(find.byType(InfoButton), findsNWidgets(infos.length));
    for (final MapEntry(key: label, value: text) in infos.entries) {
      expect(find.text(text), findsNothing);
      final icon = find.byTooltip('Explain $label');
      await tester.ensureVisible(icon);
      await tester.pumpAndSettle();
      await tester.tap(icon);
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget, reason: label);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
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
