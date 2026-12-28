import 'package:package_info_plus/package_info_plus.dart';

import 'strings.dart' as strings;

/// The version and build of the app, as the app says it.
Future<String> appVersion() async {
  final package = await PackageInfo.fromPlatform();
  return strings.version(package.version, package.buildNumber);
}
