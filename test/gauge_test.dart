import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lakes/gauge.dart';
import 'package:lakes/level.dart';

import 'fixtures.dart';

void main() {
  /// Three days of readings every 15 minutes, newest first in [newest], and all
  /// earlier ones at [rest].
  List<GaugeReading> readings({
    List<double> newest = const [],
    double rest = 4861.7,
    int count = 288,
    Duration age = const Duration(minutes: 20),
    Duration step = const Duration(minutes: 15),
  }) => [
    for (var i = count - 1; i >= 0; i--)
      (
        time: noon.subtract(age + step * i),
        feet: i < newest.length ? newest[i] : rest,
      ),
  ];

  SavedLevel? choose(
    List<GaugeReading> readings, {
    int minReadings = 192,
    double maxJumpFt = 3,
  }) => chooseGaugeLevel(
    readings,
    source: LevelSource.state,
    now: noon,
    minFt: 4751.4,
    maxFt: 4898.7,
    minReadings: minReadings,
    maxJumpFt: maxJumpFt,
  );

  group('chooseGaugeLevel', () {
    test('takes the middle of the last 8 readings', () {
      final level = choose(
        readings(newest: [4862.8, 4862.7, 4862.6, 4862.5, 4862.3, 4862.2]),
      )!;

      expect(level.feet, closeTo(4862.4, 0.001));
      expect(level.source, LevelSource.state);
      expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
    });

    for (final (name, newest) in [
      ('a spike down inside the range', [4767.0]),
      ('a spike up inside the range', [4890.0]),
      ('three spikes', [4767.0, 4890.0, 4767.0]),
      ('zeros', [0.0, 0.0, 0.0]),
      ('hours of zeros', List.filled(40, 0.0)),
      ('readings above the lake', [4992.7, 6110.7, 4898.8, 4898.8, 4898.8]),
    ]) {
      test('ignores $name', () {
        expect(choose(readings(newest: newest))!.feet, 4861.7);
      });
    }

    test('ignores the bad reading of October 13, 2026', () {
      // The feed's own numbers, newest first. The lake stood at 4858.2 ft.
      const newest = [
        4766.9,
        4858.17,
        4858.17,
        4858.16,
        4858.16,
        4858.17,
        4858.16,
        4858.16, //
      ];
      final level = choose(readings(newest: newest, rest: 4858.16))!;

      expect(level.feet, closeTo(4858.16, 0.01));
    });

    test('gives no level when half of the last 8 are bad', () {
      expect(choose(readings(newest: List.filled(3, 4766.9)))!.feet, 4861.7);
      for (final bad in [4, 5, 8, 20]) {
        expect(
          choose(readings(newest: List.filled(bad, 4766.9))),
          isNull,
          reason: '$bad bad readings',
        );
      }
    });

    test('dates the level by the newest usable reading', () {
      expect(
        choose(readings(newest: [0, 0]))!.setAt,
        noon.subtract(const Duration(minutes: 50)),
      );
    });

    for (final hours in [2, 12, 24]) {
      test('refuses a value stuck low for $hours hours', () {
        expect(choose(readings(newest: List.filled(hours * 4, 4766.6))), null);
      });

      test('refuses a value stuck high for $hours hours', () {
        expect(choose(readings(newest: List.filled(hours * 4, 4884))), null);
      });
    }

    for (final count in [100, 150]) {
      test('refuses a value stuck for 20 hours in $count readings', () {
        final stuck = readings(newest: List.filled(80, 4884), count: count);

        expect(choose(stuck), isNull);
      });
    }

    test('follows a fast but real rise', () {
      // 7.4 ft in a week.
      final rising = readings(
        newest: [for (var i = 0; i < 288; i++) 4869 - i * 7.4 / (7 * 96)],
      );

      expect(choose(rising)!.feet, closeTo(4869, 0.1));
    });

    test('needs two days of readings', () {
      expect(choose([]), isNull);
      expect(choose(readings(count: 191)), isNull);
      expect(choose(readings(count: 192))!.feet, 4861.7);
    });

    test('takes three days of hourly readings only with a lower floor', () {
      final hourly = readings(count: 72, step: const Duration(hours: 1));

      expect(choose(hourly, minReadings: 48)!.feet, 4861.7);
      expect(choose(hourly, minReadings: 192), isNull);
      expect(choose(hourly.sublist(25), minReadings: 48), isNull);
    });

    test('refuses a jump over the limit it is given', () {
      List<GaugeReading> jump(double feet) =>
          readings(newest: List.filled(8, 4861.7 + feet));

      expect(choose(jump(3.9)), isNull);
      expect(choose(jump(3.9), maxJumpFt: 4)!.feet, 4865.6);
      expect(choose(jump(4.1), maxJumpFt: 4), isNull);
    });

    test('needs the last 8 to be under 24 hours old', () {
      // The eighth is 1 hour and 45 minutes older than the newest.
      const limit = Duration(hours: 22, minutes: 15);

      expect(choose(readings(age: limit)), isNull);
      expect(
        choose(readings(age: limit - const Duration(seconds: 1)))!.feet,
        4861.7,
      );
    });

    test('ignores readings from the future', () {
      final level = choose([
        ...readings(),
        (time: noon.add(const Duration(days: 30)), feet: 4862.0),
      ])!;

      expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
    });

    /// Three days of readings, and [count] more that are [by] after now.
    List<GaugeReading> withAhead(int count, Duration by) => [
      ...readings(),
      for (var i = 0; i < count; i++)
        (time: noon.add(by + Duration(seconds: i)), feet: 4862.0),
    ];

    test('keeps a level with 8 readings over an hour ahead', () {
      const by = Duration(hours: 1, seconds: 1);

      expect(choose(withAhead(8, by))!.feet, 4861.7);
    });

    test('gives no level with 9 readings over an hour ahead', () {
      const by = Duration(hours: 1, seconds: 1);

      expect(choose(withAhead(9, by)), isNull);
    });

    test('ignores readings up to an hour ahead, however many', () {
      for (final minutes in [59, 60]) {
        final level = choose(
          withAhead(9, Duration(minutes: minutes) - const Duration(seconds: 8)),
        )!;

        expect(level.feet, 4861.7);
        expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
      }
    });

    test('counts a reading exactly an hour ahead as not over', () {
      const hour = Duration(hours: 1);
      final level = choose([
        ...withAhead(8, hour + const Duration(seconds: 1)),
        (time: noon.add(hour), feet: 4862.0),
      ]);

      expect(level!.feet, 4861.7);
    });

    /// [count] readings inside the last 3 days, and others [age] old.
    List<GaugeReading> withOld(
      int count,
      Duration age, {
      int old = 1,
      double feet = 4861.7,
    }) => [
      ...readings(count: count),
      for (var i = 0; i < old; i++)
        (time: noon.subtract(age + Duration(seconds: i)), feet: feet),
    ];

    test('counts a reading exactly 3 days old, and none older', () {
      const limit = Duration(days: 3);

      expect(choose(withOld(191, limit))!.feet, 4861.7);
      expect(choose(withOld(191, limit + const Duration(seconds: 1))), isNull);
      expect(choose(withOld(191, const Duration(days: 4), old: 90)), isNull);
    });

    test('takes the middle of only the last 3 days', () {
      // Counted, the old ones would make the new value the usual one.
      final level = choose([
        ...readings(count: 192, newest: List.filled(8, 4866)),
        for (var i = 0; i < 180; i++)
          (
            time: noon.subtract(Duration(days: 3, minutes: 1 + i)),
            feet: 4866.0,
          ),
      ]);

      expect(level, isNull);
    });

    test('counts a repeated time once', () {
      final one = (
        time: noon.subtract(const Duration(minutes: 5)),
        feet: 4880.0,
      );

      expect(choose(List.filled(192, one)), isNull);
    });

    test('is not moved by a repeated spike', () {
      final spike = (time: noon, feet: 4865.0);
      final level = choose([...readings(), for (var i = 0; i < 4; i++) spike])!;

      expect(level.feet, 4861.7);
    });

    test('keeps the last reading seen for a time', () {
      final all = readings(newest: List.filled(8, 4862.5));
      final level = choose([
        ...all,
        for (final reading in all) (time: reading.time, feet: 4861.0),
      ])!;

      expect(level.feet, 4861.0);
    });

    test('lets an out-of-range correction replace its reading', () {
      final time = noon.subtract(const Duration(minutes: 5));
      final good = (time: time, feet: 4861.7);
      final bad = (time: time, feet: -999999.0);

      expect(choose([...readings(count: 191), good, bad]), isNull);
      expect(choose([...readings(count: 191), bad, good])!.feet, 4861.7);
    });

    test('takes readings in any order', () {
      final mixed = readings(newest: List.filled(8, 4862.5))..shuffle();
      final level = choose(mixed)!;

      expect(level.feet, 4862.5);
      expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
    });
  });

  group('parseState', () {
    String body(List<Object?> rows) => jsonEncode({'ResultList': rows});
    Map<String, Object?> row({
      Object? time = '2027-06-01T05:45:00-06:00',
      Object? feet = 4861.75,
      Object? unit = 'ft',
    }) => {'measDateTime': time, 'measValue': feet, 'measUnit': unit};

    test('reads the time with its offset', () {
      expect(parseState(body([row()])), [
        (time: DateTime.utc(2027, 6, 1, 11, 45), feet: 4861.75),
      ]);
    });

    test('takes a whole number and a unit in capitals', () {
      expect(parseState(body([row(feet: 4861, unit: 'FT')])).single.feet, 4861);
    });

    test('skips malformed readings and keeps the rest', () {
      final parsed = parseState(
        body([
          null,
          'text',
          <String, Object?>{},
          row(time: null),
          row(time: 'yesterday'),
          row(time: '2027-06-01T05:45:00'),
          row(feet: null),
          row(feet: '4861.7'),
          row(unit: null),
          row(unit: 'm', feet: 1482.0),
          row(),
        ]),
      );

      expect(parsed, [(time: DateTime.utc(2027, 6, 1, 11, 45), feet: 4861.75)]);
    });

    test('finds nothing in another shape', () {
      for (final text in ['[]', 'null', '{}', '{"ResultList": {}}']) {
        expect(parseState(text), isEmpty, reason: text);
      }
    });
  });

  group('parseUsgs', () {
    String body(List<Object?> rows) => jsonEncode({'features': rows});
    Map<String, Object?> row({
      Object? time = '2027-06-01T11:45:00+00:00',
      Object? value = '4861.75',
      Object? unit = 'ft',
    }) => {
      'type': 'Feature',
      'properties': {'time': time, 'value': value, 'unit_of_measure': unit},
    };

    test('reads the text value and the UTC time', () {
      expect(parseUsgs(body([row()])), [
        (time: DateTime.utc(2027, 6, 1, 11, 45), feet: 4861.75),
      ]);
    });

    test('converts a time in another zone', () {
      expect(
        parseUsgs(body([row(time: '2027-06-01T05:45:00-06:00')])).single.time,
        DateTime.utc(2027, 6, 1, 11, 45),
      );
    });

    test('skips malformed readings and keeps the rest', () {
      final parsed = parseUsgs(
        body([
          null,
          'text',
          <String, Object?>{},
          {'properties': null},
          {'properties': <String, Object?>{}},
          row(time: null),
          row(time: 'yesterday'),
          row(time: '2027-06-01T11:45:00'),
          row(value: null),
          row(value: ''),
          row(value: 'Eqp'),
          row(unit: null),
          row(unit: 'm', value: '1482.0'),
          row(),
        ]),
      );

      expect(parsed, [(time: DateTime.utc(2027, 6, 1, 11, 45), feet: 4861.75)]);
    });

    test('finds nothing in another shape', () {
      for (final text in ['[]', 'null', '{}', '{"features": {}}']) {
        expect(parseUsgs(text), isEmpty, reason: text);
      }
    });
  });

  group('fetchGaugeLevel', () {
    final lake = lakeOf([
      [1400],
    ]);
    final realUsgs = File('test/usgs_response.json').readAsStringSync();
    final realState = File('test/state_response.json').readAsStringSync();
    // Just after the last reading of the real responses.
    final now = DateTime.utc(2026, 12, 28, 5, 50);

    Future<http.Response> usgsWorks() async => http.Response(realUsgs, 200);
    Future<http.Response> stateWorks() async => http.Response(realState, 200);
    Future<http.Response> offline() => throw http.ClientException('offline');
    Future<http.Response> never() => Completer<http.Response>().future;

    late List<http.BaseRequest> asked;
    late int open;
    setUp(() {
      asked = [];
      open = 0;
    });

    Future<SavedLevel?> fetch({
      Future<http.Response> Function()? usgs,
      Future<http.Response> Function()? state,
    }) => fetchGaugeLevel(
      lake,
      now: () => now,
      newClient: () {
        open++;
        return _Client((request) {
          asked.add(request);
          return switch (request.url.host) {
            'api.waterdata.usgs.gov' => (usgs ?? usgsWorks)(),
            'dwr.state.co.us' => (state ?? stateWorks)(),
            final host => throw StateError(host),
          };
        }, onClose: () => open--);
      },
    );

    List<String> hosts() => [for (final request in asked) request.url.host];

    /// A USGS response with these values, newest first, before older ones at
    /// 4861.7 ft.
    String usgsBody(List<double> newest) => jsonEncode({
      'features': [
        for (var i = 0; i < 288; i++)
          {
            'properties': {
              'time': now.subtract(Duration(minutes: 15 * i)).toIso8601String(),
              'value': '${i < newest.length ? newest[i] : 4861.7}',
              'unit_of_measure': 'ft',
            },
          },
      ],
    });

    test('reads a real USGS response, and leaves the state alone', () async {
      final level = (await fetch())!;

      expect(level.feet, closeTo(4861.74, 0.02));
      expect(level.source, LevelSource.usgs);
      expect(level.setAt, DateTime.utc(2026, 12, 28, 5, 45));
      expect(hosts(), ['api.waterdata.usgs.gov']);
      expect(open, 0);
    });

    test('reads a real state response when the USGS fails', () async {
      final level = (await fetch(usgs: offline))!;

      expect(level.feet, closeTo(4861.75, 0.02));
      expect(level.source, LevelSource.state);
      expect(level.setAt, DateTime.utc(2026, 12, 28, 5, 15));
      expect(hosts(), ['api.waterdata.usgs.gov', 'dwr.state.co.us']);
      expect(open, 0);
    });

    test('asks each for the last three days, and sends nothing else', () async {
      await fetch(usgs: offline);

      for (final request in asked) {
        expect(request.method, 'GET');
        expect(request.followRedirects, isFalse);
        expect(request.headers, isEmpty);
      }
      expect(
        [for (final request in asked) '${request.url}'],
        [
          'https://api.waterdata.usgs.gov/ogcapi/v1/collections/continuous/'
              'items?f=json&monitoring_location_id=USGS-07099350'
              '&parameter_code=62614&datetime=2026-12-25T00%3A00%3A00Z%2F..'
              '&properties=time%2Cvalue%2Cunit_of_measure&skipGeometry=true'
              '&limit=1000',
          'https://dwr.state.co.us/Rest/GET/api/v2/telemetrystations/'
              'telemetrytimeseriesraw/?format=json&abbrev=PUERESCO'
              '&parameter=ELEV&startDate=12%2F24%2F2026'
              '&fields=measDateTime%2CmeasValue%2CmeasUnit'
              '&dateFormat=tSeparated',
        ],
      );
    });

    test('ignores a fresh spike from the USGS', () async {
      final level = (await fetch(
        usgs: () async => http.Response(usgsBody([4766.9]), 200),
      ))!;

      expect(level.feet, 4861.7);
      expect(level.source, LevelSource.usgs);
    });

    test('gives nothing when the clock is a day slow', () async {
      final body = usgsBody([]);
      final level = await fetchGaugeLevel(
        lake,
        now: () => now.subtract(const Duration(days: 1)),
        newClient: () => MockClient(
          (request) async => request.url.host == 'api.waterdata.usgs.gov'
              ? http.Response(body, 200)
              : http.Response(realState, 200),
        ),
      );

      expect(level, isNull);
    });

    for (final (name, newest) in [
      ('sticks on a wrong value', List.filled(20, 4766.9)),
      ('sends its no-data value', List.filled(288, -999999.0)),
    ]) {
      test('asks the state when the USGS $name', () async {
        final level = (await fetch(
          usgs: () async => http.Response(usgsBody(newest), 200),
        ))!;

        expect(level.source, LevelSource.state);
      });
    }

    test('does not ask the state when the clock is slow', () async {
      // The state runs 30 minutes behind, so fewer of its readings look ahead:
      // 8, where the USGS has 10.
      final state = jsonEncode({
        'ResultList': [
          for (var i = 2; i < 290; i++)
            {
              'measDateTime': now
                  .subtract(Duration(minutes: 15 * i))
                  .toIso8601String(),
              'measValue': 4861.7,
              'measUnit': 'ft',
            },
        ],
      });
      final level = await fetchGaugeLevel(
        lake,
        now: () => now.subtract(const Duration(hours: 3, minutes: 25)),
        newClient: () => MockClient((request) async {
          asked.add(request);
          return request.url.host == 'api.waterdata.usgs.gov'
              ? http.Response(usgsBody([]), 200)
              : http.Response(state, 200);
        }),
      );

      expect(level, isNull);
      expect(hosts(), ['api.waterdata.usgs.gov']);
    });

    for (final (name, answer) in <(String, Future<http.Response> Function())>[
      ('no connection', offline),
      ('a failed handshake', () => throw const HandshakeException()),
      ('a refusal', () async => http.Response('', 403)),
      ('no records', () async => http.Response('returns zero records', 404)),
      ('too many requests', () async => http.Response('', 429)),
      ('a redirect', () async => http.Response('', 302)),
      ('a server error', () async => http.Response('', 500)),
      ('a page that is not JSON', () async => http.Response('<html>', 200)),
      ('another shape', () async => http.Response('{"value": 4861}', 200)),
      (
        'no usable reading',
        () async => http.Response('{"features": [], "ResultList": []}', 200),
      ),
    ]) {
      test('asks the state after $name', () async {
        expect((await fetch(usgs: answer))!.source, LevelSource.state);
        expect(asked, hasLength(2));
      });

      test('gives nothing after $name from both, asked once each', () async {
        expect(await fetch(usgs: answer, state: answer), isNull);
        expect(asked, hasLength(2));
        expect(open, 0);
      });
    }

    testWidgets('gives each 10 seconds', (tester) async {
      var done = false;
      final result = fetch(
        usgs: never,
        state: never,
      ).whenComplete(() => done = true);

      await tester.pump(const Duration(milliseconds: 9999));
      expect(asked, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(asked, hasLength(2));
      expect(done, isFalse);
      await tester.pump(const Duration(seconds: 10));
      expect(done, isTrue);
      expect(await result, isNull);
      expect(open, 0);
    });

    testWidgets('waits the whole timeout for the backup', (tester) async {
      var done = false;
      final result = fetch(
        usgs: offline,
        state: never,
      ).whenComplete(() => done = true);

      await tester.pump();
      expect(asked, hasLength(2));
      await tester.pump(gaugeTimeout - const Duration(milliseconds: 1));
      expect(done, isFalse);
      await tester.pump(const Duration(milliseconds: 1));
      expect(done, isTrue);
      expect(await result, isNull);
      expect(open, 0);
    });
  });

  group('fetchGaugeLevel for an hourly, state-only lake', () {
    final lake = lakeOf([
      [0],
    ], gauge: hourlyGauge);
    late List<Uri> asked;
    setUp(() => asked = []);

    /// The level from the state's hourly readings, which end at noon, by a
    /// phone whose clock is [slow]. The [newest] come first, then 4861.7 ft.
    Future<SavedLevel?> fetch({
      List<double> newest = const [],
      int count = 72,
      Duration slow = Duration.zero,
    }) => fetchGaugeLevel(
      lake,
      now: () => noon.subtract(slow),
      newClient: () => MockClient((request) async {
        asked.add(request.url);
        return http.Response(
          jsonEncode({
            'ResultList': [
              for (var i = 0; i < count; i++)
                {
                  'measDateTime': noon
                      .subtract(Duration(hours: i))
                      .toIso8601String(),
                  'measValue': i < newest.length ? newest[i] : 4861.7,
                  'measUnit': 'ft',
                },
            ],
          }),
          200,
        );
      }),
    );

    test('asks only the state, for its station', () async {
      final level = (await fetch())!;

      expect(level.feet, 4861.7);
      expect(level.source, LevelSource.state);
      expect(level.setAt, noon);
      expect(asked.single.host, 'dwr.state.co.us');
      expect(asked.single.queryParameters['abbrev'], 'HOURLY');
    });

    test('needs 48 readings', () async {
      expect(await fetch(count: 48), isNotNull);
      expect(await fetch(count: 47), isNull);
    });

    test('allows a jump of 4 ft and no more', () async {
      expect((await fetch(newest: List.filled(8, 4865.7)))!.feet, 4865.7);
      expect(await fetch(newest: List.filled(8, 4865.8)), isNull);
    });

    test('judges the clock by the state when there is no USGS', () async {
      // Exactly 8 of the readings are over an hour ahead at 9 hours slow, and 9
      // at any more.
      final level = (await fetch(slow: const Duration(hours: 9)))!;
      expect(level.setAt, noon.subtract(const Duration(hours: 9)));

      expect(await fetch(slow: const Duration(hours: 9, seconds: 1)), isNull);
      expect(asked, hasLength(2));
    });
  });

  test('fetchGaugeLevel needs 8 readings of a lake that asks for 4', () async {
    final lake = lakeOf(
      [
        [0],
      ],
      gauge: {...hourlyGauge, 'min_readings': 4},
    );
    Future<SavedLevel?> fetch(int count) => fetchGaugeLevel(
      lake,
      now: () => noon,
      newClient: () => MockClient(
        (request) async => http.Response(
          jsonEncode({
            'ResultList': [
              for (var i = 0; i < count; i++)
                {
                  'measDateTime': noon
                      .subtract(Duration(hours: i))
                      .toIso8601String(),
                  'measValue': 4861.7,
                  'measUnit': 'ft',
                },
            ],
          }),
          200,
        ),
      ),
    );

    expect(await fetch(5), isNull);
    expect(await fetch(7), isNull);
    expect((await fetch(8))!.feet, 4861.7);
  });

  test('fetchGaugeLevel asks in the order the lake gives', () async {
    final lake = lakeOf(
      [
        [0],
      ],
      gauge: {
        ...puebloGauge,
        'sources': [
          {'kind': 'state', 'station': 'FIRST'},
          {'kind': 'usgs', 'station': 'SECOND', 'parameter': '00001'},
          {'kind': 'state', 'station': 'THIRD'},
        ],
      },
    );
    final asked = <Uri>[];

    await fetchGaugeLevel(
      lake,
      now: () => noon,
      newClient: () => MockClient((request) async {
        asked.add(request.url);
        return http.Response('', 503);
      }),
    );

    expect(
      [
        for (final url in asked)
          url.queryParameters['abbrev'] ??
              '${url.queryParameters['monitoring_location_id']} '
                  '${url.queryParameters['parameter_code']}',
      ],
      ['FIRST', 'SECOND 00001', 'THIRD'],
    );
  });
}

/// Tells when it is closed, since that is what ends a request that timed out.
class _Client extends MockClient {
  _Client(super.fn, {required this.onClose});

  final void Function() onClose;

  @override
  void close() {
    onClose();
    super.close();
  }
}
