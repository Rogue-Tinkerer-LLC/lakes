import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import 'lake.dart';
import 'level.dart';
import 'map_bands.dart';
import 'map_colors.dart';
import 'map_floor.dart';

/// What one picture of the cells shows. The edges are in pixels from the
/// grid's northwest corner. Equal frames give equal pictures.
typedef MapFrame = ({
  int zoom,
  int left,
  int top,
  int width,
  int height,
  double levelFt,
  MapColors colors,
});

/// Width of the shoreline, which is drawn on the ground beside the water.
const _shorePx = 2;

/// The part of the frame's width that sets the depths for [BandStyle.near], as
/// the radius of a circle in its middle.
const _nearShare = 0.2;

/// The pixels of a frame, as red, green, blue, and alpha bytes, and the bands
/// they are shaded by.
typedef PaintedCells = ({Uint32List pixels, DepthBands? bands});

/// How many cells across a pixel of the frame is, at least one.
int blockOf(MapFrame frame) => 1 << max(-frame.zoom, 0);

/// Paints a frame. With no water in view the bands stay as they [were], as they
/// do when told to with [keepBands].
///
/// The [overview] is needed only for blocks as large as it holds.
PaintedCells paintCells(
  FloorGrid floor,
  LakeOverview? overview,
  MapFrame frame, {
  DepthBands? were,
  bool keepBands = false,
  BandStyle style = bandStyle,
}) {
  // Zoomed in, a cell is several pixels. Zoomed out, a pixel is one block.
  final shift = max(frame.zoom, 0);
  final block = blockOf(frame);
  final top = (frame.top - _shorePx) >> shift;
  final left = (frame.left - _shorePx) >> shift;
  final rows = ((frame.top + frame.height - 1 + _shorePx) >> shift) - top + 1;
  final cols = ((frame.left + frame.width - 1 + _shorePx) >> shift) - left + 1;
  final values = block < LakeOverview.firstBlock
      ? shallowestBlocks(
          floor,
          block: block,
          top: top,
          left: left,
          rows: rows,
          cols: cols,
        )
      : overview!.window(
          block: block,
          top: top,
          left: left,
          rows: rows,
          cols: cols,
        );

  // The app's own depth for every value under water, so the two always agree.
  final depths = <int>[];
  while (true) {
    final depth = depthOver(floor.elevationFt(depths.length), frame.levelFt);
    if (depth is! DepthFeet) break;
    depths.add(depth.feet);
  }
  final dryFrom = depths.length;

  /// The shallowest and deepest value under water, within [radius] cells of the
  /// middle.
  ({int highest, int lowest})? range(double radius) {
    var highest = -1;
    var lowest = dryFrom;
    for (var row = 0; row < rows; row++) {
      final y = row + 0.5 - rows / 2;
      for (var col = 0; col < cols; col++) {
        final value = values[row * cols + col];
        if (value >= dryFrom) continue;
        final x = col + 0.5 - cols / 2;
        if (x * x + y * y > radius * radius) continue;
        if (value > highest) highest = value;
        if (value < lowest) lowest = value;
      }
    }
    return highest < 0 ? null : (highest: highest, lowest: lowest);
  }

  final all = range(double.infinity);
  var bands = were;
  if (all != null && !(keepBands && were != null)) {
    // With no water near the middle, the last bands will do.
    final near = style == BandStyle.near
        ? range(frame.width / (1 << shift) * _nearShare) ??
              (were == null ? all : null)
        : all;
    if (near != null) {
      final (shallowest, deepest) = (depths[near.highest], depths[near.lowest]);
      bands =
          were?.next(shallowest, deepest) ??
          DepthBands.covering(shallowest, deepest, style);
    }
  }

  final fine = style == BandStyle.fine;
  final bandAt = Uint8List(dryFrom);
  final shades = Uint32List(dryFrom);
  final edges = Uint32List(dryFrom);
  for (var value = 0; bands != null && value < dryFrom; value++) {
    final band = bandAt[value] = bands.bandOf(depths[value]);
    shades[value] = _rgba(MapColors.band(band, bands.count));
    if (fine) edges[value] = _rgba(MapColors.edge(band, bands.count));
  }
  final dangerousFrom = depths.indexWhere((feet) => feet < dangerousFt);
  final ground = _rgba(frame.colors.ground);
  final shore = _rgba(frame.colors.shore);
  final hatch = _rgba(MapColors.hatch);

  final pixels = Uint32List(frame.width * frame.height);
  final right = frame.left + frame.width;
  final bottom = frame.top + frame.height;
  int rowAt(int y) => ((y >> shift) - top) * cols - left;
  var i = 0;
  for (var y = frame.top; y < bottom; y++) {
    final row = rowAt(y);
    final above = rowAt(y - _shorePx);
    final below = rowAt(y + _shorePx);
    for (var x = frame.left; x < right; x++) {
      final col = x >> shift;
      final value = values[row + col];
      final int pixel;
      if (value < dryFrom) {
        // The line is on the deeper side, so it never hides shallow water.
        bool deeperThan(int beside) =>
            beside < dryFrom && bandAt[beside] < bandAt[value];
        if (value >= dangerousFrom) {
          pixel = onHatch(x, y) ? hatch : shades[value];
        } else if (fine &&
            (deeperThan(values[row + ((x - 1) >> shift)]) ||
                deeperThan(values[row + ((x + 1) >> shift)]) ||
                deeperThan(values[rowAt(y - 1) + col]) ||
                deeperThan(values[rowAt(y + 1) + col]))) {
          pixel = edges[value];
        } else {
          pixel = shades[value];
        }
      } else {
        final atShore =
            values[above + col] < dryFrom ||
            values[below + col] < dryFrom ||
            values[row + ((x - _shorePx) >> shift)] < dryFrom ||
            values[row + ((x + _shorePx) >> shift)] < dryFrom;
        pixel = atShore ? shore : ground;
      }
      pixels[i++] = pixel;
    }
  }
  return (pixels: pixels, bands: bands);
}

/// The bytes of a color in the order an image wants them, read as a
/// little-endian number.
int _rgba(Color color) {
  final argb = color.toARGB32();
  return argb & 0xFF00FF00 | (argb & 0xFF) << 16 | argb >> 16 & 0xFF;
}
