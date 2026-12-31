import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'level.dart';

/// Everything known about one lake, from its bundled `lake.json` and grid.
class Lake {
  const Lake({
    required this.id,
    required this.name,
    required this.publisher,
    required this.surveyTitle,
    required this.surveyYear,
    required this.license,
    required this.sourceUrl,
    required this.minLevelFt,
    required this.maxLevelFt,
    required this.maxLevelAge,
    required this.gaugeSources,
    required this.minReadings,
    required this.maxJumpFt,
    required this.declinationDeg,
    required this.floor,
  });

  static const supportedFormat = 3;

  /// Decodes the contents of `lake.json` and the grid file it names.
  factory Lake.decode(String json, List<int> gzippedGrid) {
    final lake = jsonDecode(json) as Map<String, Object?>;
    if (lake['format'] != supportedFormat) {
      throw FormatException('Unsupported lake format: ${lake['format']}');
    }
    final source = lake['source'] as Map<String, Object?>;
    final level = lake['level_ft'] as Map<String, Object?>;
    final gauge = lake['gauge'] as Map<String, Object?>;
    return Lake(
      id: lake['id'] as String,
      name: lake['name'] as String,
      publisher: source['publisher'] as String,
      surveyTitle: source['title'] as String,
      surveyYear: source['survey_year'] as int,
      license: source['license'] as String,
      sourceUrl: source['url'] as String,
      minLevelFt: (level['min'] as num).toDouble(),
      maxLevelFt: (level['max'] as num).toDouble(),
      maxLevelAge: Duration(hours: lake['level_max_age_hours'] as int),
      gaugeSources: [
        for (final source in gauge['sources'] as List<Object?>)
          GaugeSource.decode(source as Map<String, Object?>),
      ],
      minReadings: gauge['min_readings'] as int,
      maxJumpFt: (gauge['max_jump_ft'] as num).toDouble(),
      declinationDeg: (lake['magnetic_declination_deg'] as num).toDouble(),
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

  /// The name of the lake's folder. Saved levels are filed under it, so it
  /// cannot change.
  final String id;
  final String name;

  final String publisher;
  final String surveyTitle;
  final int surveyYear;

  /// The publisher's license, or that none is stated.
  final String license;

  /// The publisher's page for the survey.
  final String sourceUrl;
  final double minLevelFt;
  final double maxLevelFt;

  /// How long a level is good for, however it was set.
  final Duration maxLevelAge;

  /// Where to look up the level, first choice first.
  final List<GaugeSource> gaugeSources;

  /// The fewest readings in the lookup's history to take a level from. Two
  /// days' worth, so that a day of fault is not most of them in a gappy feed.
  final int minReadings;

  /// The most the lake moves in the lookup's history.
  final double maxJumpFt;

  /// How far magnetic north is east of true north.
  final double declinationDeg;
  final FloorGrid floor;
}

/// One service's record of a lake's level.
sealed class GaugeSource {
  const GaugeSource(this.station);

  factory GaugeSource.decode(Map<String, Object?> source) {
    final station = source['station'] as String;
    return switch (source['kind']) {
      'usgs' => UsgsGauge(station, source['parameter'] as String),
      'state' => StateGauge(station),
      final kind => throw FormatException('Unknown kind of gauge: $kind'),
    };
  }

  final String station;
}

/// From the U.S. Geological Survey.
class UsgsGauge extends GaugeSource {
  const UsgsGauge(super.station, this.parameter);

  /// The code for the lake's elevation in the survey's own datum.
  final String parameter;
}

/// From the State of Colorado.
class StateGauge extends GaugeSource {
  const StateGauge(super.station);
}

/// Rows south and columns east of a grid's northwest corner.
typedef GridPoint = ({double row, double col});

typedef FloorRange = ({double min, double max});

/// Surveyed lake floor elevations, in the survey's own square cells.
///
/// Most of the grid is dry land with no data, so each row holds only its runs
/// of surveyed cells. `tools/grid/README.md` describes the layout.
class FloorGrid {
  const FloorGrid({
    required this.rows,
    required this.cols,
    required this.westFt,
    required this.northFt,
    required this.cellFt,
    required this.baseFt,
    required this.stepFt,
    required this.lon0,
    required this.lat0,
    required this.eastingFt,
    required this.northingFt,
    required this.rowRuns,
    required this.runCols,
    required this.runValues,
    required this.values,
  });

  factory FloorGrid.decode(Map<String, Object?> grid, List<int> gzipped) {
    double number(String key) => (grid[key] as num).toDouble();
    final fit = grid['from_wgs84'] as Map<String, Object?>;
    List<double> coefficients(String key) => [
      for (final number in (fit[key] as List<Object?>).cast<num>())
        number.toDouble(),
    ];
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
      cols: grid['cols'] as int,
      westFt: number('west_ft'),
      northFt: number('north_ft'),
      cellFt: number('cell_ft'),
      baseFt: number('base_ft'),
      stepFt: number('step_ft'),
      lon0: (fit['lon0'] as num).toDouble(),
      lat0: (fit['lat0'] as num).toDouble(),
      eastingFt: coefficients('easting_ft'),
      northingFt: coefficients('northing_ft'),
      rowRuns: rowRuns,
      runCols: Uint32List.sublistView(bytes, colsAt, runValuesAt),
      runValues: runValues,
      values: values,
    );
  }

  final int rows;
  final int cols;

  /// The northwest corner of the grid, in the survey's own coordinates.
  final double westFt;
  final double northFt;

  final double cellFt;
  final double baseFt;
  final double stepFt;

  /// The polynomial behind [toGridFt], and the point it is centered on.
  final double lon0;
  final double lat0;
  final List<double> eastingFt;
  final List<double> northingFt;

  /// The first run of each row, then the number of runs.
  final Uint32List rowRuns;

  /// The first column of each run.
  final Uint32List runCols;

  /// Where each run starts in [values], then the number of values.
  final Uint32List runValues;

  final Uint16List values;

  /// The elevation that one of the [values] stands for.
  double elevationFt(int value) => baseFt + value * stepFt;

  /// WGS84 degrees to the survey's own easting and northing.
  ({double easting, double northing}) toGridFt(double lat, double lon) {
    final x = lon - lon0;
    final y = lat - lat0;
    double evaluate(List<double> c) =>
        c[0] + c[1] * x + c[2] * y + c[3] * x * x + c[4] * x * y + c[5] * y * y;
    return (easting: evaluate(eastingFt), northing: evaluate(northingFt));
  }

  /// Rows south and columns east of the northwest corner. Whole numbers are
  /// cell edges.
  GridPoint position(double lat, double lon) {
    final (:easting, :northing) = toGridFt(lat, lon);
    return (
      row: (northFt - northing) / cellFt,
      col: (easting - westFt) / cellFt,
    );
  }

  /// The elevation of the cell the point is in, in feet, or null where the
  /// survey has no reading.
  double? floorFt(double lat, double lon) {
    final point = position(lat, lon);
    final row = point.row.floor();
    final col = point.col.floor();
    if (row < 0 || row >= rows) return null;
    for (var run = rowRuns[row]; run < rowRuns[row + 1]; run++) {
      final i = runValues[run] + col - runCols[run];
      if (i >= runValues[run] && i < runValues[run + 1]) {
        return elevationFt(values[i]);
      }
    }
    return null;
  }

  /// The lowest and highest floor among cells centered within [radiusM] of a
  /// point, counting the cell it is in, or null where the point has no reading.
  FloorRange? floorRangeFt(double lat, double lon, double radiusM) {
    final here = floorFt(lat, lon);
    if (here == null) return null;
    var low = here;
    var high = here;
    final (:row, :col) = position(lat, lon);
    final reach = radiusM * feetPerMetre / cellFt;
    final lastRow = min((row + reach).floor(), rows - 1);
    final firstCol = (col - reach).floor();
    final lastCol = (col + reach).floor();
    for (var r = max((row - reach).floor(), 0); r <= lastRow; r++) {
      final y = r + 0.5 - row;
      for (var run = rowRuns[r]; run < rowRuns[r + 1]; run++) {
        final start = runCols[run];
        final end = start + runValues[run + 1] - runValues[run];
        for (var c = max(firstCol, start); c <= lastCol && c < end; c++) {
          final x = c + 0.5 - col;
          if (x * x + y * y > reach * reach) continue;
          final floor = elevationFt(values[runValues[run] + c - start]);
          low = min(low, floor);
          high = max(high, floor);
        }
      }
    }
    return (min: low, max: high);
  }
}
