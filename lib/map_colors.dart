import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// The map's own colors. All of them are told apart by brightness alone.
class MapColors {
  const MapColors({required this.ground, required this.shore});

  static MapColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  static const light = MapColors(
    ground: Color(0xFFA6A6A6),
    shore: Colors.black,
  );
  static const dark = MapColors(ground: Color(0xFF3D3D3D), shore: Colors.white);

  /// Pale blue to navy.
  static const shallowest = Color(0xFFD6E4FF);
  static const deepest = Color(0xFF0B1F5C);

  /// The lines over dangerously shallow water.
  static const hatch = Colors.black;

  /// What is drawn over the cells is [mark] with an edge of [markEdge], so that
  /// one or the other stands out from any shade.
  static const mark = Colors.black;
  static const markEdge = Colors.white;

  /// Dry land, and ground that the survey does not cover.
  final Color ground;

  /// The line where the water ends.
  final Color shore;

  static Color band(int band, int count) =>
      Color.lerp(shallowest, deepest, band / (count - 1))!;

  /// The line where [band] meets the one before it: the end of the ramp that
  /// stands out more from both.
  static Color edge(int band, int count) {
    double contrast(Color line) => [
      band - 1,
      band,
    ].map((band) => _contrast(line, MapColors.band(band, count))).reduce(min);
    return contrast(deepest) > contrast(shallowest) ? deepest : shallowest;
  }

  static double _contrast(Color a, Color b) {
    final (x, y) = (a.computeLuminance() + 0.05, b.computeLuminance() + 0.05);
    return max(x, y) / min(x, y);
  }
}

/// Whether a pixel is on one of the slanted lines of the hatch.
bool onHatch(int x, int y) => (x + y) % 6 < 2;
