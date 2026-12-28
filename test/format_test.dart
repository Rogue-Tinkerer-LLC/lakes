import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/format.dart';

void main() {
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
