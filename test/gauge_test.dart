import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sonar/gauge.dart';
import 'package:sonar/level.dart';

import 'fixtures.dart';

void main() {
  /// Three days of readings every 15 minutes, newest first in [newest], and all
  /// earlier ones at [rest].
  List<GaugeReading> readings({
    List<double> newest = const [],
    double rest = 4861.7,
    int count = 288,
    Duration age = const Duration(minutes: 20),
  }) => [
    for (var i = count - 1; i >= 0; i--)
      (
        time: noon.subtract(age + const Duration(minutes: 15) * i),
        feet: i < newest.length ? newest[i] : rest,
      ),
  ];

  SavedLevel? choose(List<GaugeReading> readings) =>
      chooseGaugeLevel(readings, now: noon, minFt: 4751.4, maxFt: 4898.7);

  group('chooseGaugeLevel', () {
    test('takes the middle of the last 8 readings', () {
      final level = choose(
        readings(newest: [4862.8, 4862.7, 4862.6, 4862.5, 4862.3, 4862.2]),
      )!;

      expect(level.feet, closeTo(4862.4, 0.001));
      expect(level.source, LevelSource.gauge);
      expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
    });

    for (final (name, newest) in [
      ('a spike down inside the range', [4767.0]),
      ('a spike up inside the range', [4890.0]),
      ('three spikes', [4767.0, 4890.0, 4767.0]),
      ('zeros', [0.0, 0.0, 0.0]),
      ('hours of zeros', List.filled(40, 0.0)),
      ('readings above the lake', [4992.7, 6110.7, 4898.8]),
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

    test('follows a fast but real rise', () {
      // 7.4 ft in a week.
      final rising = readings(
        newest: [for (var i = 0; i < 288; i++) 4869 - i * 7.4 / (7 * 96)],
      );

      expect(choose(rising)!.feet, closeTo(4869, 0.1));
    });

    test('needs a day of readings', () {
      expect(choose([]), isNull);
      expect(choose(readings(count: 95)), isNull);
      expect(choose(readings(count: 96))!.feet, 4861.7);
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

    test('takes readings in any order', () {
      final mixed = readings(newest: List.filled(8, 4862.5))..shuffle();
      final level = choose(mixed)!;

      expect(level.feet, 4862.5);
      expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
    });
  });

  group('parseGauge', () {
    String body(List<Object?> rows) => jsonEncode({'ResultList': rows});
    Map<String, Object?> row({
      Object? time = '2027-06-01T05:45:00-06:00',
      Object? feet = 4861.75,
      Object? unit = 'ft',
    }) => {'measDateTime': time, 'measValue': feet, 'measUnit': unit};

    test('reads the time with its offset', () {
      expect(parseGauge(body([row()])), [
        (time: DateTime.utc(2027, 6, 1, 11, 45), feet: 4861.75),
      ]);
    });

    test('takes a whole number and a unit in capitals', () {
      expect(parseGauge(body([row(feet: 4861, unit: 'FT')])).single.feet, 4861);
    });

    test('skips malformed readings and keeps the rest', () {
      final parsed = parseGauge(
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
          row(unit: 'm'),
          row(),
        ]),
      );

      expect(parsed, hasLength(1));
    });

    test('finds nothing in another shape', () {
      for (final text in ['[]', 'null', '{}', '{"ResultList": {}}']) {
        expect(parseGauge(text), isEmpty, reason: text);
      }
    });
  });

  group('fetchGaugeLevel', () {
    final lake = lakeOf([
      [1400],
    ]);
    final real = File('test/gauge_response.json').readAsStringSync();
    // Just after the last reading of the real response.
    final now = DateTime.utc(2026, 12, 28, 5, 50);

    Future<SavedLevel?> fetch(
      Future<http.Response> Function(http.Request) answer, {
      List<http.BaseRequest>? asked,
    }) => fetchGaugeLevel(
      lake,
      now: () => now,
      newClient: () => MockClient((request) {
        asked?.add(request);
        return answer(request);
      }),
    );

    test('reads a real response', () async {
      final level = (await fetch((_) async => http.Response(real, 200)))!;

      expect(level.feet, closeTo(4861.75, 0.02));
      expect(level.setAt, DateTime.utc(2026, 12, 28, 5, 15));
    });

    test('asks once, for the last three days in Colorado', () async {
      final asked = <http.BaseRequest>[];
      await fetch((_) async => http.Response(real, 200), asked: asked);

      final request = asked.single;
      expect(request.method, 'GET');
      expect(request.followRedirects, isFalse);
      expect(request.headers, isEmpty);
      expect(
        request.url.toString(),
        'https://dwr.state.co.us/Rest/GET/api/v2/telemetrystations/'
        'telemetrytimeseriesraw/?format=json&abbrev=PUERESCO&parameter=ELEV'
        '&startDate=12%2F24%2F2026'
        '&fields=measDateTime%2CmeasValue%2CmeasUnit&dateFormat=tSeparated',
      );
    });

    for (final (name, answer) in <(String, Future<http.Response> Function())>[
      ('no connection', () => throw http.ClientException('offline')),
      ('a failed handshake', () => throw const HandshakeException()),
      ('a refusal', () async => http.Response(real, 403)),
      ('no records', () async => http.Response('returns zero records', 404)),
      ('a redirect', () async => http.Response('', 302)),
      ('a server error', () async => http.Response(real, 500)),
      ('a page that is not JSON', () async => http.Response('<html>', 200)),
      ('another shape', () async => http.Response('{"value": 4861}', 200)),
      (
        'no usable reading',
        () async => http.Response('{"ResultList": []}', 200),
      ),
    ]) {
      test('gives nothing after $name, and asks once', () async {
        final asked = <http.BaseRequest>[];

        expect(await fetch((_) => answer(), asked: asked), isNull);
        expect(asked, hasLength(1));
      });
    }

    testWidgets('gives up after 10 seconds', (tester) async {
      var done = false;
      final result = fetch((_) => Completer<http.Response>().future)
          .whenComplete(() => done = true);

      await tester.pump(const Duration(milliseconds: 9999));
      expect(done, isFalse);
      await tester.pump(const Duration(milliseconds: 1));
      expect(done, isTrue);
      expect(await result, isNull);
    });
  });
}
