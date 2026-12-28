import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_rotation_sensor/flutter_rotation_sensor.dart';
import 'package:geolocator/geolocator.dart';

import 'heading.dart';
import 'height.dart';
import 'level.dart';

enum NoFixReason { waiting, locationOff, permissionDenied, approximateOnly }

sealed class LocationUpdate {
  const LocationUpdate();
}

class GotFix extends LocationUpdate {
  const GotFix(this.fix);

  final Fix fix;
}

class NoFix extends LocationUpdate {
  const NoFix(this.reason);

  final NoFixReason reason;
}

/// Latitude, longitude, and ellipsoidal height in metres, separated by commas.
/// For trying the app away from the lake.
const _fakeFix = String.fromEnvironment('FAKE_FIX');

const _retry = Duration(seconds: 2);

// Provisional.
const maxFixAge = Duration(seconds: 15);

/// Fixes for as long as someone listens, with the reason whenever there are
/// none. Settings changed while the app is open are picked up by the retry.
Stream<LocationUpdate> locationUpdates() async* {
  if (!kReleaseMode && _fakeFix.isNotEmpty) {
    yield* Stream.periodic(
      const Duration(seconds: 1),
      (_) => GotFix(parseFakeFix(_fakeFix, DateTime.now())),
    );
    return;
  }
  var asked = false;
  while (true) {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        yield const NoFix(NoFixReason.locationOff);
      } else {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied && !asked) {
          asked = true;
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          yield const NoFix(NoFixReason.permissionDenied);
        } else if (await Geolocator.getLocationAccuracy() ==
            LocationAccuracyStatus.reduced) {
          yield const NoFix(NoFixReason.approximateOnly);
        } else {
          yield const NoFix(NoFixReason.waiting);
          await for (final fix in _fixes()) {
            yield GotFix(fix);
          }
        }
      }
    } on Exception catch (e) {
      // Location was switched off or revoked mid-stream. The next pass finds
      // out which and says so.
      debugPrint('Location stopped: $e');
    }
    await Future<void>.delayed(_retry);
  }
}

/// Android is read straight from its GPS because geolocator reports either
/// kind of height there without saying which, and the two are ~61 ft apart.
Stream<Fix> _fixes() => Platform.isAndroid
    ? const EventChannel('com.roguetinkerer.sonar/gps')
          .receiveBroadcastStream()
          .map((event) => fixFromAndroid(event as Map))
    : fixesFromApple(
        Geolocator.getPositionStream(
          locationSettings: AppleSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            activityType: ActivityType.otherNavigation,
            allowBackgroundLocationUpdates: false,
          ),
        ),
        DateTime.now,
      );

/// Reads a fix sent by `MainActivity`, whose height is always ellipsoidal.
Fix fixFromAndroid(Map<Object?, Object?> gps) {
  final heightM = gps['height'] as double?;
  return Fix(
    time: DateTime.fromMillisecondsSinceEpoch(gps['time'] as int, isUtc: true),
    lat: gps['lat'] as double,
    lon: gps['lon'] as double,
    accuracyM: gps['accuracy'] as double?,
    height: heightM == null ? null : Height.ellipsoidal(heightM),
    heightAccuracyM: gps['height_accuracy'] as double?,
    speedMps: gps['speed'] as double?,
    courseDeg: gps['course'] as double?,
  );
}

/// iOS can open a stream with a cached position, and a fix counts as fresh from
/// when it arrives. It marks an invalid position with a negative accuracy.
Stream<Fix> fixesFromApple(
  Stream<Position> positions,
  DateTime Function() now,
) => positions
    .where(
      (position) =>
          position.accuracy >= 0 &&
          now().difference(position.timestamp) <= maxFixAge,
    )
    .map(fixFromApple);

/// Reads an iPhone fix, whose height is always above mean sea level.
Fix fixFromApple(Position position) => Fix(
  time: position.timestamp,
  lat: position.latitude,
  lon: position.longitude,
  accuracyM: position.hasAccuracy ? position.accuracy : null,
  height: position.hasAltitude ? Height.meanSeaLevel(position.altitude) : null,
  heightAccuracyM: position.hasAltitudeAccuracy
      ? position.altitudeAccuracy
      : null,
  speedMps: position.hasSpeed ? position.speed : null,
  // iOS marks an unknown course with a negative number.
  courseDeg: position.hasHeading && position.heading >= 0
      ? position.heading
      : null,
);

Fix parseFakeFix(String text, DateTime time) {
  final [lat, lon, heightM] = text.split(',').map(double.parse).toList();
  return Fix(
    time: time,
    lat: lat,
    lon: lon,
    accuracyM: 5,
    height: Height.ellipsoidal(heightM),
    speedMps: 0,
  );
}

/// Where the phone points, in degrees from magnetic north.
Stream<double> compassUpdates() =>
    RotationSensor.orientationStreamIn(ReferenceFrame.magneticNorth)
        .map(compassFromOrientation);

double compassFromOrientation(OrientationEvent event) {
  // The columns are the phone's right, top, and screen directions. The rows
  // are east, north, and up.
  final matrix = event.rotationMatrix;
  return compassDegrees(
    topEast: matrix.b,
    screenEast: matrix.c,
    topNorth: matrix.e,
    screenNorth: matrix.f,
  );
}
