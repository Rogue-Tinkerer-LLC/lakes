import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonar/help_page.dart';
import 'package:sonar/strings.dart' as strings;
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_launcher.dart';

/// Every Help entry. The info dialogs of the rows are among them, apart from
/// the water level's.
const entries = [
  (strings.helpGaugeTitle, strings.helpGauge),
  (strings.helpLookupTitle, strings.helpLookup),
  (strings.helpTypeTitle, strings.helpType),
  (strings.helpNoLevelTitle, strings.helpNoLevel),
  (strings.helpDepthTitle, strings.helpDepth),
  (strings.shallowestLabel, strings.shallowestInfo),
  (strings.accuracyLabel, strings.accuracyInfo),
  (strings.compassTitle, strings.compassInfo),
  (strings.helpBottomTitle, strings.helpBottom),
  (strings.helpPositionTitle, strings.helpPosition),
  (strings.helpWrongLevelTitle, strings.helpWrongLevel),
];

void main() {
  const issues = 'https://github.com/Rogue-Tinkerer-LLC/pueblo/issues';

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: HelpPage()));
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

  test('no Help or info text names a removed feature', () {
    const removed = [
      'edge',
      'calibrat',
      'GPS level',
      'phone height',
      'Settings',
      'set from GPS',
      'magnetic',
      'true north',
    ];
    final texts = [
      for (final (title, text) in entries) ...[title, text],
      strings.helpLevelTitle,
      strings.helpReadingsTitle,
      strings.helpUnknownTitle,
      strings.helpSupportTitle,
      strings.levelInfo,
    ];
    for (final text in texts) {
      for (final word in removed) {
        expect(text.toLowerCase(), isNot(contains(word.toLowerCase())));
      }
    }
  });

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
