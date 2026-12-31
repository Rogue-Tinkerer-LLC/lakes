import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_rotation_sensor/flutter_rotation_sensor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lakes/level.dart';
import 'package:lakes/location.dart';

import 'fixtures.dart';

/// A phone with location on and allowed, whose position stream never ends.
class FakeGeolocator extends GeolocatorPlatform {
  LocationAccuracyStatus accuracy = LocationAccuracyStatus.precise;
  int accuracyChecks = 0;
  Exception? permissionError;
  Exception? accuracyError;
  final _positions = StreamController<Position>.broadcast();

  void send({required double accuracy}) => _positions.add(
    Position.fromMap({
      'latitude': 38.27,
      'longitude': -104.78,
      'accuracy': accuracy,
      'timestamp': DateTime.now().millisecondsSinceEpoch.toDouble(),
    }),
  );

  void fail(Exception error) => _positions.addError(error);

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async {
    if (permissionError case final error?) throw error;
    return LocationPermission.whileInUse;
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async {
    accuracyChecks++;
    if (accuracyError case final error?) throw error;
    return accuracy;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      _positions.stream;
}

void main() {
  group('fixFromAndroid', () {
    test('reads every field, and ignores the height', () {
      final fix = fixFromAndroid({
        'time': noon.millisecondsSinceEpoch,
        'lat': 38.27,
        'lon': -104.78,
        'accuracy': 4.0,
        'height': 1463.3,
        'height_accuracy': 6.0,
        'speed': 9.0,
        'course': 274.0,
      });

      expect(fix.time, noon);
      expect(fix.lat, 38.27);
      expect(fix.lon, -104.78);
      expect(fix.accuracyM, 4);
      expect(fix.speedMps, 9);
      expect(fix.courseDeg, 274);
    });

    test('leaves out what the phone did not report', () {
      final fix = fixFromAndroid({
        'time': noon.millisecondsSinceEpoch,
        'lat': 38.27,
        'lon': -104.78,
        'accuracy': null,
        'height': null,
        'height_accuracy': null,
        'speed': null,
        'course': null,
      });

      expect(fix.accuracyM, isNull);
      expect(fix.speedMps, isNull);
      expect(fix.courseDeg, isNull);
    });
  });

  group('fixFromApple', () {
    Position position({
      required bool reported,
      double heading = 274,
      double headingAccuracy = 5,
    }) => Position(
      timestamp: noon,
      latitude: 38.27,
      longitude: -104.78,
      accuracy: 4,
      altitude: 1482,
      altitudeAccuracy: 6,
      heading: heading,
      headingAccuracy: headingAccuracy,
      speed: 9,
      speedAccuracy: 1,
      hasAccuracy: reported,
      hasAltitude: reported,
      hasAltitudeAccuracy: reported,
      hasHeading: reported,
      hasSpeed: reported,
    );

    test('reads every field', () {
      final fix = fixFromApple(position(reported: true));

      expect(fix.time, noon);
      expect(fix.lat, 38.27);
      expect(fix.lon, -104.78);
      expect(fix.accuracyM, 4);
      expect(fix.speedMps, 9);
      expect(fix.courseDeg, 274);
    });

    test('leaves out what the phone did not report', () {
      final fix = fixFromApple(position(reported: false));

      expect(fix.accuracyM, isNull);
      expect(fix.speedMps, isNull);
      expect(fix.courseDeg, isNull);
    });

    test('treats a negative course as unknown', () {
      final fix = fixFromApple(position(reported: true, heading: -1));

      expect(fix.courseDeg, isNull);
    });

    test('treats a course with a negative accuracy as unknown', () {
      final fix = fixFromApple(position(reported: true, headingAccuracy: -1));

      expect(fix.courseDeg, isNull);
    });

    // Zero stands for an accuracy the phone did not report.
    for (final accuracy in [0.0, 5.0]) {
      test('keeps a course with an accuracy of $accuracy', () {
        final fix = fixFromApple(
          position(reported: true, headingAccuracy: accuracy),
        );

        expect(fix.courseDeg, 274);
      });
    }
  });

  group('fixesFromApple', () {
    Position position({Duration age = Duration.zero, double accuracy = 4}) =>
        Position.fromMap({
          'latitude': 38.27,
          'longitude': -104.78,
          'accuracy': accuracy,
          'timestamp': noon.subtract(age).millisecondsSinceEpoch.toDouble(),
        });

    Future<List<Fix>> read(Position position) =>
        fixesFromApple(Stream.value(position), () => noon).toList();

    test('drops a position older than maxFixAge', () async {
      const justOver = Duration(seconds: 15, milliseconds: 1);

      expect(await read(position(age: const Duration(minutes: 10))), isEmpty);
      expect(await read(position(age: justOver)), isEmpty);
    });

    test('keeps a position exactly maxFixAge old', () async {
      expect(await read(position(age: maxFixAge)), hasLength(1));
    });

    test('keeps a position timed slightly ahead of the clock', () async {
      const ahead = Duration(seconds: -2);

      expect(await read(position(age: ahead)), hasLength(1));
    });

    test('drops a position timed over maxFixAge ahead of the clock', () async {
      const justOver = Duration(seconds: -16);

      expect(await read(position(age: justOver)), isEmpty);
      expect(await read(position(age: const Duration(hours: -1))), isEmpty);
    });

    test('keeps a position timed exactly maxFixAge ahead', () async {
      expect(await read(position(age: -maxFixAge)), hasLength(1));
    });

    test('drops a position iOS marks as invalid', () async {
      expect(await read(position(accuracy: -1)), isEmpty);
    });

    test('keeps a position with an accuracy of zero', () async {
      expect(await read(position(accuracy: 0)), hasLength(1));
    });
  });

  // The third number was a height once, and old commands still pass it.
  for (final text in ['38.2700,-104.7800', '38.2700,-104.7800,1463.3']) {
    test('parseFakeFix reads the position in "$text"', () {
      final fix = parseFakeFix(text, noon)!;

      expect(fix.time, noon);
      expect(fix.lat, 38.27);
      expect(fix.lon, -104.78);
      expect(fix.accuracyM, 5);
      expect(fix.speedMps, 0);
      expect(fix.courseDeg, isNull);
    });
  }

  test('parseFakeFix reads a speed in mph, and a course', () {
    final fix = parseFakeFix('38.2700,-104.7800,1463.3,12,300', noon)!;

    expect(fix.lat, 38.27);
    expect(fix.lon, -104.78);
    expect(fix.speedMps, closeTo(5.36, 0.01));
    expect(fix.courseDeg, 300);
    // The course can be left out too.
    final noCourse = parseFakeFix('38.2700,-104.7800,1463.3,12', noon)!;
    expect(noCourse.speedMps, fix.speedMps);
    expect(noCourse.courseDeg, isNull);
  });

  group('locationUpdates', () {
    late FakeGeolocator geolocator;
    setUp(() => GeolocatorPlatform.instance = geolocator = FakeGeolocator());

    /// The generator sees a cancel only when a fix next reaches it.
    Future<void> stop(
      WidgetTester tester,
      StreamSubscription<LocationUpdate> subscription,
    ) async {
      unawaited(subscription.cancel());
      geolocator.send(accuracy: 4);
      await tester.pump();
    }

    // A widget test for its fake clock.
    for (final text in ['38.27', '38.27,-104.78,', '38.27,-104.78,0,fast']) {
      testWidgets('reads the GPS when FAKE_FIX is "$text"', (tester) async {
        final updates = <LocationUpdate>[];
        final subscription = locationUpdates(fakeFix: text).listen(updates.add);
        await tester.pump(const Duration(seconds: 1));
        geolocator.send(accuracy: 4);
        await tester.pump();

        expect(updates.last, isA<GotFix>());
        await stop(tester, subscription);
      });
    }

    Matcher noFix(NoFixReason reason) =>
        isA<NoFix>().having((update) => update.reason, 'reason', reason);

    // The first two are what `MainActivity` sends.
    for (final (error, reason) in [
      (PlatformException(code: 'off'), NoFixReason.locationOff),
      (PlatformException(code: 'denied'), NoFixReason.permissionDenied),
      (const LocationServiceDisabledException(), NoFixReason.locationOff),
      (const PermissionDeniedException(''), NoFixReason.permissionDenied),
      (PlatformException(code: 'no_gps'), NoFixReason.waiting),
    ]) {
      testWidgets('says at once why the stream failed with $error', (
        tester,
      ) async {
        final updates = <LocationUpdate>[];
        final subscription = locationUpdates().listen(updates.add);
        await tester.pump();
        geolocator.send(accuracy: 4);
        await tester.pump();

        geolocator.fail(error);
        await tester.pump();
        // Ending a stream waits on a future the fake clock never runs.
        await tester.runAsync(() async {});
        await tester.pump();

        expect(updates.last, noFix(reason));
        unawaited(subscription.cancel());
        await tester.pump(const Duration(seconds: 2));
      });
    }

    testWidgets('keeps reporting while the permission check throws', (
      tester,
    ) async {
      geolocator.permissionError = PlatformException(code: 'boom');
      final updates = <LocationUpdate>[];
      final subscription = locationUpdates().listen(updates.add);
      await tester.pump();

      expect(updates.single, noFix(NoFixReason.waiting));
      await tester.pump(const Duration(seconds: 2));
      expect(updates, hasLength(2));
      expect(updates.last, noFix(NoFixReason.waiting));
      unawaited(subscription.cancel());
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('says when Precise Location is switched off mid-stream', (
      tester,
    ) async {
      final updates = <LocationUpdate>[];
      final subscription = locationUpdates().listen(updates.add);
      await tester.pump();
      geolocator.send(accuracy: 4);
      await tester.pump();
      expect(updates.last, isA<GotFix>());

      // iPhone raises nothing, and the stream stays open and goes quiet.
      geolocator.accuracy = LocationAccuracyStatus.reduced;
      await tester.pump(const Duration(seconds: 4));
      // Ending a stream waits on a future the fake clock never runs.
      await tester.runAsync(() async {});
      await tester.pump(const Duration(seconds: 2));

      expect(updates.last, noFix(NoFixReason.approximateOnly));

      geolocator.accuracy = LocationAccuracyStatus.precise;
      await tester.pump(const Duration(seconds: 4));
      geolocator.send(accuracy: 4);
      await tester.pump();

      expect(updates.last, isA<GotFix>());
      await stop(tester, subscription);
    });

    testWidgets('keeps a precise stream that is too rough to use', (
      tester,
    ) async {
      final updates = <LocationUpdate>[];
      final subscription = locationUpdates().listen(updates.add);
      await tester.pump();
      for (var second = 0; second < 10; second++) {
        geolocator.send(accuracy: 500);
        await tester.pump(const Duration(seconds: 1));
      }

      expect(updates.whereType<GotFix>(), hasLength(10));
      expect(updates.whereType<NoFix>(), hasLength(1));
      await stop(tester, subscription);
    });

    testWidgets('does not ask about accuracy while the fixes are good', (
      tester,
    ) async {
      final subscription = locationUpdates().listen((_) {});
      await tester.pump();
      for (var second = 0; second < 10; second++) {
        geolocator.send(accuracy: 4);
        await tester.pump(const Duration(seconds: 1));
      }

      // Only the look before the stream is opened.
      expect(geolocator.accuracyChecks, 1);
      await stop(tester, subscription);
    });

    testWidgets('does not ask about accuracy while hidden', (tester) async {
      final subscription = locationUpdates().listen((_) {});
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(geolocator.accuracyChecks, 2);

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(minutes: 1));
      expect(geolocator.accuracyChecks, 2);

      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump(const Duration(seconds: 2));
      expect(geolocator.accuracyChecks, 3);
      await stop(tester, subscription);
    });

    testWidgets('asks about accuracy again after the check throws', (
      tester,
    ) async {
      final updates = <LocationUpdate>[];
      final subscription = locationUpdates().listen(updates.add);
      await tester.pump();
      geolocator.accuracyError = PlatformException(code: 'boom');
      await tester.pump(const Duration(seconds: 2));
      expect(geolocator.accuracyChecks, 2);
      expect(tester.takeException(), isNull);

      geolocator
        ..accuracyError = null
        ..accuracy = LocationAccuracyStatus.reduced;
      await tester.pump(const Duration(seconds: 2));
      // Ending a stream waits on a future the fake clock never runs.
      await tester.runAsync(() async {});
      await tester.pump(const Duration(seconds: 2));
      expect(updates.last, noFix(NoFixReason.approximateOnly));
      unawaited(subscription.cancel());
      await tester.pump(const Duration(seconds: 2));
    });
  });

  group('compassFromOrientation', () {
    double heading(Quaternion quaternion) => compassFromOrientation(
      OrientationEvent(quaternion: quaternion, accuracy: -1, timestamp: 0),
    );

    test('follows the top edge of a phone lying flat', () {
      final half = 90 * pi / 180 / 2;

      expect(heading(Quaternion.identity()), closeTo(0, 0.01));
      // A quarter turn clockwise seen from above.
      expect(
        heading(Quaternion(0, 0, -sin(half), cos(half))),
        closeTo(90, 0.01),
      );
    });

    test('follows the back of a phone standing upright', () {
      final half = 90 * pi / 180 / 2;

      expect(heading(Quaternion(sin(half), 0, 0, cos(half))), closeTo(0, 0.01));
    });

    /// A turn about one of the phone's axes.
    Quaternion turn(
      double degrees, {
      double x = 0,
      double y = 0,
      double z = 0,
    }) {
      final half = degrees * pi / 180 / 2;
      return Quaternion(x * sin(half), y * sin(half), z * sin(half), cos(half));
    }

    test('ignores a roll about the long axis', () {
      for (final pitch in [0.0, 45.0]) {
        for (final roll in [-30.0, 30.0]) {
          final pose = turn(-90, z: 1) * turn(pitch, x: 1) * turn(roll, y: 1);

          expect(heading(pose), closeTo(90, 0.5), reason: '$pitch, $roll');
        }
      }
    });

    test('ignores a sideways lean while upright', () {
      for (final lean in [-30.0, 30.0]) {
        final pose = turn(-90, z: 1) * turn(90, x: 1) * turn(lean, z: 1);

        expect(heading(pose), closeTo(90, 0.5), reason: '$lean');
      }
    });
  });
}
