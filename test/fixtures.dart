import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sonar/lake.dart';

const north = 38.27;
const west = -104.78;
const dlat = 0.000045;
const dlon = 0.000057;
const nodata = 65535;

String lakeJson({int rows = 1, int cols = 1, int format = 1}) => jsonEncode({
  'format': format,
  'source': {
    'publisher': 'Bureau of Reclamation',
    'survey_year': 2023,
    'license': 'CC0-1.0',
  },
  'grid': {
    'file': 'floor.u16.gz',
    'rows': rows,
    'cols': cols,
    'north': north,
    'west': west,
    'dlat': dlat,
    'dlon': dlon,
    'base_ft': 4700.0,
    'step_ft': 0.1,
    'nodata': nodata,
  },
  'level_ft': {'min': 4751.7, 'max': 4898.7},
  'ellipsoid_to_datum_ft': {
    'c': 60.980,
    'lon0': -104.78,
    'lat0': 38.27,
    'per_deg_lon': 14.551,
    'per_deg_lat': -0.440,
  },
  'msl_to_datum_ft': -0.6,
});

List<int> gzipGrid(List<List<int>> rows) => gzip.encode(
  Uint16List.fromList(rows.expand((r) => r).toList()).buffer.asUint8List(),
);

/// A lake whose grid holds these raw values, tenths of a foot above 4700.
Lake lakeOf(List<List<int>> rows) => Lake.decode(
  lakeJson(rows: rows.length, cols: rows.first.length),
  gzipGrid(rows),
);

/// Latitude of a (possibly fractional) row, and longitude of a column.
double latOf(num row) => north - row * dlat;
double lonOf(num col) => west + col * dlon;

final noon = DateTime.utc(2027, 6, 1, 12);
