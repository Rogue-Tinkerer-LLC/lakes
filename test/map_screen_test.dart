import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/agreement.dart';
import 'package:lakes/depth_map.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/format.dart';
import 'package:lakes/drop_panel.dart';
import 'package:lakes/info_button.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/level.dart';
import 'package:lakes/location.dart';
import 'package:lakes/map_bands.dart';
import 'package:lakes/map_colors.dart';
import 'package:lakes/map_legend.dart';
import 'package:lakes/map_readout.dart';
import 'package:lakes/map_view.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:lakes/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fixtures.dart';

void main() {
  setUpAll(loadInter);

  // It gets 1 ft deeper every 10 columns, from dry ground west of column 100,
  // and has no readings east of column 280.
  final floors = [
    for (var row = 0; row < 400; row++)
      [for (var col = 0; col < 300; col++) col >= 280 ? null : 1700 - col],
  ];
  late Lake lake;

  /// Where all of it is as large as fits a phone.
  const wholeZoom = 0;
  late StreamController<LocationUpdate> location;
  late StreamController<double> compass;
  late DateTime now;
  late List<SavedLevel?> stored;
  final typed = SavedLevel(4860, LevelSource.typed, noon);

  setUp(() {
    // A new one each time, since what is built from it belongs to one test.
    lake = lakeOf(floors);
    location = StreamController();
    compass = StreamController.broadcast();
    now = noon;
    stored = [];
  });

  Widget screen({bool level = true}) => DepthScreen(
    keepScreenOn: screenLeftAlone(),
    lake: lake,
    lakes: const [],
    onOpenLake: (_) {},
    location: location.stream,
    compass: compass.stream,
    savedLevel: level ? typed : null,
    onLevelChanged: stored.add,
    savedGaugeLevel: null,
    fetchGaugeLevel: () async => null,
    now: () => now,
  );

  /// Lets the pictures of the cells come, which takes real time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(
    WidgetTester tester, {
    bool level = true,
    Size size = const Size(360, 800),
    ThemeData? theme,
    double scale = 1,
    double inset = 24,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    final insets = FakeViewPadding(top: 32, bottom: inset);
    tester.view.padding = insets;
    tester.view.viewPadding = insets;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? darkTheme,
        home: RepaintBoundary(child: screen(level: level)),
      ),
    );
    await settle(tester);
  }

  /// Puts the boat in the middle of a cell.
  Future<void> fixAt(
    WidgetTester tester, {
    double row = 200,
    double col = 150,
    double accuracyM = 30,
    double speedMps = 0,
  }) async {
    location.add(
      GotFix(
        Fix(
          time: now,
          lat: latOf(row),
          lon: lonOf(col),
          accuracyM: accuracyM,
          speedMps: speedMps,
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> openPanel(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.anchor));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  final cells = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is CellsPainter,
  );
  CellsPainter cellsOf(WidgetTester tester) =>
      tester.widget<CustomPaint>(cells).painter! as CellsPainter;
  Set<CellsPicture> shown(WidgetTester tester) {
    final CellsPainter(:backdrop, :picture, :edges) = cellsOf(tester);
    return {?backdrop, ?picture, ...edges};
  }

  final rose = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is RosePainter,
  );

  testWidgets('the star turns to true north', (tester) async {
    // Its grid is turned the most.
    lake = bundledLake('blue-mesa');
    await show(tester);
    // Or the map would wait for a position.
    location.add(const NoFix(NoFixReason.locationOff));
    await settle(tester);

    final northDeg = starNorthOnGrid(lake.floor);
    expect(northDeg, closeTo(1.06, 0.01));
    expect(rose, paints..rotate(angle: northDeg * pi / 180));
  });

  /// With nothing in the way of it, and in the map's lower left.
  void expectRose(WidgetTester tester) {
    final at = tester.getRect(rose);
    final map = tester.getRect(cells);
    expect(map.expandToInclude(at), map);
    expect(at.center.dx, lessThan(map.center.dx - MarksPainter.boatRadius));
    for (final other in [
      ...find.byType(MapPlate).evaluate(),
      ...find.byTooltip(strings.recenter).evaluate(),
    ]) {
      final box = other.renderObject! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      expect(rect.overlaps(at), isFalse, reason: '$rect and $at');
    }
  }

  MarksPainter marksOf(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<MarksPainter>()
      .single;

  /// Where a cell is on the screen.
  Offset onScreen(WidgetTester tester, double row, double col) {
    final rect = tester.getRect(cells);
    return rect.topLeft +
        cellsOf(tester).view
            .toScreen((row: row + 0.5, col: col + 0.5), rect.size);
  }

  Future<void> pinch(WidgetTester tester, double times) async {
    final center = tester.getCenter(cells);
    const from = Offset(40, 0);
    final left = await tester.startGesture(center - from);
    final right = await tester.startGesture(center + from);
    await left.moveTo(center - from * times);
    await right.moveTo(center + from * times);
    await tester.pump();
    await left.up();
    await right.up();
    await settle(tester);
  }

  Future<Color Function(Offset)> pixels(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    final image = await tester.runAsync(() => boundary.toImage());
    final bytes = (await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    return (at) {
      final i = (at.dy.floor() * image!.width + at.dx.floor()) * 4;
      return Color.fromARGB(
        255,
        bytes.getUint8(i),
        bytes.getUint8(i + 1),
        bytes.getUint8(i + 2),
      );
    };
  }

  for (final (name, theme, colors) in [
    ('light', lightTheme, MapColors.light),
    ('dark', darkTheme, MapColors.dark),
  ]) {
    testWidgets('shallow is lighter than deep in the $name theme', (
      tester,
    ) async {
      await show(tester, theme: theme);
      await fixAt(tester, col: 175, accuracyM: 1);
      final pixel = await pixels(tester);
      double brightness(double col) =>
          pixel(onScreen(tester, 190, col)).computeLuminance();

      // Between 4 and 16 ft, one after another.
      expect(brightness(145), greaterThan(brightness(180)));
      expect(brightness(180), greaterThan(brightness(210)));
      expect(brightness(210), greaterThan(brightness(250)));
      expect(pixel(onScreen(tester, 190, 90)), colors.ground);
      expect(pixel(tester.getCenter(cells)), MapColors.mark);
      expect(marksOf(tester).boat, tester.getSize(cells).center(Offset.zero));
    });
  }

  group('the caution', () {
    /// The one line of it, all in view between the title and [bottom], with
    /// nothing over it.
    Rect expectCaution(WidgetTester tester, double bottom) {
      final caution = find.text(strings.caution, skipOffstage: false);
      expect(caution, findsOneWidget);
      expect(caution.hitTestable(), findsOneWidget);
      final rect = tester.getRect(caution);
      expect(
        rect.top,
        greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
      );
      expect(rect.bottom, bottom);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: caution, matching: find.byType(RichText)),
      );
      expect(
        paragraph.getMaxIntrinsicHeight(paragraph.size.width),
        lessThanOrEqualTo(paragraph.size.height),
      );
      expect(tester.takeException(), isNull);
      return rect;
    }

    for (final size in const [
      Size(320, 640),
      Size(360, 800),
      Size(393, 852),
      Size(412, 915),
    ]) {
      for (final scale in [1.0, 1.3, 1.5, 1.6, 2.0]) {
        testWidgets('is whole over the map at $size and scale $scale', (
          tester,
        ) async {
          await show(tester, size: size, scale: scale);
          // Down to the bar for gestures.
          final bottom = size.height - 24;
          final at = expectCaution(tester, bottom);
          compass.add(225);
          await fixAt(tester, speedMps: 5, accuracyM: 60);
          expect(expectCaution(tester, bottom), at);
          expect(
            tester.getRect(find.byType(DepthMap)),
            Rect.fromLTRB(0, 88, size.width, size.height),
          );

          await openPanel(tester);
          expect(expectCaution(tester, bottom), at);
          final position = tester
              .state<ScrollableState>(
                find
                    .descendant(
                      of: find.byType(DropPanel),
                      matching: find.byType(Scrollable),
                    )
                    .first,
              )
              .position;
          position.jumpTo(position.maxScrollExtent);
          await tester.pump();
          expect(expectCaution(tester, bottom), at);
          final field = tester.getRect(find.byType(TextField));
          expect(field.bottom, lessThan(at.top));
        });
      }
    }

    final plate = find
        .ancestor(
          of: find.text(strings.caution),
          matching: find.byType(ColoredBox),
        )
        .first;

    for (final size in const [
      Size(320, 640),
      Size(360, 800),
      Size(402, 874),
      Size(440, 956),
    ]) {
      // Without a bar for gestures, on Android, and on an iPhone.
      for (final inset in [0.0, 24.0, 34.0]) {
        testWidgets('has all of the map\'s marks above it at $size and inset '
            '$inset', (tester) async {
          for (final scale in [1.0, 2.0]) {
            await show(tester, size: size, scale: scale, inset: inset);
            await fixAt(tester, speedMps: 5, accuracyM: 6);
            final at = expectCaution(tester, size.height - max(2, inset));
            expect(at.left, greaterThanOrEqualTo(0));
            expect(at.right, lessThanOrEqualTo(size.width));
            final bar = tester.getRect(plate);
            expect(bar, Rect.fromLTRB(0, at.top, size.width, size.height));
            final key = tester.getRect(find.byType(MapLegend));
            expect(key.bottom, moreOrLessEquals(bar.top));
            expect(
              tester.getRect(find.byKey(const ValueKey('scale bar'))).bottom,
              lessThan(key.top),
            );
            final boat = tester.getTopLeft(cells) + marksOf(tester).boat!;
            // With its speed.
            expect(boat.dy + 50, lessThan(key.top));

            await tester.drag(cells, const Offset(60, 0));
            await settle(tester);
            expect(
              tester.getRect(find.byTooltip(strings.recenter)).bottom,
              lessThan(key.top),
            );
            await tester.pumpWidget(const SizedBox());
            location = StreamController();
          }
        });
      }
    }

    for (final (name, theme, colors) in [
      ('light', lightTheme, MapColors.light),
      ('dark', darkTheme, MapColors.dark),
    ]) {
      // With large text, more is covered than a picture holds around the map.
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'has the map behind it in the $name theme at scale $scale',
          (tester) async {
            await show(tester, theme: theme, scale: scale, inset: 34);
            // Far enough north that the lake goes on to the end of the screen.
            await fixAt(tester, row: 150);
            // Not only the coarse picture that is under it.
            final CellsPainter(:view, :picture) = cellsOf(tester);
            final down = 800 - tester.getCenter(cells).dy;
            expect(
              picture!.frame.top + picture.frame.height,
              greaterThan(view.center.row * view.pxPerCell + down),
            );
            final pixel = await pixels(tester);
            final bar = tester.getRect(plate);
            final ground = Color.alphaBlend(colors.plate, colors.ground);
            final empty = Color.alphaBlend(
              colors.plate,
              theme.colorScheme.surface,
            );
            // Beside the key, beside the words, and under the bar for gestures.
            for (final y in [bar.top - 10, bar.top + 10, 780.0, 799.0]) {
              final land = pixel(Offset(4, y));
              expect(land.r, closeTo(ground.r, 0.01), reason: '$y');
              expect(land.g, closeTo(ground.g, 0.01), reason: '$y');
              expect(land.b, closeTo(ground.b, 0.01), reason: '$y');
              final water = pixel(Offset(356, y));
              expect(water, isNot(land));
              expect(water, isNot(empty));
              // Blue, as only water is.
              expect(water.b, greaterThan(water.r));
            }
          },
        );
      }
    }

    for (final (inset, height) in [(0.0, 51), (24.0, 73), (34.0, 83)]) {
      testWidgets('is $height px high with the key at inset $inset', (
        tester,
      ) async {
        await show(tester, inset: inset);
        await fixAt(tester);
        expect(800 - tester.getRect(find.byType(MapLegend)).top, height);
      });
    }

    testWidgets('takes no tap or drag for the map, nor does the key', (
      tester,
    ) async {
      await show(tester);
      await fixAt(tester);
      final center = cellsOf(tester).view.center;
      for (final bar in [plate, find.byType(MapLegend)]) {
        await tester.tapAt(tester.getCenter(bar));
        await settle(tester);
        expect(marksOf(tester).tapped, isNull);
        await tester.dragFrom(tester.getCenter(bar), const Offset(-60, 0));
        await settle(tester);
        expect(cellsOf(tester).view.center, center);
      }
      await tester.tapAt(
        tester.getRect(find.byType(MapLegend)).topCenter - const Offset(0, 2),
      );
      await settle(tester);
      expect(marksOf(tester).tapped, isNotNull);
    });

    testWidgets('leaves the left edge to the menu', (tester) async {
      await show(tester);
      await tester.timedDragFrom(
        Offset(2, tester.getCenter(plate).dy),
        const Offset(240, 0),
        const Duration(milliseconds: 250),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Drawer), findsOneWidget);
    });

    testWidgets('is there without a map', (tester) async {
      await show(tester);
      expect(find.text(strings.waitingForGps), findsOneWidget);
      final at = expectCaution(tester, 776);
      for (var second = 0; second <= 5; second++) {
        now = noon.add(Duration(seconds: second));
        await fixAt(tester, col: 80, speedMps: 10);
      }
      expect(find.text(strings.levelTooLow), findsOneWidget);
      expect(expectCaution(tester, 776), at);

      await tester.pumpWidget(const SizedBox());
      location = StreamController();
      await show(tester, level: false);
      expect(find.text(strings.enterLevel), findsOneWidget);
      expect(expectCaution(tester, 776), at);
    });

    for (final size in const [Size(320, 640), Size(360, 800)]) {
      for (final scale in [1.0, 1.5, 2.0]) {
        testWidgets('is over the keyboard, and the field over it, at $size and '
            'scale $scale', (tester) async {
          await show(tester, size: size, scale: scale);
          await fixAt(tester);
          final before = expectCaution(tester, size.height - 24);
          final map = tester.getSize(find.byType(DepthMap));
          await openPanel(tester);
          final field = find.byType(TextField);
          await tester.ensureVisible(field);
          await tester.pump();
          await tester.tap(field);
          await tester.pump();
          for (final height in [10.0, 24.0, 300.0]) {
            tester.view.viewInsets = FakeViewPadding(bottom: height);
            tester.view.padding = FakeViewPadding(
              top: 32,
              bottom: max(0, 24 - height),
            );
            await tester.pump();
            // Or each step of it would paint the map again.
            expect(tester.getSize(find.byType(DepthMap)), map);
          }
          await tester.pump(const Duration(seconds: 1));
          final at = expectCaution(tester, size.height - 300);
          final typing = tester.getRect(find.byType(EditableText));
          expect(typing.bottom, lessThanOrEqualTo(at.top));
          expect(
            typing.top,
            greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
          );

          tester.view.viewInsets = FakeViewPadding.zero;
          tester.view.padding = const FakeViewPadding(top: 32, bottom: 24);
          await tester.pump();
          expect(expectCaution(tester, size.height - 24), before);
        });
      }
    }
  });

  group('the notes of a lake', () {
    final plate = find
        .ancestor(
          of: find.text(strings.caution),
          matching: find.byType(ColoredBox),
        )
        .first;

    /// The caution and then the [notes], in this order, each whole and with
    /// nothing over it, down to [bottom].
    void expectNotes(WidgetTester tester, List<String> notes, double bottom) {
      var end = tester.getRect(find.byType(AppBar)).bottom;
      for (final text in [strings.caution, ...notes]) {
        final found = find.text(text);
        expect(found.hitTestable(), findsOneWidget, reason: text);
        final rect = tester.getRect(found);
        expect(rect.top, greaterThanOrEqualTo(end), reason: text);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: found, matching: find.byType(RichText)),
        );
        expect(
          paragraph.getMaxIntrinsicHeight(paragraph.size.width),
          lessThanOrEqualTo(paragraph.size.height),
        );
        expect(
          paragraph.getMinIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(paragraph.size.width),
        );
        end = rect.bottom;
      }
      expect(end, moreOrLessEquals(bottom));
      expect(tester.takeException(), isNull);
    }

    /// What its file says of the lake, and the notes that come of it.
    final cases = [
      ((fastFallFt: null, longestEdgeFt: 125.0), [strings.betweenLines]),
      ((fastFallFt: 1.5, longestEdgeFt: null), [strings.fastLevel]),
      (
        (fastFallFt: 1.5, longestEdgeFt: 125.0),
        [strings.fastLevel, strings.betweenLines],
      ),
    ];

    for (final (facts, notes) in cases) {
      void noteThem() => lake = lakeOf(
        floors,
        longestEdgeFt: facts.longestEdgeFt,
        fastFallFt: facts.fastFallFt,
      );

      for (final size in const [Size(320, 640), Size(360, 800)]) {
        for (final scale in [1.0, 1.5, 2.0, 3.0]) {
          testWidgets('$notes under the caution, below the key, at '
              '$size and scale $scale', (tester) async {
            noteThem();
            await show(tester, size: size, scale: scale);
            await fixAt(tester, speedMps: 5, accuracyM: 6);

            expectNotes(tester, notes, size.height - 24);
            final bar = tester.getRect(plate);
            expect(bar.bottom, size.height);
            expect(bar.width, size.width);
            final key = tester.getRect(find.byType(MapLegend));
            expect(key.bottom, moreOrLessEquals(bar.top));
            final boat = tester.getTopLeft(cells) + marksOf(tester).boat!;
            expect(boat.dy, lessThan(key.top));
          });
        }
      }

      for (final scale in [1.0, 1.5, 2.0]) {
        testWidgets('$notes make way for the keyboard at scale '
            '$scale', (tester) async {
          const size = Size(320, 640);
          noteThem();
          await show(tester, size: size, scale: scale);
          await fixAt(tester);
          final map = tester.getSize(find.byType(DepthMap));
          await openPanel(tester);
          final field = find.byType(TextField);
          await tester.ensureVisible(field);
          await tester.pump();
          await tester.tap(field);
          await tester.pump();
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          tester.view.padding = const FakeViewPadding(top: 32);
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));

          expect(tester.getSize(find.byType(DepthMap)), map);
          final caution = find.text(strings.caution);
          expect(caution.hitTestable(), findsOneWidget);
          final at = tester.getRect(caution);
          expect(at.bottom, moreOrLessEquals(size.height - 300));
          final typing = tester.getRect(find.byType(EditableText));
          expect(typing.bottom, lessThanOrEqualTo(at.top));
          expect(
            typing.top,
            greaterThanOrEqualTo(tester.getRect(find.byType(AppBar)).bottom),
          );

          tester.view.viewInsets = FakeViewPadding.zero;
          tester.view.padding = const FakeViewPadding(top: 32, bottom: 24);
          await tester.pump();
          expect(find.text(notes.last).hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }
    }

    for (final (name, theme) in [('light', lightTheme), ('dark', darkTheme)]) {
      testWidgets('have the color of the caution in the $name theme', (
        tester,
      ) async {
        final (facts, notes) = cases.last;
        lake = lakeOf(
          floors,
          longestEdgeFt: facts.longestEdgeFt,
          fastFallFt: facts.fastFallFt,
        );
        await show(tester, theme: theme);

        for (final text in [strings.caution, ...notes]) {
          final style = tester
              .renderObject<RenderParagraph>(
                find.descendant(
                  of: find.text(text),
                  matching: find.byType(RichText),
                ),
              )
              .text
              .style!;
          // The test of the theme holds this one to its contrast.
          expect(style.color, theme.colorScheme.onSurface, reason: text);
          expect(style.fontFamily, fontFamily);
          expect(
            find.ancestor(of: find.text(text), matching: plate),
            findsOneWidget,
          );
        }
      });
    }

    for (final (id, notes) in [
      ('pueblo', <String>[]),
      ('lake-isabel', [strings.betweenLines]),
      ('pinewood', [strings.fastLevel, strings.betweenLines]),
    ]) {
      testWidgets('are ${notes.length} at $id', (tester) async {
        lake = bundledLake(id);
        await show(tester);

        expect(tester.widget<LakeNotes>(find.byType(LakeNotes)).notes, notes);
        expectNotes(tester, notes, 776);
      });
    }
  });

  group('the panel', () {
    final button = find.byIcon(Icons.anchor);
    final field = find.byType(TextField);

    Future<void> slide(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('has the water level alone', (tester) async {
      await show(tester);
      await fixAt(tester);
      expect(field, findsNothing);
      expect(find.byType(LabeledRow), findsNothing);
      // One in the corner of the map.
      expect(find.text('5 ft'), findsOneWidget);

      await openPanel(tester);
      expect(field.hitTestable(), findsOneWidget);
      expect(find.byType(LabeledRow), findsOneWidget);
      expect(find.text('5 ft'), findsOneWidget);
      expect(
        tester.getRect(find.byType(LabeledRow)).top,
        greaterThan(tester.getRect(find.byType(AppBar)).bottom),
      );
      // The map goes on under it.
      final before = cellsOf(tester).view.center;
      await fixAt(tester, col: 180);
      expect(find.text('8 ft'), findsOneWidget);
      expect(cellsOf(tester).view.center, isNot(before));
    });

    for (final size in const [
      Size(320, 640),
      Size(360, 640),
      Size(360, 800),
      Size(393, 852),
      Size(412, 915),
    ]) {
      for (final scale in [1.0, 1.3, 1.6, 2.0]) {
        testWidgets('is not over the boat, nor the depth where both fit, at '
            '$size and scale $scale', (tester) async {
          await show(tester, size: size, scale: scale);
          final panel = find
              .descendant(
                of: find.byType(DropPanel),
                matching: find.byType(Material),
              )
              .first;
          for (final accuracyM in [6.0, 60.0]) {
            await fixAt(tester, accuracyM: accuracyM);
            final before = tester.getRect(find.byType(MapReadout));
            final boat = marksOf(tester).boat;
            await openPanel(tester);
            await settle(tester);
            final end = tester.getRect(panel).bottom;
            final map = tester.getRect(cells);
            final readout = tester.getRect(find.byType(MapReadout));
            final reach = Rect.fromCircle(
              center: map.topLeft + marksOf(tester).boat!,
              radius: 20,
            );
            expect(reach.top, greaterThanOrEqualTo(end - 0.01));
            expect(map.expandToInclude(reach), map);
            expect(reach.overlaps(readout.deflate(0.01)), isFalse);
            if (accuracyM == 6 && (scale == 1 || size.height >= 800)) {
              expect(readout.top, closeTo(end + 8, 0.01));
            }
            if (readout.top < end) {
              // Not half of it.
              expect(readout.topLeft, before.topLeft);
            }

            await tester.tap(button);
            await slide(tester);
            await settle(tester);
            expect(tester.getRect(find.byType(MapReadout)), before);
            expect(marksOf(tester).boat, boat);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('has the reason for no depth under it, clear of the request '
        'for a level', (tester) async {
      await show(tester, level: false);
      // Out by itself.
      final end = tester.getRect(field).bottom;
      for (final reason in NoFixReason.values) {
        location.add(NoFix(reason));
        await settle(tester);
        final readout = tester.getRect(find.byType(MapReadout));
        final request = tester.getRect(find.text(strings.enterLevel));
        expect(readout.top, greaterThan(end));
        expect(request.top, greaterThan(readout.bottom));
      }
    });

    testWidgets('comes down from under the app bar', (tester) async {
      await show(tester);
      final bar = tester.getRect(find.byType(AppBar)).bottom;
      await tester.tap(button);
      await tester.pump();
      final tops = <double>[];
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        tops.add(tester.getRect(find.byType(SingleChildScrollView)).top);
      }
      expect(tops.first, lessThan(bar - 100));
      expect(tops, [...tops]..sort());
      expect(tops.last, bar);
    });

    final Map<String, Future<void> Function(WidgetTester)> ways = {
      'the button': (tester) => tester.tap(button),
      'a tap on the map': (tester) =>
          tester.tapAt(tester.getRect(cells).bottomCenter - const Offset(0, 9)),
      'a swipe up': (tester) => tester.fling(
        find.text(strings.levelLabel),
        const Offset(0, -120),
        800,
      ),
      'a slow swipe up': (tester) => tester.timedDrag(
        find.text(strings.levelLabel),
        const Offset(0, -250),
        const Duration(seconds: 1),
      ),
      'the back gesture': (tester) => tester.binding.handlePopRoute(),
      'the menu': (tester) async {
        await tester.tap(find.byTooltip('Open navigation menu'));
        await slide(tester);
        await tester.binding.handlePopRoute();
      },
    };
    for (final MapEntry(key: way, value: close) in ways.entries) {
      testWidgets('closes by $way', (tester) async {
        await show(tester);
        await fixAt(tester);
        await openPanel(tester);
        expect(field, findsOneWidget);
        await close(tester);
        await slide(tester);
        expect(field, findsNothing);
        // Still the app, and none of it reached the map.
        expect(find.byType(DepthMap), findsOneWidget);
        expect(find.byType(Drawer), findsNothing);
        expect(marksOf(tester).tapped, isNull);
        expect(find.byTooltip(strings.recenter), findsNothing);

        // The map has its touches back.
        await tester.tapAt(onScreen(tester, 220, 175));
        await tester.pump();
        expect(marksOf(tester).tapped, isNotNull);
        await openPanel(tester);
        expect(field, findsOneWidget);
      });
    }

    testWidgets('back leaves the app once it is closed', (tester) async {
      await show(tester);
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await openPanel(tester);
      await tester.binding.handlePopRoute();
      await slide(tester);
      expect(field, findsNothing);
      expect(calls, isNot(contains('SystemNavigator.pop')));
      await tester.binding.handlePopRoute();
      expect(calls, contains('SystemNavigator.pop'));
    });

    testWidgets('a short pull springs back', (tester) async {
      await show(tester);
      await openPanel(tester);
      final before = tester.getRect(field);
      final finger = await tester.startGesture(
        tester.getCenter(find.text(strings.levelLabel)),
      );
      for (var step = 0; step < 3; step++) {
        await finger.moveBy(const Offset(0, -10));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.getRect(field).top, lessThan(before.top));
      await finger.up();
      await slide(tester);
      expect(tester.getRect(field), before);
    });

    /// Gone, with the map under it back in reach.
    Future<void> expectClosed(WidgetTester tester) async {
      await slide(tester);
      expect(field, findsNothing);
      await tester.tapAt(onScreen(tester, 220, 175));
      await tester.pump();
      expect(marksOf(tester).tapped, isNotNull);
    }

    /// A quick swipe that ends before the panel has moved much.
    Future<void> flick(WidgetTester tester, Offset from) async {
      final finger = await tester.startGesture(from);
      for (var step = 1; step <= 5; step++) {
        await finger.moveBy(
          const Offset(0, -12),
          timeStamp: Duration(milliseconds: 8 * step),
        );
        await tester.pump(const Duration(milliseconds: 8));
      }
      await finger.up(timeStamp: const Duration(milliseconds: 41));
      await tester.pump();
    }

    for (final gap in [0, 30, 80]) {
      testWidgets('closes by two swipes $gap ms apart', (tester) async {
        await show(tester);
        await fixAt(tester);
        await openPanel(tester);
        final panel = find.byType(SingleChildScrollView);
        await flick(tester, tester.getRect(panel).bottomCenter);
        await tester.pump(Duration(milliseconds: gap));
        await flick(tester, tester.getRect(panel).bottomCenter);
        await expectClosed(tester);
      });
    }

    testWidgets('closes by back in the middle of a swipe', (tester) async {
      await show(tester);
      await fixAt(tester);
      await openPanel(tester);
      final finger = await tester.startGesture(
        tester.getCenter(find.text(strings.levelLabel)),
      );
      for (var step = 0; step < 12; step++) {
        if (step == 4) await tester.binding.handlePopRoute();
        await finger.moveBy(const Offset(0, -12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await expectClosed(tester);
    });

    testWidgets('swipes away by its handle where the rest scrolls', (
      tester,
    ) async {
      await show(tester, size: const Size(320, 640), scale: 2);
      await openPanel(tester);
      final panel = tester.getRect(find.byType(SingleChildScrollView));
      await tester.flingFrom(
        Offset(160, panel.bottom + 12),
        const Offset(0, -120),
        800,
      );
      await slide(tester);
      expect(field, findsNothing);
    });

    testWidgets('a level typed in it changes the map', (tester) async {
      await show(tester);
      await fixAt(tester);
      expect(cellsOf(tester).picture!.frame.levelFt, 4860);
      await openPanel(tester);
      await tester.enterText(field, '4865');
      await tester.pump(typingPause);
      await settle(tester);
      expect(cellsOf(tester).picture!.frame.levelFt, 4865);
      expect(find.text('10 ft'), findsOneWidget);
    });

    for (final MapEntry(key: way, value: close) in ways.entries) {
      // It lasts longer than the typing pause, which would use the level too.
      if (way == 'a slow swipe up') continue;
      testWidgets('a level typed in it counts at once on closing by $way', (
        tester,
      ) async {
        await show(tester);
        await fixAt(tester);
        await openPanel(tester);
        await tester.enterText(field, '4870');
        await tester.pump();
        expect(find.text('5 ft'), findsOneWidget);
        expect(stored, isEmpty);
        // Through the menu and back takes longer than the typing pause.
        final menu = way == 'the menu';
        await (menu
            ? tester.tap(find.byTooltip('Open navigation menu'))
            : close(tester));
        expect([for (final level in stored) level?.feet], [4870]);
        if (menu) {
          await slide(tester);
          await tester.binding.handlePopRoute();
        }
        await slide(tester);
        await settle(tester);
        expect(field, findsNothing);
        expect(tester.testTextInput.isVisible, isFalse);
        expect(cellsOf(tester).picture!.frame.levelFt, 4870);
        expect(find.text('15 ft'), findsOneWidget);
      });
    }

    for (final MapEntry(key: way, value: close) in ways.entries) {
      for (final (size, scale) in const [
        (Size(360, 800), 1.0),
        (Size(320, 640), 2.0),
      ]) {
        // Where it scrolls, only the handle takes a swipe.
        if (scale > 1 && way.contains('swipe')) continue;
        testWidgets('says why a level was not used on closing by $way, at '
            'scale $scale', (tester) async {
          final calls = <String>[];
          final messenger = tester.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(SystemChannels.platform, (
            call,
          ) async {
            calls.add(call.method);
            return null;
          });
          addTearDown(
            () => messenger.setMockMethodCallHandler(
              SystemChannels.platform,
              null,
            ),
          );
          await show(tester, size: size, scale: scale);
          await fixAt(tester);
          await openPanel(tester);
          final why = find.textContaining('Enter 47');
          await tester.enterText(field, '48.7');
          await tester.pump();
          expect(why, findsNothing);
          await close(tester);
          await slide(tester);

          // As the keyboard's done key does, with the reason in view.
          expect(tester.widget<TextField>(field).controller!.text, '4860.0');
          expect(why.hitTestable(), findsOneWidget);
          expect(tester.testTextInput.isVisible, isFalse);
          expect(
            tester.getRect(find.byType(SingleChildScrollView)).top,
            tester.getRect(find.byType(AppBar)).bottom,
          );
          expect(find.byType(Drawer), findsNothing);
          expect(cellsOf(tester).view.center.col, closeTo(150.5, 0.01));

          // It has been said. With the reason out, a tall text leaves no map
          // beside the panel to tap.
          await (way == 'a tap on the map' && scale > 1
              ? tester.tap(button)
              : close(tester));
          await slide(tester);
          expect(field, findsNothing);
          expect(calls, isNot(contains('SystemNavigator.pop')));
          await openPanel(tester);
          expect(why, findsNothing);
          expect(tester.widget<TextField>(field).controller!.text, '4860.0');
        });
      }
    }

    testWidgets('closes at once when the reason has been seen', (tester) async {
      await show(tester);
      await openPanel(tester);
      final why = find.textContaining('Enter 47');
      await tester.enterText(field, '48.7');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(why, findsOneWidget);
      await tester.tap(button);
      await slide(tester);
      expect(field, findsNothing);
    });

    testWidgets('with no level before it, keeps what was typed', (
      tester,
    ) async {
      await show(tester, level: false);
      // Out by itself.
      await tester.enterText(field, '48.7');
      await tester.pump(typingPause);
      await tester.tap(button);
      await slide(tester);
      expect(field, findsOneWidget);
      await tester.tap(button);
      await slide(tester);
      expect(field, findsNothing);
      await openPanel(tester);
      expect(find.widgetWithText(TextField, '48.7'), findsOneWidget);
      expect(find.textContaining('Enter 47'), findsOneWidget);
    });

    testWidgets('does not slide where the phone leaves out motion', (
      tester,
    ) async {
      for (final features in const [
        FakeAccessibilityFeatures(disableAnimations: true),
        FakeAccessibilityFeatures(reduceMotion: true),
      ]) {
        tester.platformDispatcher.accessibilityFeaturesTestValue = features;
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await show(tester);
        await tester.tap(button);
        await tester.pump();
        expect(
          tester.getRect(find.byType(SingleChildScrollView)).top,
          tester.getRect(find.byType(AppBar)).bottom,
        );
        await tester.tap(button);
        await tester.pump();
        await tester.pump();
        expect(field, findsNothing);
      }
    });

    testWidgets('its button says what it is for, and whether it is out', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await show(tester);
      final node = find.byTooltip('Water level');
      expect(
        tester.getSemantics(node),
        isSemantics(
          isButton: true,
          tooltip: 'Water level',
          hasExpandedState: true,
          isExpanded: false,
        ),
      );
      await openPanel(tester);
      expect(
        tester.getSemantics(node),
        isSemantics(hasExpandedState: true, isExpanded: true),
      );
      semantics.dispose();
    });
  });

  for (final width in [320.0, 360.0, 412.0]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('the far scale is in miles at width $width and scale '
          '$scale', (tester) async {
        // Too wide to be whole at a closer level.
        lake = lakeOf(floors, cols: 6000);
        await show(tester, size: Size(width, 740), scale: scale);
        await fixAt(tester);

        Future<void> check(int zoom, String label, int feet) async {
          final view = cellsOf(tester).view;
          expect(view.zoom, zoom);
          final bar = tester.getRect(find.byKey(const ValueKey('scale bar')));
          expect(
            bar.width / view.pxPerCell * lake.floor.cellFt,
            closeTo(feet, 0.5),
          );

          final text = find.text(label);
          final plate = tester.getRect(
            find.ancestor(of: text, matching: find.byType(MapPlate)),
          );
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: text, matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
          expect(
            paragraph.getMinIntrinsicWidth(double.infinity),
            lessThanOrEqualTo(paragraph.size.width + 0.5),
          );
          expect(plate.expandToInclude(tester.getRect(text)), plate);
          expect(plate.expandToInclude(bar), plate);
          final map = tester.getRect(cells);
          expect(map.expandToInclude(plate), map);
          expectRose(tester);
          expect(
            plate.bottom,
            lessThan(tester.getRect(find.byType(MapLegend)).top),
          );
          expect(tester.takeException(), isNull);
        }

        // The cells of this lake are 16.4 ft, so it gets to a mile sooner
        // than a survey of 5 ft cells.
        await pinch(tester, 0.25);
        await pinch(tester, 0.5);
        await check(-2, '1 mile', 5280);
        await pinch(tester, 0.5);
        await check(-3, '2 miles', 10560);
      });
    }
  }

  group('the map', () {
    testWidgets('has the depth, a legend, a scale bar, and the caution', (
      tester,
    ) async {
      await show(tester);
      expect(find.text('Waiting for GPS.'), findsOneWidget);

      await fixAt(tester);

      expect(find.text('5 ft'), findsOneWidget);
      expect(find.text('Shallow: 4 ft within a 98 ft radius'), findsOneWidget);
      expect(find.text('500 ft'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('scale bar'))).width,
        closeTo(500 / cellFt * 2, 0.01),
      );
      expect(find.text(strings.caution), findsOneWidget);
      expect(tester.widget<MapLegend>(find.byType(MapLegend)).bands, isNotNull);
    });

    testWidgets('follows the boat until dragged, and again when asked', (
      tester,
    ) async {
      await show(tester);
      await fixAt(tester);
      final middle = tester.getSize(cells).center(Offset.zero);
      expect(marksOf(tester).boat, middle);
      expect(find.byTooltip(strings.recenter), findsNothing);

      await tester.drag(cells, const Offset(50, 0));
      await settle(tester);
      final away = marksOf(tester).boat!;
      expect(away.dx, greaterThan(middle.dx + 25));

      await fixAt(tester, row: 210);
      expect(marksOf(tester).boat!.dy, closeTo(away.dy + 20, 0.01));

      await tester.tap(find.byTooltip(strings.recenter));
      await settle(tester);
      expect(marksOf(tester).boat, offsetMoreOrLessEquals(middle));
      await fixAt(tester, row: 205);
      expect(marksOf(tester).boat, offsetMoreOrLessEquals(middle));
      expect(find.byTooltip(strings.recenter), findsNothing);
    });

    /// The boat under any heading, and the speed below it.
    void expectBoatInView(WidgetTester tester, {bool speed = true}) {
      final map = tester.getRect(cells);
      final boat = map.topLeft + marksOf(tester).boat!;
      final readout = tester.getRect(find.byType(MapReadout));
      final reach = Rect.fromCircle(center: boat, radius: 20);
      expect(reach.overlaps(readout), isFalse, reason: '$boat, $readout');
      expect(map.expandToInclude(reach), map);
      if (!speed) return;
      final text = Rect.fromLTWH(boat.dx - 1, boat.dy + 20, 2, 30);
      expect(text.overlaps(readout), isFalse);
      expect(map.expandToInclude(text), map);
    }

    for (final size in const [
      Size(320, 640),
      Size(360, 640),
      Size(360, 800),
      Size(393, 852),
      Size(412, 915),
    ]) {
      for (final scale in [1.0, 1.3, 1.5, 1.6, 2.0]) {
        testWidgets('the readout is never over the boat at $size and scale '
            '$scale', (tester) async {
          await show(tester, size: size, scale: scale);
          for (final accuracyM in [6.0, 60.0]) {
            await fixAt(tester, accuracyM: accuracyM, speedMps: 5);
            expectBoatInView(tester);
            // Moved no more than it takes, and never sideways.
            final boat = marksOf(tester).boat!;
            final middle = tester.getSize(cells).center(Offset.zero);
            expect(boat.dx, closeTo(middle.dx, 0.01));
            final readout = tester.getRect(find.byType(MapReadout));
            final end = readout.bottom - tester.getTopLeft(cells).dy;
            expect(boat.dy, closeTo(max(middle.dy, end + 20), 0.01));
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('the readout is not over the boat zoomed out, nor at the edge '
        'of the survey', (tester) async {
      await show(tester);
      await fixAt(tester, row: 5);
      expectBoatInView(tester);
      await pinch(tester, 0.25);
      expectBoatInView(tester);
      await pinch(tester, 0.1);
      expectBoatInView(tester);
      expect(find.byTooltip(strings.recenter), findsNothing);
    });

    testWidgets('moves the map for the readout without a jump under a finger', (
      tester,
    ) async {
      await show(tester, scale: 1.5);
      await fixAt(tester, accuracyM: 60);
      final low = marksOf(tester).boat!;
      expect(low.dy, greaterThan(tester.getSize(cells).height / 2 + 10));

      final finger = await tester.startGesture(
        tester.getRect(cells).bottomCenter - const Offset(0, 90),
      );
      await finger.moveBy(const Offset(30, 0));
      await finger.moveBy(const Offset(10, 0));
      await tester.pump();
      expect(marksOf(tester).boat!.dy, closeTo(low.dy, 0.01));
      await finger.up();
      await settle(tester);
      // The map is the user's now, whatever the readout says.
      final center = cellsOf(tester).view.center;
      await fixAt(tester, accuracyM: 6);
      expect(cellsOf(tester).view.center, center);

      await fixAt(tester, accuracyM: 60);
      await tester.tap(find.byTooltip(strings.recenter));
      await settle(tester);
      expect(marksOf(tester).boat, offsetMoreOrLessEquals(low));
      // It stays when the position goes, though the words change.
      final last = cellsOf(tester).view.center;
      location.add(const NoFix(NoFixReason.locationOff));
      await settle(tester);
      expect(cellsOf(tester).view.center, last);
    });

    testWidgets('a swipe in from the left edge opens the menu', (tester) async {
      Future<void> swipe(double x) async {
        await tester.timedDragFrom(
          Offset(x, tester.getCenter(cells).dy),
          const Offset(240, 0),
          const Duration(milliseconds: 250),
        );
        await tester.pump(const Duration(seconds: 1));
      }

      await show(tester);
      await fixAt(tester);
      for (final open in [false, true]) {
        if (open) await openPanel(tester);
        await swipe(2);
        expect(find.byType(Drawer), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(Drawer), findsNothing);
        // The menu closed it.
        expect(find.byType(TextField), findsNothing);
        expect(find.byTooltip(strings.recenter), findsNothing);
      }

      // The second finger of a pinch can be there.
      final center = tester.getCenter(cells);
      final right = await tester.startGesture(center + const Offset(60, 0));
      final left = await tester.startGesture(Offset(10, center.dy));
      await right.moveBy(const Offset(-120, 0));
      await tester.pump();
      await left.up();
      await right.up();
      await settle(tester);
      expect(cellsOf(tester).view.zoom, lessThan(MapView.defaultZoom));
      expect(find.byType(Drawer), findsNothing);

      await swipe(40);
      expect(find.byType(Drawer), findsNothing);
      expect(find.byTooltip(strings.recenter), findsOneWidget);
    });

    testWidgets('a pinch goes to the next levels, and still follows', (
      tester,
    ) async {
      // Too wide to be whole at a closer level.
      lake = lakeOf(floors, cols: 6000);
      await show(tester);
      await fixAt(tester);
      expect(cellsOf(tester).view.zoom, 1);

      await pinch(tester, 2);
      expect(cellsOf(tester).view.zoom, 2);
      expect(cellsOf(tester).picture!.frame.zoom, 2);
      await pinch(tester, 1.2);
      expect(cellsOf(tester).view.zoom, 2);
      await pinch(tester, 0.25);
      expect(cellsOf(tester).view.zoom, 0);
      expect(find.byTooltip(strings.recenter), findsNothing);
      await pinch(tester, 0.2);
      expect(cellsOf(tester).view.zoom, -2);
      expect(cellsOf(tester).picture!.frame.zoom, -2);

      // The key has the stipple when the map does.
      bool key() => tester.widget<MapLegend>(find.byType(MapLegend)).stippled;
      expect(key(), isTrue);
      await pinch(tester, 0.25);
      expect(cellsOf(tester).picture!.frame.zoom, -4);
      expect(key(), isFalse);
      await pinch(tester, 2);
      expect(cellsOf(tester).picture!.frame.zoom, -3);
      expect(key(), isTrue);
    });

    testWidgets('has no empty edge while a finger drags or zooms it', (
      tester,
    ) async {
      // Wide enough that a drag can pass what a picture holds around the map.
      lake = lakeOf([
        for (var row = 0; row < 400; row++)
          [for (var col = 0; col < 600; col++) 1700 - col],
      ]);
      await show(tester);
      await fixAt(tester);
      await settle(tester);
      final map = tester.getRect(cells);
      Future<void> expectCovered(String when) async {
        final pixel = await pixels(tester);
        for (final x in [map.left + 1, map.center.dx, map.right - 2]) {
          for (final y in [map.top + 120, map.center.dy + 60]) {
            // More than one, since the hatch has black pixels too.
            expect(
              [for (var i = -3; i < 4; i++) pixel(Offset(x, y + i))],
              contains(isNot(darkTheme.colorScheme.surface)),
              reason: '$when, at $x, $y',
            );
          }
        }
      }

      // Faster than any picture could come.
      final before = cellsOf(tester).view.center.col;
      final center = tester.getCenter(cells);
      final finger = await tester.startGesture(center);
      for (var step = 1; step <= 6; step++) {
        await finger.moveBy(const Offset(-40, 0));
        await tester.pump(const Duration(milliseconds: 16));
        await expectCovered('drag $step');
      }
      // Past the 128 px that a picture holds, at 2 px to a cell.
      expect((cellsOf(tester).view.center.col - before) * 2, greaterThan(128));
      await finger.up();
      await settle(tester);

      const from = Offset(120, 0);
      final left = await tester.startGesture(center - from);
      final right = await tester.startGesture(center + from);
      for (var step = 1; step <= 6; step++) {
        await left.moveTo(center - from * (1 - step * 0.12));
        await right.moveTo(center + from * (1 - step * 0.12));
        await tester.pump(const Duration(milliseconds: 16));
        await expectCovered('pinch $step');
      }
      await left.up();
      await right.up();
      await settle(tester);
    });

    testWidgets('swiping paints only what it uncovers', (tester) async {
      await show(tester);
      await fixAt(tester);
      await pinch(tester, 4);
      await settle(tester);
      expect(cellsOf(tester).view.zoom, MapView.maxZoom);
      // With the part that is covered.
      final size = tester.getSize(find.byType(DepthMap));
      final seen = shown(tester);
      final sizes = <int>[];
      // One width of the map, in swipes with little time between them.
      for (var swipe = 0; swipe < 3; swipe++) {
        final finger = await tester.startGesture(
          tester.getCenter(cells) + const Offset(60, 0),
        );
        for (var step = 0; step < 15; step++) {
          await finger.moveBy(const Offset(-8, 0));
          if (step == 14) await finger.up();
          await tester.pump(const Duration(milliseconds: 16));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          for (final picture in shown(tester).where(seen.add)) {
            sizes.add(picture.frame.width * picture.frame.height);
          }
        }
      }
      expect(sizes, isNotEmpty);
      // None is large enough to hold up a frame of the screen.
      expect(sizes.reduce(max), lessThanOrEqualTo(256 * 256));
      expect(
        sizes.reduce((a, b) => a + b),
        lessThan(3 * size.width * size.height),
      );
    });

    testWidgets('keeps the edges near the view, and none after a drag', (
      tester,
    ) async {
      // Tall enough that a drag leaves pieces far behind.
      lake = lakeOf([
        for (var row = 0; row < 1600; row++)
          [for (var col = 0; col < 300; col++) col >= 280 ? null : 1700 - col],
      ]);
      await show(tester);
      await fixAt(tester);
      final picture = cellsOf(tester).picture;
      final finger = await tester.startGesture(tester.getCenter(cells));
      final seen = <CellsPicture>{};
      for (var step = 0; step < 20; step++) {
        await finger.moveBy(const Offset(0, -60));
        await tester.pump(const Duration(milliseconds: 16));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        seen.addAll(cellsOf(tester).edges);
      }
      expect(cellsOf(tester).picture, same(picture));

      // With the finger still down, but at rest.
      await finger.moveBy(const Offset(0, -300));
      for (var i = 0; i < 4; i++) {
        await settle(tester);
      }
      final CellsPainter(:view, :edges) = cellsOf(tester);
      expect(edges, isNotEmpty);
      final size = tester.getSize(cells);
      Rect area(CellsPicture picture) {
        final frame = picture.frame;
        return Rect.fromLTWH(
          frame.left.toDouble(),
          frame.top.toDouble(),
          frame.width.toDouble(),
          frame.height.toDouble(),
        );
      }

      // What a picture for this view would take in, at 2 px to a cell.
      final wanted = Rect.fromCenter(
        center: Offset(view.center.col, view.center.row) * 2,
        width: picture!.frame.width.toDouble(),
        height: picture.frame.height.toDouble(),
      );
      expect(seen.where((edge) => !area(edge).overlaps(wanted)), isNotEmpty);
      for (final edge in edges) {
        expect(area(edge).overlaps(wanted), isTrue, reason: '${area(edge)}');
      }
      for (final corner in [
        Offset.zero,
        size.topRight(Offset.zero),
        size.bottomLeft(Offset.zero),
        size.bottomRight(Offset.zero),
      ]) {
        final (:row, :col) = view.toGrid(corner, size);
        final at = Offset(col, row) * 2;
        expect(
          [picture, ...edges].any((held) => area(held).contains(at)),
          isTrue,
          reason: '$corner',
        );
      }

      await finger.up();
      await settle(tester);
      expect(cellsOf(tester).edges, isEmpty);
      expect(cellsOf(tester).picture, isNot(same(picture)));
    });

    testWidgets('can be left while a pinch comes to rest', (tester) async {
      await show(tester);
      await fixAt(tester);
      final center = tester.getCenter(cells);
      final left = await tester.startGesture(center - const Offset(50, 0));
      final right = await tester.startGesture(center + const Offset(50, 0));
      await right.moveBy(const Offset(25, 0));
      await left.up();
      await right.up();
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('holds its shades under a finger, then goes by the middle', (
      tester,
    ) async {
      await show(tester);
      await fixAt(tester);
      await settle(tester);
      DepthBands bands() =>
          tester.widget<MapLegend>(find.byType(MapLegend)).bands!;
      final before = bands();
      final finger = await tester.startGesture(tester.getCenter(cells));
      for (var step = 0; step < 6; step++) {
        await finger.moveBy(const Offset(-60, 0));
        await settle(tester);
        expect(bands(), before);
      }
      await finger.up();
      await settle(tester);
      expect(bands(), isNot(before));
      expect(bands().near.to, greaterThan(before.near.to));
    });

    testWidgets('a pinch zooms smoothly, then comes to rest at a level', (
      tester,
    ) async {
      await show(tester);
      await fixAt(tester);
      final center = tester.getCenter(cells);
      const from = Offset(50, 0);
      final left = await tester.startGesture(center - from);
      final right = await tester.startGesture(center + from);
      await left.moveTo(center - from * 1.25);
      await right.moveTo(center + from * 1.25);
      await tester.pump();
      expect(cellsOf(tester).view.pxPerCell, closeTo(2.5, 0.01));

      await left.up();
      await right.up();
      await settle(tester);
      expect(cellsOf(tester).view.pxPerCell, 2);
    });

    testWidgets('a tap gives the depth the app would show there', (
      tester,
    ) async {
      await show(tester);
      await fixAt(tester, col: 180);
      for (final col in [115.0, 124.0, 220.0]) {
        await tester.tapAt(onScreen(tester, 220, col));
        await tester.pump();
        final depth = depthOver(
          lake.floor.floorFt(latOf(220), lonOf(col)),
          4860,
        )!;
        expect(
          find.text(describeDepth(depth, dry: strings.dry)),
          findsOneWidget,
          reason: '$col',
        );
        expect(
          marksOf(tester).tapped! + tester.getTopLeft(cells),
          offsetMoreOrLessEquals(onScreen(tester, 220, col)),
        );
      }
      await tester.tapAt(onScreen(tester, 220, 105));
      await tester.pump();
      expect(find.text('Under 1 ft'), findsOneWidget);
    });

    testWidgets('a tapped depth is clear of the depth here', (tester) async {
      await show(tester, size: const Size(360, 600));
      await fixAt(tester);
      Rect plate(Finder text) => tester.getRect(
        find.ancestor(of: text, matching: find.byType(MapPlate)),
      );
      final readout = plate(find.textContaining('Shallow:'));
      final map = tester.getRect(cells);
      // Below it, on it, and beside it.
      for (final at in [
        for (final below in [4.0, 20.0, 40.0, 80.0, -20.0])
          Offset(60, readout.bottom + below),
        Offset(map.right - 4, readout.bottom + 4),
        Offset(map.right - 4, readout.top + 4),
      ]) {
        await tester.tapAt(at);
        await tester.pump();
        final label = plate(
          find.descendant(
            of: find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics && widget.properties.liveRegion == true,
            ),
            matching: find.byType(Text),
          ),
        );
        expect(label.overlaps(readout), isFalse, reason: '$at $label');
        expect(map.expandToInclude(label), map, reason: '$at $label');
        expect(label.contains(at), isFalse, reason: '$at $label');
      }
    });

    testWidgets('a touch that the phone takes away is no tap', (tester) async {
      await show(tester);
      await fixAt(tester);
      final label = find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      );
      final center = tester.getCenter(cells);
      Future<void> cancel(Offset at, Offset move) async {
        final finger = await tester.startGesture(at);
        await finger.moveBy(move);
        await finger.cancel();
        await tester.pump();
      }

      for (final move in const [Offset.zero, Offset(-8, 0), Offset(60, 0)]) {
        await cancel(center + const Offset(40, 60), move);
        expect(marksOf(tester).tapped, isNull, reason: '$move');
        expect(label, findsNothing, reason: '$move');
      }
      await settle(tester);

      await tester.tapAt(center + const Offset(-60, 60));
      await tester.pump();
      final tapped = marksOf(tester).tapped;
      expect(tapped, isNotNull);
      expect(label, findsOneWidget);
      // Nor does it take the place of a real one.
      await cancel(center + const Offset(40, 60), const Offset(-8, 0));
      expect(marksOf(tester).tapped, tapped);
    });

    testWidgets('a tap says dry, or that there is no data', (tester) async {
      await show(tester);
      await fixAt(tester, col: 100);
      await tester.tapAt(onScreen(tester, 220, 50));
      await tester.pump();
      expect(find.text('Dry'), findsOneWidget);
      expect(marksOf(tester).tapped, isNotNull);

      await fixAt(tester, col: 240);
      await tester.tapAt(onScreen(tester, 220, 290));
      await tester.pump();
      expect(find.text('Dry'), findsNothing);
      expect(find.text('No data here'), findsOneWidget);
      expect(marksOf(tester).tapped, isNotNull);

      // Past the edge of the grid, which shows only when zoomed out.
      await pinch(tester, 0.5);
      final past = onScreen(tester, 220, 310);
      expect(tester.getRect(cells).contains(past), isTrue);
      await tester.tapAt(past);
      await tester.pump();
      expect(find.text('No data here'), findsOneWidget);
      expect(
        marksOf(tester).tapped! + tester.getTopLeft(cells),
        offsetMoreOrLessEquals(past),
      );
    });

    testWidgets(
      'draws the accuracy to scale, and the heading from true north',
      (tester) async {
        await show(tester);
        // Rough enough that the circle clears the arrow.
        await fixAt(tester, accuracyM: 90);
        final marks = marksOf(tester);
        expect(marks.accuracyPx, closeTo(90 * feetPerMetre / cellFt * 2, 1e-6));
        expect(marks.arrow, isNull);

        // True east.
        compass.add(90 - 7.24);
        await tester.pump();
        final MarksPainter(:arrow, :boat) = marksOf(tester);
        expect(
          arrow!.first - boat!,
          offsetMoreOrLessEquals(const Offset(17, 0)),
        );
        // The rest is behind it.
        for (final corner in arrow.skip(1)) {
          expect(corner.dx, lessThan(boat.dx));
        }
        await tester.pump();
        final pixel = await pixels(tester);
        final origin = tester.getTopLeft(cells);
        expect(pixel(origin + boat + const Offset(12, 0)), MapColors.mark);
        expect(
          pixel(origin + boat + const Offset(-12, 0)),
          isNot(MapColors.mark),
        );
        // The circle, west of the boat: a dark line with light on each side.
        double west(double far) =>
            pixel(origin + boat - Offset(far, 0)).computeLuminance();
        final radius = marks.accuracyPx!;
        expect(west(radius), lessThan(0.1));
        expect(west(radius - 2), greaterThan(0.5));
        expect(west(radius + 2), greaterThan(0.5));
      },
    );

    testWidgets('asks for a level in place of the map', (tester) async {
      await show(tester, level: false);
      await fixAt(tester);
      expect(cells, findsNothing);
      expect(find.text(strings.enterLevel), findsOneWidget);
    });

    testWidgets('zooms out to the whole lake and no further', (tester) async {
      await show(tester);
      await fixAt(tester);
      await pinch(tester, 0.1);
      expect(cellsOf(tester).view.zoom, wholeZoom);
      final shown = tester.getSize(cells);
      expect(lake.floor.rows, lessThanOrEqualTo(shown.height));
      expect(lake.floor.cols, lessThanOrEqualTo(shown.width));
    });

    testWidgets('shows the whole lake until there is a boat on it', (
      tester,
    ) async {
      await show(tester);
      location.add(const NoFix(NoFixReason.locationOff));
      await settle(tester);
      expect(cellsOf(tester).view.zoom, wholeZoom);
      expect(cellsOf(tester).picture?.image, isNotNull);
      expect(marksOf(tester).boat, isNull);

      await fixAt(tester, col: 5000);
      expect(cellsOf(tester).view.zoom, wholeZoom);
      expect(marksOf(tester).boat, isNull);

      await fixAt(tester);
      expect(cellsOf(tester).view.zoom, MapView.defaultZoom);
      expect(marksOf(tester).boat, isNotNull);

      // The view stays when the position goes.
      final center = cellsOf(tester).view.center;
      location.add(const NoFix(NoFixReason.locationOff));
      await settle(tester);
      expect(marksOf(tester).boat, isNull);
      expect(cellsOf(tester).view.center, center);
    });
  });

  for (final (name, theme) in [('light', lightTheme), ('dark', darkTheme)]) {
    testWidgets('a rose points up in the $name theme', (tester) async {
      await show(tester, theme: theme);
      // On gray, and on water.
      for (final col in [20.0, 240.0]) {
        await fixAt(tester, col: col);
        expectRose(tester);
        expect(find.bySemanticsLabel('North is up'), findsOneWidget);
        final pixel = await pixels(tester);
        final at = tester.getRect(rose);
        Color from(double x, double y) =>
            pixel(at.topLeft + Offset(16 + x, 30 + y));
        // Longer to the north than to the other three sides.
        expect(from(0, -13), MapColors.north);
        expect(from(0, 8), MapColors.mark);
        expect(from(-8, 0), MapColors.mark);
        expect(from(8, 0), MapColors.mark);
        // The upright of the N, with its light edge.
        expect(from(-4, -26), MapColors.north);
        expect(from(-7, -26).computeLuminance(), greaterThan(0.5));
        for (final (x, y) in [(13.0, 0.0), (0.0, 13.0), (-14.0, 0.0)]) {
          expect(from(x, y), isNot(MapColors.mark), reason: '$x, $y');
        }
      }
    });
  }

  group('the speed under the boat', () {
    double mps(double mph) => mph / mphPerMps;
    String? speed(WidgetTester tester) => marksOf(tester).speed;

    testWidgets('is there above 2 mph', (tester) async {
      await show(tester);
      for (final (mph, text) in [
        (0.0, null),
        (1.9, null),
        (2.1, '2 mph'),
        // Holds, as the heading does, rather than come and go at 2 mph.
        (1.6, '2 mph'),
        (1.4, null),
        (1.9, null),
        (24.6, '25 mph'),
      ]) {
        await fixAt(tester, speedMps: mps(mph));
        expect(speed(tester), text, reason: '$mph');
      }
      expect(find.textContaining('mph'), findsNothing);
    });

    testWidgets('is there only over water', (tester) async {
      await show(tester);
      for (final (col, text) in [
        (150.0, '10 mph'),
        // Under 1 ft, then dry, and then not surveyed.
        (105.0, '10 mph'),
        (80.0, null),
        (290.0, null),
        (150.0, '10 mph'),
      ]) {
        await fixAt(tester, col: col, speedMps: mps(10));
        expect(speed(tester), text, reason: '$col');
        expect(marksOf(tester).boat, isNotNull);
      }
    });

    testWidgets('is there only with the boat', (tester) async {
      await show(tester);
      await fixAt(tester, speedMps: mps(10));
      expect(speed(tester), '10 mph');
      await fixAt(tester, speedMps: mps(10), accuracyM: 101);
      expect(marksOf(tester).boat, isNull);
      expect(speed(tester), isNull);
      await fixAt(tester, speedMps: mps(10));
      expect(speed(tester), '10 mph');
      location.add(const NoFix(NoFixReason.locationOff));
      await settle(tester);
      expect(speed(tester), isNull);
    });

    testWidgets('is upright below the boat for any heading', (tester) async {
      await show(tester);
      // The accuracy's circle is outside of the text.
      await fixAt(tester, speedMps: mps(1.9), accuracyM: 90);
      final boat = tester.getTopLeft(cells) + marksOf(tester).boat!;
      Future<List<Color>> below() async {
        await tester.pump();
        final pixel = await pixels(tester);
        return [
          for (var y = 21.0; y < 44; y++)
            for (var x = -40.0; x < 40; x++) pixel(boat + Offset(x, y)),
        ];
      }

      final without = await below();
      await fixAt(tester, speedMps: mps(12), accuracyM: 90);
      final seen = <List<Color>>[];
      for (final degrees in [0.0, 45.0, 90.0, 180.0, 270.0]) {
        compass.add(degrees);
        seen.add(await below());
      }
      expect(seen.first, isNot(without));
      expect(seen.first, contains(MapColors.mark));
      expect(seen.first, contains(MapColors.markEdge));
      for (final other in seen.skip(1)) {
        expect(other, seen.first);
      }
    });
  });

  group('when the app withholds the depth', () {
    /// Ends with the level found too low: 10 mph and more over dry ground.
    Future<void> speedOverGround(WidgetTester tester) async {
      for (var second = 0; second <= 5; second++) {
        now = noon.add(Duration(seconds: second));
        await fixAt(tester, col: 80, speedMps: 10);
      }
    }

    testWidgets('for a level that looks too low, there is no map', (
      tester,
    ) async {
      await show(tester);
      await fixAt(tester);
      expect(cells, findsOneWidget);

      await speedOverGround(tester);
      expect(cells, findsNothing);
      expect(find.byType(MapLegend), findsNothing);
      expect(find.text(strings.levelTooLow), findsOneWidget);
      await tester.tapAt(tester.getCenter(find.byType(DepthMap)));
      await tester.pump();
      expect(find.textContaining(RegExp(r'^(Dry|\d+ ft)')), findsNothing);

      // Back with the depth.
      await fixAt(tester);
      expect(cells, findsOneWidget);
      expect(find.text(strings.levelTooLow), findsNothing);
    });

    testWidgets('a drag that the message cut short is over', (tester) async {
      await show(tester);
      await fixAt(tester);
      final finger = await tester.startGesture(tester.getCenter(cells));
      await finger.moveBy(const Offset(-60, 0));
      await tester.pump();
      await speedOverGround(tester);
      expect(cells, findsNothing);
      await finger.up();
      await fixAt(tester);

      await tester.tapAt(onScreen(tester, 220, 175));
      await tester.pump();
      expect(find.text('7 ft'), findsOneWidget);
    });

    testWidgets('a pinch that the message cut short comes to rest', (
      tester,
    ) async {
      await show(tester);
      await fixAt(tester);
      final center = tester.getCenter(cells);
      const from = Offset(40, 0);
      final left = await tester.startGesture(center - from);
      final right = await tester.startGesture(center + from);
      await left.moveTo(center - from * 1.25);
      await right.moveTo(center + from * 1.25);
      await tester.pump();
      expect(cellsOf(tester).view.pxPerCell, closeTo(2.5, 0.01));

      await speedOverGround(tester);
      expect(cells, findsNothing);
      await left.up();
      await right.up();
      await fixAt(tester);

      expect(cellsOf(tester).view.pxPerCell, 2);
    });

    testWidgets('for a rough position, the map is there without the boat', (
      tester,
    ) async {
      await show(tester);
      compass.add(225);
      await fixAt(tester);
      final center = cellsOf(tester).view.center;
      expect(marksOf(tester).boat, isNotNull);

      void expectNoBoat() {
        expect(marksOf(tester).boat, isNull);
        expect(marksOf(tester).accuracyPx, isNull);
        expect(marksOf(tester).arrow, isNull);
        expect(find.text(strings.poorAccuracy(329)), findsOneWidget);
      }

      await fixAt(tester, col: 200, accuracyM: 100.1);
      expectNoBoat();
      // Where the boat last was for sure.
      expect(cellsOf(tester).view.center, center);

      // What the shades and a tap say does not come from the position.
      expect(cellsOf(tester).picture, isNotNull);
      await tester.tapAt(onScreen(tester, 220, 175));
      await tester.pump();
      expect(marksOf(tester).tapped, isNotNull);

      await fixAt(tester, col: 200, accuracyM: 100);
      expect(marksOf(tester).boat, isNotNull);
      expect(marksOf(tester).accuracyPx, isNotNull);
    });

    for (final reason in NoFixReason.values) {
      testWidgets('for no position (${reason.name}), it is the same', (
        tester,
      ) async {
        await show(tester);
        await fixAt(tester);
        final center = cellsOf(tester).view.center;
        location.add(NoFix(reason));
        await settle(tester);
        expect(marksOf(tester).boat, isNull);
        expect(cellsOf(tester).view.center, center);
        expect(marksOf(tester).boat, isNull);
        expect(cellsOf(tester).picture, isNotNull);
      });
    }

    testWidgets('off the survey, the boat is on the gray', (tester) async {
      await show(tester, theme: darkTheme);
      await fixAt(tester, col: 290);
      expect(find.text(strings.noReading), findsOneWidget);
      expect(marksOf(tester).boat, isNotNull);
      final pixel = await pixels(tester);
      expect(pixel(onScreen(tester, 220, 290)), MapColors.dark.ground);
    });

    for (final width in [320.0, 360.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'off the survey, the readout fits at width $width and scale '
          '$scale',
          (tester) async {
            await show(tester, size: Size(width, 640), scale: scale);
            await fixAt(tester, col: 290);

            final text = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.text(strings.noReading),
                matching: find.byType(RichText),
              ),
            );
            expect(text.didExceedMaxLines, isFalse);
            expect(
              text.getMinIntrinsicWidth(double.infinity),
              lessThanOrEqualTo(text.size.width),
            );
            final map = tester.getRect(cells);
            final readout = tester.getRect(find.byType(MapReadout));
            expect(map.expandToInclude(readout), map);
            final boat = map.topLeft + marksOf(tester).boat!;
            expect(
              Rect.fromCircle(center: boat, radius: 20).overlaps(readout),
              isFalse,
            );
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  testWidgets('no new picture for a tick or a turn', (tester) async {
    await show(tester);
    await fixAt(tester);
    final image = cellsOf(tester).picture?.image;
    expect(image, isNotNull);
    compass.add(100);
    now = now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(cellsOf(tester).picture?.image, same(image));
  });

  testWidgets('nothing of the map runs before the terms are agreed to', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: TermsGate(agreement: null, start: screen)),
    );
    await tester.pump();
    expect(find.byType(DepthMap, skipOffstage: false), findsNothing);
    expect(location.hasListener, isFalse);
  });

  testWidgets('far from the water, the map comes to rest', (tester) async {
    // Dry for 600 ft and more around the boat, which is past the picture, but
    // not past the wider one under it.
    lake = lakeOf([
      for (var row = 0; row < 800; row++)
        [for (var col = 0; col < 1000; col++) col < 500 ? 1700 : 1300],
    ]);
    await show(tester);
    await fixAt(tester, row: 400, col: 200);
    await settle(tester);
    final backdrop = cellsOf(tester).backdrop!;
    expect(cellsOf(tester).picture!.bands, isNull);
    expect(backdrop.bands, isNotNull);

    for (var i = 0; i < 5; i++) {
      await settle(tester);
      expect(cellsOf(tester).backdrop!.image, same(backdrop.image));
    }
    // For the water that a drag would bring in.
    final legend = tester.widget<MapLegend>(find.byType(MapLegend));
    expect(legend.bands, backdrop.bands);
  });

  group('while the first position is on its way', () {
    const waiting = NoFix(NoFixReason.waiting);

    Future<void> agree(WidgetTester tester) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      // Or it would wait forever on the copy that an earlier test cached.
      rootBundle.clear();
      addTearDown(rootBundle.clear);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(home: TermsGate(agreement: null, start: screen)),
      );
      bool ready() =>
          tester.widget<FilledButton>(find.byType(FilledButton)).enabled;
      for (var i = 0; i < 20 && !ready(); i++) {
        await settle(tester);
      }
      await tester.tap(find.text(strings.agree));
    }

    /// Every level the map is seen at, over a time that ends with a fix.
    Future<Set<int>> levelsSeen(
      WidgetTester tester,
      List<LocationUpdate> updates,
    ) async {
      final levels = <int>{};
      Future<void> watch() async {
        for (var frame = 0; frame < 20; frame++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          if (cells.evaluate().isEmpty) continue;
          final CellsPainter(:view, :picture) = cellsOf(tester);
          levels.addAll([view.zoom, ?picture?.frame.zoom]);
        }
      }

      await watch();
      for (final update in updates) {
        location.add(update);
        await watch();
      }
      return levels;
    }

    GotFix fix({double accuracyM = 5}) => GotFix(
      Fix(time: now, lat: latOf(200), lon: lonOf(150), accuracyM: accuracyM),
    );

    testWidgets('the map never shows the whole lake', (tester) async {
      await agree(tester);
      expect(await levelsSeen(tester, [waiting, fix()]), {MapView.defaultZoom});
      expect(cellsOf(tester).picture, isNotNull);
    });

    testWidgets('a rough position is still on its way', (tester) async {
      await agree(tester);
      expect(await levelsSeen(tester, [waiting, fix(accuracyM: 400), fix()]), {
        MapView.defaultZoom,
      });
    });

    testWidgets('the whole lake comes once that takes too long', (
      tester,
    ) async {
      await show(tester);
      location.add(waiting);
      await tester.pump();
      await tester.pump(firstFixWait - const Duration(milliseconds: 1));
      expect(cells, findsNothing);
      // The stream starting over is no reason to wait longer.
      location.add(waiting);
      await tester.pump(const Duration(milliseconds: 1));
      await settle(tester);
      expect(cellsOf(tester).view.zoom, wholeZoom);
      expect(cellsOf(tester).picture, isNotNull);

      // Not the picture of the lake blown up until the next one comes.
      location.add(fix());
      await tester.pump();
      await tester.pump();
      expect(cellsOf(tester).view.zoom, MapView.defaultZoom);
      expect(shown(tester), isEmpty);
      await settle(tester);
      expect(cellsOf(tester).picture!.frame.zoom, MapView.defaultZoom);
    });

    /// Sends a good fix with the whole lake still being painted, and expects
    /// none of that under the boat.
    Future<void> expectNoLakeUnderBoat(WidgetTester tester) async {
      expect(cellsOf(tester).view.zoom, wholeZoom);
      expect(cellsOf(tester).picture, isNull);
      location.add(
        GotFix(Fix(time: now, lat: latOf(200), lon: lonOf(150), accuracyM: 5)),
      );
      await tester.pump();
      await tester.pump();
      for (var i = 0; i < 100; i++) {
        final CellsPainter(:view, :picture) = cellsOf(tester);
        expect(view.zoom, MapView.defaultZoom);
        expect(picture?.frame.zoom, anyOf(isNull, MapView.defaultZoom));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 2));
      }
      expect(cellsOf(tester).picture, isNotNull);
    }

    testWidgets('a position just as the whole lake comes', (tester) async {
      await show(tester);
      location.add(const NoFix(NoFixReason.waiting));
      await tester.pump();
      await tester.pump(firstFixWait);
      await expectNoLakeUnderBoat(tester);
    });

    for (final reason in NoFixReason.values.skip(1)) {
      testWidgets('the whole lake comes at once for ${reason.name}', (
        tester,
      ) async {
        await show(tester);
        location.add(NoFix(reason));
        await settle(tester);
        expect(cellsOf(tester).view.zoom, wholeZoom);
        // It does not go away again.
        location.add(waiting);
        await settle(tester);
        expect(cellsOf(tester).view.zoom, wholeZoom);
      });
    }

    testWidgets('a position away from the lake shows all of it', (
      tester,
    ) async {
      await show(tester);
      await fixAt(tester, col: 5000);
      expect(cellsOf(tester).view.zoom, wholeZoom);
      expect(cellsOf(tester).picture, isNotNull);
    });
  });

  group('the legend', () {
    LegendPainter legend(DepthBands bands, double scale) => LegendPainter(
      bands: bands,
      ink: Colors.white,
      style: const TextStyle(fontFamily: fontFamily, fontSize: 13),
      textScaler: TextScaler.linear(scale),
    );

    // The most bands there can be, with the widest numbers.
    final most = DepthBands.covering(
      near: (from: 101, to: 125),
      view: (from: 0, to: 147),
      deepest: 147,
    );

    test('has the number of every edge, down to the deepest water', () {
      expect(most.count, DepthBands.most);
      expect(
        [for (final (text, _) in legend(most, 1).labelsIn(380)) text],
        [
          for (final feet in [0, 3, ...most.starts.skip(1)]) '$feet',
          '147',
        ],
      );
    });

    test('keeps enough room for them at every width and scale', () {
      final numbers = [
        most,
        // The widest numbers side by side, 140 and 144.
        DepthBands.covering(
          near: (from: 0, to: 50),
          view: (from: 0, to: 144),
          deepest: 144,
        ),
        // Lakes that never have as wide numbers, or always have wider ones.
        for (final deepest in [36, 99, 244, 444])
          DepthBands.covering(
            near: (from: deepest - 24, to: deepest),
            view: (from: 0, to: deepest),
            deepest: deepest,
          ),
      ];
      for (var width = 320.0; width <= 440; width++) {
        for (final scale in [1.0, 1.1, 1.15, 1.2, 1.3, 1.4, 1.5]) {
          for (final bands in numbers) {
            final painter = legend(bands, scale);
            final room = LegendPainter.heightFor(
              width - 2 * LegendPainter.margin,
              painter.style,
              painter.textScaler,
              mostFt: bands.deepest.toDouble(),
            );
            final labels = painter.labelsIn(width - 2 * LegendPainter.margin);
            for (final (text, rect) in labels) {
              expect(
                rect.bottom,
                lessThanOrEqualTo(room + 0.01),
                reason: '$text of ${bands.starts} at $width and $scale',
              );
            }
          }
        }
      }
    });

    for (final width in [320.0, 360.0, 402.0, 412.0, 440.0]) {
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        testWidgets('has room for them at width $width and scale $scale', (
          tester,
        ) async {
          tester.view.physicalSize = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          for (final bands in [
            most,
            // Few of three digits, as in most of the lake.
            DepthBands.covering(
              near: (from: 31, to: 55),
              view: (from: 0, to: 110),
              deepest: 110,
            ),
          ]) {
            await tester.pumpWidget(
              MaterialApp(
                theme: darkTheme,
                home: Scaffold(body: MapLegend(bands: bands, mostFt: 147)),
              ),
            );
            final paint = find.descendant(
              of: find.byType(MapLegend),
              matching: find.byType(CustomPaint),
            );
            final bar = tester.getRect(paint);
            final painter =
                tester.widget<CustomPaint>(paint).painter! as LegendPainter;
            final labels = painter.labelsIn(bar.width);
            expect(
              [for (final (text, _) in labels) text],
              [
                for (final feet in [0, 3, ...bands.starts.skip(1)]) '$feet',
                '${bands.deepest}',
              ],
            );
            final rects = [for (final (_, rect) in labels) rect];
            for (final (i, rect) in rects.indexed) {
              expect(bar.left + rect.left, greaterThanOrEqualTo(0));
              expect(bar.left + rect.right, lessThanOrEqualTo(width + 0.01));
              expect(rect.bottom, lessThanOrEqualTo(bar.height + 0.01));
              for (final other in rects.skip(i + 1)) {
                final apart = max(
                  other.left - rect.right,
                  max(rect.left - other.right, 0),
                );
                expect(other.top == rect.top && apart < 1.9, isFalse);
              }
            }
            if (scale == 1 && width >= 360) {
              expect({for (final rect in rects) rect.top}, hasLength(1));
              // And no room is kept for another.
              expect(bar.height, rects.first.bottom);
            }
            expect(rects.first.center.dx, closeTo(0, 1));
            expect(rects.last.center.dx, closeTo(bar.width, 1));
            expect(width - bar.right, bar.left);
          }
        });
      }
    }
  });

  for (final width in [320.0, 360.0, 412.0]) {
    for (final scale in [1.0, 1.3, 1.6, 2.0]) {
      testWidgets('nothing is cut at width $width and scale $scale', (
        tester,
      ) async {
        void check(String where) {
          expect(tester.takeException(), isNull, reason: where);
          for (final element in find.byType(RichText).evaluate()) {
            final text = element.renderObject! as RenderParagraph;
            expect(
              text.didExceedMaxLines ||
                  text.getMinIntrinsicWidth(double.infinity) >
                      text.size.width + 0.5,
              isFalse,
              reason: '$where: ${text.text.toPlainText()}',
            );
          }
        }

        await show(tester, size: Size(width, 740), scale: scale);
        check('no boat');
        final title = tester.getRect(find.text(lake.name));
        expect(
          title.right,
          lessThanOrEqualTo(
            tester.getRect(find.byTooltip(strings.levelLabel)).left,
          ),
        );
        await fixAt(tester);
        check('a depth');
        expectRose(tester);
        expect(tester.getSize(cells).height, greaterThan(100));
        final readout = tester.getRect(
          find.ancestor(of: find.text('5 ft'), matching: find.byType(MapPlate)),
        );
        expect(readout.right, lessThanOrEqualTo(width));
        expect(readout.contains(tester.getCenter(cells)), isFalse);
        await fixAt(tester, accuracyM: 60);
        check('poor accuracy');
        expectRose(tester);

        for (var second = 0; second <= 5; second++) {
          now = noon.add(Duration(seconds: second));
          await fixAt(tester, col: 80, speedMps: 10);
        }
        check('level too low');
        final room = tester.getRect(find.byType(DepthMap));
        final message = tester.getRect(find.text(strings.levelTooLow));
        expect(room.expandToInclude(message), room);
        await openPanel(tester);
        check('panel, level too low');
        await fixAt(tester, accuracyM: 60);
        check('panel, poor accuracy');
      });
    }
  }
}
