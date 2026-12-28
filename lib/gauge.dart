import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'lake.dart';
import 'level.dart';

const gaugeTimeout = Duration(seconds: 10);

/// How far back to ask. Faults have lasted almost a day, so a shorter history
/// could be mostly fault.
const _history = Duration(days: 3);

const _recentCount = 8;
const _minReadings = 96;
const _maxRecentAge = Duration(hours: 24);

/// The most the lake moves in the history. It rose 7.4 ft in its fastest week.
const _maxJumpFt = 3.0;

typedef GaugeReading = ({DateTime time, double feet});

/// The state gauge's readings for the last few days.
Uri gaugeUrl(DateTime now) {
  // The API takes the date in Colorado, whatever the phone's time zone is. An
  // hour off in summer makes no difference here.
  final start = now.toUtc().subtract(_history + const Duration(hours: 7));
  return Uri.https(
    'dwr.state.co.us',
    '/Rest/GET/api/v2/telemetrystations/telemetrytimeseriesraw/',
    {
      'format': 'json',
      'abbrev': 'PUERESCO',
      'parameter': 'ELEV',
      'startDate': '${start.month}/${start.day}/${start.year}',
      'fields': 'measDateTime,measValue,measUnit',
      // Colorado's own time otherwise, with no offset to say so.
      'dateFormat': 'tSeparated',
    },
  );
}

/// Looks up the water level once. Null for any failure at all, since there is
/// always another way to get a level.
Future<SavedLevel?> fetchGaugeLevel(
  Lake lake, {
  http.Client Function() newClient = http.Client.new,
  DateTime Function() now = DateTime.now,
}) async {
  http.Client? client;
  try {
    client = newClient();
    // No other host is ever contacted, so a redirect counts as a failure.
    final request = http.Request('GET', gaugeUrl(now()))
      ..followRedirects = false;
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(gaugeTimeout);
    if (response.statusCode != 200) return null;
    return chooseGaugeLevel(
      parseGauge(response.body),
      now: now(),
      minFt: lake.minLevelFt,
      maxFt: lake.maxLevelFt,
    );
  } on Exception catch (e) {
    debugPrint('No gauge level: $e');
    return null;
  } finally {
    client?.close();
  }
}

/// Every well-formed reading in a response, in the order given.
List<GaugeReading> parseGauge(String body) => switch (jsonDecode(body)) {
  {'ResultList': final List<Object?> rows} => [
    for (final row in rows)
      if (row
          case {
            'measDateTime': final String time,
            'measValue': final num feet,
            'measUnit': final String unit,
          }
          when unit.toLowerCase() == 'ft')
        // Only a time with an offset parses as UTC.
        if (DateTime.tryParse(time) case final time? when time.isUtc)
          (time: time, feet: feet.toDouble()),
  ],
  _ => const [],
};

/// The water level from the newest readings, or null when they cannot be
/// trusted.
///
/// The gauge sends lone spikes, and can also hold a wrong value for most of a
/// day. The median of the newest readings settles the first. Comparing it with
/// the median of the whole history catches the second.
SavedLevel? chooseGaugeLevel(
  List<GaugeReading> readings, {
  required DateTime now,
  required double minFt,
  required double maxFt,
}) {
  final usable = [
    for (final reading in readings)
      if (reading.feet >= minFt &&
          reading.feet <= maxFt &&
          !reading.time.isAfter(now))
        reading,
  ]..sort((a, b) => a.time.compareTo(b.time));
  if (usable.length < _minReadings) return null;
  final recent = usable.sublist(usable.length - _recentCount);
  if (now.difference(recent.first.time) >= _maxRecentAge) return null;
  final feet = median([for (final reading in recent) reading.feet]);
  final usual = median([for (final reading in usable) reading.feet]);
  if ((feet - usual).abs() > _maxJumpFt) return null;
  return SavedLevel(feet, LevelSource.gauge, recent.last.time);
}
