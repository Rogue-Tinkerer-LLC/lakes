import 'package:material_ui/material_ui.dart';

import 'app_version.dart';
import 'lake.dart';
import 'link_tile.dart';
import 'selection_menu.dart';
import 'strings.dart' as strings;

class AboutPage extends StatefulWidget {
  const AboutPage({super.key, required this.lake});

  final LakeInfo lake;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final Future<String> _version = appVersion();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final lake = widget.lake;
    return FutureBuilder(
      future: _version,
      builder: (context, snapshot) {
        final version = snapshot.data;
        return Scaffold(
          appBar: AppBar(title: const Text(strings.aboutTitle)),
          body: SafeArea(
            child: SelectionArea(
              contextMenuBuilder: pageMenu,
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
                  Text(lake.name, style: theme.titleMedium),
                  Text(
                    strings.disclaimer(lake.surveyYear),
                    style: theme.bodyLarge,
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
                  for (final gauge in lake.gaugeSources)
                    ...switch (gauge) {
                      UsgsGauge(:final station) => [
                        LinkTile(
                          title: strings.usgsCredit(station),
                          url: strings.usgsStationUrl(station),
                        ),
                        Text(strings.usgsNote, style: theme.bodySmall),
                      ],
                      StateGauge(:final station, :final fromUsgs) => [
                        LinkTile(
                          title: strings.stateCredit(
                            station,
                            fromUsgs: fromUsgs,
                          ),
                          url: strings.stateStationUrl(station),
                        ),
                        Text(strings.stateDisclaimer, style: theme.bodySmall),
                      ],
                      UsaceGauge(:final office, :final location) => [
                        LinkTile(
                          title: strings.usaceCredit(location),
                          url: strings.usaceLocationUrl(office, location),
                        ),
                      ],
                    },
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
