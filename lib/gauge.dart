import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'lake.dart';
import 'level.dart';

/// Our own server, which reads the gauges and decides each lake's level. One
/// answer holds every lake, so asking does not say which one is on screen.
final gaugeUrl = Uri.https('lakes.roguetinkerer.com', '/v1/levels');

/// The server can take 8 seconds, and a weak signal adds its own.
const gaugeTimeout = Duration(seconds: 20);

/// The server's own times are never closer. Without a least wait, a wrong one
/// would have the app ask every second.
const shortestWait = Duration(minutes: 1);

/// What the server said of one lake. The level is null when it gave none that
/// can be used, and the wait before asking again when it gave no time for that.
typedef GaugeAnswer = ({SavedLevel? level, Duration? wait});

/// What it said of each lake, by id, and how far the phone's clock is behind
/// its own. That is zero for a clock that is ahead.
typedef GaugeAnswers = ({Duration behind, Map<String, GaugeAnswer> lakes});

/// The server's answer about the [lakes]. Null when it cannot be reached or
/// makes no sense, since there is always another way to get a level.
Future<GaugeAnswers?> fetchGaugeLevels(
  List<LakeInfo> lakes, {
  http.Client Function() newClient = http.Client.new,
  DateTime Function() now = DateTime.now,
}) async {
  http.Client? client;
  try {
    client = newClient();
    // No other host is ever contacted, so a redirect counts as a failure.
    final request = http.Request('GET', gaugeUrl)..followRedirects = false;
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(gaugeTimeout);
    if (response.statusCode != 200) return null;
    return parseGaugeLevels(response.body, lakes, now());
  } on Exception catch (e) {
    debugPrint('No levels from ${gaugeUrl.host}: $e');
    return null;
  } finally {
    client?.close();
  }
}

/// The answers in [body], which came at [now] by the phone's clock. Null
/// without the server's own time. That alone still tells of the clock.
GaugeAnswers? parseGaugeLevels(
  String body,
  List<LakeInfo> lakes,
  DateTime now,
) {
  final Object? answer = jsonDecode(body);
  if (answer is! Map<String, Object?>) return null;
  final serverNow = _time(answer['now']);
  if (serverNow == null) return null;
  final answers = switch (answer['lakes']) {
    final Map<String, Object?> lakes => lakes,
    _ => const <String, Object?>{},
  };
  return (
    behind: serverNow.isAfter(now) ? serverNow.difference(now) : Duration.zero,
    lakes: {
      for (final lake in lakes)
        if (answers[lake.id] case final Map<String, Object?> answer)
          lake.id: _answer(answer, lake, serverNow),
    },
  );
}

GaugeAnswer _answer(
  Map<String, Object?> answer,
  LakeInfo lake,
  DateTime serverNow,
) {
  final level = _level(answer, lake, serverNow);
  var next = _time(answer['try_again_after'] ?? answer['refresh_after']);
  // Once the level has ended, if that is sooner.
  final end = level?.endsAt(lake.maxLevelAge).add(const Duration(seconds: 1));
  if (next != null && end != null && end.isBefore(next)) next = end;
  final wait = next?.difference(serverNow);
  return (
    level: level,
    wait: wait != null && wait < shortestWait ? shortestWait : wait,
  );
}

/// An error can come beside a level that is still good, so it is not looked at.
SavedLevel? _level(
  Map<String, Object?> answer,
  LakeInfo lake,
  DateTime serverNow,
) {
  if (answer
      case {
        'water': {'level': final num feet, 'unit': 'ft'},
        'source': final String name,
      }
      when feet >= lake.minLevelFt && feet <= lake.maxLevelFt) {
    final source = switch (name) {
      'usgs' => LevelSource.usgs,
      'state' => LevelSource.state,
      'usace' => LevelSource.usace,
      // Nothing true could be shown of where it came from.
      _ => null,
    };
    final readAt = _time(answer['read_at']);
    final useUntil = _time(answer['use_until']);
    if (source == null || readAt == null || useUntil == null) return null;
    final level = SavedLevel(
      feet.toDouble(),
      source,
      readAt,
      useUntil: useUntil,
    );
    return level.isFresh(serverNow, lake.maxLevelAge) ? level : null;
  }
  return null;
}

/// Only a time with an offset parses as UTC.
DateTime? _time(Object? text) => switch (text) {
  final String text => switch (DateTime.tryParse(text)) {
    final time? when time.isUtc => time,
    _ => null,
  },
  _ => null,
};
