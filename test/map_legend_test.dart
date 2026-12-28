import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/map_bands.dart';
import 'package:lakes/map_colors.dart';
import 'package:lakes/map_legend.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  DepthBands lakeOf(int deepest) => DepthBands.covering(
    near: (from: 0, to: deepest),
    view: (from: 0, to: deepest),
    deepest: deepest,
  );

  for (final (deepest, edges) in [
    (1, ['0', '1 ft']),
    (2, ['0', '2 ft']),
    (3, ['0', '3 ft']),
    (4, ['0', '3', '4 ft']),
    (6, ['0', '3', '6 ft']),
    (10, ['0', '3', '6', '10 ft']),
    (11, ['0', '3', '6', '10', '11 ft']),
  ]) {
    test('a lake $deepest ft deep has the edges $edges', () async {
      const width = 300;
      final painter = LegendPainter(
        bands: lakeOf(deepest),
        ink: const Color(0xFFFF0000),
        style: const TextStyle(fontSize: 13),
        textScaler: TextScaler.noScaling,
      );
      expect([
        for (final (text, _) in painter.labelsIn(width.toDouble())) text,
      ], edges);

      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), Size(width.toDouble(), 60));
      final image = await recorder.endRecording().toImage(width, 60);
      final bytes = (await image.toByteData())!;
      // Inside of the outline, and clear of the edges of the cells.
      final cell = width ~/ (edges.length - 1);
      for (var i = 0; i < edges.length - 1; i++) {
        final colors = {
          for (var y = 2; y < 12; y++)
            for (var x = i * cell + 2; x < (i + 1) * cell - 2; x++)
              bytes.getUint32((y * width + x) * 4) >> 8,
        };
        final hatch = MapColors.hatch.toARGB32() & 0xFFFFFF;
        expect(colors.contains(hatch), i == 0, reason: 'cell $i');
      }
    });
  }

  testWidgets('water of less than a foot needs no legend', (tester) async {
    Finder painted() => find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is LegendPainter,
    );
    Future<Size> show(int deepest) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: MapLegend(bands: lakeOf(deepest)),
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
