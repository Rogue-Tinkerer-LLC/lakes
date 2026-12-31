import 'dart:io';
import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/level.dart';
import 'package:lakes/map_bands.dart';
import 'package:lakes/map_colors.dart';
import 'package:lakes/map_floor.dart';
import 'package:lakes/map_image.dart';
import 'package:lakes/map_view.dart';

import 'fixtures.dart';

void main() {
  DepthBands made(int from, int to) => DepthBands.covering(
    near: (from: from, to: to),
    view: (from: from, to: to),
    deepest: 147,
  );

  const level = 4861.7;

  /// Grid values for these depths under [level].
  int value(double depth) => ((level - depth - 4700) * 10).round();

  Color color(int rgba) => Color.fromARGB(
    rgba >> 24 & 0xFF,
    rgba & 0xFF,
    rgba >> 8 & 0xFF,
    rgba >> 16 & 0xFF,
  );

  /// As a pixel can hold it.
  Color shadeAt(int depthFt, DepthBands bands) =>
      Color(MapColors.shadesOf(bands)[bands.bandOf(depthFt)].toARGB32());

  /// The cells of one row, each 8 px wide, at the middle of its second px row.
  ({List<Color> Function(int cell) cell, DepthBands? bands}) paint(
    List<int?> row, {
    MapColors colors = MapColors.dark,
    double levelFt = level,
  }) {
    final frame = (
      zoom: 3,
      left: 0,
      top: 0,
      width: row.length * 8,
      height: 8,
      levelFt: levelFt,
      colors: colors,
    );
    final floor = lakeOf([row, row, row]).floor;
    final painted = paintCells(floor, null, frame);
    return (
      cell: (cell) => [
        for (var y = 0; y < 8; y++)
          for (var x = cell * 8; x < cell * 8 + 8; x++)
            color(painted.pixels[y * frame.width + x]),
      ],
      bands: painted.bands,
    );
  }

  test('hatches under 3 ft, and not 3.0 ft', () {
    final painted = paint([value(3), value(2.9), value(0.1), value(9)]);
    expect(painted.cell(0), isNot(contains(MapColors.hatch)));
    expect(painted.cell(1), contains(MapColors.hatch));
    expect(painted.cell(2), contains(MapColors.hatch));
    expect(painted.cell(3), isNot(contains(MapColors.hatch)));
  });

  for (final (name, colors) in [
    ('light', MapColors.light),
    ('dark', MapColors.dark),
  ]) {
    test('0 ft is ground with a shoreline in the $name theme', () {
      final painted = paint([
        value(0),
        value(0),
        value(0.1),
        null,
        null,
        value(-1),
      ], colors: colors);
      expect(painted.cell(0).toSet(), {colors.ground});
      expect(painted.cell(1).toSet(), {colors.ground, colors.shore});
      expect(painted.cell(2), isNot(contains(colors.ground)));
      // The hatch and the light theme's shoreline are both black.
      expect(painted.cell(2).toSet(), {MapColors.shallowest, MapColors.hatch});
      expect(painted.cell(3).toSet(), {colors.ground, colors.shore});
      expect(painted.cell(4).toSet(), {colors.ground});
      expect(painted.cell(5).toSet(), {colors.ground});
    });
  }

  test('a band edge is rounded down, as the depth is', () {
    final painted = paint([value(9.9), value(10), value(58), value(4)]);
    final bands = painted.bands!;
    expect('$bands', '0, 6, 10, 20, 30, 40, 50 to 58 ft');
    expect(painted.cell(0).toSet(), {shadeAt(9, bands)});
    expect(painted.cell(1).toSet(), {shadeAt(10, bands)});
    expect(shadeAt(9, bands), isNot(shadeAt(10, bands)));
    expect(painted.cell(2).toSet(), {shadeAt(58, bands)});
  });

  test('every value is in the band of the depth the app gives it', () {
    const levelFt = 4807.34;
    final row = [for (var value = 1000; value < 1080; value++) value];
    final painted = paint(row, levelFt: levelFt);
    for (final (cell, value) in row.indexed) {
      final depth = depthOver(4700.0 + value * 0.1, levelFt);
      final colors = painted.cell(cell).toSet();
      if (depth is! DepthFeet) {
        expect(colors, contains(MapColors.dark.ground), reason: '$value');
        continue;
      }
      final bands = painted.bands!;
      // Any other shade is that of the band before.
      expect(colors, {
        shadeAt(depth.feet, bands),
        if (depth.feet < 3) MapColors.hatch,
        if (bands.quartersOf(depth.feet) > 0)
          shadeAt(bands.starts[bands.bandOf(depth.feet)] - 1, bands),
      }, reason: '$value');
    }
  });

  for (final levelFt in [4820.3, level, 4898.7]) {
    test('a stipple never makes a depth look deeper at $levelFt ft', () {
      // Each depth is a square of this many pixels.
      const side = 8;
      // The middle of the row sets the fine bands.
      for (final middle in [15, 40, 57, 80, 105]) {
        final depths = [
          for (var feet = 3; feet <= 110; feet++) feet,
          for (var i = 0; i < 60; i++) middle,
          for (var feet = 110; feet >= 3; feet--) feet,
        ];
        for (var zoom = MapView.maxZoom; isStippled(zoom); zoom--) {
          final cells = zoom < 0 ? side << -zoom : side >> zoom;
          final row = [
            for (final feet in depths)
              for (var i = 0; i < cells; i++)
                ((levelFt - feet - 0.5 - 4700) * 10).round(),
          ];
          final floor = lakeOf(List.filled(cells, row)).floor;
          final width = depths.length * side;
          final painted = paintCells(floor, LakeOverview.of(floor), (
            zoom: zoom,
            left: 0,
            top: 0,
            width: width,
            height: side,
            levelFt: levelFt,
            colors: MapColors.dark,
          ));
          final bands = painted.bands!;
          var stippledDepths = 0;
          for (final (i, feet) in depths.indexed) {
            final reason = '$feet ft of $bands at zoom $zoom';
            final own = shadeAt(feet, bands);
            final square = [
              for (var y = 0; y < side; y++)
                for (var x = i * side; x < (i + 1) * side; x++)
                  color(painted.pixels[y * width + x]),
            ];
            final colors = square.toSet();
            expect(colors, contains(own), reason: reason);
            for (final color in colors) {
              expect(
                color.computeLuminance(),
                greaterThanOrEqualTo(own.computeLuminance()),
                reason: reason,
              );
            }
            // At least half of it is, or the edge of the band would look
            // blurred.
            expect(
              square.where((color) => color == own).length,
              greaterThanOrEqualTo(side * side ~/ 2),
              reason: reason,
            );
            if (colors.length > 1) stippledDepths++;
            // The bands that are the same in every view.
            if (feet < 10) expect(colors, {own}, reason: reason);
          }
          expect(stippledDepths, greaterThan(0), reason: '$bands');
        }
      }
    });
  }

  test('nothing on Shadow Mountain is drawn deeper than the app says', () {
    final floor = bundledLake('shadow-mountain').floor;
    final overview = LakeOverview.of(floor);
    const levelFt = 8367.0;
    for (final zoom in [-3, -1, 1]) {
      final view = MapView(
        center: (row: floor.rows / 2, col: floor.cols / 2),
        zoom: zoom,
      );
      final corner = view.toGrid(Offset.zero, const Size(360, 400));
      final frame = (
        zoom: zoom,
        left: (corner.col * view.pxPerCell).round(),
        top: (corner.row * view.pxPerCell).round(),
        width: 360,
        height: 400,
        levelFt: levelFt,
        colors: MapColors.dark,
      );
      final (:pixels, :bands) = paintCells(floor, overview, frame);
      final shades = [
        for (final shade in MapColors.shadesOf(bands!)) shade.toARGB32(),
      ];
      expect(bands.deepest, 33);
      expect(bands.trimmed, isFalse);

      var water = 0;
      final block = view.block;
      for (var y = 0; y < frame.height; y += 3) {
        for (var x = 0; x < frame.width; x += 3) {
          final band = shades.lastIndexOf(
            color(pixels[y * frame.width + x]).toARGB32(),
          );
          if (band < 0) continue;
          final value = shallowestBlocks(
            floor,
            block: block,
            top: ((frame.top + y) / view.pxPerCell / block).floor(),
            left: ((frame.left + x) / view.pxPerCell / block).floor(),
            rows: 1,
            cols: 1,
          ).single;
          final depth = depthOver(floor.elevationFt(value), levelFt);
          expect(
            bands.starts[band],
            lessThanOrEqualTo((depth! as DepthFeet).feet),
          );
          water++;
        }
      }
      expect(water, greaterThan(1000), reason: 'zoom $zoom');
    }
  });

  group('near the deepest water of a full lake', () {
    const size = Size(400, 600);

    /// As the map frames a view, with its margin of 128 px.
    MapFrame frameOf(MapView view, double levelFt) {
      final corner =
          Offset(view.center.col, view.center.row) * view.pxPerCell -
          size.center(Offset.zero);
      return (
        zoom: view.zoom,
        left: corner.dx.floor() - 128,
        top: corner.dy.floor() - 128,
        width: 657,
        height: 857,
        levelFt: levelFt,
        colors: MapColors.light,
      );
    }

    test('Blue Mesa has these bands', () {
      final lake = bundledLake('blue-mesa');
      final floor = lake.floor;
      // What the app shows before it has a position.
      final overview = LakeOverview.of(floor);
      final whole = paintCells(
        floor,
        overview,
        frameOf(MapView.whole(floor, size), 7519.4),
      );
      // Then zoomed in, 100 cells east of the deepest one, on the water.
      final near = const MapView(
        center: (row: 2571.5, col: 231.5),
        zoom: 0,
      ).within(floor, size);

      late PaintedCells painted;
      expect(
        () => painted = paintCells(
          floor,
          overview,
          frameOf(near, 7519.4),
          were: whole.bands,
        ),
        returnsNormally,
      );
      expect(
        '${painted.bands}',
        '0, 6, 10, 50, 100, 150, 200, 250, 300, 310, 320 to 325 ft',
      );
    });

    for (final folder in Directory('assets/lakes').listSync()) {
      final id = folder.uri.pathSegments.lastWhere((part) => part.isNotEmpty);

      test('$id can be painted', () {
        final lake = bundledLake(id);
        final floor = lake.floor;
        final overview = LakeOverview.of(floor);
        final whole = paintCells(
          floor,
          overview,
          frameOf(MapView.whole(floor, size), lake.maxLevelFt),
        );
        final lowest = lowestValue(floor);
        final deepest =
            depthOver(floor.elevationFt(lowest), lake.maxLevelFt)! as DepthFeet;
        expect(whole.bands!.deepest, deepest.feet);

        // From the deepest cell to the shore around it.
        final at = _cellOf(floor, lowest);
        for (var east = -300; east <= 300; east += 100) {
          for (final zoom in [0, -1, -2]) {
            final view = MapView(
              center: (row: at.row, col: at.col + east),
              zoom: zoom,
            ).within(floor, size);
            for (final were in [null, whole.bands]) {
              final reason = '$east cells east at zoom $zoom, after $were';
              late PaintedCells painted;
              expect(
                () => painted = paintCells(
                  floor,
                  overview,
                  frameOf(view, lake.maxLevelFt),
                  were: were,
                ),
                returnsNormally,
                reason: reason,
              );
              expect(painted.bands!.deepest, deepest.feet, reason: reason);
            }
          }
        }
      });
    }
  });

  test('zoomed far out, the bands are plain', () {
    Set<Color> colorsAt(int zoom) {
      final cells = 8 << -zoom;
      final floor = lakeOf([
        for (var row = 0; row < cells; row++)
          [for (var col = 0; col < cells; col++) value(col < 9 ? 50 : 32)],
      ]).floor;
      final painted = paintCells(
        floor,
        LakeOverview.of(floor),
        (
          zoom: zoom,
          left: 0,
          top: 0,
          width: 8,
          height: 8,
          levelFt: level,
          colors: MapColors.dark,
        ),
        were: made(3, 147),
        keepBands: true,
      );
      return {for (var y = 0; y < 8; y++) color(painted.pixels[y * 8 + 7])};
    }

    final bands = made(3, 147);
    expect(bands.quartersOf(32), greaterThan(0));
    expect(colorsAt(-3), hasLength(2));
    expect(colorsAt(-4), {shadeAt(32, bands)});
  });

  group('the shades', () {
    double contrast(Color light, Color dark) =>
        (light.computeLuminance() + 0.05) / (dark.computeLuminance() + 0.05);

    /// As the screen can show them.
    List<Color> shadesFor(
      int from,
      int to,
      int shallowest,
      int lowest, [
      int deepest = 147,
    ]) => [
      for (final shade in MapColors.shadesOf(
        DepthBands.covering(
          near: (from: from, to: to),
          view: (from: shallowest, to: lowest),
          deepest: deepest,
        ),
      ))
        Color(shade.toARGB32()),
    ];

    test('are each darker than the one before by a clear step', () {
      final counts = <int>{};
      for (var deepest = 0; deepest <= 147; deepest += 3) {
        for (var from = 0; from <= deepest; from += 3) {
          for (var to = from; to <= deepest; to += 2) {
            for (final (shallowest, lowest) in [
              (from, to),
              (0, to),
              (0, deepest),
            ]) {
              final shades = shadesFor(from, to, shallowest, lowest, deepest);
              counts.add(shades.length);
              for (var i = 1; i < shades.length; i++) {
                expect(
                  contrast(shades[i - 1], shades[i]),
                  // Rounding to 8 bits costs up to 0.0064 of the 1.245 aimed for.
                  greaterThanOrEqualTo(1.238),
                  reason:
                      '$i for $from to $to in $shallowest to $lowest of '
                      '$deepest',
                );
              }
            }
          }
        }
      }
      expect(counts, {for (var count = 1; count <= 12; count++) count});
    });

    test('are the same under 10 ft for any view, and end at the darkest', () {
      final shades = shadesFor(57, 58, 3, 61);
      expect(shades.first, MapColors.shallowest);
      expect(shades.last, MapColors.deepest);
      expect(shadesFor(0, 147, 0, 147).take(3), shades.take(3));
      expect(shadesFor(2, 8, 0, 9).take(2), shades.take(2));
    });

    test('are farther apart for the fine bands', () {
      final shades = shadesFor(57, 58, 3, 61);
      // 56 to 59 ft, a foot each.
      for (final i in [7, 8, 9]) {
        expect(contrast(shades[i - 1], shades[i]), greaterThan(1.35));
      }
    });
  });

  test('the bands stay when there is no water in view', () {
    final floor = lakeOf([
      [null, null],
    ]).floor;
    final were = made(3, 20);
    final painted = paintCells(floor, null, (
      zoom: 0,
      left: 0,
      top: 0,
      width: 2,
      height: 1,
      levelFt: level,
      colors: MapColors.dark,
    ), were: were);
    expect(painted.bands, were);
  });

  test('the bands end at the deepest water when there is none in view', () {
    final floor = lakeOf([
      [value(110), value(60), for (var col = 0; col < 20; col++) null],
    ]).floor;
    PaintedCells paintAt(int left, double levelFt, [DepthBands? were]) =>
        paintCells(floor, null, (
          zoom: 0,
          left: left,
          top: 0,
          width: 6,
          height: 1,
          levelFt: levelFt,
          colors: MapColors.dark,
        ), were: were);
    final afloat = paintAt(0, level).bands!;
    expect(afloat.deepest, 110);
    final ashore = paintAt(12, level, afloat).bands!;
    expect(ashore, afloat);
    expect(paintAt(12, level - 32, ashore).bands!.deepest, 78);
  });

  test('there are no bands once all of the lake is dry', () {
    PaintedCells paintAt(double levelFt, [DepthBands? were]) => paintCells(
      lakeOf([
        [value(110), value(60), null],
      ]).floor,
      null,
      (
        zoom: 0,
        left: 0,
        top: 0,
        width: 3,
        height: 1,
        levelFt: levelFt,
        colors: MapColors.dark,
      ),
      were: were,
    );
    final wet = paintAt(level).bands;
    expect(wet, isNotNull);
    // At the lowest floor, as below it.
    expect(paintAt(level - 110, wet).bands, isNull);
    expect(paintAt(level - 111, wet).bands, isNull);
    expect(paintAt(level - 109.9, wet).bands!.deepest, 0);
  });

  test('a hump is still there with the whole lake in view', () {
    final floor = lakeOf([
      for (var row = 0; row < 64; row++)
        [
          for (var col = 0; col < 64; col++)
            row == 40 && col == 50 ? value(1) : value(30),
        ],
    ]).floor;
    final painted = paintCells(floor, LakeOverview.of(floor), (
      zoom: -5,
      left: 0,
      top: 0,
      width: 2,
      height: 2,
      levelFt: level,
      colors: MapColors.dark,
    ));
    // The other three are deep. This one is hatched, or the lightest.
    expect(
      color(painted.pixels[3]),
      anyOf(MapColors.hatch, MapColors.shallowest),
    );
    expect(color(painted.pixels[0]), shadeAt(30, painted.bands!));
  });

  group('bands for the depths near the middle', () {
    /// 200 by 100 cells, 1 px each: a bank from dry at the west edge down to 40
    /// ft at column 40, then a flat floor of 57 ft with a low hump east of its
    /// middle.
    PaintedCells paintBank({DepthBands? were, bool keepBands = false}) {
      final row = [
        for (var col = 0; col < 200; col++)
          value(
            col < 40
                ? col.toDouble()
                : col >= 130 && col < 160
                ? 56
                : 57,
          ),
      ];
      return paintCells(
        lakeOf([for (var i = 0; i < 100; i++) row]).floor,
        null,
        (
          zoom: 0,
          left: 0,
          top: 0,
          width: 200,
          height: 100,
          levelFt: level,
          colors: MapColors.dark,
        ),
        were: were,
        keepBands: keepBands,
      );
    }

    List<Color> middleRow(PaintedCells painted) => [
      for (var x = 0; x < 200; x++) color(painted.pixels[50 * 200 + x]),
    ];

    test(
      'are fine there, and coarse for the bank past a fifth of the width',
      () {
        final painted = paintBank();
        final bands = painted.bands!;
        expect('$bands', '0, 6, 10, 20, 30, 40, 50, 55, 56 to 57 ft');
        final row = middleRow(painted);
        for (final (col, depth) in [(8, 8), (29, 29), (100, 57), (145, 56)]) {
          expect(row[col], shadeAt(depth, bands), reason: '$col');
        }
      },
    );

    test('are for the floor beside a steep bank, and not for the bank', () {
      // From dry at the west edge to 56 ft in 7 columns.
      final row = [
        for (var col = 0; col < 200; col++)
          value(col < 75 ? 0 : min((col - 75) * 8, col < 108 ? 56 : 58) + 0.5),
      ];
      final painted = paintCells(
        lakeOf([for (var i = 0; i < 100; i++) row]).floor,
        null,
        (
          zoom: 0,
          left: 0,
          top: 0,
          width: 200,
          height: 100,
          levelFt: level,
          colors: MapColors.dark,
        ),
      );
      final bands = painted.bands!;
      expect(bands.near, (from: 56, to: 58));
      expect(shadeAt(56, bands), isNot(shadeAt(58, bands)));
      // The bank still has the bands of any other depths in view.
      expect(bands.starts, containsAllInOrder([0, 6, 10, 20, 30, 40]));
    });

    group('with a bank near the middle', () {
      /// 200 by 100 cells, 1 px each, of which columns 68 to 132 are near the
      /// middle: a slope down to a flat floor at 56 ft, below a narrow ledge
      /// that is [span] feet above the floor.
      DepthBands paintSpan(int span, [DepthBands? were]) {
        final row = [
          for (var col = 0; col < 200; col++)
            value(
              col < 72 ? 56.5 - span : max(56.5 - span, min(56.5, col / 2)),
            ),
        ];
        return paintCells(
          lakeOf([for (var i = 0; i < 100; i++) row]).floor,
          null,
          (
            zoom: 0,
            left: 0,
            top: 0,
            width: 200,
            height: 100,
            levelFt: level,
            colors: MapColors.dark,
          ),
          were: were,
        ).bands!;
      }

      test('do not flip where its height is about the limit', () {
        final wide = paintSpan(40);
        expect(wide.near, (from: 16, to: 56));
        final settled = paintSpan(41, wide);
        expect(settled.near.from, greaterThan(30));
        var bands = settled;
        for (final span in [40, 41, 38, 42, 34, 41, 40]) {
          bands = paintSpan(span, bands);
          expect(bands.starts, settled.starts, reason: '$span');
        }
      });

      test('are for all of it again once it is well below the limit', () {
        final bands = paintSpan(30, paintSpan(41));
        expect(bands.near, (from: 26, to: 56));
      });

      test('are for all of it until it is over the limit', () {
        final flat = paintSpan(0);
        for (final span in [31, 35, 40]) {
          expect(paintSpan(span, flat).near, (from: 56 - span, to: 56));
        }
      });
    });

    test('stay as they were when told to, as under a finger', () {
      final were = made(10, 20);
      expect(paintBank(were: were, keepBands: true).bands, were);
      expect(paintBank(were: were).bands, isNot(were));
    });

    test('stay as they were with no water near the middle', () {
      final floor = lakeOf([
        [for (var col = 0; col < 200; col++) col < 20 ? value(30) : null],
      ]).floor;
      final frame = (
        zoom: 0,
        left: 0,
        top: 0,
        width: 200,
        height: 1,
        levelFt: level,
        colors: MapColors.dark,
      );
      final were = made(3, 20);
      expect(paintCells(floor, null, frame, were: were).bands!.near, were.near);
      // For want of anything better.
      expect(paintCells(floor, null, frame).bands!.near, (from: 30, to: 30));
    });
  });
}

/// The middle of the first cell with this value.
GridPoint _cellOf(FloorGrid floor, int value) {
  final at = floor.values.indexOf(value);
  final run = floor.runValues.lastIndexWhere((start) => start <= at);
  final row = floor.rowRuns.lastIndexWhere((first) => first <= run);
  return (
    row: row + 0.5,
    col: floor.runCols[run] + at - floor.runValues[run] + 0.5,
  );
}
