import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/level.dart';
import 'package:sonar/map_bands.dart';
import 'package:sonar/map_colors.dart';
import 'package:sonar/map_floor.dart';
import 'package:sonar/map_image.dart';

import 'fixtures.dart';

void main() {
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
  Color band(int band, int count) =>
      Color(MapColors.band(band, count).toARGB32());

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
      expect(painted.cell(2).toSet(), {band(0, 6), MapColors.hatch});
      expect(painted.cell(3).toSet(), {colors.ground, colors.shore});
      expect(painted.cell(4).toSet(), {colors.ground});
      expect(painted.cell(5).toSet(), {colors.ground});
    });
  }

  test('a band edge is rounded down, as the depth is', () {
    final painted = paint([value(9.9), value(10), value(58), value(4)]);
    expect('${painted.bands}', '0 to 60 ft by 10');
    expect(painted.cell(0).toSet(), {band(0, 6)});
    expect(painted.cell(1).toSet(), {band(1, 6)});
    expect(painted.cell(2).toSet(), {band(5, 6)});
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
      expect(colors, {
        band(bands.bandOf(depth.feet), bands.count),
        if (depth.feet < 3) MapColors.hatch,
      }, reason: '$value');
    }
  });

  test('each shade is darker than the one before by a clear step', () {
    for (
      var count = BandStyle.wide.least;
      count <= BandStyle.wide.most;
      count++
    ) {
      for (var i = 1; i < count; i++) {
        final [light, dark] = [
          for (final i in [i - 1, i]) band(i, count).computeLuminance() + 0.05,
        ];
        expect(light / dark, greaterThan(1.2));
      }
    }
  });

  test('the bands stay when there is no water in view', () {
    final floor = lakeOf([
      [null, null],
    ]).floor;
    final were = DepthBands.covering(3, 20);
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
    expect(painted.bands!.fromFt, 0);
    // The other three are deep. This one is hatched, or the lightest.
    expect(
      color(painted.pixels[3]),
      anyOf(MapColors.hatch, band(0, painted.bands!.count)),
    );
    expect(
      color(painted.pixels[0]),
      band(painted.bands!.bandOf(30), painted.bands!.count),
    );
  });

  group('fine bands', () {
    // Two levels, 8 px to a cell: 52 ft, then 57 ft, and 1 ft to widen them.
    ({List<Color> row, DepthBands bands}) paintTwoLevels(BandStyle style) {
      final row = [value(52), value(52), value(57), value(57), value(1)];
      final painted = paintCells(lakeOf([row, row, row]).floor, null, (
        zoom: 3,
        left: 0,
        top: 8,
        width: 40,
        height: 8,
        levelFt: level,
        colors: MapColors.dark,
      ), style: style);
      return (
        row: [for (var x = 0; x < 32; x++) color(painted.pixels[4 * 40 + x])],
        bands: painted.bands!,
      );
    }

    test('have a line of one pixel where two meet, and none inside', () {
      final (:row, :bands) = paintTwoLevels(BandStyle.fine);
      expect('$bands', '0 to 60 ft by 5');
      final line = Color(MapColors.edge(11, 12).toARGB32());
      expect(row.sublist(0, 16).toSet(), {band(10, 12)});
      expect(row[16], line);
      expect(row.sublist(17, 31).toSet(), {band(11, 12)});
    });

    test('are the only ones with a line', () {
      final (:row, :bands) = paintTwoLevels(BandStyle.wide);
      expect('$bands', '0 to 60 ft by 10');
      expect(row.toSet(), {band(5, 6)});
    });

    test('have lines that stand out from both sides', () {
      double contrast(Color a, Color b) {
        final (x, y) = (
          a.computeLuminance() + 0.05,
          b.computeLuminance() + 0.05,
        );
        return x > y ? x / y : y / x;
      }

      for (var count = 10; count <= 16; count++) {
        for (var i = 1; i < count; i++) {
          final line = MapColors.edge(i, count);
          expect(contrast(line, band(i - 1, count)), greaterThan(2.9));
          expect(contrast(line, band(i, count)), greaterThan(2.9));
          expect(
            contrast(band(i - 1, count), band(i, count)),
            greaterThan(1.13),
          );
        }
      }
    });
  });
}
