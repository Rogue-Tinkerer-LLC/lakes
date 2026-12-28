import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonar/compass.dart';
import 'package:sonar/depth_screen.dart';
import 'package:sonar/info_button.dart';
import 'package:sonar/level.dart';
import 'package:sonar/location.dart';
import 'package:sonar/theme.dart';

import 'fixtures.dart';

void main() {
  // The usual test font is far wider than the one on a phone.
  setUpAll(loadRoboto);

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
    Size size = const Size(360, 740),
    ThemeData? theme,
  }) async {
    location = StreamController();
    compass = StreamController.broadcast();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? lightTheme,
        home: DepthScreen(
          lake: lake,
          location: location.stream,
          compass: compass.stream,
          savedLevel: savedLevel,
          onLevelChanged: (_) {},
          savedGaugeLevel: gauge,
          fetchGaugeLevel: () async => null,
          onGaugeLevelChanged: (_) {},
          now: () => now,
          // The map has tests of its own.
          map: MapPlacement.page,
        ),
      ),
    );
  }

  Future<void> fix(WidgetTester tester, {double? speedMps}) {
    location.add(
      GotFix(
        Fix(
          time: now,
          lat: latOf(0),
          lon: lonOf(0),
          accuracyM: 30,
          speedMps: speedMps,
          courseDeg: 225,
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
    expect(rows, greaterThan(4));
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
      (
        SavedLevel(
          4861.7,
          LevelSource.typed,
          noon.subtract(const Duration(minutes: 59)),
        ),
        'Entered 59 minutes ago',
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
        if (scale == 1) {
          await fix(tester, speedMps: 0);
          expectOneLineEach(tester);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('rows fit one line with an entered level', (tester) async {
    now = noon;
    await show(tester, SavedLevel(4861.7, LevelSource.typed, set));
    compass.add(225);
    await fix(tester, speedMps: 0);
    expect(find.text('0\u00a0ft within a 98\u00a0ft radius'), findsNothing);
    expect(
      find.text('Under 1\u00a0ft within a 98\u00a0ft radius'),
      findsOneWidget,
    );
    expect(find.text('225° SW'), findsOneWidget);
    expectOneLineEach(tester);

    await fix(tester, speedMps: 30);
    expect(find.text('218° SW'), findsOneWidget);
    expectOneLineEach(tester);
  });

  testWidgets('rows fit one line with no level', (tester) async {
    now = noon;
    await show(tester, null);
    await fix(tester, speedMps: 0);
    expect(find.text('Enter the water level.'), findsOneWidget);
    expectOneLineEach(tester);

    await tester.enterText(find.byType(TextField), '9');
    await tester.pump(typingPause);
    expect(find.text('Enter 4751.7 to 4898.7 ft.'), findsOneWidget);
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
    await send(at(0), 'no level');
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

  testWidgets('everything fits a 360 by 800 screen', (tester) async {
    now = noon;
    await show(tester, typed);
    tester.view.physicalSize = const Size(360, 800);
    // A status bar, and the bar for gestures.
    tester.view.padding = const FakeViewPadding(top: 32, bottom: 24);
    compass.add(225);
    await fix(tester, speedMps: 0);

    final footer = find.text('Estimate only. Not for navigation.');
    expect(
      tester.getBottomLeft(find.text('Position')).dy,
      lessThanOrEqualTo(tester.getTopLeft(footer).dy),
    );
    final dial = tester.getRect(find.byType(Compass));
    expect(tester.getBottomLeft(footer).dy, lessThanOrEqualTo(dial.top));
    expect(dial.bottom, lessThanOrEqualTo(800 - 24));
    final scrolling = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrolling.position.maxScrollExtent, 0);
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
        of: find.text('Lake Pueblo Map and Depth Finder'),
        matching: find.byType(RichText),
      ),
    );
    expect(title.text.style!.fontSize, 22);
    expect(
      title.getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(title.size.width),
    );
  });

  testWidgets('the unit is always there, and never moves', (tester) async {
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
    final rects = {'empty': unit()};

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
    await tester.enterText(find.byType(TextField), '4');
    await tester.pump();
    rects['typing'] = unit();
    await tester.pump(typingPause);

    expect(rects, hasLength(5));
    expect(rects.values.toSet(), hasLength(1), reason: '$rects');
  });

  /// What is cut off, or broken inside a word.
  List<String> cutTexts(WidgetTester tester) => [
    for (final element in find.byType(RichText).evaluate())
      if (element.renderObject! as RenderParagraph case final paragraph
          when paragraph.didExceedMaxLines ||
              paragraph.getMinIntrinsicWidth(double.infinity) >
                  paragraph.size.width + 0.5)
        paragraph.text.toPlainText(),
  ];

  /// Whether all of the field's text is inside the field.
  bool fieldShowsAll(WidgetTester tester) {
    final editable = tester.state<EditableTextState>(find.byType(EditableText));
    final render = editable.renderEditable;
    final boxes = render.getBoxesForSelection(
      TextSelection(
        baseOffset: 0,
        extentOffset: editable.textEditingValue.text.length,
      ),
    );
    return boxes.isNotEmpty &&
        boxes.every(
          (box) => box.left >= -0.5 && box.right <= render.size.width + 0.5,
        );
  }

  /// Whether each row has its value below its label. A value beside its label
  /// must be on one line.
  Map<String, bool> stackedRows(WidgetTester tester) {
    final stacked = <String, bool>{};
    for (final element in find.byType(LabeledRow).evaluate()) {
      final row = element.widget as LabeledRow;
      Finder inRow(Finder matching) => find.descendant(
        of: find.byWidget(row),
        matching: matching,
        skipOffstage: false,
      );
      final label = tester.getRect(inRow(find.text(row.label)).first);
      final value = tester.getRect(inRow(find.byWidget(row.child)).first);
      final below = value.top >= label.bottom;
      stacked[row.label] = below;
      if (below) {
        expect(value.left, 16, reason: row.label);
        continue;
      }
      expect(value.left, greaterThan(label.right), reason: row.label);
      for (final text
          in find
              .descendant(
                of: find.byWidget(row.child),
                matching: find.byType(RichText),
              )
              .evaluate()) {
        final paragraph = text.renderObject! as RenderParagraph;
        expect(
          paragraph.getMaxIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(paragraph.size.width + 0.5),
          reason: row.label,
        );
      }
    }
    return stacked;
  }

  for (final width in [360.0, 412.0]) {
    testWidgets('only the Shallow value spans a $width screen', (tester) async {
      now = noon;
      await show(tester, typed, size: Size(width, 800));
      await fix(tester, speedMps: 0);

      expect(stackedRows(tester), {
        'Shallow': true,
        'Water level': false,
        'Speed': false,
        'Position': false,
      });
      final value = tester.getRect(find.textContaining('within'));
      expect(value.left, 16);
      expect(value.right, width - 16);
    });
  }

  testWidgets('a wrapped Shallow value does not move the rows', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3.12;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    now = noon;
    final tops = <double>{};
    // Dry, and the longer "Under 1 ft".
    for (final level in [4839.0, 4861.7]) {
      await tester.pumpWidget(const SizedBox());
      await show(
        tester,
        SavedLevel(level, LevelSource.typed, noon),
        size: const Size(320, 740),
      );
      await fix(tester, speedMps: 0);
      tops.add(tester.getTopLeft(find.text('Water level')).dy);
      expect(
        tester.getRect(find.textContaining('within')).bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(Divider).first).top),
      );
    }
    expect(tops, hasLength(1));
  });

  testWidgets('stacked rows are evenly spaced', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    now = noon;
    await show(tester, typed, size: const Size(360, 1500));
    await fix(tester, speedMps: 0);

    final rows = [
      for (final label in ['Speed', 'Position'])
        find.widgetWithText(LabeledRow, label),
    ];
    final labels = {
      for (final (i, label) in ['Speed', 'Position'].indexed)
        tester.getCenter(find.text(label)).dy - tester.getTopLeft(rows[i]).dy,
    };
    expect(labels, hasLength(1));
  });

  for (final width in [320.0, 360.0, 412.0]) {
    for (final scale in [1.0, 1.3, 1.6, 2.0, 2.5, 3.0, 3.12]) {
      testWidgets('nothing is cut at width $width and scale $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        now = noon;
        final size = Size(width, 740);
        final wrong = <String>[];

        void check(String state) {
          wrong.addAll([
            for (final text in cutTexts(tester)) '$state: "$text"',
          ]);
          final error = tester.takeException();
          if (error != null) wrong.add('$state: $error');
          final stacked = stackedRows(tester);
          expect(stacked, hasLength(greaterThan(3)), reason: state);
          // The Shallow value always has the row to itself.
          expect(stacked.remove('Shallow'), isNot(false));
          expect(stacked.values.toSet(), hasLength(1), reason: '$stacked');
          if (width == 360 && scale == 1) {
            expect(stacked.values, everyElement(isFalse));
          }
          if (scale >= 2) expect(stacked.values, everyElement(isTrue));
        }

        for (final (name, theme) in [
          ('light', lightTheme),
          ('dark', darkTheme),
        ]) {
          await tester.pumpWidget(const SizedBox());
          await show(
            tester,
            null,
            gauge: SavedLevel(4898.7, LevelSource.usgs, noon),
            size: size,
            theme: theme,
          );
          compass.add(257);
          await fix(tester, speedMps: 0);
          expect(find.text('4898.7'), findsOneWidget);
          expect(find.text('257° W'), findsOneWidget);
          check('$name hint');

          final field = find.byType(TextField);
          await tester.ensureVisible(field);
          await tester.pump();
          await tester.enterText(field, '4898.7');
          await tester.pump(typingPause);
          await tester.pumpAndSettle();
          if (!fieldShowsAll(tester)) wrong.add('$name: typing cut');
          check('$name typing');

          await tester.enterText(field, '4,861.745');
          await tester.pump(typingPause);
          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pumpAndSettle();
          expect(find.widgetWithText(TextField, '4861.7'), findsOneWidget);
          if (!fieldShowsAll(tester)) wrong.add('$name: applied cut');
          check('$name applied');

          await tester.pumpWidget(const SizedBox());
          await show(
            tester,
            SavedLevel(4898.7, LevelSource.typed, noon),
            size: size,
            theme: theme,
          );
          await fix(tester, speedMps: 30);
          if (!fieldShowsAll(tester)) wrong.add('$name: entered cut');
          check('$name entered');

          final unit = find.descendant(of: field, matching: find.text('ft'));
          final clear = find.byTooltip('Clear the field');
          await tester.ensureVisible(clear);
          await tester.pump();
          expect(unit.hitTestable(), findsOneWidget);
          final target = tester.getSize(clear);
          expect(target.shortestSide, greaterThanOrEqualTo(48));
          await tester.tap(clear);
          await tester.pump();
          // The level stays in use, and shows as the hint.
          expect(tester.widget<TextField>(field).controller!.text, isEmpty);
          check('$name cleared');
        }

        expect(wrong, isEmpty);
      });
    }
  }
}
