import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:sonar/lake.dart';
import 'package:sonar/level.dart';

/// The font on a phone, in place of the far wider one of the tests.
Future<void> loadRoboto() async {
  final fonts =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/'
      'material_fonts';
  final roboto = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('$fonts/Roboto-$weight.ttf').readAsBytesSync();
    roboto.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await roboto.load();
}

const north = 38.27;
const west = -104.78;
const dlat = 0.000045;
const dlon = 0.000057;
const cellFt = 5 * feetPerMetre;

String lakeJson({int rows = 1, int cols = 1, int format = 3}) => jsonEncode({
  'format': format,
  'source': {
    'publisher': 'Bureau of Reclamation',
    'survey_year': 2023,
    'license': 'CC0-1.0',
    'url': 'https://example.com/survey',
  },
  'grid': {
    'file': 'floor.gz',
    'rows': rows,
    'cols': cols,
    // The first cell is centered on (north, west).
    'west_ft': -cellFt / 2,
    'north_ft': cellFt / 2,
    'cell_ft': cellFt,
    'base_ft': 4700.0,
    'step_ft': 0.1,
    'from_wgs84': {
      'lon0': west,
      'lat0': north,
      'easting_ft': [0, cellFt / dlon, 0, 0, 0, 0],
      'northing_ft': [0, 0, cellFt / dlat, 0, 0, 0],
    },
  },
  'level_ft': {'min': 4751.7, 'max': 4898.7},
  'magnetic_declination_deg': 7.24,
});

/// The grid file for these raw values, where null is no data.
List<int> gzipGrid(List<List<int?>> rows) {
  final rowRuns = [0];
  final runCols = <int>[];
  final runValues = <int>[];
  final values = <int>[];
  for (final row in rows) {
    for (final (col, value) in row.indexed) {
      if (value == null) continue;
      if (col == 0 || row[col - 1] == null) {
        runCols.add(col);
        runValues.add(values.length);
      }
      values.add(value);
    }
    rowRuns.add(runCols.length);
  }
  runValues.add(values.length);
  final tables = Uint32List.fromList([...rowRuns, ...runCols, ...runValues]);
  return gzip.encode([
    ...tables.buffer.asUint8List(),
    ...Uint16List.fromList(values).buffer.asUint8List(),
  ]);
}

/// A lake whose grid holds these raw values, tenths of a foot above 4700, where
/// null is no data.
Lake lakeOf(List<List<int?>> rows) => Lake.decode(
  lakeJson(rows: rows.length, cols: rows.first.length),
  gzipGrid(rows),
);

/// Latitude of a (possibly fractional) row, and longitude of a column.
double latOf(num row) => north - row * dlat;
double lonOf(num col) => west + col * dlon;

final noon = DateTime.utc(2027, 6, 1, 12);
