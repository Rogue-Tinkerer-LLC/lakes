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

/// What the server said of one lake. The level is null when it gave none that
/// can be used, and the wait before asking again when it gave no time for that.
typedef GaugeAnswer = ({SavedLevel? level, Duration? wait});

/// The server's answer for each of the [lakes], by id. Empty when it cannot be
/// reached or makes no sense, since there is always another way to get a level.
Future<Map<String, GaugeAnswer>> fetchGaugeLevels(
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
    if (response.statusCode != 200) return const {};
    return parseGaugeLevels(response.body, lakes, now());
  } on Exception catch (e) {
    debugPrint('No levels from ${gaugeUrl.host}: $e');
    return const {};
  } finally {
    client?.close();
  }
}

/// The answers in [body], which came at [now] by the phone's clock.
Map<String, GaugeAnswer> parseGaugeLevels(
  String body,
  List<LakeInfo> lakes,
  DateTime now,
) {
  if (jsonDecode(body) case {
    'now': final String serverTime,
    'lakes': final Map<String, Object?> answers,
  }) {
    if (_time(serverTime) case final serverNow?) {
      return {
        for (final lake in lakes)
          if (answers[lake.id] case final Map<String, Object?> answer)
            lake.id: (
              level: _level(answer, lake, serverNow, now),
              wait: _time(answer['try_again_after'] ?? answer['refresh_after'])
                  ?.difference(serverNow),
            ),
      };
    }
  }
  return const {};
}

/// An error can come beside a level that is still good, so it is not looked at.
SavedLevel? _level(
  Map<String, Object?> answer,
  LakeInfo lake,
  DateTime serverNow,
  DateTime now,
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
      // Nothing true could be shown of where it came from.
      _ => null,
    };
    final readAt = _time(answer['read_at']);
    final useUntil = _time(answer['use_until']);
    if (source == null || readAt == null || useUntil == null) return null;
    // By a slow clock an old level would pass for current, so its times are
    // moved back as far as the clock is behind. By a fast one it only looks
    // older, and moving its times ahead would make it last too long once the
    // clock is set right.
    final behind = serverNow.isAfter(now)
        ? serverNow.difference(now)
        : Duration.zero;
    final level = SavedLevel(
      feet.toDouble(),
      source,
      readAt.subtract(behind),
      useUntil: useUntil.subtract(behind),
    );
    // An ended one must not take the place of a saved one that is still good.
    return level.isFresh(serverNow.subtract(behind), lake.maxLevelAge)
        ? level
        : null;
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
