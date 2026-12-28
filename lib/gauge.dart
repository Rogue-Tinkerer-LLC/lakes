import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'lake.dart';
import 'level.dart';

const gaugeTimeout = Duration(seconds: 10);

/// How far back to ask and to count. Faults have lasted almost a day, so a shorter history
/// could be mostly fault.
const _history = Duration(days: 3);

const _recentCount = 8;

/// Two days' worth, so that a day of fault is not most of them in a gappy feed.
const _minReadings = 192;
const _maxRecentAge = Duration(hours: 24);

/// More than [_maxAheadCount] readings over [_maxAhead] after now mean the
/// phone's clock is slow, and an old level would pass for current.
const _maxAhead = Duration(hours: 1);
const _maxAheadCount = 8;

/// The most the lake moves in the history. It rose 7.4 ft in its fastest week.
const _maxJumpFt = 3.0;

typedef GaugeReading = ({DateTime time, double feet});

/// The U.S. Geological Survey's readings of its gauge for the last few days.
Uri usgsUrl(DateTime now) {
  final start = now.toUtc().subtract(_history);
  return Uri.https(
    'api.waterdata.usgs.gov',
    '/ogcapi/v1/collections/continuous/items',
    {
      'f': 'json',
      'monitoring_location_id': 'USGS-07099350',
      // Feet above NGVD 1929, like the survey.
      'parameter_code': '62614',
      'datetime': '${start.toIso8601String().substring(0, 10)}T00:00:00Z/..',
      'properties': 'time,value,unit_of_measure',
      'skipGeometry': 'true',
      // More than the history holds, so that it all comes on one page.
      'limit': '1000',
    },
  );
}

/// The same gauge's readings as the state passes them on.
Uri stateUrl(DateTime now) {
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

/// Looks up the water level from the USGS, and from the state when that gives
/// nothing usable, unless the USGS shows the phone's clock is slow. Null when both fail in any way at all, since there is always
/// another way to get a level.
Future<SavedLevel?> fetchGaugeLevel(
  Lake lake, {
  http.Client Function() newClient = http.Client.new,
  DateTime Function() now = DateTime.now,
}) async {
  for (final (source, url, parse) in [
    (LevelSource.usgs, usgsUrl, parseUsgs),
    (LevelSource.state, stateUrl, parseState),
  ]) {
    final body = await _get(url(now()), newClient);
    if (body == null) continue;
    try {
      final readings = parse(body);
      // The state runs behind the USGS, so it could pass where the USGS did not.
      if (_clockIsSlow(readings, now())) return null;
      final level = chooseGaugeLevel(
        readings,
        source: source,
        now: now(),
        minFt: lake.minLevelFt,
        maxFt: lake.maxLevelFt,
      );
      if (level != null) return level;
    } on FormatException catch (e) {
      debugPrint('Not a gauge response: $e');
    }
  }
  return null;
}

Future<String?> _get(Uri url, http.Client Function() newClient) async {
  http.Client? client;
  try {
    client = newClient();
    // No other host is ever contacted, so a redirect counts as a failure.
    final request = http.Request('GET', url)..followRedirects = false;
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(gaugeTimeout);
    return response.statusCode == 200 ? response.body : null;
  } on Exception catch (e) {
    debugPrint('No answer from ${url.host}: $e');
    return null;
  } finally {
    client?.close();
  }
}

/// Every well-formed reading in a USGS response, in the order given.
List<GaugeReading> parseUsgs(String body) => switch (jsonDecode(body)) {
  {'features': final List<Object?> rows} => [
    for (final row in rows)
      if (row case {
        'properties': {
          'time': final String time,
          'value': final String value,
          'unit_of_measure': 'ft',
        },
      })
        if ((DateTime.tryParse(time), double.tryParse(value))
            case (final time?, final feet?) when time.isUtc)
          (time: time, feet: feet),
  ],
  _ => const [],
};

/// Every well-formed reading in a state response, in the order given.
List<GaugeReading> parseState(String body) => switch (jsonDecode(body)) {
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

bool _clockIsSlow(List<GaugeReading> readings, DateTime now) {
  final latest = now.add(_maxAhead);
  return readings.where((reading) => reading.time.isAfter(latest)).length >
      _maxAheadCount;
}

/// The water level from the newest readings, or null when they cannot be
/// trusted.
///
/// Either feed can carry lone spikes, and also hold a wrong value for most of a
/// day. The median of the newest readings settles the first. Comparing it with
/// the median of the whole history catches the second.
SavedLevel? chooseGaugeLevel(
  List<GaugeReading> readings, {
  required LevelSource source,
  required DateTime now,
  required double minFt,
  required double maxFt,
}) {
  if (_clockIsSlow(readings, now)) return null;
  final earliest = now.subtract(_history);
  // By time, since the state's feed can repeat one. The last one replaces the
  // others before the range is checked, as it may be their correction.
  final byTime = {for (final reading in readings) reading.time: reading};
  final usable = [
    for (final reading in byTime.values)
      if (reading.feet >= minFt &&
          reading.feet <= maxFt &&
          !reading.time.isAfter(now) &&
          !reading.time.isBefore(earliest))
        reading,
  ]..sort((a, b) => a.time.compareTo(b.time));
  if (usable.length < _minReadings) return null;
  final recent = usable.sublist(usable.length - _recentCount);
  if (now.difference(recent.first.time) >= _maxRecentAge) return null;
  final feet = median([for (final reading in recent) reading.feet]);
  final usual = median([for (final reading in usable) reading.feet]);
  if ((feet - usual).abs() > _maxJumpFt) return null;
  return SavedLevel(feet, source, recent.last.time);
}
