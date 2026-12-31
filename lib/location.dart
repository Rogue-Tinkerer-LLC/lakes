import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_rotation_sensor/flutter_rotation_sensor.dart';
import 'package:geolocator/geolocator.dart';

import 'heading.dart';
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

/// For trying the app away from the lake: `38.27,-104.78`, or
/// `38.27,-104.78,0,12,300` for a boat that reports 12 mph on a course of 300
/// degrees from true north. See [parseFakeFix].
const _fakeFix = String.fromEnvironment('FAKE_FIX');

const _retry = Duration(seconds: 2);

// Provisional.
const maxFixAge = Duration(seconds: 15);

/// Fixes for as long as someone listens, with the reason whenever there are
/// none. Settings changed while the app is open are picked up by the retry,
/// which rests while the app is off screen.
Stream<LocationUpdate> locationUpdates({String fakeFix = _fakeFix}) async* {
  if (!kReleaseMode && fakeFix.isNotEmpty) {
    if (parseFakeFix(fakeFix, DateTime.now()) != null) {
      yield* Stream.periodic(
        const Duration(seconds: 1),
        (_) => GotFix(parseFakeFix(fakeFix, DateTime.now())!),
      );
      return;
    }
    debugPrint('Ignoring a malformed FAKE_FIX: $fakeFix');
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
      debugPrint('Location stopped: $e');
      // Said before the wait, so that no old depth stays up through it.
      yield NoFix(_failureReason(e));
    }
    await Future<void>.delayed(_retry);
    await inView();
  }
}

bool get _hidden => switch (WidgetsBinding.instance.lifecycleState) {
  AppLifecycleState.hidden || AppLifecycleState.paused => true,
  _ => false,
};

/// True at once with the app on screen, or else as soon as it is back. False if
/// [closed] ends before that.
Future<bool> inView({Future<void>? closed}) async {
  if (!_hidden) return true;
  final shown = Completer<bool>();
  final lifecycle = AppLifecycleListener(onShow: () => shown.complete(true));
  final back = await Future.any([
    shown.future,
    if (closed != null) closed.then((_) => false),
  ]);
  lifecycle.dispose();
  return back;
}

/// The codes are the ones `MainActivity` sends. An error that names no cause
/// reads as waiting, since the next pass tries again.
NoFixReason _failureReason(Exception error) => switch (error) {
  PlatformException(code: 'off') ||
  LocationServiceDisabledException() => NoFixReason.locationOff,
  PlatformException(code: 'denied') ||
  PermissionDeniedException() => NoFixReason.permissionDenied,
  _ => NoFixReason.waiting,
};

/// Android is read straight from its GPS, by `MainActivity`.
Stream<Fix> _fixes() => Platform.isAndroid
    ? const EventChannel('com.roguetinkerer.lakes/gps')
          .receiveBroadcastStream()
          .map((event) => fixFromAndroid(event as Map))
    : _whilePrecise(
        fixesFromApple(
          Geolocator.getPositionStream(
            locationSettings: AppleSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              activityType: ActivityType.otherNavigation,
              allowBackgroundLocationUpdates: false,
            ),
          ),
          DateTime.now,
        ),
      );

/// iPhone raises no error and keeps the stream open when Precise Location is
/// switched off. Ends [fixes] then, so that the retry says so.
Stream<Fix> _whilePrecise(Stream<Fix> fixes) {
  final checked = StreamController<Fix>();
  checked.onListen = () {
    var sharp = false;
    final subscription = fixes.listen(
      (fix) {
        sharp |= (fix.accuracyM ?? double.infinity) <= maxNearbyRadiusM;
        checked.add(fix);
      },
      onError: checked.addError,
      onDone: checked.close,
    );
    // A timer, since an approximate stream can go minutes without a fix.
    final check = Timer.periodic(_retry, (_) async {
      if (_hidden) return;
      final ask = !sharp;
      sharp = false;
      try {
        if (ask &&
            await Geolocator.getLocationAccuracy() ==
                LocationAccuracyStatus.reduced) {
          subscription.cancel();
          checked.close();
        }
      } on Exception catch (e) {
        debugPrint('Accuracy unknown until the next look: $e');
      }
    });
    checked.onCancel = () {
      check.cancel();
      return subscription.cancel();
    };
  };
  return checked.stream;
}

/// Reads a fix sent by `MainActivity`.
Fix fixFromAndroid(Map<Object?, Object?> gps) => Fix(
  time: DateTime.fromMillisecondsSinceEpoch(gps['time'] as int, isUtc: true),
  lat: gps['lat'] as double,
  lon: gps['lon'] as double,
  accuracyM: gps['accuracy'] as double?,
  speedMps: gps['speed'] as double?,
  courseDeg: gps['course'] as double?,
);

/// iOS can open a stream with a cached position, and a fix counts as fresh from
/// when it arrives. It marks an invalid position with a negative accuracy.
Stream<Fix> fixesFromApple(
  Stream<Position> positions,
  DateTime Function() now,
) => positions
    .where(
      (position) =>
          position.accuracy >= 0 &&
          now().difference(position.timestamp).abs() <= maxFixAge,
    )
    .map(fixFromApple);

Fix fixFromApple(Position position) => Fix(
  time: position.timestamp,
  lat: position.latitude,
  lon: position.longitude,
  accuracyM: position.hasAccuracy ? position.accuracy : null,
  speedMps: position.hasSpeed ? position.speed : null,
  // iOS marks an unknown course with a negative course or a negative accuracy.
  courseDeg:
      position.hasHeading &&
          position.heading >= 0 &&
          position.headingAccuracy >= 0
      ? position.heading
      : null,
);

/// Latitude, longitude, a height that is ignored, speed in mph, and course in
/// degrees clockwise from true north. All after the longitude can be left out.
/// The position stays put, whatever the speed. Null when [text] is malformed.
Fix? parseFakeFix(String text, DateTime time) {
  final values = text.split(',').map(double.tryParse).toList();
  if (values.length < 2 || values.contains(null)) return null;
  final [lat!, lon!, ...] = values;
  return Fix(
    time: time,
    lat: lat,
    lon: lon,
    accuracyM: 5,
    speedMps: (values.elementAtOrNull(3) ?? 0) / mphPerMps,
    courseDeg: values.elementAtOrNull(4),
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
