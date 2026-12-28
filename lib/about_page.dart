import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'lake.dart';
import 'legal_page.dart';
import 'link_tile.dart';
import 'strings.dart' as strings;

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, required this.lake});

  final Lake lake;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final Future<PackageInfo> _package = PackageInfo.fromPlatform();

  void _openLegal(String title, String asset) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => LegalPage(title: title, asset: asset),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final lake = widget.lake;
    return FutureBuilder(
      future: _package,
      builder: (context, snapshot) {
        final version = switch (snapshot.data) {
          null => null,
          final package => strings.version(
            package.version,
            package.buildNumber,
          ),
        };
        return Scaffold(
          appBar: AppBar(title: const Text(strings.aboutTitle)),
          body: SafeArea(
            child: SelectionArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    child: Text(strings.dedication, style: theme.titleLarge),
                  ),
                  Text(strings.appName, style: theme.headlineMedium),
                  Text(strings.appSubtitle, style: theme.titleMedium),
                  if (version != null) Text(version, style: theme.bodyLarge),
                  const SizedBox(height: 16),
                  Text(
                    strings.notAffiliated,
                    style: theme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(strings.disclaimer, style: theme.bodyLarge),
                  const Divider(height: 32),
                  _PageTile(
                    icon: Icons.description_outlined,
                    title: strings.termsTitle,
                    onTap: () => _openLegal(strings.termsTitle, termsAsset),
                  ),
                  _PageTile(
                    icon: Icons.lock_outline,
                    title: strings.privacyTitle,
                    onTap: () => _openLegal(strings.privacyTitle, privacyAsset),
                  ),
                  _PageTile(
                    icon: Icons.code,
                    title: strings.licensesTitle,
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: strings.appName,
                      applicationVersion: version,
                    ),
                  ),
                  const Divider(height: 32),
                  const LinkTile(
                    title: strings.sourceCodeLabel,
                    url: strings.sourceCodeUrl,
                  ),
                  LinkTile(
                    title: strings.credit(
                      lake.publisher,
                      lake.surveyYear,
                      lake.license,
                    ),
                    url: lake.sourceUrl,
                  ),
                  const LinkTile(
                    title: strings.usgsCredit,
                    url: strings.usgsStationUrl,
                  ),
                  Text(strings.usgsNote, style: theme.bodySmall),
                  const LinkTile(
                    title: strings.stateCredit,
                    url: strings.stateStationUrl,
                  ),
                  Text(strings.stateDisclaimer, style: theme.bodySmall),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PageTile extends StatelessWidget {
  const _PageTile({
    required this.icon,
    required this.title,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(title),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}
