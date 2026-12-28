import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/format.dart';

void main() {
  test('compassPoint picks the nearest of eight points', () {
    expect(compassPoint(0), 'N');
    expect(compassPoint(22), 'N');
    expect(compassPoint(23), 'NE');
    expect(compassPoint(180), 'S');
    expect(compassPoint(315), 'NW');
    expect(compassPoint(338), 'N');
    expect(compassPoint(360), 'N');
  });

  test('formatHeading never shows 360', () {
    expect(formatHeading(274.4), '274° W');
    expect(formatHeading(359.7), '0° N');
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

  test('formatTimeLeft rounds up to ten seconds', () {
    expect(formatTimeLeft(const Duration(seconds: 120)), '120 seconds');
    expect(formatTimeLeft(const Duration(seconds: 81)), '90 seconds');
    expect(formatTimeLeft(const Duration(seconds: 1)), '10 seconds');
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
