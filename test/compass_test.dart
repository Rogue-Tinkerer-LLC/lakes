import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonar/compass.dart';
import 'package:sonar/heading.dart';
import 'package:sonar/theme.dart';

import 'fixtures.dart';

void main() {
  setUpAll(loadRoboto);

  Future<void> show(
    WidgetTester tester,
    double? heading, {
    double width = 360,
    double textScale = 1,
  }) {
    tester.view.physicalSize = Size(width, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      MaterialApp(
        theme: darkTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 740),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: Column(children: [Compass(heading: heading)]),
          ),
        ),
      ),
    );
  }

  /// Where the dial is turned to now, or null when it is blank.
  double? dial(WidgetTester tester) => tester
      .widgetList<CustomPaint>(
        find.descendant(
          of: find.byType(Compass),
          matching: find.byType(CustomPaint),
        ),
      )
      .map((paint) => paint.painter)
      .whereType<CompassPainter>()
      .single
      .heading;

  for (final (from, to) in [(359.0, 1.0), (1.0, 359.0)]) {
    testWidgets('turns from $from to $to through north', (tester) async {
      await show(tester, from);
      await show(tester, to);
      expect(find.text('${to.round()}° N'), findsOneWidget);

      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final degrees = dial(tester)! % 360;
        expect(degrees <= 1 || degrees >= 359, isTrue, reason: '$degrees');
      }
      expect(dial(tester)! % 360, closeTo(to, 1e-9));
    });
  }

  testWidgets('keeps up over several turns', (tester) async {
    await show(tester, 0);
    for (var degrees = 0; degrees <= 1080; degrees += 90) {
      await show(tester, degrees % 360);
      await tester.pumpAndSettle();
      expect(dial(tester), closeTo(degrees, 1e-9));
    }
  });

  for (final (gap, first, second) in [
    (20, 170.0, 340.0),
    (200, 170.0, 340.0),
  ]) {
    testWidgets('goes the short way from where it is after $gap ms', (
      tester,
    ) async {
      await show(tester, 0);
      await show(tester, first);
      await tester.pump(Duration(milliseconds: gap));
      final from = dial(tester)!;
      final short = turnBetween(from, second);
      expect((second - from).abs(), greaterThan(180));

      await show(tester, second);
      await tester.pumpAndSettle();
      expect(dial(tester)! - from, closeTo(short, 1e-9));
    });
  }

  testWidgets('a rebuild does not hold up a turn', (tester) async {
    await show(tester, 0);
    await show(tester, 90);
    await tester.pump(const Duration(milliseconds: 200));
    await show(tester, 90);
    await tester.pump(const Duration(milliseconds: 50));
    expect(dial(tester), 90);
  });

  testWidgets('without a heading it is blank, not north', (tester) async {
    await show(tester, null);

    expect(find.text('No heading'), findsOneWidget);
    expect(find.textContaining('°'), findsNothing);
    expect(dial(tester), isNull);
  });

  testWidgets('starts at the first heading, without a swing', (tester) async {
    await show(tester, null);
    await show(tester, 200);
    expect(dial(tester), 200);

    await show(tester, null);
    expect(dial(tester), isNull);
  });

  /// What the dial looks like: whether the point of the screen that is this
  /// far in from the rim, at an angle clockwise from the top, is as bright as
  /// the ink. The [across] is to the clockwise side.
  Future<bool Function(double angle, double fromRim, [double across])> look(
    WidgetTester tester,
    double? heading,
  ) async {
    await show(tester, heading);
    await tester.pumpAndSettle();
    final paint = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is CompassPainter,
    );
    final size = tester.getSize(paint);
    final painter = tester.widget<CustomPaint>(paint).painter!;
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), size);
    final picture = recorder.endRecording();
    final pixels = (await tester.runAsync(() async {
      final image = await picture.toImage(
        size.width.ceil(),
        size.height.ceil(),
      );
      return image.toByteData();
    }))!;
    return (angle, fromRim, [across = 0]) {
      final radians = angle * pi / 180;
      final out = CompassPainter.radius - fromRim;
      final x = size.width / 2 + out * sin(radians) + across * cos(radians);
      final y =
          CompassPainter.rimTop +
          CompassPainter.radius -
          out * cos(radians) +
          across * sin(radians);
      // Red stands for brightness, since the ink is white and the rest gray.
      final at = y.floor() * size.width.ceil() + x.floor();
      return pixels.getUint8(at * 4) > 200;
    };
  }

  /// Ink to both sides of the middle, where a tick has none.
  bool isArrowhead(bool Function(double, double, [double]) ink, double angle) {
    const inside = CompassPainter.arrowLength - 2;
    return ink(angle, inside, -4) &&
        ink(angle, inside, 4) &&
        !ink(angle, 3, -6) &&
        !ink(angle, 3, 6);
  }

  bool hasLetter(bool Function(double, double, [double]) ink, double angle) {
    var dots = 0;
    for (var down = -7.0; down <= 7; down++) {
      for (var across = -7.0; across <= 7; across++) {
        if (ink(angle, CompassPainter.northFromRim + down, across)) dots++;
      }
    }
    return dots > 30;
  }

  for (final (heading, angle) in [
    (0.0, 0.0),
    (45.0, -45.0),
    (315.0, 45.0),
    (20.0, -20.0),
  ]) {
    testWidgets('draws north at $angle when heading $heading', (tester) async {
      final ink = await look(tester, heading);

      expect(isArrowhead(ink, angle), isTrue);
      expect(hasLetter(ink, angle), isTrue);
      if (angle != 0) expect(isArrowhead(ink, -angle), isFalse);
    });
  }

  for (final heading in [90.0, 180.0, 270.0]) {
    testWidgets('draws no other point like north, at $heading', (tester) async {
      final ink = await look(tester, heading);

      expect(isArrowhead(ink, 0), isFalse);
      expect(hasLetter(ink, 0), isTrue);
    });
  }

  testWidgets('draws nothing in ink without a heading', (tester) async {
    final ink = await look(tester, null);

    for (var angle = -60.0; angle <= 60; angle += 5) {
      expect(isArrowhead(ink, angle), isFalse);
      expect(hasLetter(ink, angle), isFalse);
    }
  });

  testWidgets('grows no wider than the rows', (tester) async {
    await show(tester, 200);
    final height = tester.getSize(find.byType(Compass)).height;

    for (final width in [320.0, 360.0, 412.0]) {
      await show(tester, 200, width: width, textScale: 3.12);
      final grown = tester.getSize(find.byType(Compass)).height;
      expect(grown, closeTo(height * (width - 32) / 280, 0.01));
    }
  });
}
