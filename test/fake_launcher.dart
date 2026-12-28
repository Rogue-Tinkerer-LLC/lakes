import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Stands in for the phone's browser and keeps what it was asked to open.
class FakeLauncher extends UrlLauncherPlatform {
  FakeLauncher({this.opens = true});

  final bool opens;
  final launched = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    expect(options.mode, PreferredLaunchMode.externalApplication);
    launched.add(url);
    return opens;
  }
}
