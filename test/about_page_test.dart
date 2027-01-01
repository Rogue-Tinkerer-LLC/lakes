import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/about_page.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/link_tile.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_launcher.dart';
import 'fixtures.dart';

void main() {
  setUp(
    () => PackageInfo.setMockInitialValues(
      appName: 'Colorado Lake Depths',
      packageName: 'com.roguetinkerer.lakes',
      version: '1.2.3',
      buildNumber: '45',
      buildSignature: '',
    ),
  );

  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(360, 740),
    LakeInfo? lake,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: AboutPage(lake: lake ?? bundledInfo('pueblo'))),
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
    // The test font is much wider than Inter.
    await show(tester, size: const Size(360, 3000));

    expect(find.text('Colorado Lake Depths'), findsOneWidget);
    expect(find.text('Version 1.2.3 (45)'), findsOneWidget);
    expect(
      find.text(
        'Not affiliated with Lake Pueblo State Park, Colorado Parks and '
        'Wildlife, the State of Colorado, New Mexico State Parks, the State '
        'of New Mexico, Larimer County, Pueblo Water, the Bureau of '
        'Reclamation, the U.S. Geological Survey, the U.S. Army Corps of '
        'Engineers, the National Park Service, or the U.S. Forest Service.',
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
      lessThan(tester.getTopLeft(find.text('Colorado Lake Depths')).dy),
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

  testWidgets('leaves the legal pages to the menu', (tester) async {
    // Tall enough that the list builds every row at once.
    await show(tester, size: const Size(360, 3000));

    expect(find.text(strings.stateDisclaimer), findsOneWidget);
    for (final title in [
      strings.termsTitle,
      strings.privacyTitle,
      strings.licensesTitle,
    ]) {
      expect(find.text(title), findsNothing);
    }
    expect(find.byType(Divider), findsOneWidget);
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
        strings.usgsCredit('USGS-07099350'),
        strings.usgsNote,
        strings.stateCredit('PUERESCO', fromUsgs: 'USGS-07099350'),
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
    expect(
      find.text('https://data.usbr.gov/catalog/4596/item/133939'),
      findsOneWidget,
    );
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
      'https://github.com/Rogue-Tinkerer-LLC/lakes',
      'https://data.usbr.gov/catalog/4596/item/133939',
      'https://waterdata.usgs.gov/monitoring-location/USGS-07099350/',
      'https://dwr.state.co.us/Tools/Stations/PUERESCO',
    ]);
  });

  for (final (name, lake, survey, station) in [
    (
      'Shadow Mountain',
      bundledInfo('shadow-mountain'),
      'https://data.usbr.gov/catalog/8066/item/134218',
      'SHARESCO',
    ),
    ('an hourly lake', hourlyInfo, 'https://example.com/survey', 'HOURLY'),
  ]) {
    testWidgets('credits only the sources of $name', (tester) async {
      await show(tester, size: const Size(360, 3000), lake: lake);

      expect(
        [
          for (final tile in tester.widgetList<LinkTile>(find.byType(LinkTile)))
            (tile.title, tile.url),
        ],
        [
          ('Source code', 'https://github.com/Rogue-Tinkerer-LLC/lakes'),
          (
            'Survey data: Bureau of Reclamation, ${lake.surveyYear}. CC0-1.0.',
            survey,
          ),
          (
            'Water level data: Colorado Division of Water Resources, station '
                '$station.',
            'https://dwr.state.co.us/Tools/Stations/$station',
          ),
        ],
      );
      expect(find.text(strings.usgsNote), findsNothing);
      expect(find.text(strings.stateDisclaimer), findsOneWidget);
      expect(
        find.textContaining('from a ${lake.surveyYear} survey.'),
        findsOneWidget,
      );
    });
  }

  testWidgets('credits the Army Corps of Engineers for its gauge', (
    tester,
  ) async {
    final lake = LakeInfo.decode(lakeJson(gauge: usaceGauge));
    await show(tester, size: const Size(360, 3000), lake: lake);

    final credit = tester.widgetList<LinkTile>(find.byType(LinkTile)).last;
    expect(
      (credit.title, credit.url),
      (
        'Water level data: U.S. Army Corps of Engineers, Navajo.',
        'https://water.usace.army.mil/overview/spa/locations/navajo',
      ),
    );
    expect(find.text(strings.usgsNote), findsNothing);
    expect(find.text(strings.stateDisclaimer), findsNothing);
  });

  for (final (id, name) in [
    ('pueblo', 'Pueblo Reservoir'),
    ('shadow-mountain', 'Shadow Mountain Lake'),
  ]) {
    testWidgets('names $name above its survey and credits', (tester) async {
      final lake = bundledInfo(id);
      await show(tester, size: const Size(360, 3000), lake: lake);

      final tops = [
        for (final text in [
          strings.appName,
          strings.notAffiliated,
          name,
          strings.disclaimer(lake.surveyYear),
          strings.credit(lake.publisher, lake.surveyYear, lake.license),
        ])
          tester.getTopLeft(find.text(text)).dy,
      ];
      expect(tops, orderedEquals([...tops]..sort()));
    });
  }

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
