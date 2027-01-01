import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/map_view.dart';
import 'package:lakes/strings.dart' as strings;

import 'fixtures.dart';

void main() {
  const size = Size(400, 300);
  const boat = (row: 1000.0, col: 2000.0);
  final pueblo = Lake.decode(
    File('assets/lakes/pueblo/lake.json').readAsStringSync(),
    File('assets/lakes/pueblo/floor.gz').readAsBytesSync(),
  );

  for (final (zoom, px) in [
    (3, 8.0),
    (2, 4.0),
    (1, 2.0),
    (0, 1.0),
    (-1, 0.5),
    (-2, 0.25),
    (-3, 0.125),
    (-4, 0.0625),
    (-5, 0.03125),
  ]) {
    test('a cell is $px px at zoom $zoom', () {
      final view = MapView(center: boat, zoom: zoom);
      expect(view.toScreen(boat, size), const Offset(200, 150));
      expect(
        view.toScreen((row: 1016, col: 2032), size),
        Offset(200 + 32 * px, 150 + 16 * px),
      );
      expect(view.toGrid(Offset(200 + 32 * px, 150 + 16 * px), size), (
        row: 1016.0,
        col: 2032.0,
      ));
      expect(view.block, px >= 1 ? 1 : 1 / px);
      // 16.4 ft of accuracy is 3.28 cells.
      expect(
        metresToPx(5, pueblo.floor, view),
        closeTo(5 * 3937 / 1200 / 5 * px, 1e-9),
      );
    });
  }

  test('the default view is 900 ft across a 360 px phone', () {
    const view = MapView(center: boat, zoom: MapView.defaultZoom);
    expect(360 / view.pxPerCell * pueblo.floor.cellFt, 900);
  });

  test('zooming keeps the place under the fingers', () {
    const view = MapView(center: boat, zoom: 1);
    const focal = Offset(320, 40);
    final under = view.toGrid(focal, size);
    expect(view.zoomedTo(3, focal, size).toScreen(under, size), focal);
    expect(view.zoomedTo(9, focal, size).zoom, MapView.maxZoom);
    expect(view.zoomedTo(-9, focal, size).zoom, MapView.minZoom);
  });

  test('a view stays on the grid, and centers one smaller than it', () {
    final floor = pueblo.floor;
    final corner = const MapView(
      center: (row: -50, col: 99999),
      zoom: 0,
    ).within(floor, size);
    expect(corner.center, (row: 150.0, col: floor.cols - 200.0));
    final whole = const MapView(
      center: (row: 0, col: 0),
      zoom: -5,
    ).within(floor, size);
    expect(whole.center, MapView.whole(floor, size).center);
  });

  // The map of a phone, without its bars.
  for (final (id, zoom, screen) in [
    ('navajo', -5, const Size(360, 600)),
    ('navajo', -5, const Size(320, 420)),
    ('pueblo', -5, const Size(360, 600)),
    ('pueblo', -5, const Size(320, 420)),
    ('shadow-mountain', -3, const Size(360, 600)),
    ('shadow-mountain', -3, const Size(320, 420)),
    ('shadow-mountain', -4, const Size(700, 220)),
  ]) {
    test('all of $id is at zoom $zoom on $screen', () {
      final floor = bundledLake(id).floor;
      final view = MapView.whole(floor, screen);
      expect(view.zoom, zoom);
      // Pueblo is 322 px wide, just past the smallest phone.
      expect(floor.cols * view.pxPerCell, lessThanOrEqualTo(screen.width + 2));
      expect(floor.rows * view.pxPerCell, lessThanOrEqualTo(screen.height));
    });
  }

  test('a tiny grid does not start closer than a boat would', () {
    final floor = lakeOf([
      [1, 2],
    ]).floor;
    expect(MapView.whole(floor, size).zoom, MapView.defaultZoom);
  });

  test('north is where the star says, all over every lake', () {
    for (final id in [
      'blue-mesa',
      'clear-creek',
      'lake-isabel',
      'navajo',
      'pinewood',
      'pueblo',
      'shadow-mountain',
    ]) {
      final vectors = jsonDecode(
        File('tools/grid/lakes/$id/vectors.json').readAsStringSync(),
      ) as List<Object?>;
      final area = bundledInfo(id).area;
      for (final vector in vectors.cast<Map<String, Object?>>()) {
        final lat = (vector['lat'] as num).toDouble();
        final lon = (vector['lon'] as num).toDouble();
        if (pointOnGrid(area, lat, lon) == null) continue;
        expect(
          trueNorthOnGrid(area, lat, lon),
          closeTo(starNorthOnGrid(area), 0.15),
          reason: id,
        );
      }
    }
  });

  test('a position outside of the grid is not on the map', () {
    final floor = lakeOf([
      [1, 2],
    ]).floor;
    expect(pointOnGrid(floor, latOf(0), lonOf(1))!.col, closeTo(1.5, 1e-6));
    expect(pointOnGrid(floor, latOf(0), lonOf(2)), isNull);
    expect(pointOnGrid(floor, latOf(1), lonOf(0)), isNull);
  });

  group('the heading on the map', () {
    test('adds the declination', () {
      // The grid of this lake is exactly north-up.
      final lake = lakeOf([
        [1],
      ]);
      expect(headingOnGrid(lake, north, west, 257), closeTo(264.24, 1e-6));
      expect(headingOnGrid(lake, north, west, 355), closeTo(2.24, 1e-6));
    });

    test('allows for how far the survey grid is turned', () {
      // At (38.27, -104.78), 0.007 south and 0.035 east of the fit's center, a
      // degree north goes -2676.95 - 3888.01 * 0.035 - 2 * 5.51 * 0.007 =
      // -2813.1 ft east and 364159.1 ft north. That is 0.4426 degrees west.
      expect(
        trueNorthOnGrid(pueblo.floor, 38.27, -104.78),
        closeTo(-0.4426, 0.0005),
      );
      // Magnetic 257 is true 264.24.
      expect(
        headingOnGrid(pueblo, 38.27, -104.78, 257),
        closeTo(263.797, 0.001),
      );
    });
  });

  // A map at least 360 px wide allows the bar 120 px.
  for (final (zoom, feet) in [
    (3, 50),
    (2, 100),
    (1, 200),
    (0, 500),
    (-1, 1000),
    (-2, 2000),
    (-3, 2000),
    (-4, 5280),
    (-5, 10560),
  ]) {
    test('the scale bar is $feet ft at zoom $zoom', () {
      final view = MapView(center: boat, zoom: zoom);
      final bar = scaleBar(pueblo.floor, view, 120);
      expect(bar.feet, feet);
      expect(
        bar.px / view.pxPerCell * pueblo.floor.cellFt,
        closeTo(feet, 1e-6),
      );
    });
  }

  // Between two levels, as while the user pinches.
  test('the scale bar goes from feet to whole miles', () {
    double most(num zoom) =>
        120 / MapView(center: boat, zoom: zoom).pxPerCell * pueblo.floor.cellFt;
    final seen = <int>{};
    for (var tenth = 30; tenth >= MapView.minZoom * 10; tenth--) {
      final view = MapView(center: boat, zoom: tenth / 10);
      final bar = scaleBar(pueblo.floor, view, 120);
      expect(bar.feet, lessThanOrEqualTo(most(tenth / 10)));
      seen.add(bar.feet);
    }
    expect(seen, [50, 100, 200, 500, 1000, 2000, 5280, 10560]);
  });

  for (final (cellFt, feet, label) in [
    (1.0, 2000, '2000 ft'),
    (10.0, 26400, '5 miles'),
    (20.0, 52800, '10 miles'),
  ]) {
    test('the scale bar is $label zoomed out on cells of $cellFt ft', () {
      final grid = jsonDecode(lakeJson()) as Map<String, Object?>;
      (grid['grid'] as Map<String, Object?>)['cell_ft'] = cellFt;
      final area = LakeInfo.decode(jsonEncode(grid)).area;
      const view = MapView(center: boat, zoom: MapView.minZoom);
      final bar = scaleBar(area, view, 120);
      expect(bar.feet, feet);
      expect(bar.px, inInclusiveRange(40, 120));
      expect(bar.px * 32 * cellFt, closeTo(feet, 1e-6));
    });
  }

  test('a mile on the scale is one, and more are miles', () {
    expect(strings.miles(1), '1 mile');
    expect(strings.miles(2), '2 miles');
  });
}
