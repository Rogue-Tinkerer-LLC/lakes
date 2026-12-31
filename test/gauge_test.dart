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

  Future<Map<String, GaugeAnswer>> fetch(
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
      ))['test-lake'];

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
    final answers = await fetch(
      () async => http.Response(body, 200),
      of: [
        for (final id in ['blue-mesa', 'pueblo', 'shadow-mountain'])
          bundledInfo(id),
      ],
      now: DateTime.utc(2027),
    );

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

  test('leaves out a lake the answer lacks, or has wrong', () async {
    for (final lake in [null, 'text', 4861.7, <Object?>[]]) {
      expect(await told(lake), isNull);
    }
    final body = gaugeBody({'other-lake': gaugeLevel(4861.7)});
    expect(await fetch(() async => http.Response(body, 200)), isEmpty);
  });

  group('the age of a level', () {
    const day = Duration(days: 1);
    const week = Duration(days: 7);

    test('is right by a slow clock, and stays so', () async {
      final slow = noon.subtract(day * 3);
      final level = (await told(gaugeLevel(4861.7), now: slow))!.level!;

      expect(slow.difference(level.setAt), const Duration(minutes: 20));
      expect(level.isFresh(slow.add(day * 6), week), isTrue);
      const second = Duration(seconds: 1);
      expect(level.isFresh(slow.add(day * 6 + second), week), isFalse);
      // Too old, and never too new, once the clock is set right.
      expect(level.isFresh(noon.add(day * 3 + second), week), isFalse);
    });

    test('is never too low by a fast clock, even once it is right', () async {
      final fast = noon.add(day * 2);
      final level = (await told(gaugeLevel(4861.7), now: fast))!.level!;

      expect(level.setAt, noon.subtract(const Duration(minutes: 20)));
      expect(level.useUntil, noon.add(day * 6));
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
    ('no lakes', () async => http.Response('{"now": "$_now"}', 200)),
    (
      'lakes in a list',
      () async => http.Response('{"now": "$_now", "lakes": []}', 200),
    ),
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
      expect(await fetch(answer), isEmpty);
      expect(asked, hasLength(1));
      expect(open, 0);
    });
  }

  testWidgets('gives up after 20 seconds', (tester) async {
    var done = false;
    final result = fetch(() => Completer<http.Response>().future)
        .whenComplete(() => done = true);

    await tester.pump(gaugeTimeout - const Duration(milliseconds: 1));
    expect(done, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(done, isTrue);
    expect(await result, isEmpty);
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
