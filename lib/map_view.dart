import 'dart:math';
import 'dart:ui';

import 'lake.dart';
import 'level.dart';

/// Which part of the grid a map shows, and how large. North on the grid is up.
class MapView {
  const MapView({required this.center, required num zoom}) : exactZoom = zoom;

  /// All of the grid, as large as it fits in [size].
  MapView.whole(FloorGrid floor, Size size)
    : center = (row: floor.rows / 2, col: floor.cols / 2),
      exactZoom = wholeZoom(floor, size);

  /// Zoom levels are powers of two: at 0 a survey cell is 1 logical pixel.
  static const minZoom = -5;
  static const defaultZoom = 1;
  static const maxZoom = 3;

  /// The closest level with all of the grid in [size]. There is no use in going
  /// further out. The largest lakes do not quite fit a small phone at [minZoom].
  static int wholeZoom(FloorGrid floor, Size size) {
    var zoom = minZoom;
    while (zoom < defaultZoom &&
        floor.cols * pow(2, zoom + 1) <= size.width &&
        floor.rows * pow(2, zoom + 1) <= size.height) {
      zoom++;
    }
    return zoom;
  }

  final GridPoint center;

  /// Between two levels only while the user pinches.
  final num exactZoom;

  /// The level this is at or closest to.
  int get zoom => exactZoom.round();

  double get pxPerCell => pow(2, exactZoom).toDouble();

  /// How many cells across one pixel is, at least one.
  int get block => zoom < 0 ? 1 << -zoom : 1;

  Offset toScreen(GridPoint point, Size size) =>
      size.center(Offset.zero) +
      Offset(point.col - center.col, point.row - center.row) * pxPerCell;

  GridPoint toGrid(Offset position, Size size) {
    final from = (position - size.center(Offset.zero)) / pxPerCell;
    return (row: center.row + from.dy, col: center.col + from.dx);
  }

  MapView panned(Offset delta) => MapView(
    center: (
      row: center.row - delta.dy / pxPerCell,
      col: center.col - delta.dx / pxPerCell,
    ),
    zoom: exactZoom,
  );

  /// Zoomed, keeping what is at [focal] there.
  MapView zoomedTo(num zoom, Offset focal, Size size) {
    final fixed = toGrid(focal, size);
    final view = MapView(center: center, zoom: zoom.clamp(minZoom, maxZoom));
    return view.panned(focal - view.toScreen(fixed, size));
  }

  /// Moved so that no room goes to what is past the edge of the grid.
  MapView within(FloorGrid floor, Size size) {
    double keep(double center, int cells, double length) {
      final half = length / pxPerCell / 2;
      return half * 2 >= cells ? cells / 2 : center.clamp(half, cells - half);
    }

    return MapView(
      center: (
        row: keep(center.row, floor.rows, size.height),
        col: keep(center.col, floor.cols, size.width),
      ),
      zoom: exactZoom,
    );
  }
}

/// Where a position is on the grid, or within [marginM] of it, or null when it
/// is farther out.
GridPoint? pointOnGrid(
  GridArea area,
  double lat,
  double lon, {
  double marginM = 0,
}) {
  final point = area.position(lat, lon);
  final margin = marginM * feetPerMetre / area.cellFt;
  return point.row >= -margin &&
          point.row < area.rows + margin &&
          point.col >= -margin &&
          point.col < area.cols + margin
      ? point
      : null;
}

/// Where true north points on the grid, in degrees clockwise from its up.
double trueNorthOnGrid(GridArea area, double lat, double lon) {
  final from = area.toGridFt(lat, lon);
  final to = area.toGridFt(lat + 0.001, lon);
  return atan2(to.easting - from.easting, to.northing - from.northing) *
      180 /
      pi;
}

/// The same for the star, which is for all of the lake. No part of one is over
/// 0.15 degrees from it.
double starNorthOnGrid(GridArea area) =>
    trueNorthOnGrid(area, area.lat0, area.lon0);

/// The direction on the map, in degrees clockwise from up, of a heading from
/// magnetic north.
double headingOnGrid(Lake lake, double lat, double lon, double magneticDeg) =>
    (magneticDeg +
        lake.declinationDeg +
        trueNorthOnGrid(lake.floor, lat, lon)) %
    360;

double metresToPx(double metres, FloorGrid floor, MapView view) =>
    metres * feetPerMetre / floor.cellFt * view.pxPerCell;

/// The round lengths of the scale, in feet, with whole miles past 2,000. No zoom
/// level has room for more than 2 miles on cells of 5 ft, or 10 on 20 ft.
const _scaleFeet = [
  ...[1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000],
  ...[feetPerMile, 2 * feetPerMile, 5 * feetPerMile, 10 * feetPerMile],
];

/// The longest length of the scale that fits in [maxPx].
({int feet, double px}) scaleBar(GridArea area, MapView view, double maxPx) {
  final pxPerFt = view.pxPerCell / area.cellFt;
  final most = maxPx / pxPerFt;
  final feet = _scaleFeet.lastWhere((feet) => feet <= most, orElse: () => 1);
  return (feet: feet, px: feet * pxPerFt);
}
