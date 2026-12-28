import 'dart:async';
import 'dart:io';
import 'dart:math';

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

  Future<void> show(
    WidgetTester tester,
    SavedLevel? savedLevel, {
    SavedLevel? gauge,
  }) async {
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
          savedGaugeLevel: gauge,
          fetchGaugeLevel: () async => null,
          onGaugeLevelChanged: (_) {},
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

  /// The right edge of the words themselves, not of the box that holds them.
  double inkRight(WidgetTester tester, String text) {
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)),
    );
    // Word by word, since a wrapped line keeps the space it broke at.
    final right = RegExp(r'\S+')
        .allMatches(text)
        .expand(
          (word) => paragraph.getBoxesForSelection(
            TextSelection(baseOffset: word.start, extentOffset: word.end),
          ),
        )
        .map((box) => box.right)
        .reduce(max);
    return paragraph.localToGlobal(Offset(right, 0)).dx;
  }

  for (final scale in [1.0, 2.0]) {
    for (final (level, line) in [
      (SavedLevel(4861.7, LevelSource.typed, noon), 'Entered just now'),
      (null, 'No level in use'),
      (
        SavedLevel(4861.7, LevelSource.typed, DateTime(2000)),
        'Set ${noon.difference(DateTime(2000)).inDays} days ago, '
            'too old to use',
      ),
    ]) {
      testWidgets('"$line" ends where the field does at scale $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        now = noon;
        await show(tester, level);

        expect(
          inkRight(tester, line),
          closeTo(tester.getTopRight(find.byType(TextField)).dx, 1),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  final set = noon.subtract(const Duration(minutes: 59));

  for (final (source, line) in [
    (LevelSource.usgs, 'USGS gauge, 59 minutes ago'),
    (LevelSource.state, 'State gauge, 59 minutes ago'),
  ]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('"$line" fits at scale $scale', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        now = noon;
        await show(tester, null, gauge: SavedLevel(4861.7, source, set));
        await tester.pump();

        expect(find.text('4861.7'), findsOneWidget);
        expect(
          inkRight(tester, line),
          closeTo(tester.getTopRight(find.byType(TextField)).dx, 1),
        );
        if (scale == 1) expectOneLineEach(tester);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final source in [LevelSource.typed, LevelSource.detected]) {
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

    // Too little water under this spot for the fix to count.
    await fix(tester, speedMps: 0, col: 1);
    expect(
      find.text('GPS lock requires 1 minute over open water.'),
      findsOneWidget,
    );
    expectOneLineEach(tester);

    await fix(tester, speedMps: 0);
    expect(find.text('Scanning for GPS. ETA 60 seconds.'), findsOneWidget);
    expectOneLineEach(tester);

    for (var second = 0; second <= 60; second++) {
      now = noon.add(Duration(seconds: second));
      await fix(tester, speedMps: 0);
    }
    expect(find.text('~4,861'), findsOneWidget);
    expect(find.text('~4,861 ft'), findsOneWidget);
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

  final typed = SavedLevel(4861.7, LevelSource.typed, noon);

  /// Goes through everything that can fill the top of the screen.
  Future<void> everyTopState(
    WidgetTester tester,
    void Function(String state) check,
  ) async {
    now = noon;
    Future<void> send(LocationUpdate update, [String? state]) async {
      location.add(update);
      await tester.pump();
      await tester.pump();
      if (state != null) check(state);
    }

    GotFix at(double col, {double accuracyM = 30, double speedMps = 0}) =>
        GotFix(
          Fix(
            time: now,
            lat: latOf(0),
            lon: lonOf(col),
            accuracyM: accuracyM,
            speedMps: speedMps,
            height: const Height.meanSeaLevel(1482.9),
          ),
        );

    await show(tester, typed);
    check('waiting for GPS');
    await send(at(0), 'a depth');
    await send(at(0, accuracyM: 99), 'a depth with poor accuracy');
    await send(at(5), 'off the survey');
    await send(at(0, accuracyM: 200), 'too rough for a depth');
    for (final reason in NoFixReason.values) {
      await send(NoFix(reason), reason.name);
    }
    for (var second = 0; second <= 5; second++) {
      now = noon.add(Duration(seconds: second));
      await send(at(1, speedMps: 10));
    }
    expect(find.textContaining('looks too low'), findsOneWidget);
    check('level too low');

    await tester.pumpWidget(const SizedBox());
    await show(tester, null);
    await send(at(1), 'awaiting the first reading');
    await send(at(0), 'awaiting the countdown');
  }

  testWidgets('the rows below the depth hold still', (tester) async {
    final tops = <String, double>{};
    await everyTopState(
      tester,
      (state) => tops[state] = tester.getTopLeft(find.text('Water level')).dy,
    );

    // These two are taller than a depth, and too rare to leave a gap for.
    tops.remove('a depth with poor accuracy');
    tops.remove(NoFixReason.permissionDenied.name);
    expect(tops.values.toSet(), hasLength(1), reason: '$tops');
  });

  testWidgets('the accuracy warning pushes the rows down', (tester) async {
    now = noon;
    await show(tester, typed);
    await fix(tester, speedMps: 0);
    final level = find.text('Water level');
    final before = tester.getTopLeft(level).dy;

    location.add(
      GotFix(Fix(time: now, lat: latOf(0), lon: lonOf(0), accuracyM: 99)),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('GPS accuracy is poor'), findsOneWidget);
    expect(tester.getTopLeft(level).dy, greaterThan(before));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a depth and every row fit a 360 by 800 screen', (tester) async {
    now = noon;
    await show(tester, typed);
    tester.view.physicalSize = const Size(360, 800);
    compass.add(225);
    await fix(tester, speedMps: 0);

    final footer = find.text('Estimate only. Not for navigation.');
    expect(
      tester.getBottomLeft(find.text('GPS level')).dy,
      lessThanOrEqualTo(tester.getTopLeft(footer).dy),
    );
    expect(tester.getBottomLeft(footer).dy, lessThanOrEqualTo(800));
  });

  testWidgets('nothing overflows above the rows with large text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await everyTopState(
      tester,
      (state) => expect(tester.takeException(), isNull, reason: state),
    );
  });

  testWidgets('the title is whole on a narrow phone', (tester) async {
    now = noon;
    await show(tester, null);

    final title = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Lake Pueblo Depth Finder'),
        matching: find.byType(RichText),
      ),
    );
    expect(title.text.style!.fontSize, 22);
    expect(
      title.getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(title.size.width),
    );
  });

  testWidgets('the unit goes with a number, and never moves', (tester) async {
    final ft = find.descendant(
      of: find.byType(TextField),
      matching: find.text('ft'),
    );
    Rect unit() => tester.getRect(ft);
    void expectWhole(String text) {
      final hint = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      );
      expect(
        hint.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(hint.size.width),
        reason: text,
      );
    }

    now = noon;
    await show(tester, null);
    expectWhole('No GPS level');
    expect(ft, findsNothing);
    final rects = <String, Rect>{};

    for (var second = 0; second <= 60; second++) {
      now = noon.add(Duration(seconds: second));
      await fix(tester, speedMps: 0);
    }
    expectWhole('~4,861');
    rects['GPS hint'] = unit();

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    rects['focused'] = unit();

    await tester.enterText(find.byType(TextField), '4861.7');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.cancel_outlined), findsOneWidget);
    rects['entered'] = unit();

    await tester.pump(typingPause);

    await tester.pumpWidget(const SizedBox());
    await show(tester, null, gauge: SavedLevel(4861.7, LevelSource.usgs, now));
    expectWhole('4861.7');
    rects['gauge hint'] = unit();

    await tester.pumpWidget(const SizedBox());
    await show(tester, null);
    expect(ft, findsNothing);
    await tester.enterText(find.byType(TextField), '4');
    await tester.pump();
    rects['typing with no GPS level'] = unit();
    await tester.pump(typingPause);

    expect(rects, hasLength(5));
    expect(rects.values.toSet(), hasLength(1), reason: '$rects');
  });
}
