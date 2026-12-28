import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/format.dart';

void main() {
  group('formatLatitude and formatLongitude', () {
    test('name the hemisphere', () {
      expect(formatLatitude(38.27), '38°16\'12.0"N');
      expect(formatLatitude(-38.27), '38°16\'12.0"S');
      expect(formatLongitude(104.78), '104°46\'48.0"E');
      expect(formatLongitude(-104.78), '104°46\'48.0"W');
    });

    test('pad minutes and seconds with zeros', () {
      expect(formatLatitude(38 + 5 / 60 + 3.4 / 3600), '38°05\'03.4"N');
      expect(formatLongitude(-104 - 9 / 3600), '104°00\'09.0"W');
    });

    test('carry rounded seconds into the minutes and degrees', () {
      expect(formatLatitude(38 + 16 / 60 + 59.94 / 3600), '38°16\'59.9"N');
      expect(formatLatitude(38 + 16 / 60 + 59.96 / 3600), '38°17\'00.0"N');
      expect(formatLongitude(-104 - 59 / 60 - 59.96 / 3600), '105°00\'00.0"W');
    });
  });

  test('wholeMph rounds to the nearest mile per hour', () {
    expect(wholeMph(0), 0);
    expect(wholeMph(4.4704), 10);
    expect(wholeMph(13.6), 30);
  });

  test('formatFixAge counts seconds, then follows formatAge', () {
    expect(formatFixAge(const Duration(seconds: 1)), '1 second ago');
    expect(formatFixAge(const Duration(seconds: 59)), '59 seconds ago');
    expect(formatFixAge(const Duration(minutes: 3)), '3 minutes ago');
  });

  test('formatAge uses plain words', () {
    expect(formatAge(const Duration(seconds: 59)), 'just now');
    expect(formatAge(const Duration(minutes: 1)), '1 minute ago');
    expect(formatAge(const Duration(minutes: 59)), '59 minutes ago');
    expect(formatAge(const Duration(hours: 2)), '2 hours ago');
    expect(formatAge(const Duration(days: 1)), '1 day ago');
    expect(formatAge(const Duration(days: 3, hours: 5)), '3 days ago');
  });
}
