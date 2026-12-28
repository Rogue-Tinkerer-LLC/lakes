import 'dart:math';

import 'package:flutter_rotation_sensor/flutter_rotation_sensor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sonar/depth_screen.dart';
import 'package:sonar/height.dart';
import 'package:sonar/level.dart';
import 'package:sonar/location.dart';

import 'fixtures.dart';

void main() {
  group('fixFromAndroid', () {
    test('reads every field, with an ellipsoidal height', () {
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
      expect(fix.height!.kind, HeightKind.ellipsoidal);
      expect(fix.height!.metres, 1463.3);
      expect(fix.heightAccuracyM, 6);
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
      expect(fix.height, isNull);
      expect(fix.speedMps, isNull);
      expect(fix.courseDeg, isNull);
    });
  });

  group('fixFromApple', () {
    Position position({required bool reported, double heading = 274}) =>
        Position(
          timestamp: noon,
          latitude: 38.27,
          longitude: -104.78,
          accuracy: 4,
          altitude: 1482,
          altitudeAccuracy: 6,
          heading: heading,
          headingAccuracy: 5,
          speed: 9,
          speedAccuracy: 1,
          hasAccuracy: reported,
          hasAltitude: reported,
          hasAltitudeAccuracy: reported,
          hasHeading: reported,
          hasSpeed: reported,
        );

    test('reads every field, with a mean sea level height', () {
      final fix = fixFromApple(position(reported: true));

      expect(fix.time, noon);
      expect(fix.accuracyM, 4);
      expect(fix.height!.kind, HeightKind.meanSeaLevel);
      expect(fix.height!.metres, 1482);
      expect(fix.heightAccuracyM, 6);
      expect(fix.speedMps, 9);
      expect(fix.courseDeg, 274);
    });

    test('leaves out what the phone did not report', () {
      final fix = fixFromApple(position(reported: false));

      expect(fix.accuracyM, isNull);
      expect(fix.height, isNull);
      expect(fix.heightAccuracyM, isNull);
      expect(fix.speedMps, isNull);
      expect(fix.courseDeg, isNull);
    });

    test('treats a negative course as unknown', () {
      final fix = fixFromApple(position(reported: true, heading: -1));

      expect(fix.courseDeg, isNull);
    });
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

    test('drops a position iOS marks as invalid', () async {
      expect(await read(position(accuracy: -1)), isEmpty);
    });

    test('keeps a position with an accuracy of zero', () async {
      expect(await read(position(accuracy: 0)), hasLength(1));
    });
  });

  test('parseFakeFix reads a position and an ellipsoidal height', () {
    final fix = parseFakeFix('38.2700,-104.7800,1463.3', noon);

    expect(fix.time, noon);
    expect(fix.lat, 38.27);
    expect(fix.lon, -104.78);
    expect(fix.height!.kind, HeightKind.ellipsoidal);
    expect(fix.height!.metres, 1463.3);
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
  });
}
