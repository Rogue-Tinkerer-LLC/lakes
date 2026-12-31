import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'map_bands.dart';
import 'map_colors.dart';

const _style = TextStyle(fontSize: 13, height: 1);

/// Says which depths the map's shades stand for right now. Without [bands], or
/// with less than a foot of water, it only keeps its room, so that the map does
/// not change size as they come.
class MapLegend extends StatelessWidget {
  const MapLegend({
    super.key,
    required this.bands,
    required this.mostFt,
    this.stippled = true,
  });

  final DepthBands? bands;

  /// The deepest that the lake can be.
  final double mostFt;
  final bool stippled;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final style = DefaultTextStyle.of(context).style.merge(_style);
    // Larger, the numbers would need so many lines that no map is left.
    final textScaler = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: 1.5);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        LegendPainter.margin,
        2,
        LegendPainter.margin,
        0,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(
            constraints.maxWidth,
            LegendPainter.heightFor(
              constraints.maxWidth,
              style,
              textScaler,
              mostFt: mostFt,
            ),
          );
          return switch (bands) {
            null || DepthBands(deepest: 0) => SizedBox.fromSize(size: size),
            final bands => CustomPaint(
              size: size,
              painter: LegendPainter(
                bands: bands,
                stippled: stippled,
                ink: ink,
                style: style,
                textScaler: textScaler,
              ),
            ),
          };
        },
      ),
    );
  }
}

typedef _Label = ({double x, int row, double edgeX, TextPainter text});

/// The bands side by side as they look on the map, first the hatched depths,
/// with the depth at every edge. All are as wide, whatever depths they hold.
class LegendPainter extends CustomPainter {
  const LegendPainter({
    required this.bands,
    this.stippled = true,
    required this.ink,
    required this.style,
    required this.textScaler,
  });

  static const barHeight = 14.0;

  /// Beside the bar. The numbers at its ends go half their width into it.
  static const margin = 16.0;
  static const _gap = 2.0;

  final DepthBands bands;

  /// Whether the map has the steps within a band.
  final bool stippled;
  final Color ink;
  final TextStyle style;
  final TextScaler textScaler;

  /// The most edges there can be, with the widest numbers: the shallow ones
  /// never have three digits. The widest digit is a 4.
  static List<int> _widest(double mostFt) => [
    0,
    hatchedFt,
    6,
    10,
    ...List.filled(
      DepthBands.most - 2,
      mostFt < 100
          ? 44
          : mostFt < 200
          ? 144
          : 444,
    ),
  ];

  /// Room for any bands, so that the map above does not change size with them.
  static double heightFor(
    double width,
    TextStyle style,
    TextScaler scaler, {
    required double mostFt,
  }) {
    final widest = _widest(mostFt);
    final cell = width / (widest.length - 1);
    final labels = _layOut(widest, cell, width, style, scaler);
    final rows = labels.map((label) => label.row).reduce(max) + 1;
    final height = _top(rows, labels.first.text.height);
    _dispose(labels);
    return height;
  }

  /// Puts each number in the first row that has room for it.
  static List<_Label> _layOut(
    List<int> edges,
    double cell,
    double width,
    TextStyle style,
    TextScaler scaler,
  ) {
    final ends = <double>[];
    return [
      for (final (i, feet) in edges.indexed)
        if (TextPainter(
              text: TextSpan(text: '$feet', style: style),
              textDirection: TextDirection.ltr,
              textScaler: scaler,
            )..layout()
            case final text)
          _place(text, i * cell, width, ends),
    ];
  }

  static _Label _place(
    TextPainter text,
    double edgeX,
    double width,
    List<double> ends,
  ) {
    final x = (edgeX - text.width / 2).clamp(
      -margin,
      width + margin - text.width,
    );
    var row = ends.indexWhere((end) => end + _gap <= x);
    if (row < 0) {
      row = ends.length;
      ends.add(0);
    }
    ends[row] = x + text.width;
    return (x: x, row: row, edgeX: edgeX, text: text);
  }

  static double _top(int row, double textHeight) =>
      barHeight + 2 + row * textHeight;

  static void _dispose(List<_Label> labels) {
    for (final label in labels) {
      label.text.dispose();
    }
  }

  /// Water of just [hatchedFt] has a cell of its own, past the last number, as
  /// it is not hatched.
  int get _cells => bands.count + (hatchedFt <= bands.deepest ? 1 : 0);

  List<_Label> _labels(double width) => _layOut(
    [
      0,
      if (hatchedFt < bands.deepest) hatchedFt,
      ...bands.starts.skip(1),
      bands.deepest,
    ],
    width / _cells,
    width,
    style.copyWith(color: ink),
    textScaler,
  );

  /// The numbers and where they are in [width].
  @visibleForTesting
  List<(String, Rect)> labelsIn(double width) {
    final labels = _labels(width);
    final placed = [
      for (final (:x, :row, edgeX: _, :text) in labels)
        (text.plainText, Offset(x, _top(row, text.height)) & text.size),
    ];
    _dispose(labels);
    return placed;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final shades = MapColors.shadesOf(bands);
    final all = [if (_cells > shades.length) shades.first, ...shades];
    final width = size.width / all.length;
    for (final (i, shade) in all.indexed) {
      canvas.drawRect(
        Rect.fromLTWH(i * width, 0, width + 0.5, barHeight),
        Paint()..color = shade,
      );
    }
    for (var band = 1; stippled && band < shades.length; band++) {
      final steps = bands.stepsOf(band).length;
      final left = ((band + 1) * width).ceil();
      final before = Paint()..color = shades[band - 1];
      for (var y = 0; y < barHeight; y++) {
        for (var x = 0; x < width.floor(); x++) {
          if (onStipple(x, y, steps - 1 - x * steps ~/ width)) {
            canvas.drawRect(
              Rect.fromLTWH(left + x + 0.0, y + 0.0, 1, 1),
              before,
            );
          }
        }
      }
    }
    final hatch = Paint()..color = MapColors.hatch;
    for (var y = 0; y < barHeight; y++) {
      for (var x = 0; x < width.floor(); x++) {
        if (onHatch(x, y)) {
          canvas.drawRect(Rect.fromLTWH(x + 0.0, y + 0.0, 1, 1), hatch);
        }
      }
    }
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke;
    canvas.drawRect(
      const Offset(0.5, 0.5) & Size(size.width - 1, barHeight - 1),
      line,
    );
    final labels = _labels(size.width);
    for (final (:x, :row, :edgeX, :text) in labels) {
      final top = _top(row, text.height);
      // Leads down to a number that is not right under its edge.
      if (row > 0) {
        canvas.drawLine(Offset(edgeX, barHeight), Offset(edgeX, top), line);
      }
      text.paint(canvas, Offset(x, top));
    }
    _dispose(labels);
  }

  @override
  bool shouldRepaint(LegendPainter old) =>
      old.bands != bands ||
      old.stippled != stippled ||
      old.ink != ink ||
      old.style != style ||
      old.textScaler != textScaler;
}
