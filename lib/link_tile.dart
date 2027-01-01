import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'strings.dart' as strings;

const _linkStyle = TextStyle(decoration: TextDecoration.underline);

/// A link that opens in the phone's browser. The address is shown in full, so
/// it can be read or copied where there is no signal, unless the link is
/// [short].
class LinkTile extends StatelessWidget {
  const LinkTile({
    super.key,
    required this.title,
    required this.url,
    this.short = false,
  });

  final String title;
  final String url;

  /// Leaves the address to the About page, where there is little room.
  final bool short;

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
      messenger.showSnackBar(
        SnackBar(
          content: Text(short ? strings.noBrowserSeeAbout : strings.noBrowser),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    minTileHeight: short ? kMinInteractiveDimension : null,
    minVerticalPadding: short ? 0 : null,
    title: Text(title, style: short ? _linkStyle : null),
    subtitle: short ? null : Text(url, style: _linkStyle),
    trailing: const Icon(Icons.open_in_new),
    onTap: () => _open(context),
  );
}
