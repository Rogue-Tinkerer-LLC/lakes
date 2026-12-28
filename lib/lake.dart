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

  static const supportedFormat = 1;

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
class FloorGrid {
  const FloorGrid({
    required this.rows,
    required this.cols,
    required this.north,
    required this.west,
    required this.dlat,
    required this.dlon,
    required this.baseFt,
    required this.stepFt,
    required this.nodata,
    required this.values,
  });

  factory FloorGrid.decode(Map<String, Object?> grid, List<int> gzipped) {
    double number(String key) => (grid[key] as num).toDouble();
    final rows = grid['rows'] as int;
    final cols = grid['cols'] as int;
    final bytes = Uint8List.fromList(gzip.decode(gzipped));
    if (bytes.length != rows * cols * 2) {
      throw FormatException(
        'Grid holds ${bytes.length} bytes, expected ${rows * cols * 2}',
      );
    }
    return FloorGrid(
      rows: rows,
      cols: cols,
      north: number('north'),
      west: number('west'),
      dlat: number('dlat'),
      dlon: number('dlon'),
      baseFt: number('base_ft'),
      stepFt: number('step_ft'),
      nodata: grid['nodata'] as int,
      // Little-endian in the file, as is every phone Flutter runs on.
      values: bytes.buffer.asUint16List(),
    );
  }

  static const _metresPerDegree = 111320.0;

  final int rows;
  final int cols;

  /// The center of the northwest cell.
  final double north;
  final double west;

  final double dlat;
  final double dlon;
  final double baseFt;
  final double stepFt;
  final int nodata;
  final Uint16List values;

  double? _cell(int row, int col) {
    if (row < 0 || row >= rows || col < 0 || col >= cols) return null;
    final value = values[row * cols + col];
    return value == nodata ? null : baseFt + value * stepFt;
  }

  /// The floor elevation in feet, or null where the survey has no reading.
  double? floorFt(double lat, double lon) {
    final row = (north - lat) / dlat;
    final col = (lon - west) / dlon;
    final r = row.floor();
    final c = col.floor();
    final nw = _cell(r, c);
    final ne = _cell(r, c + 1);
    final sw = _cell(r + 1, c);
    final se = _cell(r + 1, c + 1);
    if (nw != null && ne != null && sw != null && se != null) {
      final y = row - r;
      final x = col - c;
      final top = nw + (ne - nw) * x;
      final bottom = sw + (se - sw) * x;
      return top + (bottom - top) * y;
    }
    return _cell(row.round(), col.round());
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
    for (var r = (row - rowReach).ceil(); r <= row + rowReach; r++) {
      for (var c = (col - colReach).ceil(); c <= col + colReach; c++) {
        final y = (r - row) * rowM;
        final x = (c - col) * colM;
        if (x * x + y * y > radiusM * radiusM) continue;
        final floor = _cell(r, c);
        if (floor == null) continue;
        low = min(low, floor);
        high = max(high, floor);
      }
    }
    return (min: low, max: high);
  }
}
