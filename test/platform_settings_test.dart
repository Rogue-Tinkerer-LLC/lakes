import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/strings.dart' as strings;

const _id = 'com.roguetinkerer.lakes';

void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();
  final plist = File('ios/Runner/Info.plist').readAsStringSync();

  String plistString(String key) =>
      RegExp('<key>$key</key>\\s*<string>(.*?)</string>')
          .firstMatch(plist)!
          .group(1)!;

  test('Android asks for location and the network, and nothing else', () {
    // Whole elements, since the name need not come first or share a line.
    final permissions = RegExp(r'<uses-permission[^>]*>')
        .allMatches(manifest.replaceAll(RegExp('<!--.*?-->', dotAll: true), ''))
        .map(
          (element) =>
              RegExp(r'android:name\s*=\s*"(.*?)"')
                  .firstMatch(element.group(0)!)
                  ?.group(1),
        );

    expect(permissions, {
      'android.permission.ACCESS_COARSE_LOCATION',
      'android.permission.ACCESS_FINE_LOCATION',
      'android.permission.INTERNET',
    });
  });

  test('neither platform declares background location', () {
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
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();

    expect(manifest, contains(r'android:label="${appLabel}"'));
    expect(
      gradle,
      contains('manifestPlaceholders["appLabel"] = "${strings.appName}"'),
    );
    expect(plistString('CFBundleDisplayName'), strings.appName);
    expect(plistString('CFBundleName'), strings.appName);
  });

  test('only the Android debug build has its own ID and name', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final debug = RegExp(
      r'^        debug \{$(.*?)^        \}$',
      multiLine: true,
      dotAll: true,
    ).firstMatch(gradle)!.group(1)!;
    const suffix = 'applicationIdSuffix = ".dev"';
    const label = 'manifestPlaceholders["appLabel"] = "${strings.appName} Dev"';

    expect(debug, contains(suffix));
    expect(debug, contains(label));
    expect('applicationIdSuffix'.allMatches(gradle), hasLength(1));
    expect('manifestPlaceholders'.allMatches(gradle), hasLength(2));
  });

  test('both platforms hold the screen upright', () {
    List<String?> orientations(String key) => [
      for (final match in RegExp('<string>(.*?)</string>').allMatches(
        RegExp(
          '<key>$key</key>\\s*<array>(.*?)</array>',
          dotAll: true,
        ).firstMatch(plist)!.group(1)!,
      ))
        match.group(1),
    ];

    expect(manifest, contains('android:screenOrientation="portrait"'));
    const upright = ['UIInterfaceOrientationPortrait'];
    expect(orientations('UISupportedInterfaceOrientations'), upright);
  });

  test('the iPhone app is for iPhones alone', () {
    final project = File('ios/Runner.xcodeproj/project.pbxproj')
        .readAsStringSync();
    final families = [
      for (final match in RegExp(
        'TARGETED_DEVICE_FAMILY = (.*);',
      ).allMatches(project))
        match.group(1),
    ];

    // Debug, release, and profile.
    expect(families, ['1', '1', '1']);
    expect(plist, isNot(contains('~ipad')));
    expect(plist, isNot(contains('UIRequiresFullScreen')));
  });

  test('the iPhone app declares no encryption but HTTPS', () {
    expect(
      plist,
      matches(RegExp(r'<key>ITSAppUsesNonExemptEncryption</key>\s*<false/>')),
    );
  });

  test('git ignores the Android signing key', () {
    const secrets = [
      'android/key.properties',
      'android/app/upload-keystore.jks',
      'android/app/upload.keystore',
    ];
    final ignored = Process.runSync('git', ['check-ignore', ...secrets]);

    expect((ignored.stdout as String).trim().split('\n'), secrets);
  });
}
