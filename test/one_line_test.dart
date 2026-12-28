import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonar/depth_screen.dart';
import 'package:sonar/height.dart';
import 'package:sonar/level.dart';
import 'package:sonar/location.dart';
import 'package:sonar/theme.dart';

import 'fixtures.dart';

void main() {
  // The usual test font is far wider than the one on a phone.
  setUpAll(() async {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/'
        'material_fonts';
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('$fonts/Roboto-$weight.ttf').readAsBytesSync();
      roboto.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await roboto.load();
  });

  // Floors of 4840 and 4861.5 ft.
  final lake = lakeOf([
    [1400, 1615],
  ]);

  late StreamController<LocationUpdate> location;
  late StreamController<double> compass;
  late DateTime now;

  Future<void> show(WidgetTester tester, SavedLevel? savedLevel) async {
    location = StreamController();
    compass = StreamController();
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: DepthScreen(
          lake: lake,
          location: location.stream,
          compass: compass.stream,
          savedLevel: savedLevel,
          onLevelChanged: (_) {},
          phoneHeightFt: 3,
          onPhoneHeightChanged: (_) {},
          now: () => now,
        ),
      ),
    );
  }

  Future<void> fix(WidgetTester tester, {double? speedMps, double col = 0}) {
    location.add(
      GotFix(
        Fix(
          time: now,
          lat: latOf(0),
          lon: lonOf(col),
          accuracyM: 30,
          speedMps: speedMps,
          courseDeg: 225,
          height: const Height.meanSeaLevel(1482.9),
        ),
      ),
    );
    return tester.pump().then((_) => tester.pump());
  }

  /// Every text of the body below the depth, which has rows and short lines.
  void expectOneLineEach(WidgetTester tester) {
    final texts = find.descendant(
      of: find.byType(SingleChildScrollView),
      matching: find.byType(RichText),
    );
    var rows = 0;
    for (final element in texts.evaluate()) {
      final paragraph = element.renderObject! as RenderParagraph;
      final text = paragraph.text.toPlainText();
      if (paragraph.text.style?.fontSize case final size? when size > 20) {
        continue;
      }
      expect(
        paragraph.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(paragraph.size.width),
        reason: text,
      );
      rows++;
    }
    expect(rows, greaterThan(5));
  }

  final set = noon.subtract(const Duration(minutes: 59));

  for (final source in LevelSource.values) {
    testWidgets('rows fit one line with a ${source.name} level', (
      tester,
    ) async {
      now = noon;
      await show(tester, SavedLevel(4861.7, source, set));
      compass.add(225);
      await fix(tester, speedMps: 0);
      expect(find.text('0 ft within 98 ft'), findsNothing);
      expect(find.text('Under 1 ft within 98 ft'), findsOneWidget);
      expect(find.text('225° SW (magnetic)'), findsOneWidget);
      expect(find.text('About 120 seconds more on the water'), findsOneWidget);
      expectOneLineEach(tester);

      await fix(tester, speedMps: 30);
      expect(find.text('225° SW'), findsOneWidget);
      expectOneLineEach(tester);
    });
  }

  testWidgets('rows fit one line with no level', (tester) async {
    now = noon;
    await show(tester, null);
    expectOneLineEach(tester);
    expect(find.text('Needs 2 minutes over 10 ft of water'), findsOneWidget);

    for (var second = 0; second <= 120; second++) {
      now = noon.add(Duration(seconds: second));
      await fix(tester, speedMps: 0);
    }
    expect(find.text('~4,861 ft'), findsNWidgets(2));
    expect(find.text('Under 1 ft within 98 ft'), findsOneWidget);
    expectOneLineEach(tester);

    await tester.enterText(find.byType(TextField), '9');
    await tester.pump(typingPause);
    expect(find.text('Enter 4751.7 to 4898.7 ft.'), findsOneWidget);
    expectOneLineEach(tester);
  });

  testWidgets('rows fit one line with an old level', (tester) async {
    now = noon.add(const Duration(days: 365));
    await show(tester, SavedLevel(4861.7, LevelSource.typed, noon));

    expect(find.text('Set 365 days ago, too old to use'), findsOneWidget);
    expectOneLineEach(tester);
  });
}
