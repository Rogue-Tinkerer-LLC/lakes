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
