import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/agreement.dart';
import 'package:lakes/depth_map.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/level.dart';
import 'package:lakes/licenses.dart';
import 'package:lakes/location.dart';
import 'package:lakes/map_legend.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:lakes/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_launcher.dart';
import 'fixtures.dart';

void main() {
  setUpAll(loadInter);

  late Lake lake;
  late StreamController<LocationUpdate> location;

  setUp(() {
    lake = lakeOf([
      for (var row = 0; row < 40; row++)
        [for (var col = 0; col < 40; col++) 1400],
    ]);
    location = StreamController();
    UrlLauncherPlatform.instance = FakeLauncher(opens: false);
    PackageInfo.setMockInitialValues(
      appName: 'Lake Pueblo',
      packageName: 'com.roguetinkerer.lakes',
      version: '1.2.3',
      buildNumber: '45',
      buildSignature: '',
    );
    LicenseRegistry.reset();
    addTearDown(LicenseRegistry.reset);
    registerLicenses();
    // A later test would wait forever on the copy this one cached.
    addTearDown(rootBundle.clear);
  });

  /// Every text on screen, which must hold [expected], with its font.
  void expectInter(WidgetTester tester, String expected) {
    final fonts = <String, Set<String?>>{};
    void add(InlineSpan span, TextStyle? above) {
      if (span is! TextSpan) return;
      final style = above?.merge(span.style) ?? span.style;
      if (span.text case final text? when text.trim().isNotEmpty) {
        fonts.putIfAbsent(text, () => {}).add(style?.fontFamily);
      }
      for (final child in span.children ?? const <InlineSpan>[]) {
        add(child, style);
      }
    }

    for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
      add(text.text, null);
    }
    for (final field in tester.widgetList<EditableText>(
      find.byType(EditableText),
    )) {
      fonts[field.controller.text] = {field.style.fontFamily};
    }
    // An icon is a letter of a font of its own.
    fonts.removeWhere(
      (_, families) =>
          families.length == 1 && families.single == 'MaterialIcons',
    );
    expect(fonts.keys, contains(contains(expected)));
    fonts.removeWhere(
      (_, families) => families.length == 1 && families.single == fontFamily,
    );
    expect(fonts, isEmpty, reason: 'on the screen with "$expected"');
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> show(
    WidgetTester tester,
    ThemeData theme, {
    bool agreed = true,
    bool onGauge = false,
    double height = 740,
  }) async {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // An alarm that goes on and on would never settle.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: TermsGate(
          agreement: agreed ? Agreement(termsVersion, termsSha256, noon) : null,
          start: () => DepthScreen(
            keepScreenOn: ValueNotifier(false),
            lake: lake,
            lakes: [bundledInfo('pueblo'), bundledInfo('shadow-mountain')],
            onOpenLake: (_) {},
            location: location.stream,
            compass: const Stream.empty(),
            savedLevel: onGauge
                ? null
                : SavedLevel(4861.7, LevelSource.typed, noon),
            onLevelChanged: (_) {},
            savedGaugeLevel: onGauge
                ? SavedLevel(
                    4861.7,
                    LevelSource.usgs,
                    noon.subtract(const Duration(minutes: 12)),
                  )
                : null,
            fetchGaugeLevel: () async => null,
            onGaugeLevelChanged: (_) {},
            now: () => noon,
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> openFromMenu(WidgetTester tester, String title) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expectInter(tester, strings.licensesTitle);
    expectInter(tester, strings.mapsTitle);
    expectInter(tester, 'Shadow Mountain Lake');
    await tester.tap(find.widgetWithText(ListTile, title));
    await settle(tester);
  }

  const platforms = TargetPlatformVariant({
    TargetPlatform.android,
    TargetPlatform.iOS,
  });

  test('the app has a file for each weight that it uses', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final inter = manifest.cast<Map<String, Object?>>().singleWhere(
      (family) => family['family'] == fontFamily,
    );
    expect(
      [for (final font in inter['fonts']! as List) (font as Map)['weight']],
      [400, 500, 700],
    );
  });

  for (final (name, themeOf) in [
    ('light', () => lightTheme),
    ('dark', () => darkTheme),
  ]) {
    group('all text is in Inter in the $name theme,', () {
      testWidgets('on the map', (tester) async {
        await show(tester, themeOf());
        expectInter(tester, strings.waitingForGps);
        location.add(
          GotFix(
            Fix(
              time: noon,
              lat: latOf(20),
              lon: lonOf(20),
              accuracyM: 30,
              speedMps: 5,
            ),
          ),
        );
        await settle(tester);
        await tester.tapAt(
          tester.getCenter(find.byType(DepthMap)) + const Offset(30, 30),
        );
        await settle(tester);
        expectInter(tester, strings.caution);
        expectInter(tester, strings.shallowestLabel);

        // What is painted there, with no widget for its text.
        final painters = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((paint) => paint.painter);
        final marks = painters.whereType<MarksPainter>().single;
        expect(marks.speed, isNotNull);
        expect(marks.tapped, isNotNull);
        expect(marks.style.fontFamily, fontFamily);
        final legend = painters.whereType<LegendPainter>().single;
        expect(legend.style.fontFamily, fontFamily);
      }, variant: platforms);

      testWidgets('under a level from the gauge', (tester) async {
        await show(tester, themeOf(), onGauge: true);
        await tester.tap(find.byIcon(Icons.anchor));
        await settle(tester);
        expectInter(tester, 'USGS gauge, 12 minutes ago');
        expectInter(tester, '4861.7');
      }, variant: platforms);

      testWidgets('in the panel and what it opens', (tester) async {
        await show(tester, themeOf());
        await tester.tap(find.byIcon(Icons.anchor));
        await settle(tester);
        expectInter(tester, 'Entered just now');

        await tester.longPress(find.byTooltip(strings.levelLabel));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(Tooltip), findsWidgets);
        expectInter(tester, strings.levelLabel);
        await settle(tester);

        await tester.longPress(find.byType(TextField));
        await tester.pumpAndSettle();
        expectInter(tester, 'Select ');

        await tester.enterText(find.byType(TextField), '9');
        await tester.pump(typingPause);
        await settle(tester);
        expectInter(tester, 'Enter 4751.7');

        await tester.tap(find.byTooltip(strings.explain(strings.levelLabel)));
        await tester.pumpAndSettle();
        expectInter(tester, strings.close);
      }, variant: platforms);

      for (final (title, text) in [
        (strings.aboutTitle, strings.dedication),
        (strings.helpTitle, strings.helpDepth),
        (strings.termsTitle, 'Rogue Tinkerer, LLC'),
        (strings.privacyTitle, 'Rogue Tinkerer, LLC'),
      ]) {
        testWidgets('on the page "$title"', (tester) async {
          await show(tester, themeOf());
          await openFromMenu(tester, title);
          // Tall enough that the list builds every line.
          tester.view.physicalSize = const Size(360, 30000);
          await tester.pumpAndSettle();
          expectInter(tester, text);

          await tester.longPress(
            find
                .descendant(
                  of: find.byType(SelectionArea),
                  matching: find.byType(RichText),
                )
                .first,
          );
          await tester.pumpAndSettle();
          expectInter(tester, 'Copy');

          await tester.tap(find.byIcon(Icons.open_in_new).first);
          await settle(tester);
          expectInter(tester, strings.noBrowser);
        }, variant: platforms);
      }

      testWidgets('on the pages of the licenses', (tester) async {
        await show(tester, themeOf());
        await openFromMenu(tester, strings.licensesTitle);
        await tester.pumpAndSettle();
        expectInter(tester, 'Version 1.2.3 (45)');
        await tester.tap(find.widgetWithText(ListTile, strings.appName));
        await tester.pumpAndSettle();
        expectInter(tester, 'Sedimentation Survey');
      }, variant: platforms);

      testWidgets('on the page to agree to the terms', (tester) async {
        await show(tester, themeOf(), agreed: false, height: 30000);
        expectInter(tester, strings.mustAgree);
        expectInter(tester, strings.privacyTitle);
        expectInter(tester, 'Rogue Tinkerer, LLC');
        expectInter(tester, strings.agree);
      }, variant: platforms);
    });
  }
}
