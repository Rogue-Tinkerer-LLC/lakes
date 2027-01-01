import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/level.dart';
import 'package:lakes/link_tile.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:lakes/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_launcher.dart';
import 'fixtures.dart';

/// Every bundled lake, with the name and the page of each of its gauges.
const _links = {
  'blue-mesa': [
    (
      'Colorado DWR station BLMRESCO',
      'https://dwr.state.co.us/Tools/Stations/BLMRESCO',
    ),
  ],
  'clear-creek': [
    (
      'Colorado DWR station CLRRESCO',
      'https://dwr.state.co.us/Tools/Stations/CLRRESCO',
    ),
  ],
  'lake-isabel': [
    (
      'Colorado DWR station LKISBLCO',
      'https://dwr.state.co.us/Tools/Stations/LKISBLCO',
    ),
  ],
  'navajo': [
    (
      'Corps of Engineers: Navajo',
      'https://water.usace.army.mil/overview/spa/locations/navajo',
    ),
  ],
  'pinewood': [
    (
      'Colorado DWR station PINRESCO',
      'https://dwr.state.co.us/Tools/Stations/PINRESCO',
    ),
  ],
  'pueblo': [
    (
      'USGS gauge 07099350',
      'https://waterdata.usgs.gov/monitoring-location/USGS-07099350/',
    ),
    (
      'Colorado DWR station PUERESCO',
      'https://dwr.state.co.us/Tools/Stations/PUERESCO',
    ),
  ],
  'shadow-mountain': [
    (
      'Colorado DWR station SHARESCO',
      'https://dwr.state.co.us/Tools/Stations/SHARESCO',
    ),
  ],
};

/// A one-cell lake with the gauge of a bundled one.
Lake _lakeWithGaugeOf(String id) {
  final real = File('assets/lakes/$id/lake.json').readAsStringSync();
  final lake = jsonDecode(lakeJson()) as Map<String, Object?>;
  for (final key in ['gauge', 'level_ft']) {
    lake[key] = (jsonDecode(real) as Map<String, Object?>)[key];
  }
  return Lake.decode(
    jsonEncode(lake),
    gzipGrid([
      [0],
    ]),
  );
}

void main() {
  setUpAll(loadInter);

  late FakeLauncher launcher;
  setUp(() => UrlLauncherPlatform.instance = launcher = FakeLauncher());

  Future<void> show(
    WidgetTester tester,
    String id, {
    bool level = false,
    Size size = const Size(360, 740),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final lake = _lakeWithGaugeOf(id);
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: DepthScreen(
          keepScreenOn: screenLeftAlone(),
          lake: lake,
          lakes: const [],
          onOpenLake: (_) {},
          location: const Stream.empty(),
          compass: const Stream.empty(),
          savedLevel: level
              ? SavedLevel(lake.minLevelFt, LevelSource.typed, noon)
              : null,
          onLevelChanged: (_) {},
          savedGaugeLevel: null,
          fetchGaugeLevel: () async => null,
          now: () => noon,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Out by itself without a level.
    if (level) await tester.tap(find.byIcon(Icons.anchor));
    await tester.pumpAndSettle();
  }

  test('every bundled lake is here', () {
    expect(
      _links.keys,
      unorderedEquals([
        for (final folder in Directory('assets/lakes').listSync())
          folder.uri.pathSegments.lastWhere((part) => part.isNotEmpty),
      ]),
    );
  });

  for (final MapEntry(key: id, value: links) in _links.entries) {
    for (final level in [true, false]) {
      testWidgets('the panel links the gauges of $id '
          '${level ? 'with' : 'without'} a level', (tester) async {
        await show(tester, id, level: level);

        expect(find.text('Check the gauge'), findsOneWidget);
        expect([
          for (final tile in tester.widgetList<LinkTile>(find.byType(LinkTile)))
            (tile.title, tile.url),
        ], links);
        expect(launcher.launched, isEmpty);
        for (final (title, _) in links) {
          await tester.ensureVisible(find.text(title));
          await tester.pumpAndSettle();
          await tester.tap(find.text(title));
          await tester.pumpAndSettle();
        }
        expect(launcher.launched, [for (final (_, url) in links) url]);
      });
    }
  }

  testWidgets('says when no browser opens', (tester) async {
    UrlLauncherPlatform.instance = FakeLauncher(opens: false);
    await show(tester, 'pinewood');
    await tester.tap(find.byType(LinkTile));
    await tester.pumpAndSettle();

    expect(
      find.text('No browser opened. The address is shown on the About page.'),
      findsOneWidget,
    );
  });

  for (final (size, scale) in [
    (const Size(360, 740), 1.0),
    (const Size(320, 740), 2.0),
  ]) {
    testWidgets('leaves the caution in view when no browser opens, at a width '
        'of ${size.width} and a text scale of $scale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      UrlLauncherPlatform.instance = FakeLauncher(opens: false);
      await show(tester, 'pueblo', level: true, size: size);
      final caution = find.text(strings.caution);
      final message = find.text(strings.noBrowserSeeAbout);
      for (final tile in [
        find.byType(LinkTile).first,
        find.byType(LinkTile).last,
      ]) {
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(of: tile, matching: find.byIcon(Icons.open_in_new)),
        );
        await tester.pumpAndSettle();

        final at = tester.getRect(caution);
        for (final spot in [
          at.center,
          at.topLeft + const Offset(1, 1),
          at.bottomRight - const Offset(1, 1),
        ]) {
          expect(
            tester.hitTestOnBinding(spot).path.map((entry) => entry.target),
            contains(tester.renderObject(caution)),
          );
        }
        // All of the message can be read, above the panel's handle.
        final said = find.descendant(of: tile, matching: message);
        final text = tester.getRect(said);
        final panel = tester.getRect(
          find.ancestor(of: tile, matching: find.byType(Scrollable)).first,
        );
        expect(text.top, greaterThanOrEqualTo(panel.top));
        expect(text.bottom, lessThanOrEqualTo(panel.bottom));
        expect(panel.bottom, lessThan(at.top));
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final id in ['pueblo', 'navajo']) {
    for (final keyboard in [0.0, 260.0]) {
      testWidgets('the links of $id stay clear of the field and the caution on '
          'a narrow phone with large text, over a keyboard of $keyboard', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await show(tester, id, level: true, size: const Size(320, 740));
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final tiles = find.byType(LinkTile);
        final field = tester.getRect(find.byType(TextField));
        expect(tester.getRect(tiles.first).top, greaterThan(field.bottom));

        // Where a link runs on under the caution, a tap there is not for it.
        final caution = find.text(strings.caution);
        await tester.tapAt(tester.getCenter(caution));
        await tester.pumpAndSettle();
        expect(launcher.launched, isEmpty);

        for (final (i, (_, url)) in _links[id]!.indexed) {
          await tester.ensureVisible(tiles.at(i));
          await tester.pumpAndSettle();
          await tester.tap(
            find.descendant(
              of: tiles.at(i),
              matching: find.byIcon(Icons.open_in_new),
            ),
          );
          await tester.pumpAndSettle();
          expect(launcher.launched.last, url);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
