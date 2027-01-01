import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/map_bands.dart';
import 'package:lakes/map_colors.dart';
import 'package:lakes/map_floor.dart';
import 'package:lakes/map_image.dart';
import 'package:lakes/map_legend.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures.dart' as grid;

void main() {
  DepthBands lakeOf(int deepest) => DepthBands.covering(
    near: (from: 0, to: deepest),
    view: (from: 0, to: deepest),
    deepest: deepest,
  );

  LegendPainter painterOf(DepthBands bands) => LegendPainter(
    bands: bands,
    ink: const Color(0xFFFF0000),
    style: const TextStyle(fontSize: 13),
    textScaler: TextScaler.noScaling,
  );

  test('the key has room for the deepest water of every lake', () {
    for (final folder in Directory('assets/lakes').listSync()) {
      final lake = grid.bundledLake(
        folder.uri.pathSegments.lastWhere((part) => part.isNotEmpty),
      );
      final lowest = lake.floor.elevationFt(lowestValue(lake.floor));
      double height(double mostFt) => LegendPainter.heightFor(
        320,
        const TextStyle(fontSize: 13),
        TextScaler.noScaling,
        mostFt: mostFt,
      );

      // What the map gives it. The lowest level can be far above the floor.
      expect(
        height(lake.maxLevelFt - lake.minLevelFt),
        height(lake.maxLevelFt - lowest),
        reason: lake.id,
      );
    }
  });

  for (final (deepest, labels) in [
    (1, [(0, '0'), (300, '1')]),
    (2, [(0, '0'), (300, '2')]),
    // Right of its number is the water of 3 ft, which is not hatched.
    (3, [(0, '0'), (150, '3')]),
    (4, [(0, '0'), (150, '3'), (300, '4')]),
    (6, [(0, '0'), (150, '3'), (300, '6')]),
    (10, [(0, '0'), (100, '3'), (200, '6'), (300, '10')]),
    (11, [(0, '0'), (75, '3'), (150, '6'), (225, '10'), (300, '11')]),
  ]) {
    test('a lake $deepest ft deep has the numbers $labels', () {
      expect([
        for (final (text, rect) in painterOf(lakeOf(deepest)).labelsIn(300))
          (rect.center.dx.round(), text),
      ], labels);
    });
  }

  test(
    'a shallow lake has the same swatches in the key as on the map',
    () async {
      for (var deepest = 1; deepest <= 12; deepest++) {
        // A row of cells of 8 px, one for each depth.
        final floor = grid.lakeOf([
          [for (var feet = 0; feet <= deepest; feet++) 1000 - feet * 10 - 5],
        ]).floor;
        final width = (deepest + 1) * 8;
        final painted = paintCells(floor, null, (
          zoom: 3,
          left: 0,
          top: 0,
          width: width,
          height: 8,
          levelFt: 4800,
          colors: MapColors.dark,
        ));
        final map = {
          for (var feet = 0; feet <= deepest; feet++)
            ({
              for (var y = 0; y < 8; y++)
                for (var x = feet * 8; x < feet * 8 + 8; x++)
                  painted.pixels[y * width + x],
            }.toList()..sort()).join(' '),
        };

        final bands = painted.bands!;
        final recorder = ui.PictureRecorder();
        painterOf(bands).paint(Canvas(recorder), const Size(300, 60));
        final image = await recorder.endRecording().toImage(300, 60);
        final bytes = (await image.toByteData())!.buffer.asUint32List();
        // Inside of the outline, and clear of the edges of the swatches.
        final cell = 300 / map.length;
        final key = {
          for (var i = 0; i < map.length; i++)
            ({
              for (var y = 2; y < 12; y++)
                for (
                  var x = (i * cell).ceil() + 2;
                  x < ((i + 1) * cell).floor() - 2;
                  x++
                )
                  bytes[y * 300 + x],
            }.toList()..sort()).join(' '),
        };
        expect(key, map, reason: '$deepest ft');
      }
    },
  );

  testWidgets('water of less than a foot needs no legend', (tester) async {
    Finder painted() => find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is LegendPainter,
    );
    Future<Size> show(int deepest) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: MapLegend(bands: lakeOf(deepest), mostFt: 147),
          ),
        ),
      );
      return tester.getSize(find.byType(MapLegend));
    }

    final size = await show(1);
    expect(painted(), findsOneWidget);
    // The map does not change size.
    expect(await show(0), size);
    expect(painted(), findsNothing);
  });
}
