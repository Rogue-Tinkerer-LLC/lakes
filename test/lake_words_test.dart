import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/about_page.dart';
import 'package:lakes/format.dart';
import 'package:lakes/help_page.dart';
import 'package:lakes/licenses.dart';
import 'package:lakes/link_tile.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:material_ui/material_ui.dart';

import 'fixtures.dart';

/// The sentences that differ by lake, word for word.
void main() {
  test('a limit is in days, or in hours up to a day', () {
    expect(formatLimit(const Duration(days: 7)), '7 days');
    expect(formatLimit(const Duration(hours: 48)), '2 days');
    expect(formatLimit(const Duration(hours: 24)), '24 hours');
    expect(formatLimit(const Duration(hours: 36)), '36 hours');
    expect(formatLimit(const Duration(hours: 3)), '3 hours');
  });

  for (final (name, lake, limit, year, agencies) in [
    (
      'Pueblo',
      bundledInfo('pueblo'),
      '7 days',
      2023,
      'the U.S. Geological Survey, with the State of Colorado as backup',
    ),
    (
      'Shadow Mountain',
      bundledInfo('shadow-mountain'),
      '7 days',
      2019,
      'the State of Colorado',
    ),
    ('an hourly lake', hourlyInfo, '24 hours', 2023, 'the State of Colorado'),
    (
      'Clear Creek',
      bundledInfo('clear-creek'),
      '24 hours',
      2016,
      'the State of Colorado',
    ),
  ]) {
    testWidgets('Help is right for $name', (tester) async {
      tester.view.physicalSize = const Size(360, 100000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: HelpPage(lake: lake)));

      for (final text in [
        'The app looks up the level while it is open. It asks our server, '
            'which gets the gauge readings from $agencies. The level is the '
            "gauge's newest reading. Tap the anchor to "
            'see the level. When the field is empty, the fainter text in it is '
            'the level in use. The line under it says where the level came '
            'from and how old it is. The level comes from readings that '
            'government agencies publish. We provide it as a courtesy. We do '
            'not check it against the lake, and we are not responsible for its '
            'accuracy.',
        'If the app cannot reach our server, it keeps using the last gauge '
            'level for up to $limit. If our server answers that it has no '
            'level for that lake, the app stops using the last gauge level. If '
            "the phone's clock is far ahead, the level can look too old to "
            'use.',
        'A level you enter replaces the gauge level. It is used for $limit, or '
            'until you enter another. '
            '${lake.gaugeZeroFt == null ? 'Enter the elevation of the lake '
                      'surface in feet, as the gauge pages give it.' : 'Enter '
                      'the number the gauge page gives, or the elevation of the '
                      'lake surface, in feet.'} The X only clears the field '
            'so you can type. It does not bring the gauge level back. A typing '
            'mistake or an old level makes every depth wrong.',
        'The survey is from $year. The app does not know about silt, rocks, '
            'trees, or anything else that has moved or built up since. The '
            'real depth can be much less than shown.',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
    });

    test('the level is explained for $name', () {
      expect(
        strings.levelInfo(formatLimit(lake.maxLevelAge)),
        'The app looks up the gauge level and shows it in fainter text. '
        'A level you enter replaces it for $limit. The line under the field '
        'says where the level came from and how old it is. Without a level '
        'there is no depth.',
      );
    });
  }

  test('a survey with no known license is not called public domain', () {
    expect(
      strings.surveyLicense(
        publisher: 'Someone',
        title: 'A Survey',
        license: 'No license stated',
        highestFloorFt: '10',
        cellFt: '5',
      ),
      startsWith('Lake floor data: Someone, "A Survey". No license stated.\n'),
    );
  });

  test('merged cells are not called the survey\'s own', () {
    expect(
      strings.surveyLicense(
        publisher: 'Someone',
        title: 'A Survey',
        license: 'CC0-1.0',
        highestFloorFt: '10',
        cellFt: '15',
        surveyCellFt: '5',
      ),
      contains(
        "\n\nThis app merges the survey's 5 ft cells into 15 ft cells, each "
        'with the highest floor in it. Elevations are rounded up to 0.1 ft, '
        'and ground above 10 ft is left out. ',
      ),
    );
  });

  for (final folder in Directory('assets/lakes').listSync()) {
    final id = folder.uri.pathSegments.lastWhere((part) => part.isNotEmpty);

    testWidgets('$id has its source on the About and licenses pages', (
      tester,
    ) async {
      final lake = bundledInfo(id);
      for (final fact in [lake.publisher, lake.surveyTitle, lake.license]) {
        expect(fact.trim(), isNotEmpty);
      }
      expect(Uri.parse(lake.sourceUrl).isScheme('https'), isTrue);

      tester.view.physicalSize = const Size(360, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: AboutPage(lake: lake)));
      final credit = tester
          .widgetList<LinkTile>(find.byType(LinkTile))
          .singleWhere((tile) => tile.url == lake.sourceUrl);
      expect(credit.title, contains(lake.publisher));
      expect(credit.title, contains('${lake.surveyYear}'));
      expect(credit.title, contains(lake.license));

      LicenseRegistry.reset();
      addTearDown(LicenseRegistry.reset);
      addTearDown(rootBundle.clear);
      registerLicenses();
      final entries = await tester.runAsync(LicenseRegistry.licenses.toList);
      expect(
        [for (final entry in entries!) entry.paragraphs.first.text]
            .where((text) => text.contains('"${lake.surveyTitle}"')),
        hasLength(1),
      );
    });
  }

  test('the licenses credit every bundled lake, each source once', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    LicenseRegistry.reset();
    addTearDown(LicenseRegistry.reset);
    addTearDown(rootBundle.clear);
    registerLicenses();
    final entries = await LicenseRegistry.licenses.take(10).toList();
    String survey(String title, int feet) =>
        'Lake floor data: Bureau of Reclamation, "$title". CC0 1.0, a public '
        'domain dedication.\n\n'
        "This app keeps the survey's own cells. Elevations are rounded up to "
        '0.1 ft, and ground above $feet ft is left out. Reclamation provides the '
        'data "as is" and is not responsible for any mistake made in preparing '
        'it.';
    String sounded(String title, int feet) =>
        'Lake floor data: Bureau of Reclamation, "$title". Public domain, a '
        'work of the U.S. Government.\n\n'
        "This app makes the lake floor from the survey's soundings. Each 5 ft "
        'cell takes the shallowest of the measurements around it. Elevations '
        'are rounded up to 0.1 ft, and ground above $feet ft is left out. '
        'Reclamation gives no warranty with its report on the survey, and is '
        'not responsible for any mistake made in preparing the data.';

    expect(
      [
        for (final entry in entries)
          entry.paragraphs.map((paragraph) => paragraph.text).join('\n\n'),
      ],
      [
        'Lake floor data: Bureau of Reclamation, "Blue Mesa Reservoir 2019 '
            'Sedimentation Survey". Public domain, a work of the U.S. '
            'Government.\n\n'
            "This app keeps the survey's own cells. Elevations are rounded up "
            'to 0.1 ft, and ground above 7521 ft is left out. Reclamation gives '
            'no warranty with its report on the survey, and is not responsible '
            'for any mistake made in preparing the data.',
        'Lake floor data: U.S. Geological Survey, "Gridded bathymetry data '
            'of Clear Creek Reservoir, Chaffee County, Colorado, 2016". Public '
            'domain, a work of the U.S. Government.\n\n'
            "This app merges the survey's 1 ft cells into 5 ft cells, each "
            'with the highest floor in it. Elevations are rounded up to 0.1 '
            'ft, and ground above 8883 ft is left out. The U.S. Geological '
            'Survey gives no warranty for this data. Neither it nor the U.S. '
            'Government is liable for damages from its use.',
        sounded('Lake Isabel 2012 Reservoir Survey', 8479),
        'Lake floor data: Bureau of Reclamation, "Navajo Reservoir 2019 '
            'Sedimentation Survey". Public domain, a work of the U.S. '
            'Government.\n\n'
            "This app merges the survey's 5 ft cells into 10 ft cells, each "
            'with the highest floor in it. Elevations are rounded up to 0.1 '
            'ft, and ground above 6087 ft is left out. Reclamation gives no '
            'warranty with its report on the survey, and is not responsible '
            'for any mistake made in preparing the data.',
        sounded(
          'Pinewood Reservoir - Rattlesnake Dam 2012 Bathymetric Survey',
          6581,
        ),
        survey(
          'Pueblo Reservoir (Colorado) Sedimentation Survey Geospatial Data '
          '2023',
          4900,
        ),
        survey(
          'Shadow Mountain Lake (Colorado) Sedimentation Survey Geospatial '
          'Data 2019',
          8370,
        ),
        'Water level data: gauge 07099350. Credit: U.S. Geological Survey.\n\n'
            'Recent USGS readings are provisional. They have not received '
            'final approval and may be revised. You use them at your own risk.',
        'Water level data: Colorado Division of Water Resources, station '
            'BLMRESCO.\n\n'
            'Water level data: Colorado Division of Water Resources, station '
            'CLRRESCO.\n\n'
            'Water level data: Colorado Division of Water Resources, station '
            'LKISBLCO.\n\n'
            'Water level data: Colorado Division of Water Resources, station '
            'PINRESCO.\n\n'
            'Water level data: Colorado Division of Water Resources, station '
            'PUERESCO, from U.S. Geological Survey gauge 07099350.\n\n'
            'Water level data: Colorado Division of Water Resources, station '
            'SHARESCO.\n\n'
            '${strings.stateDisclaimer}',
        'Water level data: U.S. Army Corps of Engineers, Navajo.',
      ],
    );
  });
}
