import 'package:material_ui/material_ui.dart';

import 'help_page.dart';
import 'strings.dart' as strings;

/// The menu that slides out from the top left corner.
class MenuDrawer extends StatelessWidget {
  const MenuDrawer({super.key, required this.settings, required this.about});

  final WidgetBuilder settings;
  final WidgetBuilder about;

  /// Closes the drawer first, so the way back does not lead to an open one.
  void _open(BuildContext context, WidgetBuilder page) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(MaterialPageRoute<void>(builder: page));
  }

  @override
  Widget build(BuildContext context) => Drawer(
    child: SafeArea(
      child: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text(strings.settingsTitle),
            onTap: () => _open(context, settings),
          ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text(strings.helpTitle),
            onTap: () => _open(context, (_) => const HelpPage()),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text(strings.aboutTitle),
            onTap: () => _open(context, about),
          ),
        ],
      ),
    ),
  );
}
