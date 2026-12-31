import 'package:material_ui/material_ui.dart';

import 'about_page.dart';
import 'app_version.dart';
import 'help_page.dart';
import 'keep_screen_on.dart';
import 'lake.dart';
import 'legal_page.dart';
import 'settings_page.dart';
import 'strings.dart' as strings;

/// The menu that slides out from the top left corner.
class MenuDrawer extends StatelessWidget {
  const MenuDrawer({
    super.key,
    required this.lake,
    required this.lakes,
    required this.onOpenLake,
    required this.keepScreenOn,
  });

  /// The one whose map is open.
  final LakeInfo lake;

  final List<LakeInfo> lakes;

  /// Called with the id of the one to open.
  final ValueChanged<String> onOpenLake;

  final KeepScreenOn keepScreenOn;

  /// Closes the drawer first, so the way back does not lead to an open one.
  void _open(BuildContext context, WidgetBuilder page) {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(MaterialPageRoute<void>(builder: page));
  }

  void _openLicenses(BuildContext context) {
    final version = appVersion();
    _open(
      context,
      (_) => FutureBuilder(
        future: version,
        builder: (_, snapshot) => LicensePage(
          applicationName: strings.appName,
          applicationVersion: snapshot.data,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Drawer(
    child: SafeArea(
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Semantics(
              header: true,
              child: Text(
                strings.mapsTitle,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ),
          for (final LakeInfo(:id, :name) in lakes)
            ListTile(
              leading: const Icon(Icons.map_outlined),
              title: Text(name),
              selected: id == lake.id,
              trailing: id == lake.id ? const Icon(Icons.check) : null,
              onTap: () {
                Navigator.pop(context);
                onOpenLake(id);
              },
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text(strings.settingsTitle),
            onTap: () =>
                _open(context, (_) => SettingsPage(keepScreenOn: keepScreenOn)),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text(strings.aboutTitle),
            onTap: () => _open(context, (_) => AboutPage(lake: lake)),
          ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text(strings.helpTitle),
            onTap: () => _open(context, (_) => HelpPage(lake: lake)),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text(strings.termsTitle),
            onTap: () => _open(
              context,
              (_) =>
                  const LegalPage(title: strings.termsTitle, asset: termsAsset),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text(strings.privacyTitle),
            onTap: () => _open(
              context,
              (_) => const LegalPage(
                title: strings.privacyTitle,
                asset: privacyAsset,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.code),
            title: const Text(strings.licensesTitle),
            onTap: () => _openLicenses(context),
          ),
        ],
      ),
    ),
  );
}
