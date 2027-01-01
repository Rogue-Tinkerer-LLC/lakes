import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'level.dart';

/// What a bundled `lake.json` says of a lake. It is small, so that of every lake
/// can be in memory, where the grids could not.
class LakeInfo {
  factory LakeInfo.decode(String json) => LakeInfo._(_read(json));

  LakeInfo._(Map<String, Object?> lake)
    : this._parts(
        lake,
        source: lake['source'] as Map<String, Object?>,
        grid: lake['grid'] as Map<String, Object?>,
        level: lake['level_ft'] as Map<String, Object?>,
        gauge: lake['gauge'] as Map<String, Object?>,
      );

  LakeInfo._parts(
    Map<String, Object?> lake, {
    required Map<String, Object?> source,
    required Map<String, Object?> grid,
    required Map<String, Object?> level,
    required Map<String, Object?> gauge,
  }) : id = lake['id'] as String,
       name = lake['name'] as String,
       publisher = source['publisher'] as String,
       surveyTitle = source['title'] as String,
       surveyYear = source['survey_year'] as int,
       license = source['license'] as String,
       sourceUrl = source['url'] as String,
       minLevelFt = (level['min'] as num).toDouble(),
       maxLevelFt = (level['max'] as num).toDouble(),
       maxLevelAge = Duration(hours: lake['level_max_age_hours'] as int),
       fastFallFt = (lake['fast_fall_ft'] as num?)?.toDouble(),
       gaugeSources = [
         for (final source in gauge['sources'] as List<Object?>)
           GaugeSource.decode(source as Map<String, Object?>),
       ],
       gaugeZeroFt = _zeroFt(gauge, level),
       declinationDeg = (lake['magnetic_declination_deg'] as num).toDouble(),
       highestFloorFt = (grid['highest_floor_ft'] as num).toDouble(),
       surveyCellFt = (grid['survey_cell_ft'] as num?)?.toDouble(),
       longestEdgeFt = (grid['longest_edge_ft'] as num?)?.toDouble(),
       area = GridArea.decode(grid);

  static const supportedFormat = 3;

  static Map<String, Object?> _read(String json) {
    final lake = jsonDecode(json) as Map<String, Object?>;
    if (lake['format'] != supportedFormat) {
      throw FormatException('Unsupported lake format: ${lake['format']}');
    }
    return lake;
  }

  /// The zero of the first source that has one.
  static double? _zeroFt(
    Map<String, Object?> gauge,
    Map<String, Object?> level,
  ) {
    for (final source in gauge['sources'] as List<Object?>) {
      if ((source as Map<String, Object?>)['zero_ft'] case final num zero) {
        final apart = scalesApart(
          zero.toDouble(),
          (level['min'] as num).toDouble(),
          (level['max'] as num).toDouble(),
        );
        assert(apart, 'A level could be on either scale with a zero of $zero');
        return apart ? zero.toDouble() : null;
      }
    }
    return null;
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

  /// How far the water can fall in [maxLevelAge], where that is fast enough to
  /// make depths read too deep. Null where it is not.
  final double? fastFallFt;

  /// Where our server looks up the level, first choice first. For the credits.
  final List<GaugeSource> gaugeSources;

  /// The elevation of the gauge's own zero, where its page gives the height
  /// above that. Null where it gives elevations.
  final double? gaugeZeroFt;

  /// How far magnetic north is east of true north.
  final double declinationDeg;

  /// Ground above this is not in the grid.
  final double highestFloorFt;

  /// The size of the survey's own cells, where the grid merges them into larger
  /// ones. Null where the grid has the survey's own.
  final double? surveyCellFt;

  /// The longest gap between soundings that the floor was made across. Null
  /// where the survey is a surface.
  final double? longestEdgeFt;

  /// Where the lake is.
  final GridArea area;
}

/// Whether no number can be both an elevation from [minFt] to [maxFt] and such
/// a level above a gauge's zero at [zeroFt].
bool scalesApart(double zeroFt, double minFt, double maxFt) =>
    zeroFt.abs() > maxFt - minFt;

/// Everything known about one lake, from its bundled `lake.json` and grid.
class Lake extends LakeInfo {
  /// Decodes the contents of `lake.json` and the grid file it names.
  factory Lake.decode(String json, List<int> gzippedGrid) =>
      Lake._(LakeInfo._read(json), gzippedGrid);

