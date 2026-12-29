import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'map_bands.dart';

/// The map's own colors. All of them are told apart by brightness alone.
class MapColors {
  const MapColors({
    required this.ground,
    required this.shore,
    required this.plate,
  });

  static MapColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  static const light = MapColors(
    ground: Color(0xFFA6A6A6),
    shore: Colors.black,
    plate: Color(0xAAFFFFFF),
  );
  static const dark = MapColors(
    ground: Color(0xFF3D3D3D),
    shore: Colors.white,
    plate: Color(0xAA000000),
  );

  /// Pale blue to navy.
  static const shallowest = Color(0xFFD6E4FF);
  static const deepest = Color(0xFF0B1F5C);

  /// The lines over the shallowest band.
  static const hatch = Colors.black;

  /// What is drawn over the cells is [mark] with an edge of [markEdge], so that
  /// one or the other stands out from any shade.
  static const mark = Colors.black;
  static const markEdge = Colors.white;

  /// North on the rose. A red that is brighter than [mark], for those who see
  /// little of the red. It too stands out by its [markEdge].
  static const north = Color(0xFFD50000);

  /// Dry land, and ground that the survey does not cover.
  final Color ground;

  /// The line where the water ends.
  final Color shore;

  /// Goes between the map and the text at the bottom of it. The map shows
  /// through, but never so much that the text is hard to read.
  final Color plate;

  /// The least contrast between two bands that meet.
  static const _step = 1.245;

  /// A shade for each band, from [shallowest] to [deepest], each darker than
  /// the one before. The bands are only [_step] apart, but for the fine ones,
  /// which get all of the contrast that is left. The first shades are the same
  /// for any bands.
  static List<Color> shadesOf(DepthBands bands) {
    final last = bands.count - 1;
    final (:from, :to) = bands.fine;
    bool isFine(int band) => to > from
        ? band > from && band <= to
        // Without fine bands, what is left goes to all but the first two.
        : band > 2;
    final wide = [
      for (var band = 1; band <= last; band++)
        if (isFine(band)) band,
    ].length;
    final all = log(_level(shallowest) / _level(deepest));
    final fine = wide == 0 ? 0 : (all - (last - wide) * log(_step)) / wide;
    var down = 0.0;
    return [
      shallowest,
      for (var band = 1; band <= last; band++)
        _atLevel(
          _level(shallowest) / exp(down += isFine(band) ? fine : log(_step)),
        ),
    ];
  }

  /// What contrast is a ratio of.
  static double _level(Color color) => color.computeLuminance() + 0.05;

  static Color _atLevel(double level) {
    var (light, dark) = (0.0, 1.0);
    for (var i = 0; i < 20; i++) {
      final middle = (light + dark) / 2;
      if (_level(Color.lerp(shallowest, deepest, middle)!) > level) {
        light = middle;
      } else {
        dark = middle;
      }
    }
    return Color.lerp(shallowest, deepest, dark)!;
  }
}

/// Whether a pixel is on one of the slanted lines of the hatch.
bool onHatch(int x, int y) => (x + y) % 6 < 2;
