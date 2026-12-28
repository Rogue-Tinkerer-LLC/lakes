import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'info_button.dart';
import 'map_bands.dart';
import 'map_colors.dart';
import 'strings.dart' as strings;

const _style = TextStyle(fontSize: 13);

/// Says which depths the map's shades stand for right now. Without [bands] it
/// keeps its room, so that the map does not change size as they come.
class MapLegend extends StatelessWidget {
  const MapLegend({super.key, required this.bands});

  final DepthBands? bands;

  @override
  Widget build(BuildContext context) {
    final text = MediaQuery.textScalerOf(context);
    final bar = SizedBox(
      width: double.infinity,
      height: LegendPainter.barHeight + 2 + text.scale(_style.fontSize!) * 1.3,
      child: bands == null
          ? null
          : CustomPaint(
              painter: LegendPainter(
                bands: bands!,
                ink: Theme.of(context).colorScheme.onSurface,
                style: DefaultTextStyle.of(context).style.merge(_style),
                textScaler: text,
              ),
            ),
    );
    final hatch = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        const CustomPaint(
          size: Size(24, LegendPainter.barHeight),
          painter: _HatchPainter(),
        ),
        Flexible(child: Text(strings.dangerous(dangerousFt), style: _style)),
      ],
    );
    final hatchWidth =
        28 + textWidth(context, strings.dangerous(dangerousFt), _style);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: LayoutBuilder(
        // Large text needs a line of its own.
        builder: (context, constraints) =>
            hatchWidth > constraints.maxWidth * 0.35
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [bar, hatch],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Expanded(child: bar),
                  hatch,
                ],
              ),
      ),
    );
  }
}

/// The shades side by side, with the depth at the edges between them.
class LegendPainter extends CustomPainter {
  const LegendPainter({
    required this.bands,
    required this.ink,
    required this.style,
    required this.textScaler,
  });

  static const barHeight = 14.0;

  final DepthBands bands;
  final Color ink;
  final TextStyle style;
  final TextScaler textScaler;

  /// The edges that get a number: every one, or every second or so where they
  /// would run together.
  static List<int> labeledEdges(int count, double bandPx, double labelPx) {
    final every = max(1, ((labelPx + 6) / bandPx).ceil());
    return [for (var edge = 0; edge <= count; edge += every) edge];
  }

  TextPainter _label(int edge) => TextPainter(
    text: TextSpan(
      // The unit once, where there is always room for it.
      text: edge == 0
          ? strings.feet(bands.fromFt)
          : '${bands.fromFt + edge * bands.step}',
      style: style.copyWith(color: ink),
    ),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width / bands.count;
    for (var band = 0; band < bands.count; band++) {
      canvas.drawRect(
        Rect.fromLTWH(band * width, 0, width + 0.5, barHeight),
        Paint()..color = MapColors.band(band, bands.count),
      );
    }
    canvas.drawRect(
      const Offset(0.5, 0.5) & Size(size.width - 1, barHeight - 1),
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke,
    );
    final widest = _label(bands.count);
    final first = _label(0);
    // The others are centered on their edges, but the first and last labels
    // stay inside the bar, so each is half a label closer to its neighbor.
    final spacing = max(first.width, widest.width) + widest.width / 2;
    for (final edge in labeledEdges(bands.count, width, spacing)) {
      final label = _label(edge);
      final x = edge == 0
          ? 0.0
          : min(edge * width - label.width / 2, size.width - label.width);
      label.paint(canvas, Offset(x, barHeight + 2));
      label.dispose();
    }
    widest.dispose();
    first.dispose();
  }

  @override
  bool shouldRepaint(LegendPainter old) =>
      old.bands != bands ||
      old.ink != ink ||
      old.style != style ||
      old.textScaler != textScaler;
}

class _HatchPainter extends CustomPainter {
  const _HatchPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = MapColors.shallowest);
    final line = Paint()..color = MapColors.hatch;
    for (var y = 0; y < size.height; y++) {
      for (var x = 0; x < size.width; x++) {
        if (onHatch(x, y)) {
          canvas.drawRect(Rect.fromLTWH(x + 0.0, y + 0.0, 1, 1), line);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_HatchPainter old) => false;
}