  Lake._(super.lake, List<int> gzippedGrid)
    : floor = FloorGrid.decode(
        lake['grid'] as Map<String, Object?>,
        gzippedGrid,
      ),
      super._();

  /// The grid file `lake.json` names, relative to its own folder.
  static String gridFile(String json) {
    final lake = jsonDecode(json) as Map<String, Object?>;
    return (lake['grid'] as Map<String, Object?>)['file'] as String;
  }

  final FloorGrid floor;
}

/// One service's record of a lake's level.
sealed class GaugeSource {
  const GaugeSource(this.station);

  factory GaugeSource.decode(Map<String, Object?> source) {
    final station = source['station'] as String;
    return switch (source['kind']) {
      'usgs' => UsgsGauge(station),
      'state' => StateGauge(station, fromUsgs: source['from_usgs'] as String?),
      'usace' => UsaceGauge(station, source['office'] as String),
      final kind => throw FormatException('Unknown kind of gauge: $kind'),
    };
  }

  final String station;
}

/// From the U.S. Geological Survey.
class UsgsGauge extends GaugeSource {
  const UsgsGauge(super.station);
}

/// From the State of Colorado.
class StateGauge extends GaugeSource {
  const StateGauge(super.station, {this.fromUsgs});

  /// The U.S. Geological Survey's gauge whose readings the state passes on, or
  /// null when the gauge is not theirs.
  final String? fromUsgs;
}

/// From the U.S. Army Corps of Engineers.
class UsaceGauge extends GaugeSource {
  const UsaceGauge(super.station, this.office);

  /// The code of their office that keeps the readings.
  final String office;

  /// The lake, which the name of the readings starts with.
  String get location => station.split('.').first;
}

/// Rows south and columns east of a grid's northwest corner.
typedef GridPoint = ({double row, double col});

typedef FloorRange = ({double min, double max});

/// Where a grid of the survey's own square cells lies.
class GridArea {
  GridArea.decode(Map<String, Object?> grid)
    : this._(grid, grid['from_wgs84'] as Map<String, Object?>);

  GridArea._(Map<String, Object?> grid, Map<String, Object?> fit)
    : rows = grid['rows'] as int,
      cols = grid['cols'] as int,
      westFt = (grid['west_ft'] as num).toDouble(),
      northFt = (grid['north_ft'] as num).toDouble(),
      cellFt = (grid['cell_ft'] as num).toDouble(),
      lon0 = (fit['lon0'] as num).toDouble(),
      lat0 = (fit['lat0'] as num).toDouble(),
      eastingFt = _coefficients(fit['easting_ft']),
      northingFt = _coefficients(fit['northing_ft']);

  static List<double> _coefficients(Object? numbers) => [
    for (final number in (numbers as List<Object?>).cast<num>())
      number.toDouble(),
  ];

  final int rows;
  final int cols;

  /// The northwest corner of the grid, in the survey's own coordinates.
  final double westFt;
  final double northFt;

  final double cellFt;

  /// The polynomial behind [toGridFt], and the point it is centered on.
  final double lon0;
  final double lat0;
  final List<double> eastingFt;
  final List<double> northingFt;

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
}

/// Surveyed lake floor elevations, in the survey's own square cells.
///
/// Most of the grid is dry land with no data, so each row holds only its runs
/// of surveyed cells. `tools/grid/README.md` describes the layout.
class FloorGrid extends GridArea {
  FloorGrid._(
    super.grid, {
    required this.rowRuns,
    required this.runCols,
    required this.runValues,
    required this.values,
  }) : baseFt = (grid['base_ft'] as num).toDouble(),
       stepFt = (grid['step_ft'] as num).toDouble(),
       super.decode();

  factory FloorGrid.decode(Map<String, Object?> grid, List<int> gzipped) {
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
    return FloorGrid._(
      grid,
      rowRuns: rowRuns,
      runCols: Uint32List.sublistView(bytes, colsAt, runValuesAt),
      runValues: runValues,
      values: values,
    );
  }

  final double baseFt;
  final double stepFt;

  /// The first run of each row, then the number of runs.
  final Uint32List rowRuns;

  /// The first column of each run.
  final Uint32List runCols;

  /// Where each run starts in [values], then the number of values.
  final Uint32List runValues;

  final Uint16List values;

  /// The elevation that one of the [values] stands for.
  double elevationFt(int value) => baseFt + value * stepFt;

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
