import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonar/about_page.dart';
import 'package:sonar/depth_screen.dart';
import 'package:sonar/height.dart';
import 'package:sonar/help_page.dart';
import 'package:sonar/info_button.dart';
import 'package:sonar/level.dart';
import 'package:sonar/location.dart';
import 'package:sonar/settings_page.dart';
import 'package:sonar/strings.dart' as strings;

import 'fixtures.dart';

void main() {
  // Floors of 4840, 4850, 4860, 4900 ft, then a hole.
  final lake = lakeOf([
    [1400, 1500, 1600, 2000, null],
  ]);

  Finder row(String label) => find.widgetWithText(LabeledRow, label);
  Finder fieldIn(String label) =>
      find.descendant(of: row(label), matching: find.byType(TextField));
  final heightField = fieldIn(strings.phoneHeightLabel);

  late StreamController<LocationUpdate> location;
  late StreamController<double> compass;
  late DateTime now;
  late List<SavedLevel?> stored;
  late List<double> storedHeights;

  setUp(() {
    location = StreamController();
    compass = StreamController();
    now = noon;
    stored = [];
    storedHeights = [];
  });

  Future<void> show(WidgetTester tester, {SavedLevel? savedLevel}) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: DepthScreen(
          lake: lake,
          location: location.stream,
          compass: compass.stream,
          savedLevel: savedLevel,
          onLevelChanged: stored.add,
          phoneHeightFt: 3,
          onPhoneHeightChanged: storedHeights.add,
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
    Height? height,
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
          height: height,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    // A focused field scrolls itself into view, which must finish first.
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.tap(find.text(text));
  }

  Future<void> openFromMenu(WidgetTester tester, String title) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, title));
    await tester.pumpAndSettle();
  }

  /// Sets the phone height in Settings and comes back.
  Future<void> setPhoneHeight(WidgetTester tester, String feet) async {
    await openFromMenu(tester, 'Settings');
    await tester.enterText(heightField, feet);
    await tester.pageBack();
    await tester.pumpAndSettle();
  }

  /// The large reading, not the same number in a row.
  Finder depth(String text) =>
      find.descendant(of: find.byType(FittedBox), matching: find.text(text));

  void expectRow(String label, String value) => expect(
    find.descendant(of: row(label), matching: find.text(value)),
    findsOneWidget,
    reason: label,
  );

  final levelField = fieldIn(strings.levelLabel);
  final typed = SavedLevel(4861.7, LevelSource.typed, noon);

  testWidgets('always shows the name and a caution', (tester) async {
    await show(tester);

    expect(find.text('Lake Pueblo'), findsOneWidget);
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
    expectRow('Shallow', '11 ft within 20 ft');
    expect(find.textContaining('GPS accuracy is poor'), findsNothing);
    expect(find.widgetWithText(TextField, '4861.7'), findsOneWidget);
    expect(find.text('Entered 2 days ago'), findsOneWidget);
    expectRow('Speed', '20 mph');
    expectRow('Heading', '274° W');
    expectRow('Position', '38°16\'12.0"N');
    expectRow('Position', '104°46\'48.0"W');
    expectRow('Accuracy', '20 ft');
    final tops = [
      for (final label in [
        'Speed',
        'Heading',
        'Position',
        'Accuracy',
        'GPS level',
      ])
        tester.getTopLeft(row(label)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.textContaining('Lake floor'), findsNothing);
  });

  testWidgets('says when a spot nearby is dry', (tester) async {
    await show(tester, savedLevel: SavedLevel(4849, LevelSource.typed, noon));
    await fixAt(tester, 0, accuracyM: 6);

    expect(depth('9 ft'), findsOneWidget);
    expectRow('Shallow', 'Dry within 20 ft');
  });

  testWidgets('says when GPS accuracy is past the search', (tester) async {
    await show(tester, savedLevel: typed);
    const warning =
        'GPS accuracy is poor: 197 ft. The boat could be outside the 98 ft '
        'searched for the shallowest spot.';

    await fixAt(tester, 0, accuracyM: 30);
    expect(find.textContaining('within 98 ft'), findsOneWidget);
    expect(find.textContaining('GPS accuracy is poor'), findsNothing);

    await fixAt(tester, 0, accuracyM: 60);
    expect(find.textContaining('within 98 ft'), findsOneWidget);
    expect(find.text(warning), findsOneWidget);
  });

  testWidgets('shows the compass when still', (tester) async {
    await show(tester, savedLevel: typed);
    compass.add(45);
    await tester.pump();
    await fixAt(tester, 0, speedMps: 0, courseDeg: 274);

    expectRow('Heading', '45° NE (magnetic)');
  });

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

  testWidgets('shows no depth without a level', (tester) async {
    await show(tester);
    await fixAt(tester, 0);

    expect(
      find.text('Set the water level below to show the depth.'),
      findsOneWidget,
    );
    expect(find.text('No level in use'), findsOneWidget);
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

  testWidgets('says a level over 7 days old is not used', (tester) async {
    await show(tester, savedLevel: typed);
    now = noon.add(const Duration(days: 9));
    await fixAt(tester, 0);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Set 9 days ago, too old to use'), findsOneWidget);
    expect(find.text('4861.7'), findsNothing);
    expect(stored, isEmpty);
    expect(find.text(strings.needsLevel), findsOneWidget);
  });

  /// Sits on the lake for [seconds], long enough at 60 for a GPS level.
  /// 1482.9 m is 4865.15 ft, less 0.6 for the datum and 3 for the phone, so
  /// that level is 4861.55 ft.
  Future<void> sitOnTheLake(WidgetTester tester, {int seconds = 60}) async {
    for (var second = 0; second <= seconds; second++) {
      now = noon.add(Duration(seconds: second));
      await fixAt(tester, 0, height: const Height.meanSeaLevel(1482.9));
    }
  }

  testWidgets('the phone height shifts the GPS level at once', (tester) async {
    await show(tester);
    await sitOnTheLake(tester);
    await setPhoneHeight(tester, '13');

    expectRow('GPS level', '~4,851 ft');
    expect(find.text('Rough, using the GPS level'), findsOneWidget);
    expect(depth('11 ft'), findsOneWidget);
    expect(storedHeights, [13]);
  });

  testWidgets('the phone height leaves a set level alone', (tester) async {
    await show(tester, savedLevel: typed);
    await fixAt(tester, 0);
    await setPhoneHeight(tester, '13');

    expect(find.text('Entered just now'), findsOneWidget);
    expect(depth('21 ft'), findsOneWidget);
    expect(stored, isEmpty);
  });

  testWidgets('estimates a level from GPS on the lake', (tester) async {
    await show(tester);
    await sitOnTheLake(tester);

    expect(find.text('Rough, using the GPS level'), findsOneWidget);
    expect(depth('21 ft'), findsOneWidget);
  });

  testWidgets('shows the GPS level beside a set one', (tester) async {
    await show(tester, savedLevel: typed);
    expectRow('GPS level', 'None yet');

    await sitOnTheLake(tester);
    expect(find.text('Entered 1 minute ago'), findsOneWidget);
    expectRow('GPS level', '~4,861 ft');
  });

  group('typing a level', () {
    const range = 'Enter 4751.7 to 4898.7 ft.';

    testWidgets('uses it after a pause', (tester) async {
      await show(tester);
      await fixAt(tester, 0);
      await tester.enterText(levelField, '4,870.5');
      await tester.pump(typingPause - const Duration(milliseconds: 1));
      expect(stored, isEmpty);
      expect(find.text('No level in use'), findsOneWidget);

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
      await tester.tap(find.text('Lake Pueblo'));
      await tester.pump();

      expect(find.text('Entered just now'), findsOneWidget);
      expect(stored, hasLength(1));
    });

    testWidgets('leaves a level alone when nothing was typed', (tester) async {
      await show(tester, savedLevel: SavedLevel(4859.7, LevelSource.gps, noon));
      now = noon.add(const Duration(days: 2));
      await tester.tap(levelField);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.tap(find.text('Lake Pueblo'));
      await tester.pump(typingPause);

      expect(find.text('Rough, set from GPS 2 days ago'), findsOneWidget);
      expect(stored, isEmpty);
    });

    testWidgets('falls back to GPS for a bad one', (tester) async {
      await show(tester, savedLevel: typed);
      await sitOnTheLake(tester);
      for (final text in ['486', '4899', '48.61.7']) {
        stored.clear();
        await tester.enterText(levelField, text);
        await tester.pump(typingPause);

        expect(find.text(range), findsOneWidget);
        expect(find.text('Rough, using the GPS level'), findsOneWidget);
        expect(find.widgetWithText(TextField, text), findsOneWidget);
        expect(stored, [null]);
      }

      await tester.enterText(levelField, '4870');
      await tester.pump(typingPause);
      expect(find.text(range), findsNothing);
      expect(find.text('Entered just now'), findsOneWidget);
      expect(depth('30 ft'), findsOneWidget);
    });

    testWidgets('falls back to GPS when emptied', (tester) async {
      await show(tester, savedLevel: typed);
      await sitOnTheLake(tester);
      await tester.enterText(levelField, '');
      await tester.pump(typingPause);

      expect(find.text(range), findsNothing);
      expect(find.text('Rough, using the GPS level'), findsOneWidget);
      expect(stored, [null]);
    });

    testWidgets('gives way to a Set button', (tester) async {
      await show(tester);
      await fixAt(tester, 2);
      await tester.enterText(levelField, '4870');
      await tapText(tester, "Set at water's edge");
      await tester.pump(typingPause);

      expect(find.widgetWithText(TextField, '4860.0'), findsOneWidget);
      expect(stored.last!.source, LevelSource.detected);
    });
  });

  group('the hint', () {
    String hint(WidgetTester tester) =>
        tester.widget<TextField>(levelField).decoration!.hintText!;

    testWidgets('shows the GPS level the depth uses', (tester) async {
      await show(tester);
      expect(hint(tester), 'No GPS level');
      expect(find.text('No GPS level'), findsOneWidget);

      await sitOnTheLake(tester);
      expect(hint(tester), '~4,861 ft');
      expect(tester.widget<TextField>(levelField).controller!.text, isEmpty);
      expect(depth('21 ft'), findsOneWidget);
      expect(stored, isEmpty);
    });

    testWidgets('gives way to text and comes back', (tester) async {
      await show(tester);
      await sitOnTheLake(tester);
      await tapText(tester, 'Set from GPS');
      await tester.pump();
      expect(find.widgetWithText(TextField, '4861'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear the water level'));
      await tester.pump();
      expect(find.widgetWithText(TextField, '4861'), findsNothing);
      expect(find.text('Rough, using the GPS level'), findsOneWidget);
      expect(hint(tester), '~4,861 ft');
    });
  });

  group('the clear icon', () {
    final clear = find.byTooltip('Clear the water level');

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

    testWidgets('empties the field and opens no keyboard', (tester) async {
      await show(tester, savedLevel: typed);
      await tester.tap(clear);
      await tester.pump();

      expect(find.text('No level in use'), findsOneWidget);
      expect(find.text('4861.7'), findsNothing);
      expect(clear, findsNothing);
      expect(stored, [null]);
      expect(tester.testTextInput.isVisible, isFalse);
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

  group("Set at water's edge", () {
    Future<void> detect(WidgetTester tester) async {
      await tapText(tester, "Set at water's edge");
      await tester.pump();
    }

    testWidgets('warns that standing uphill reads too deep', (tester) async {
      await show(tester);
      final icon = find.byTooltip("Explain Set at water's edge");
      await tester.ensureVisible(icon);
      await tester.pumpAndSettle();
      await tester.tap(icon);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Stand where the water meets the land, then press the button. The '
          'level is set to the height of the ground there. Standing uphill '
          'from the water makes the depth read too deep.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('fills the field with the ground here', (tester) async {
      await show(tester);
      await fixAt(tester, 2);
      await detect(tester);

      expect(find.text('4860.0'), findsOneWidget);
      expect(find.text("Set at the water's edge just now"), findsOneWidget);
      expect(stored.single!.source, LevelSource.detected);
    });

    testWidgets('warns about a steep bank and still fills it', (tester) async {
      await show(tester);
      await fixAt(tester, 1, accuracyM: 6);
      await detect(tester);

      expect(find.text('4850.0'), findsOneWidget);
      expect(
        find.text(
          'The bank is steep here, so this level could be off by 20 ft or '
          'more. Try again on a gentler spot.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('says why it cannot', (tester) async {
      await show(tester);
      await detect(tester);
      expect(find.text(strings.detectNeedsGps), findsOneWidget);

      await fixAt(tester, 4);
      await detect(tester);
      expect(find.text(strings.detectOffGrid), findsOneWidget);

      await fixAt(tester, 3);
      await detect(tester);
      expect(find.text(strings.detectTooHigh), findsOneWidget);

      expect(stored, isEmpty);
    });

    testWidgets('refuses over water', (tester) async {
      await show(tester);
      await sitOnTheLake(tester);
      await detect(tester);

      expect(find.text(strings.overWater), findsOneWidget);
      expect(stored, isEmpty);
    });

    testWidgets('works after waiting on higher ground', (tester) async {
      await show(tester);
      for (var second = 0; second <= 60; second++) {
        now = noon.add(Duration(seconds: second));
        // 4903 ft, so 3 ft above the ground there.
        await fixAt(tester, 3, height: const Height.meanSeaLevel(1494.6));
      }
      expect(find.text(strings.gpsNotStarted), findsOneWidget);
      await fixAt(tester, 2);
      await detect(tester);

      expect(stored.single!.feet, closeTo(4860, 0.001));
    });

    testWidgets('still works on shore with a GPS level', (tester) async {
      await show(tester);
      await sitOnTheLake(tester);
      await fixAt(tester, 2);
      await detect(tester);

      expect(find.text(strings.overWater), findsNothing);
      expect(stored.single!.feet, closeTo(4860, 0.001));
    });
  });

  group('Set from GPS', () {
    final button = find.widgetWithText(OutlinedButton, 'Set from GPS');
    bool enabled(WidgetTester tester) =>
        tester.widget<OutlinedButton>(button).enabled;

    testWidgets('waits for 1 minute of data and says so', (tester) async {
      await show(tester);
      expect(enabled(tester), isFalse);
      expect(find.text(strings.gpsNotStarted), findsOneWidget);

      expect(strings.setFromGpsInfo, contains('at least 10 ft deep'));

      await sitOnTheLake(tester, seconds: 25);
      expect(enabled(tester), isFalse);
      expect(find.text('Scanning for GPS. ETA 40 seconds.'), findsOneWidget);
    });

    testWidgets('fills the field with the GPS level', (tester) async {
      await show(tester);
      await sitOnTheLake(tester);
      expect(enabled(tester), isTrue);
      expect(find.textContaining('Scanning for GPS'), findsNothing);
      await tapText(tester, 'Set from GPS');
      await tester.pump();

      expect(find.widgetWithText(TextField, '4861'), findsOneWidget);
      expect(find.text('Rough, set from GPS just now'), findsOneWidget);
      expect(stored.single!.feet, closeTo(4861.55, 0.01));
      expect(stored.single!.source, LevelSource.gps);
      expect(stored.single!.setAt, now);

      await setPhoneHeight(tester, '13');
      expect(find.widgetWithText(TextField, '4861'), findsOneWidget);
    });

    testWidgets('rounds down for a saved GPS level', (tester) async {
      await show(tester, savedLevel: SavedLevel(4859.7, LevelSource.gps, noon));

      expect(find.widgetWithText(TextField, '4859'), findsOneWidget);
      expect(find.text('Rough, set from GPS just now'), findsOneWidget);

      now = noon.add(const Duration(days: 9));
      await fixAt(tester, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Set 9 days ago, too old to use'), findsOneWidget);
      expect(find.text('4859'), findsNothing);
    });

    testWidgets('refuses a level the lake cannot reach', (tester) async {
      await show(tester);
      for (var second = 0; second <= 60; second++) {
        now = noon.add(Duration(seconds: second));
        await fixAt(tester, 0, height: const Height.meanSeaLevel(1600));
      }
      await tapText(tester, 'Set from GPS');
      await tester.pump();

      expect(
        find.text(
          'GPS puts the level at 5246 ft, which this lake cannot reach. The '
          'level was not changed.',
        ),
        findsOneWidget,
      );
      expect(stored, isEmpty);
    });
  });

  testWidgets('says the level is too low for a fast boat', (tester) async {
    await show(tester, savedLevel: typed);
    for (var second = 0; second <= 5; second++) {
      now = noon.add(Duration(seconds: second));
      expect(find.text(strings.levelTooLow), findsNothing);
      await fixAt(tester, 3, speedMps: 10);
    }
    expect(
      find.text(
        'No depth: the level in use looks too low. Check the water level.',
      ),
      findsOneWidget,
    );
    expect(depth('Dry or very shallow'), findsNothing);
    expect(stored, isEmpty);

    now = now.add(const Duration(seconds: 1));
    await fixAt(tester, 0, speedMps: 10);
    expect(find.text(strings.levelTooLow), findsNothing);
    expect(depth('21 ft'), findsOneWidget);
  });

  for (final (title, page) in [
    ('Settings', SettingsPage),
    ('Help', HelpPage),
    ('About', AboutPage),
  ]) {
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

  testWidgets('every circled i explains its label', (tester) async {
    await show(tester, savedLevel: typed);
    compass.add(45);
    await fixAt(tester, 0, accuracyM: 6);
    await tester.pumpAndSettle();

    final infos = {
      strings.shallowestLabel: strings.shallowestInfo,
      strings.levelLabel: strings.levelInfo,
      strings.setAtEdge: strings.edgeInfo,
      strings.setFromGps: strings.setFromGpsInfo,
      strings.headingLabel: strings.headingInfo,
      strings.accuracyLabel: strings.accuracyInfo,
      strings.gpsLevelLabel: strings.gpsLevelInfo,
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

  testWidgets('the phone height explains itself', (tester) async {
    await show(tester);
    await openFromMenu(tester, 'Settings');
    await tester.tap(find.byType(InfoButton));
    await tester.pumpAndSettle();

    expect(find.text(strings.phoneHeightInfo), findsOneWidget);
  });

  testWidgets('buttons and fields are large and labeled', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester, savedLevel: typed);
    await fixAt(tester, 0);

    Future<void> check() async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    await check();
    expect(
      tester.getSemantics(levelField),
      isSemantics(isTextField: true, label: strings.levelLabel),
    );
    await openFromMenu(tester, 'Settings');
    await check();
    expect(
      tester.getSemantics(heightField),
      isSemantics(isTextField: true, label: strings.phoneHeightLabel),
    );
    semantics.dispose();
  });

  for (final scale in [1.3, 2.0]) {
    testWidgets('fits a narrow phone at text scale $scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester);
      compass.add(45);
      await sitOnTheLake(tester);
      await fixAt(
        tester,
        0,
        accuracyM: 60,
        speedMps: 8.94,
        courseDeg: 274,
        height: const Height.ellipsoidal(1463.27),
      );
      expect(tester.takeException(), isNull);

      await openFromMenu(tester, 'Settings');
      await tester.enterText(heightField, '99');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
