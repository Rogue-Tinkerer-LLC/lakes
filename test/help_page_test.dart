import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/heading.dart';
import 'package:lakes/help_page.dart';
import 'package:lakes/level.dart';
import 'package:lakes/map_bands.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_launcher.dart';
import 'fixtures.dart';

/// The Help entries for Pueblo, in order.
final entries = [
  (strings.helpAnchorTitle, strings.helpAnchor),
  (
    strings.helpGaugeTitle,
    strings.helpGauge(strings.usgs, backup: strings.state),
  ),
  (strings.helpLookupTitle, strings.helpLookup('7 days')),
  (strings.helpTypeTitle, strings.helpType('7 days')),
  (strings.helpNoLevelTitle, strings.helpNoLevel),
  (strings.helpDepthTitle, strings.helpDepth),
  (strings.shallowestLabel, strings.shallowestInfo),
  (strings.helpMapMoveTitle, strings.helpMapMove),
  (strings.helpMapShadesTitle, strings.helpMapShades),
  (strings.helpMapMarksTitle, strings.helpMapMarks),
  (strings.helpMapBoatTitle, strings.helpMapBoat),
  (strings.helpMapWrongTitle, strings.helpMapWrong),
  (
    'Battery use',
    'The screen stays on the whole time the app is open. If you allow location, '
        'the app uses GPS the whole time too. This uses more battery.',
  ),
  (strings.helpBottomTitle, strings.helpBottom(2023)),
  (strings.helpPositionTitle, strings.helpPosition),
  (strings.helpWrongLevelTitle, strings.helpWrongLevel),
];

void main() {
  const issues = 'https://github.com/Rogue-Tinkerer-LLC/lakes/issues';

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: HelpPage(lake: bundledInfo('pueblo'))),
    );
  }

  Future<void> scrollTo(WidgetTester tester, String text) =>
      tester.scrollUntilVisible(
        find.text(text),
        300,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 100,
      );

  testWidgets('shows every entry in order, then the issues link', (
    tester,
  ) async {
    await show(tester);

    for (final (title, text) in entries) {
      await scrollTo(tester, text);
      expect(find.text(title), findsOneWidget);
    }
    await scrollTo(tester, issues);
  });

  const removed = [
    'edge',
    'calibrat',
    'GPS level',
    'phone height',
    'Settings',
    'set from GPS',
    'magnetic',
    'true north',
    'compass',
  ];

  void expectNoneRemoved(Iterable<String> texts) {
    for (final text in texts) {
      for (final word in removed) {
        expect(text.toLowerCase(), isNot(contains(word.toLowerCase())));
      }
    }
  }

  testWidgets('the Help page names no removed feature', (tester) async {
    await show(tester);
    // Tall enough that the list builds every entry, listed above or not.
    tester.view.physicalSize = const Size(360, 100000);
    await tester.pump();

    // The link comes last, so the whole page was built.
    expect(find.text(issues), findsOneWidget);
    // A removed row, though "accuracy" is still a fair word elsewhere.
    expect(find.text('Accuracy'), findsNothing);
    expectNoneRemoved(
      tester
          .widgetList<RichText>(find.byType(RichText))
          .map((rich) => rich.text.toPlainText()),
    );
  });

  // The dialogs behind the circled i are not on the Help page.
  test('no info dialog names a removed feature', () {
    final dialogs = {
      'levelInfo': strings.levelInfo('7 days'),
      'shallowestInfo': strings.shallowestInfo,
    };
    // A new one must be added above.
    final declared = RegExp(r'(?:const|String) (\w+Info)\b')
        .allMatches(File('lib/strings.dart').readAsStringSync())
        .map((match) => match.group(1));

    expect(declared, unorderedEquals(dialogs.keys));
    expectNoneRemoved(dialogs.values);
  });

  test('the Shallow text says where its distance comes from', () {
    expect(
      strings.shallowestInfo,
      contains('how close the phone thinks its GPS position is, up to 98 ft'),
    );
    expect(
      strings.shallowestInfo,
      contains('It is also 98 ft when the phone does not say.'),
    );
  });

  test('the boat text names the speed where the course takes over', () {
    expect(
      strings.helpMapBoat,
      contains(
        'Above ${courseMinMph.round()} mph, it shows where the boat is going, '
        'if GPS can tell.',
      ),
    );
  });

  test('the level text names the limits of the too low warning', () {
    expect(
      strings.helpWrongLevel,
      contains(
        'over ${afloatMph.round()} mph for ${afloatHold.inSeconds} seconds '
        'where the app reads dry or under ${afloatMinDepthFt.round()} ft',
      ),
    );
  });

  test('the map text says how long the map can stay empty', () {
    expect(
      strings.helpMapMove,
      contains('empty for up to ${firstFixWait.inSeconds} seconds'),
    );
  });

  test('the map text names the same limit as the map', () {
    expect(strings.helpMapMarks, contains('under $hatchedFt ft'));
  });

  test('the terms name the same limit as the map', () {
    expect(
      File('assets/legal/terms.md').readAsStringSync(),
      contains('water under $hatchedFt ft'),
    );
  });

  // Help names it. A second copy could fall behind.
  test('the terms leave the speed where the course takes over to Help', () {
    expect(
      File('assets/legal/terms.md').readAsStringSync(),
      isNot(contains('mph')),
    );
  });

  test(
    'Help says up to where the shades never change, and the terms do not',
    () {
      List<int> startsNear(int feet) => DepthBands.covering(
        near: (from: feet, to: feet + 1),
        view: (from: 0, to: feet + 1),
        deepest: 147,
      ).starts;
      final flat = startsNear(57);
      final deep = startsNear(103);
      var same = 0;
      while (flat[same] == deep[same]) {
        same++;
      }
      final fixedFt = flat[same - 1];

      expect(strings.helpMapShades, contains('Up to $fixedFt ft'));
      final terms = File('assets/legal/terms.md').readAsStringSync();
      expect(terms, contains('the shades change with the view'));
      expect(terms, isNot(contains('$fixedFt ft')));
    },
  );

  testWidgets('fits a narrow phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester);
    await scrollTo(tester, issues);

    expect(tester.takeException(), isNull);
  });

  testWidgets('support opens the issues page in the browser', (tester) async {
    final launcher = FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    await show(tester);
    await scrollTo(tester, issues);
    await tester.ensureVisible(find.text(issues));
    await tester.pumpAndSettle();
    await tester.tap(find.text(issues));
    await tester.pumpAndSettle();

    expect(launcher.launched, [issues]);
    expect(find.text(strings.noBrowser), findsNothing);
  });

  testWidgets('says when no browser opens', (tester) async {
    UrlLauncherPlatform.instance = FakeLauncher(opens: false);
    await show(tester);
    await scrollTo(tester, issues);
    await tester.ensureVisible(find.text(issues));
    await tester.pumpAndSettle();
    await tester.tap(find.text(issues));
    await tester.pumpAndSettle();

    expect(find.text(strings.noBrowser), findsOneWidget);
  });
}
