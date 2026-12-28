import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonar/strings.dart' as strings;

const _id = 'com.roguetinkerer.sonar';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();
  final plist = File('ios/Runner/Info.plist').readAsStringSync();

  String plistString(String key) =>
      RegExp('<key>$key</key>\\s*<string>(.*?)</string>')
          .firstMatch(plist)!
          .group(1)!;

  test('Android asks for location and the network, and nothing else', () {
    final permissions = RegExp(
      '<uses-permission android:name="android.permission.(.*?)"',
    ).allMatches(manifest).map((match) => match.group(1));

    expect(permissions, {
      'ACCESS_COARSE_LOCATION',
      'ACCESS_FINE_LOCATION',
      'INTERNET',
    });
  });

  test('location is only ever used while the app is open', () {
    expect(manifest, contains('android.permission.ACCESS_FINE_LOCATION'));
    expect(manifest, isNot(contains('ACCESS_BACKGROUND_LOCATION')));
    expect(plistString('NSLocationWhenInUseUsageDescription'), isNotEmpty);
    expect(plist, isNot(contains('NSLocationAlways')));
    expect(plist, isNot(contains('UIBackgroundModes')));
  });

  test('both platforms use the same ID', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    final iosIds = RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = (.*);')
        .allMatches(project)
        .map((match) => match.group(1))
        .toSet();

    expect(gradle, contains('applicationId = "$_id"'));
    expect(iosIds, {_id, '$_id.RunnerTests'});
  });

  test('both platforms show the app name', () {
    expect(manifest, contains('android:label="${strings.appName}"'));
    expect(plistString('CFBundleDisplayName'), strings.appName);
    expect(plistString('CFBundleName'), strings.appName);
  });
}
