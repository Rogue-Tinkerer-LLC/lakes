import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/keep_screen_on.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/level.dart';
import 'package:lakes/theme.dart';

/// The app's own font, in place of the far wider one of the tests.
Future<void> loadInter() async {
  final inter = FontLoader(fontFamily);
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('assets/fonts/Inter-$weight.ttf').readAsBytesSync();
    inter.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await inter.load();
}

const north = 38.27;
const west = -104.78;
const dlat = 0.000045;
const dlon = 0.000057;
const cellFt = 5 * feetPerMetre;

const puebloGauge = {
  'min_readings': 192,
  'max_jump_ft': 3.0,
  'sources': [
    {'kind': 'usgs', 'station': 'USGS-07099350', 'parameter': '62614'},
    {'kind': 'state', 'station': 'PUERESCO', 'from_usgs': 'USGS-07099350'},
  ],
};

/// The state's alone, read once an hour.
const hourlyGauge = {
  'min_readings': 48,
  'max_jump_ft': 4.0,
  'sources': [
    {'kind': 'state', 'station': 'HOURLY'},
  ],
};

/// The Army Corps of Engineers' alone, as at Navajo.
const usaceGauge = {
  'min_readings': 48,
  'max_jump_ft': 4.0,
  'sources': [
    {
      'kind': 'usace',
      'office': 'SPA',
      'station': 'Navajo.Elev.Inst.1Hour.0.DCP-rev',
    },
  ],
};

String lakeJson({
  String id = 'test-lake',
  String name = 'Test Lake',
  int rows = 1,
  int cols = 1,
  int format = 3,
  int maxLevelAgeHours = 168,
  Map<String, Object?> gauge = puebloGauge,
  double? longestEdgeFt,
  double? fastFallFt,
}) => jsonEncode({
  'format': format,
  'id': id,
  'name': name,
  'source': {
    'publisher': 'Bureau of Reclamation',
    'title': 'Test Lake Survey',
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
    'longest_edge_ft': ?longestEdgeFt,
    'base_ft': 4700.0,
    'step_ft': 0.1,
    'highest_floor_ft': 4900.0,
    'from_wgs84': {
      'lon0': west,
      'lat0': north,
      'easting_ft': [0, cellFt / dlon, 0, 0, 0, 0],
      'northing_ft': [0, 0, cellFt / dlat, 0, 0, 0],
    },
  },
  'level_ft': {'min': 4751.7, 'max': 4898.7},
  'level_max_age_hours': maxLevelAgeHours,
  'fast_fall_ft': ?fastFallFt,
  'gauge': gauge,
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
/// null is no data. The grid can go on for more [cols], with no data.
Lake lakeOf(
  List<List<int?>> rows, {
  int? cols,
  int maxLevelAgeHours = 168,
  double? longestEdgeFt,
  double? fastFallFt,
}) => Lake.decode(
  lakeJson(
    rows: rows.length,
    cols: cols ?? rows.first.length,
    maxLevelAgeHours: maxLevelAgeHours,
    longestEdgeFt: longestEdgeFt,
    fastFallFt: fastFallFt,
  ),
  gzipGrid(rows),
);

/// What the app knows of a lake it ships with before its map is opened.
LakeInfo bundledInfo(String id) =>
    LakeInfo.decode(File('assets/lakes/$id/lake.json').readAsStringSync());

/// A lake whose level is good for a day, from the state's gauge alone.
final hourlyInfo = LakeInfo.decode(
  lakeJson(maxLevelAgeHours: 24, gauge: hourlyGauge),
);

/// A lake the app ships with.
Lake bundledLake(String id) {
  final folder = 'assets/lakes/$id';
  final json = File('$folder/lake.json').readAsStringSync();
  return Lake.decode(
    json,
    File('$folder/${Lake.gridFile(json)}').readAsBytesSync(),
  );
}

/// Waits for the grid to unpack on its isolate, which takes real time. Fails
/// after 10 seconds of it.
Future<void> untilLakeOpens(WidgetTester tester) async {
  final waited = Stopwatch()..start();
  while (find.byType(DepthScreen).evaluate().isEmpty) {
    if (waited.elapsed.inSeconds >= 10) fail('No lake opened in 10 seconds.');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
}

/// Latitude of a (possibly fractional) row, and longitude of a column.
double latOf(num row) => north - row * dlat;
double lonOf(num col) => west + col * dlon;

final noon = DateTime.utc(2027, 6, 1, 12);

/// The settings as they are at first, with no battery to read.
KeepScreenOn screenLeftAlone() => KeepScreenOn(
  always: false,
  whileCharging: true,
  battery: const Stream.empty(),
  wakelock: ({required enable}) async {},
);

/// The body of our server's answer about these lakes, given at [noon].
String gaugeBody(Map<String, Object?> lakes) =>
    jsonEncode({'now': noon.toIso8601String(), 'lakes': lakes});

/// What the server says of a lake with a level read 20 minutes before [noon].
Map<String, Object?> gaugeLevel(double feet, {String source = 'usgs'}) => {
  'water': {'level': feet, 'unit': 'ft'},
  'read_at': '2027-06-01T11:40:00Z',
  'source': source,
  'use_until': '2027-06-07T12:00:00Z',
  'refresh_after': '2027-06-01T12:15:00Z',
};

/// What the server says of a lake in trouble.
Map<String, Object?> gaugeError(String error) => {
  'error': error,
  'try_again_after': '2027-06-01T13:00:00Z',
};
