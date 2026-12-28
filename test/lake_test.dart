import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/lake.dart';

import 'fixtures.dart';

void main() {
  group('Lake.decode', () {
    test('reads the credit and the level range', () {
      final lake = lakeOf([
        [0],
      ]);

      expect(lake.publisher, 'Bureau of Reclamation');
      expect(lake.surveyYear, 2023);
      expect(lake.license, 'CC0-1.0');
      expect(lake.minLevelFt, 4751.7);
      expect(lake.maxLevelFt, 4898.7);
    });

    test('names the grid file', () {
      expect(Lake.gridFile(lakeJson()), 'floor.u16.gz');
    });

    test('rejects a format it does not know', () {
      expect(
        () => Lake.decode(lakeJson(format: 2), const []),
        throwsFormatException,
      );
    });

    test('rejects a grid of the wrong size', () {
      expect(
        () => Lake.decode(
          lakeJson(rows: 2, cols: 2),
          gzipGrid([
            [1, 2, 3],
          ]),
        ),
        throwsFormatException,
      );
    });
  });

  group('FloorGrid.floorFt', () {
    final square = lakeOf([
      [0, 100],
      [200, 300],
    ]).floor;

    test('reads the cell center, row 0 north and column 0 west', () {
      expect(square.floorFt(latOf(0), lonOf(0)), closeTo(4700, 0.001));
      expect(square.floorFt(latOf(0), lonOf(1)), closeTo(4710, 0.001));
      expect(square.floorFt(latOf(1), lonOf(0)), closeTo(4720, 0.001));
      expect(square.floorFt(latOf(1), lonOf(1)), closeTo(4730, 0.001));
    });

    test('interpolates between four valid cells', () {
      expect(square.floorFt(latOf(0.5), lonOf(0.5)), closeTo(4715, 0.001));
      expect(square.floorFt(latOf(0.25), lonOf(0.75)), closeTo(4712.5, 0.001));
    });

    test('takes the nearest cell when a neighbor has no data', () {
      final holed = lakeOf([
        [0, 100],
        [200, nodata],
      ]).floor;

      expect(holed.floorFt(latOf(0.4), lonOf(0.4)), closeTo(4700, 0.001));
      expect(holed.floorFt(latOf(0.4), lonOf(0.6)), closeTo(4710, 0.001));
    });

    test('has no reading when the nearest cell has no data', () {
      final holed = lakeOf([
        [0, 100],
        [200, nodata],
      ]).floor;

      expect(holed.floorFt(latOf(0.9), lonOf(0.9)), isNull);
    });

    test('reaches half a cell past the edge and no further', () {
      expect(square.floorFt(latOf(-0.4), lonOf(0)), closeTo(4700, 0.001));
      expect(square.floorFt(latOf(1.4), lonOf(1.4)), closeTo(4730, 0.001));
      expect(square.floorFt(latOf(-0.6), lonOf(0)), isNull);
      expect(square.floorFt(latOf(1.6), lonOf(0)), isNull);
      expect(square.floorFt(latOf(0), lonOf(-0.6)), isNull);
      expect(square.floorFt(latOf(0), lonOf(1.6)), isNull);
    });
  });

  group('FloorGrid.floorRangeFt', () {
    // Cells are ~5 m on a side.
    final row = lakeOf([
      [100, 200, 300, 400, 500],
    ]).floor;

    test('spans the cells inside the radius', () {
      final range = row.floorRangeFt(latOf(0), lonOf(2), 6)!;

      expect(range.min, closeTo(4720, 0.001));
      expect(range.max, closeTo(4740, 0.001));
    });

    test('is the point itself when no cell center is inside', () {
      final range = row.floorRangeFt(latOf(0), lonOf(1.4), 0.5)!;

      expect(range.min, range.max);
    });

    test('skips cells with no data', () {
      final holed = lakeOf([
        [100, 200, nodata],
      ]).floor;
      final range = holed.floorRangeFt(latOf(0), lonOf(1), 6)!;

      expect(range.min, closeTo(4710, 0.001));
      expect(range.max, closeTo(4720, 0.001));
    });

    test('is null off the grid even when cells are in reach', () {
      expect(row.floorRangeFt(latOf(0), lonOf(-1), 30), isNull);
    });
  });

  test('the bundled grid matches the converter at every check point', () {
    const folder = 'assets/lakes/pueblo';
    final json = File('$folder/lake.json').readAsStringSync();
    final lake = Lake.decode(
      json,
      File('$folder/${Lake.gridFile(json)}').readAsBytesSync(),
    );
    final vectors = jsonDecode(
      File('tools/grid/vectors.json').readAsStringSync(),
    ) as List<Object?>;

    expect(vectors, isNotEmpty);
    for (final vector in vectors.cast<Map<String, Object?>>()) {
      final floor = lake.floor.floorFt(
        (vector['lat'] as num).toDouble(),
        (vector['lon'] as num).toDouble(),
      );
      final expected = vector['floor_ft'] as num?;
      expect(
        floor,
        expected == null ? isNull : closeTo(expected, 0.01),
        reason: '$vector',
      );
    }
  }, skip: _missingAssets());
}

String? _missingAssets() {
  final missing = [
    'assets/lakes/pueblo/lake.json',
    'assets/lakes/pueblo/floor.u16.gz',
    'tools/grid/vectors.json',
  ].where((path) => !File(path).existsSync());
  return missing.isEmpty ? null : 'Not generated yet: ${missing.join(', ')}';
}
