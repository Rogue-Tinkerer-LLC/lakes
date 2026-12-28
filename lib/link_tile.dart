import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'strings.dart' as strings;

/// A link that opens in the phone's browser. The address is shown in full, so
/// it can be read or copied where there is no signal.
class LinkTile extends StatelessWidget {
  const LinkTile({super.key, required this.title, required this.url});

  final String title;
  final String url;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );
    } on PlatformException catch (e) {
      debugPrint('Could not open $url: $e');
    }
    if (!opened) {
      messenger.showSnackBar(const SnackBar(content: Text(strings.noBrowser)));
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: Text(
      url,
      style: const TextStyle(decoration: TextDecoration.underline),
    ),
    trailing: const Icon(Icons.open_in_new),
    onTap: () => _open(context),
  );
}
