import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'strings.dart' as strings;

const _linkStyle = TextStyle(decoration: TextDecoration.underline);

/// A link that opens in the phone's browser. The address is shown in full, so
/// it can be read or copied where there is no signal, unless the link is
/// [short].
class LinkTile extends StatefulWidget {
  const LinkTile({
    super.key,
    required this.title,
    required this.url,
    this.short = false,
  });

  final String title;
  final String url;

  /// Leaves the address to the About page, where there is little room. When no
  /// browser opens it says so itself, since a bar would cover the map's caution.
  final bool short;

  @override
  State<LinkTile> createState() => _LinkTileState();
}

class _LinkTileState extends State<LinkTile> {
  /// Whether a [LinkTile.short] link last failed to open.
  bool _failed = false;

  Future<void> _open() async {
    final LinkTile(:url, :short) = widget;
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
    if (short) {
      if (!mounted) return;
      setState(() => _failed = !opened);
      // The panel may have to scroll to it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _failed) Scrollable.ensureVisible(context, alignment: 1);
      });
    } else if (!opened) {
      messenger.showSnackBar(const SnackBar(content: Text(strings.noBrowser)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final LinkTile(:title, :url, :short) = widget;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: short ? kMinInteractiveDimension : null,
      minVerticalPadding: short ? 0 : null,
      title: Text(title, style: short ? _linkStyle : null),
      subtitle: switch (short) {
        false => Text(url, style: _linkStyle),
        // Read out as it comes, as a bar would be.
        true when _failed => Semantics(
          liveRegion: true,
          child: const Text(strings.noBrowserSeeAbout),
        ),
        true => null,
      },
      trailing: const Icon(Icons.open_in_new),
      onTap: _open,
    );
  }
}
