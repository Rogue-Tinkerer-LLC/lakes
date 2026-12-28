import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/about_page.dart';
import 'package:lakes/licenses.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_launcher.dart';
import 'fixtures.dart';

void main() {
  setUp(
    () => PackageInfo.setMockInitialValues(
      appName: 'Lake Pueblo',
      packageName: 'com.roguetinkerer.lakes',
      version: '1.2.3',
      buildNumber: '45',
      buildSignature: '',
    ),
  );

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(360, 740),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: AboutPage(
          lake: lakeOf([
            [1400],
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the name, version, and cautions', (tester) async {
    await show(tester);

    expect(find.text('Lake Pueblo'), findsOneWidget);
    expect(find.text('Depth Map'), findsOneWidget);
    expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
    expect(
      find.text(
        'Not affiliated with Lake Pueblo State Park, Colorado Parks and '
        'Wildlife, the State of Colorado, the Bureau of Reclamation, or the '
        'U.S. Geological Survey.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Estimated depth from a 2023 survey. Not a depth sounder and not for '
        'navigation. Water level, silt, rocks, trees, and GPS error can make '
        'the real depth much less than shown.',
      ),
      findsOneWidget,
    );
  });

  const dedication =
      'This app is dedicated to Travis Thomsen, my brother in Christ.';

  testWidgets('puts the dedication first, above the name', (tester) async {
    final semantics = tester.ensureSemantics();
    await show(tester);

    expect(
      tester.getBottomLeft(find.text(dedication)).dy,
      lessThan(tester.getTopLeft(find.text('Lake Pueblo')).dy),
    );
    // Read out as one sentence.
    expect(find.bySemanticsLabel(dedication), findsOneWidget);
    semantics.dispose();
  });

  for (final width in [320.0, 360.0, 412.0]) {
    for (final scale in [1.0, 2.0]) {
      for (final brightness in Brightness.values) {
        testWidgets('wraps the dedication at $width, scale $scale, '
            '${brightness.name}', (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          await show(tester, size: Size(width, 740));

          final text = tester.getRect(find.text(dedication));
          expect(text.left, greaterThanOrEqualTo(0));
          expect(text.right, lessThanOrEqualTo(width));
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('opens the terms', (tester) async {
    await show(tester);
    await tap(tester, 'Terms of service');

    expect(
      find.text('Lake Pueblo Depth Map: Terms of Service'),
      findsOneWidget,
    );
  });

  testWidgets('opens the privacy policy', (tester) async {
    await show(tester);
    await tap(tester, 'Privacy policy');

    expect(find.text('Lake Pueblo Depth Map: Privacy Policy'), findsOneWidget);
  });

  testWidgets('opens the licenses, with our own and the survey\'s', (
    tester,
  ) async {
    registerLicenses();
    addTearDown(LicenseRegistry.reset);
    await show(tester);
    await tap(tester, 'Licenses');

    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Lake Pueblo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sedimentation Survey'), findsOneWidget);
    for (final text in [
      strings.usgsCredit,
      strings.usgsNote,
      strings.stateCredit,
      strings.stateDisclaimer,
    ]) {
      await tester.scrollUntilVisible(
        find.text(text),
        200,
        scrollable: find.byType(Scrollable).last,
      );
    }
    await tester.scrollUntilVisible(
      find.textContaining('Version 2.0, January 2004'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
  });

  testWidgets('says that USGS readings are provisional', (tester) async {
    await show(tester);
    await tester.scrollUntilVisible(
      find.text(
        'Recent USGS readings are provisional. They have not received final '
        'approval and may be revised. You use them at your own risk.',
      ),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  });

  testWidgets("shows the state's disclaimer word for word", (tester) async {
    await show(tester);
    await tester.scrollUntilVisible(
      find.text(
        'The data presented here may have been modified, processed, or '
        'incorporated into other data, products, or analyses, and may differ '
        'from the original source data obtained from the State of Colorado. '
        'The State of Colorado has not verified the appropriateness or '
        "accuracy of the data's use for this purpose. THE STATE OF COLORADO "
        'MAKES NO REPRESENTATIONS OR WARRANTY AS TO THE COMPLETENESS, '
        'ACCURACY, TIMELINESS, OR CONTENT OF ANY DATA MADE AVAILABLE UNDER '
        'THESE TERMS OF SERVICE. THE STATE OF COLORADO EXPRESSLY DISCLAIMS '
        'ALL WARRANTIES, WHETHER EXPRESS OR IMPLIED, INCLUDING ANY IMPLIED '
        'WARRANTIES OF MERCHANTABILITY OR FITNESS FOR A PARTICULAR PURPOSE. '
        'The source data is subject to change as corrections, modifications, '
        "and updates are made. Use of the data is at one's own risk.",
      ),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  });

  testWidgets('orders the links, each note under its own', (tester) async {
    // Tall enough that the list builds every row at once.
    await show(tester, size: const Size(360, 3000));

    final tops = [
      for (final text in [
        strings.sourceCodeLabel,
        'Survey data: Bureau of Reclamation, 2023. CC0-1.0.',
        strings.usgsCredit,
        strings.usgsNote,
        strings.stateCredit,
        strings.stateDisclaimer,
      ])
        tester.getTopLeft(find.text(text)).dy,
    ];

    expect(tops, orderedEquals([...tops]..sort()));
  });

  testWidgets('links to the data and the source code', (tester) async {
    final launcher = FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    await show(tester);
    await tap(tester, 'Source code');
    await tap(tester, 'Survey data: Bureau of Reclamation, 2023. CC0-1.0.');
    // Checked before the list scrolls it away.
    expect(find.text('https://example.com/survey'), findsOneWidget);
    await tap(
      tester,
      'Water level data: gauge 07099350. Credit: U.S. Geological Survey.',
    );
    await tap(
      tester,
      'Water level data: Colorado Division of Water Resources, station '
      'PUERESCO, from U.S. Geological Survey gauge 07099350.',
    );

    expect(launcher.launched, [
      'https://github.com/Rogue-Tinkerer-LLC/pueblo',
      'https://example.com/survey',
      'https://waterdata.usgs.gov/monitoring-location/USGS-07099350/',
      'https://dwr.state.co.us/Tools/Stations/PUERESCO',
    ]);
  });

  testWidgets('fits a narrow phone with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester);
    await tester.scrollUntilVisible(
      find.text(strings.stateDisclaimer),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    expect(tester.takeException(), isNull);
  });
}
