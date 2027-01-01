import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lakes/gauge.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/level.dart';

import 'fixtures.dart';

void main() {
  final lakes = [LakeInfo.decode(lakeJson())];
  late List<http.BaseRequest> asked;
  late int open;
  setUp(() {
    asked = [];
    open = 0;
  });

  Future<GaugeAnswers?> fetch(
    Future<http.Response> Function() answer, {
    List<LakeInfo>? of,
    DateTime? now,
  }) => fetchGaugeLevels(
    of ?? lakes,
    now: () => now ?? noon,
    newClient: () {
      open++;
      return _Client((request) {
        asked.add(request);
        return answer();
      }, onClose: () => open--);
    },
  );

  /// What comes of the one lake when the server says [lake] of it.
  Future<GaugeAnswer?> told(Object? lake, {DateTime? now}) async =>
      (await fetch(
        () async => http.Response(gaugeBody({'test-lake': lake}), 200),
        now: now,
      ))?.lakes['test-lake'];

  test('asks our server once, and sends nothing else', () async {
    await fetch(() async => http.Response(gaugeBody({}), 200));

    final request = asked.single;
    expect('${request.url}', 'https://lakes.roguetinkerer.com/v1/levels');
    expect(request.method, 'GET');
    expect(request.followRedirects, isFalse);
    expect(request.headers, isEmpty);
    expect(request.contentLength, 0);
    expect(open, 0);
  });

  test('reads a real answer for the lakes it holds', () async {
    final body = File('test/levels_response.json').readAsStringSync();
    final answers = (await fetch(
      () async => http.Response(body, 200),
      of: [
        for (final id in ['blue-mesa', 'pueblo', 'shadow-mountain'])
          bundledInfo(id),
      ],
      now: DateTime.utc(2027),
    ))!.lakes;

    // From before the server had Blue Mesa.
    expect(answers.keys, ['pueblo', 'shadow-mountain']);
    final (:level, :wait) = answers['pueblo']!;
    expect(level!.feet, inInclusiveRange(4861, 4863));
    expect(level.source, LevelSource.usgs);
    expect(level.useUntil!.difference(level.setAt), const Duration(hours: 168));
    expect(wait, isNotNull);
    expect(answers['shadow-mountain']!.level!.source, LevelSource.state);
  });

  test('takes a level with its source, its times, and the wait', () async {
    final (:level, :wait) = (await told(gaugeLevel(4861.745)))!;

    expect(level!.feet, 4861.745);
    expect(level.source, LevelSource.usgs);
    expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
    expect(level.useUntil, noon.add(const Duration(days: 6)));
    expect(wait, const Duration(minutes: 15));
  });

  group('Navajo, from the Army Corps of Engineers,', () {
    final navajo = bundledInfo('navajo');

    Future<GaugeAnswer> toldOfNavajo(Map<String, Object?> lake) async =>
        (await fetch(
          () async => http.Response(
            gaugeBody({'navajo': lake, 'pueblo': gaugeLevel(4861.7)}),
            200,
          ),
          of: [navajo, bundledInfo('pueblo')],
        ))!.lakes['navajo']!;

    test('has its level, its source, and the wait', () async {
      final (:level, :wait) = await toldOfNavajo({
        ...gaugeLevel(6076.61, source: 'usace'),
        'use_until': '2027-06-02T11:40:00Z',
      });

      expect(level!.feet, 6076.61);
      expect(level.source, LevelSource.usace);
      expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
      expect(level.useUntil, DateTime.utc(2027, 6, 2, 11, 40));
      expect(wait, const Duration(minutes: 15));
    });

    test('has only a wait when the server has an error for it', () async {
      expect(await toldOfNavajo(gaugeError('READINGS_NOT_TRUSTED')), (
        level: null,
        wait: const Duration(hours: 1),
      ));
    });

    test('keeps a level that comes beside an error', () async {
      final (:level, :wait) = await toldOfNavajo({
        ...gaugeLevel(6076.61, source: 'usace')..remove('refresh_after'),
        ...gaugeError('UPSTREAM_UNAVAILABLE'),
      });

      expect((level!.feet, level.source), (6076.61, LevelSource.usace));
      expect(wait, const Duration(hours: 1));
    });
  });

  for (final (id, level, refused) in [
    // The first refused is what the gauge itself says of that level, where the
    // server adds the zero to it.
    ('clear-creek', 8861.44, [30.24, 8839.1, 8883.1]),
    ('lake-isabel', 8476.39, [72.89, 8453.4, 8477.6]),
    // Where the gauge sits flat.
    ('pinewood', 6571.73, [6555.6, 6555.9, 6581.1]),
  ]) {
    test('takes an elevation in the range of $id, and no other', () async {
      final lake = bundledInfo(id);
      Future<double?> taken(double feet) async => (await fetch(
        () async => http.Response(
          gaugeBody({id: gaugeLevel(feet, source: 'state')}),
          200,
        ),
        of: [lake],
      ))!.lakes[id]!.level?.feet;

      for (final feet in [level, lake.minLevelFt, lake.maxLevelFt]) {
        expect(await taken(feet), feet);
      }
      for (final feet in refused) {
        expect(await taken(feet), isNull, reason: '$feet');
      }
    });
  }

  test('knows every source the server can name', () async {
    for (final (name, source) in [
      ('usgs', LevelSource.usgs),
      ('state', LevelSource.state),
      ('usace', LevelSource.usace),
    ]) {
      final answer = await told(gaugeLevel(4861.7, source: name));
      expect(answer!.level!.source, source, reason: name);
    }
  });

  group('a level that comes with trouble', () {
    for (final error in ['UPSTREAM_UNAVAILABLE', 'INTERNAL_ERROR', 'NEW']) {
      test('($error) is still used, and the wait is of the error', () async {
        final (:level, :wait) = (await told({
          ...gaugeLevel(4861.7)..remove('refresh_after'),
          ...gaugeError(error),
        }))!;

        expect(level!.feet, 4861.7);
        expect(wait, const Duration(hours: 1));
      });
    }
  });

  for (final error in [
    'UPSTREAM_UNAVAILABLE',
    'READINGS_NOT_TRUSTED',
    'INTERNAL_ERROR',
    'NEW',
  ]) {
    test('$error alone is no level, with a wait', () async {
      expect(await told(gaugeError(error)), (
        level: null,
        wait: const Duration(hours: 1),
      ));
    });
  }

  test('a first attempt under way is no level, with a wait', () async {
    expect(await told({'refresh_after': '2027-06-01T12:01:00Z'}), (
      level: null,
      wait: const Duration(minutes: 1),
    ));
  });

  group('gives no level', () {
    for (final (name, change) in <(String, Map<String, Object?>)>[
      (
        'in meters',
        {
          'water': {'level': 4861.7, 'unit': 'm'},
        },
      ),
      (
        'with no unit',
        {
          'water': {'level': 4861.7},
        },
      ),
      (
        'that is text',
        {
          'water': {'level': '4861.7', 'unit': 'ft'},
        },
      ),
      (
        'under the range of the lake',
        {
          'water': {'level': 4751.6, 'unit': 'ft'},
        },
      ),
      (
        'over the range of the lake',
        {
          'water': {'level': 4898.8, 'unit': 'ft'},
        },
      ),
      ('from a source it does not know', {'source': 'sonar'}),
      // It would pass for one that the user entered.
      ('from a source called typed', {'source': 'typed'}),
      ('with no source', {'source': null}),
      ('with no time', {'read_at': null}),
      ('with a time that has no offset', {'read_at': '2027-06-01T11:40:00'}),
      ('with no end', {'use_until': null}),
    ]) {
      test('$name, but keeps the wait', () async {
        expect(await told({...gaugeLevel(4861.7), ...change}), (
          level: null,
          wait: const Duration(minutes: 15),
        ));
      });
    }
  });

  test('gives no level that has ended by the time of the server', () async {
    Future<SavedLevel?> until(String end, {String? readAt}) async =>
        (await told({
          ...gaugeLevel(4861.7),
          'use_until': end,
          'read_at': ?readAt,
        }))!.level;

    expect(await until('2027-06-01T12:00:00Z'), isNotNull);
    expect(await until('2027-06-01T11:59:59Z'), isNull);
    // Past the limit of the lake, whatever the server says.
    expect(
      await until('2027-06-09T12:00:00Z', readAt: '2027-05-25T11:59:59Z'),
      isNull,
    );
  });

  test('takes a level at either end of the range', () async {
    for (final feet in [4751.7, 4898.7]) {
      expect((await told(gaugeLevel(feet)))!.level!.feet, feet);
    }
  });

  test('has no wait when the server gives no time for it', () async {
    for (final time in [null, 'soon', 5]) {
      final answer = await told({...gaugeLevel(4861.7), 'refresh_after': time});
      expect(answer!.level!.feet, 4861.7);
      expect(answer.wait, isNull);
    }
  });

  test('waits no longer than the level lasts', () async {
    final answer = await told({
      ...gaugeLevel(4861.7),
      'use_until': '2027-06-01T12:10:00Z',
    });
    expect(answer!.wait, const Duration(minutes: 10, seconds: 1));
  });

  test('waits a minute at least', () async {
    for (final time in ['2027-06-01T11:59:00Z', '2027-06-01T12:00:30Z']) {
      final answer = await told({...gaugeLevel(4861.7), 'refresh_after': time});
      expect(answer!.wait, const Duration(minutes: 1));
    }
  });

  test('leaves out a lake the answer lacks, or has wrong', () async {
    for (final lake in [null, 'text', 4861.7, <Object?>[]]) {
      expect(await told(lake), isNull);
    }
    final body = gaugeBody({'other-lake': gaugeLevel(4861.7)});
    expect((await fetch(() async => http.Response(body, 200)))!.lakes, isEmpty);
  });

  group('the age of a level', () {
    const day = Duration(days: 1);

    test('is told by the time of the server, whatever the clock', () async {
      for (final (off, behind) in [
        (-day * 3, day * 3),
        (Duration.zero, Duration.zero),
        // Setting it right would make a level last too long.
        (day * 2, Duration.zero),
      ]) {
        final now = noon.add(off);
        final body = gaugeBody({'test-lake': gaugeLevel(4861.7)});
        final answers = (await fetch(
          () async => http.Response(body, 200),
          now: now,
        ))!;
        final level = answers.lakes['test-lake']!.level!;

        expect(answers.behind, behind);
        expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
        expect(level.useUntil, noon.add(day * 6));
      }
    });

    test('can be told from an answer with no lakes', () async {
      for (final lakes in ['', ', "lakes": []', ', "lakes": null']) {
        final answers = (await fetch(
          () async => http.Response('{"now": "$_now"$lakes}', 200),
          now: noon.subtract(day),
        ))!;
        expect(answers.behind, day);
        expect(answers.lakes, isEmpty);
      }
    });

    test('does not change the wait', () async {
      for (final off in [day, -day]) {
        final answer = await told(gaugeLevel(4861.7), now: noon.add(off));
        expect(answer!.wait, const Duration(minutes: 15));
      }
    });
  });

  for (final (name, answer) in <(String, Future<http.Response> Function())>[
    ('no connection', () => throw http.ClientException('offline')),
    ('a failed handshake', () => throw const HandshakeException()),
    ('a refusal', () async => http.Response('', 403)),
    ('no such page', () async => http.Response('', 404)),
    ('too many requests', () async => http.Response('', 429)),
    ('a redirect', () async => http.Response('', 302)),
    ('a server error', () async => http.Response('', 500)),
    ('a page that is not JSON', () async => http.Response('<html>', 200)),
    ('an empty page', () async => http.Response('', 200)),
    ('a list', () async => http.Response('[]', 200)),
    // Without it no age can be told.
    (
      "no time of the server's",
      () async => http.Response(
        jsonEncode({
          'lakes': {'test-lake': gaugeLevel(4861.7)},
        }),
        200,
      ),
    ),
  ]) {
    test('gives nothing after $name, asked once', () async {
      expect(await fetch(answer), isNull);
      expect(asked, hasLength(1));
      expect(open, 0);
    });
  }

  for (final status in [203, 404, 500]) {
    test('takes no level from an answer with status $status', () async {
      final body = gaugeBody({'test-lake': gaugeLevel(4861.7)});
      expect(await fetch(() async => http.Response(body, status)), isNull);
    });
  }

  testWidgets('gives up after 20 seconds', (tester) async {
    var done = false;
    final result = fetch(() => Completer<http.Response>().future)
        .whenComplete(() => done = true);

    // Not gaugeTimeout, which would then agree with itself.
    await tester.pump(const Duration(seconds: 20, milliseconds: -1));
    expect(done, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(done, isTrue);
    expect(await result, isNull);
    expect(open, 0);
  });
}

const _now = '2027-06-01T12:00:00Z';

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
