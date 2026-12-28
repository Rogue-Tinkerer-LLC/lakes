import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'height.dart';

/// Everything known about one lake, from its bundled `lake.json` and grid.
class Lake {
  const Lake({
    required this.publisher,
    required this.surveyYear,
    required this.license,
    required this.minLevelFt,
    required this.maxLevelFt,
    required this.heights,
    required this.floor,
  });

  static const supportedFormat = 2;

  /// Decodes the contents of `lake.json` and the grid file it names.
  factory Lake.decode(String json, List<int> gzippedGrid) {
    final lake = jsonDecode(json) as Map<String, Object?>;
    if (lake['format'] != supportedFormat) {
      throw FormatException('Unsupported lake format: ${lake['format']}');
    }
    final source = lake['source'] as Map<String, Object?>;
    final level = lake['level_ft'] as Map<String, Object?>;
    return Lake(
      publisher: source['publisher'] as String,
      surveyYear: source['survey_year'] as int,
      license: source['license'] as String,
      minLevelFt: (level['min'] as num).toDouble(),
      maxLevelFt: (level['max'] as num).toDouble(),
      heights: HeightConversion.fromJson(lake),
      floor: FloorGrid.decode(
        lake['grid'] as Map<String, Object?>,
        gzippedGrid,
      ),
    );
  }

  /// The grid file `lake.json` names, relative to its own folder.
  static String gridFile(String json) {
    final lake = jsonDecode(json) as Map<String, Object?>;
    return (lake['grid'] as Map<String, Object?>)['file'] as String;
  }

  final String publisher;
  final int surveyYear;
  final String license;
  final double minLevelFt;
  final double maxLevelFt;
  final HeightConversion heights;
  final FloorGrid floor;
}

typedef FloorRange = ({double min, double max});

/// Surveyed lake floor elevations on a regular latitude and longitude grid.
///
/// Most of the grid is dry land with no data, so each row holds only its runs
/// of surveyed cells. `tools/grid/README.md` describes the layout.
class FloorGrid {
  const FloorGrid({
    required this.rows,
    required this.north,
    required this.west,
    required this.dlat,
    required this.dlon,
    required this.baseFt,
    required this.stepFt,
    required this.rowRuns,
    required this.runCols,
    required this.runValues,
    required this.values,
  });

  factory FloorGrid.decode(Map<String, Object?> grid, List<int> gzipped) {
    double number(String key) => (grid[key] as num).toDouble();
    final rows = grid['rows'] as int;
    // Every table is a view of these bytes, so nothing is copied. They are
    // little-endian, as is every phone Flutter runs on.
    final bytes = gzip.decode(gzipped) as Uint8List;
    final colsAt = (rows + 1) * 4;
    final rowRuns = Uint32List.sublistView(bytes, 0, colsAt);
    final runs = rowRuns[rows];
    final runValuesAt = colsAt + runs * 4;
    final valuesAt = runValuesAt + (runs + 1) * 4;
    final runValues = Uint32List.sublistView(bytes, runValuesAt, valuesAt);
    final values = Uint16List.sublistView(bytes, valuesAt);
    if (values.length != runValues[runs]) {
      throw FormatException(
        'Grid holds ${values.length} values, expected ${runValues[runs]}',
      );
    }
    return FloorGrid(
      rows: rows,
      north: number('north'),
      west: number('west'),
      dlat: number('dlat'),
      dlon: number('dlon'),
      baseFt: number('base_ft'),
      stepFt: number('step_ft'),
      rowRuns: rowRuns,
      runCols: Uint32List.sublistView(bytes, colsAt, runValuesAt),
      runValues: runValues,
      values: values,
    );
  }

  static const _metresPerDegree = 111320.0;

  final int rows;

  /// The center of the northwest cell.
  final double north;
  final double west;

  final double dlat;
  final double dlon;
  final double baseFt;
  final double stepFt;

  /// The first run of each row, then the number of runs.
  final Uint32List rowRuns;

  /// The first column of each run.
  final Uint32List runCols;

  /// Where each run starts in [values], then the number of values.
  final Uint32List runValues;

  final Uint16List values;

  /// The elevation of the nearest cell in feet, or null where the survey has no
  /// reading.
  double? floorFt(double lat, double lon) {
    final row = ((north - lat) / dlat + 0.5).floor();
    final col = ((lon - west) / dlon + 0.5).floor();
    if (row < 0 || row >= rows) return null;
    for (var run = rowRuns[row]; run < rowRuns[row + 1]; run++) {
      final i = runValues[run] + col - runCols[run];
      if (i >= runValues[run] && i < runValues[run + 1]) {
        return baseFt + values[i] * stepFt;
      }
    }
    return null;
  }

  /// The lowest and highest floor within [radiusM] of a point, counting the
  /// point itself, or null where the point has no reading.
  FloorRange? floorRangeFt(double lat, double lon, double radiusM) {
    final here = floorFt(lat, lon);
    if (here == null) return null;
    var low = here;
    var high = here;
    final rowM = dlat * _metresPerDegree;
    final colM = dlon * _metresPerDegree * cos(lat * pi / 180);
    final row = (north - lat) / dlat;
    final col = (lon - west) / dlon;
    final rowReach = radiusM / rowM;
    final colReach = radiusM / colM;
    final lastRow = min((row + rowReach).floor(), rows - 1);
    final firstCol = (col - colReach).ceil();
    final lastCol = (col + colReach).floor();
    for (var r = max((row - rowReach).ceil(), 0); r <= lastRow; r++) {
      final y = (r - row) * rowM;
      for (var run = rowRuns[r]; run < rowRuns[r + 1]; run++) {
        final start = runCols[run];
        final end = start + runValues[run + 1] - runValues[run];
        for (var c = max(firstCol, start); c <= lastCol && c < end; c++) {
          final x = (c - col) * colM;
          if (x * x + y * y > radiusM * radiusM) continue;
          final floor = baseFt + values[runValues[run] + c - start] * stepFt;
          low = min(low, floor);
          high = max(high, floor);
        }
      }
    }
    return (min: low, max: high);
  }
}
