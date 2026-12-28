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

/// The part of the frame's width that sets the depths for the fine bands, as the
/// radius of a circle in its middle.
const _nearShare = 0.16;

/// Fine bands for more feet than this would hardly be finer than the coarse ones.
/// Beside a steep bank, most of the water is a floor of nearly one depth, so
/// then they are only for the middle of it: without the shallowest and the
/// deepest fifth.
const _mostNearFt = 40;
const _nearTrim = 0.2;

/// Trimmed depths stay so down to this many feet. In 9 of 10 places where a
/// drift of 15 ft crosses [_mostNearFt], it does not go below this.
const _leastTrimmedFt = 30;

/// The pixels of a frame, as red, green, blue, and alpha bytes, and the bands
/// they are shaded by.
typedef PaintedCells = ({Uint32List pixels, DepthBands? bands});

/// How many cells across a pixel of the frame is, at least one.
int blockOf(MapFrame frame) => 1 << max(-frame.zoom, 0);

/// Paints a frame. With no water in view the bands stay as they [were], but for
/// where they end, and there are none once all of the lake is dry. They do not
/// change at all when told so with [keepBands].
///
/// The [overview] is needed only for blocks as large as it holds.
PaintedCells paintCells(
  FloorGrid floor,
  LakeOverview? overview,
  MapFrame frame, {
  DepthBands? were,
  bool keepBands = false,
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

  /// The depths of the water within [radius] cells of the middle, without the
  /// [trim] shallowest and the [trim] deepest part of it.
  DepthRange? range(double radius, {double trim = 0}) {
    final counts = Uint32List(dryFrom);
    var water = 0;
    for (var row = 0; row < rows; row++) {
      final y = row + 0.5 - rows / 2;
      for (var col = 0; col < cols; col++) {
        final value = values[row * cols + col];
        if (value >= dryFrom) continue;
        final x = col + 0.5 - cols / 2;
        if (x * x + y * y > radius * radius) continue;
        counts[value]++;
        water++;
      }
    }
    if (water == 0) return null;
    final out = (water * trim).floor();
    var lowest = 0;
    for (var left = out - counts[0]; left >= 0; left -= counts[lowest]) {
      lowest++;
    }
    var highest = dryFrom - 1;
    for (var left = out - counts[highest]; left >= 0; left -= counts[highest]) {
      highest--;
    }
    return (from: depths[highest], to: depths[lowest]);
  }

  var bands = were;
  if (were == null || !keepBands) {
    final view = range(double.infinity) ?? were?.view;
    final lowest = lowestValue(floor);
    if (lowest >= dryFrom && lowest != noReadingValue) {
      bands = null;
    } else if (view != null && lowest < dryFrom) {
      final nearPx = frame.width / (1 << shift) * _nearShare;
      final all = range(nearPx);
      final wasTrimmed = were?.trimmed ?? false;
      final trimmed = all == null
          ? wasTrimmed
          : all.to - all.from > (wasTrimmed ? _leastTrimmedFt : _mostNearFt);
      final near = trimmed ? range(nearPx, trim: _nearTrim) : all;
      final deepest = depths[lowest];
      bands =
          were?.next(
            near: near,
            view: view,
            deepest: deepest,
            trimmed: trimmed,
          ) ??
          DepthBands.covering(
            near: near ?? view,
            view: view,
            deepest: deepest,
            trimmed: trimmed,
          );
    }
  }

  final shadeOf = [
    if (bands != null)
      for (final shade in MapColors.shadesOf(bands)) _rgba(shade),
  ];
  final stipple = isStippled(frame.zoom);
  final shades = Uint32List(dryFrom);
  final shallower = Uint32List(dryFrom);
  final quarters = Uint8List(dryFrom);
  for (var value = 0; bands != null && value < dryFrom; value++) {
    final band = bands.bandOf(depths[value]);
    shades[value] = shadeOf[band];
    shallower[value] = shadeOf[max(band - 1, 0)];
    if (stipple) quarters[value] = bands.quartersOf(depths[value]);
  }
  final hatchedFrom = depths.indexWhere((feet) => feet < hatchedFt);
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
        pixel = value >= hatchedFrom && onHatch(x, y)
            ? hatch
            : onStipple(x, y, quarters[value])
            ? shallower[value]
            : shades[value];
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
