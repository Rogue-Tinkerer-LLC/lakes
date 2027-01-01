import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/lake.dart';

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

    test('reads what the lake and its survey are called', () {
      final lake = lakeOf([
        [0],
      ]);

      expect(lake.id, 'test-lake');
      expect(lake.name, 'Test Lake');
      expect(lake.surveyTitle, 'Test Lake Survey');
      expect(lake.sourceUrl, 'https://example.com/survey');
    });

    test('reads how long a level lasts', () {
      const floor = [
        [0],
      ];

      expect(lakeOf(floor).maxLevelAge, const Duration(days: 7));
      expect(
        lakeOf(floor, maxLevelAgeHours: 24).maxLevelAge,
        const Duration(hours: 24),
      );
    });

    /// `lake.json` after [change].
    String changed(void Function(Map<String, Object?> lake) change) {
      final lake = jsonDecode(lakeJson()) as Map<String, Object?>;
      change(lake);
      return jsonEncode(lake);
    }

    // Another lake's rules in their place would give wrong depths.
    for (final (parent, key) in [
      (null, 'id'),
      (null, 'name'),
      (null, 'level_max_age_hours'),
      (null, 'gauge'),
      ('source', 'title'),
      ('gauge', 'sources'),
    ]) {
      test('fails without ${parent == null ? '' : '$parent.'}$key', () {
        final json = changed((lake) {
          final fields = parent == null
              ? lake
              : lake[parent] as Map<String, Object?>;
          expect(fields.remove(key), isNotNull);
        });

        expect(
          () => Lake.decode(
            json,
            gzipGrid([
              [0],
            ]),
          ),
          throwsA(isA<TypeError>()),
        );
      });
    }

    test('rejects a kind of gauge it does not know', () {
      final json = changed((lake) {
        (lake['gauge'] as Map<String, Object?>)['sources'] = [
          {'kind': 'sonar', 'station': 'X'},
        ];
      });

      expect(
        () => Lake.decode(
          json,
          gzipGrid([
            [0],
          ]),
        ),
        throwsFormatException,
      );
    });

    test('takes a gauge that reads from a zero of its own', () {
      final json = changed((lake) {
        (lake['gauge'] as Map<String, Object?>)['sources'] = [
          {'kind': 'state', 'station': 'LOCAL', 'zero_ft': 8831.2},
        ];
      });
      final lake = Lake.decode(
        json,
        gzipGrid([
          [0],
        ]),
      );

      expect(lake.gaugeSources.single.station, 'LOCAL');
      expect(lake.gaugeZeroFt, 8831.2);
    });

    test('has no zero where the gauge gives elevations', () {
      expect(bundledInfo('pueblo').gaugeZeroFt, isNull);
    });

    test(
      'refuses a zero that leaves the two scales in reach of each other',
      () {
        // The range of the lake is 147 ft.
        expect(scalesApart(147.1, 4751.7, 4898.7), isTrue);
        expect(scalesApart(147, 4751.7, 4898.7), isFalse);
        expect(scalesApart(10, 4751.7, 4898.7), isFalse);
        final json = changed((lake) {
          (lake['gauge'] as Map<String, Object?>)['sources'] = [
            {'kind': 'state', 'station': 'LOCAL', 'zero_ft': 10},
          ];
        });
        expect(() => LakeInfo.decode(json), throwsAssertionError);
      },
    );

    test('reads how far east magnetic north is', () {
      final lake = lakeOf([
        [0],
      ]);

      expect(lake.declinationDeg, 7.24);
    });

    test('names the grid file', () {
      expect(Lake.gridFile(lakeJson()), 'floor.gz');
    });

    test('rejects a format it does not know', () {
      expect(
        () => Lake.decode(lakeJson(format: 2), const []),
        throwsFormatException,
      );
    });

    test('rejects a grid with values missing', () {
      final whole = gzip.decode(
        gzipGrid([
          [1, 2, 3],
        ]),
      );

      expect(
        () => Lake.decode(
          lakeJson(cols: 3),
          gzip.encode(whole.sublist(0, whole.length - 2)),
        ),
        throwsFormatException,
      );
    });
  });

  test('FloorGrid.toGridFt evaluates every term', () {
    final json = jsonDecode(lakeJson()) as Map<String, Object?>;
    final grid = json['grid'] as Map<String, Object?>;
    grid['from_wgs84'] = {
      'lon0': 10,
      'lat0': 20,
      'easting_ft': [1, 2, 3, 4, 5, 6],
      'northing_ft': [6, 5, 4, 3, 2, 1],
    };
    final floor = FloorGrid.decode(
      grid,
      gzipGrid([
        [0],
      ]),
    );

    final (:easting, :northing) = floor.toGridFt(23, 12);

    expect(easting, closeTo(1 + 4 + 9 + 16 + 30 + 54, 1e-9));
    expect(northing, closeTo(6 + 10 + 12 + 12 + 12 + 9, 1e-9));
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

    test('takes the cell the point is in without blending', () {
      expect(square.floorFt(latOf(0.4), lonOf(0.4)), closeTo(4700, 0.001));
      expect(square.floorFt(latOf(0.4), lonOf(0.6)), closeTo(4710, 0.001));
      expect(square.floorFt(latOf(0.6), lonOf(0.4)), closeTo(4720, 0.001));
    });

    test('reads each run of a row, and nothing in the gaps', () {
      final floor = lakeOf([
        [null, 10, 20, null, null, 30, null],
        [null, null, null, null, null, null, null],
        [40, null, null, null, null, null, 50],
      ]).floor;
      List<double?> read(int row) => [
        for (var col = -1; col <= 7; col++)
          floor.floorFt(latOf(row), lonOf(col))?.roundToDouble(),
      ];

      expect(read(0), [
        ...[null, null, 4701, 4702, null, null, 4703, null, null],
      ]);
      expect(read(1), everyElement(isNull));
      expect(read(2), [
        ...[null, 4704, null, null, null, null, null, 4705, null],
      ]);
    });

    test('has no reading in a cell with no data', () {
      final holed = lakeOf([
        [0, 100],
        [200, null],
      ]).floor;

      expect(holed.floorFt(latOf(0.9), lonOf(0.9)), isNull);
    });

    test('reads up to the edge of the grid and no further', () {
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
      final here = row.floorFt(latOf(0), lonOf(1.4));

      expect(range.min, here);
      expect(range.max, here);
    });

    test('skips cells with no data', () {
      final holed = lakeOf([
        [100, 200, null],
      ]).floor;
      final range = holed.floorRangeFt(latOf(0), lonOf(1), 6)!;

      expect(range.min, closeTo(4710, 0.001));
      expect(range.max, closeTo(4720, 0.001));
    });

    test('spans rows and the gaps between runs', () {
      final floor = lakeOf([
        [100, null, 300, null, 900],
        [null, null, null, null, null],
        [null, 50, 200, null, null],
      ]).floor;

      final near = floor.floorRangeFt(latOf(0), lonOf(2), 10.1)!;
      expect(near.min, closeTo(4710, 0.001));
      expect(near.max, closeTo(4790, 0.001));

      final wide = floor.floorRangeFt(latOf(0), lonOf(2), 12)!;
      expect(wide.min, closeTo(4705, 0.001));
    });

    test('is null off the grid even when cells are in reach', () {
      expect(row.floorRangeFt(latOf(0), lonOf(-1), 30), isNull);
    });
  });

  group('the bundled lakes credit', () {
    List<String> sources(Lake lake) => [
      for (final source in lake.gaugeSources)
        switch (source) {
          UsgsGauge(:final station) => 'usgs $station',
          StateGauge(:final station) => 'state $station',
          UsaceGauge(:final office, :final station) => 'usace $office $station',
        },
    ];

    for (final (id, name, credited, hours) in [
      (
        'pueblo',
        'Pueblo Reservoir',
        ['usgs USGS-07099350', 'state PUERESCO'],
        168,
      ),
      ('shadow-mountain', 'Shadow Mountain Lake', ['state SHARESCO'], 168),
      ('blue-mesa', 'Blue Mesa Reservoir', ['state BLMRESCO'], 24),
      (
        'navajo',
        'Navajo Reservoir',
        ['usace SPA Navajo.Elev.Inst.1Hour.0.DCP-rev'],
        24,
      ),
      ('clear-creek', 'Clear Creek Reservoir', ['state CLRRESCO'], 24),
      ('lake-isabel', 'Lake Isabel', ['state LKISBLCO'], 24),
      ('pinewood', 'Pinewood Reservoir', ['state PINRESCO'], 3),
    ]) {
      test('$credited for $id', () {
        final lake = bundledLake(id);

        expect(lake.id, id);
        expect(lake.name, name);
        expect(sources(lake), credited);
        expect(lake.maxLevelAge, Duration(hours: hours));
      });
    }
  });

  for (final id in [
    'blue-mesa',
    'clear-creek',
    'lake-isabel',
    'navajo',
    'pinewood',
    'pueblo',
    'shadow-mountain',
  ]) {
    group('the bundled $id', () {
      late Lake lake;

      setUpAll(() => lake = bundledLake(id));

      test('grid matches the converter at every check point', () {
        // What tells where the phone is has no grid.
        final info = bundledInfo(id);
        final vectors = jsonDecode(
          File('tools/grid/lakes/$id/vectors.json').readAsStringSync(),
        ) as List<Object?>;

        expect(vectors, isNotEmpty);
        for (final vector in vectors.cast<Map<String, Object?>>()) {
          final lat = (vector['lat'] as num).toDouble();
          final lon = (vector['lon'] as num).toDouble();
          final (:easting, :northing) = lake.floor.toGridFt(lat, lon);
          expect(easting, closeTo(vector['easting_ft'] as num, 0.001));
          expect(northing, closeTo(vector['northing_ft'] as num, 0.001));

          expect(info.area.position(lat, lon), lake.floor.position(lat, lon));

          final floor = lake.floor.floorFt(lat, lon);
          final expected = vector['floor_ft'] as num?;
          expect(
            floor,
            expected == null ? isNull : closeTo(expected, 0.01),
            reason: '$vector',
          );
        }
      });
    });
  }
}
