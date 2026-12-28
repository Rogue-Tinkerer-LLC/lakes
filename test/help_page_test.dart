import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonar/help_page.dart';
import 'package:sonar/strings.dart' as strings;
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_launcher.dart';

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

  testWidgets('covers the level, the readings, and the limits', (tester) async {
    await show(tester);

    for (final text in [
      strings.helpGauge,
      strings.helpType,
      strings.edgeInfo,
      strings.phoneHeightInfo,
      strings.shallowestInfo,
      strings.gpsLevelInfo,
      strings.helpBottom,
      strings.helpPosition,
      strings.helpWrongLevel,
    ]) {
      await scrollTo(tester, text);
    }
  });

  testWidgets('does not mention a level set from GPS', (tester) async {
    await show(tester);
    for (var page = 0; page < 20; page++) {
      expect(find.textContaining('Set from GPS'), findsNothing);
      expect(find.textContaining('set from GPS'), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pump();
    }
    expect(find.text(issues), findsOneWidget);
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
