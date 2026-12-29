import 'package:material_ui/material_ui.dart';

import 'link_tile.dart';
import 'selection_menu.dart';
import 'strings.dart' as strings;

class HelpPage extends StatelessWidget {
  const HelpPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(strings.helpTitle)),
    body: SafeArea(
      child: SelectionArea(
        contextMenuBuilder: pageMenu,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          children: const [
            _Section(strings.helpLevelTitle),
            _Entry(strings.helpAnchorTitle, strings.helpAnchor),
            _Entry(strings.helpGaugeTitle, strings.helpGauge),
            _Entry(strings.helpLookupTitle, strings.helpLookup),
            _Entry(strings.helpTypeTitle, strings.helpType),
            _Entry(strings.helpNoLevelTitle, strings.helpNoLevel),
            _Section(strings.helpReadingsTitle),
            _Entry(strings.helpDepthTitle, strings.helpDepth),
            _Entry(strings.shallowestLabel, strings.shallowestInfo),
            _Section(strings.helpMapTitle),
            _Entry(strings.helpMapMoveTitle, strings.helpMapMove),
            _Entry(strings.helpMapShadesTitle, strings.helpMapShades),
            _Entry(strings.helpMapMarksTitle, strings.helpMapMarks),
            _Entry(strings.helpMapBoatTitle, strings.helpMapBoat),
            _Entry(strings.helpMapWrongTitle, strings.helpMapWrong),
            _Section(strings.helpUnknownTitle),
            _Entry(strings.helpBottomTitle, strings.helpBottom),
            _Entry(strings.helpPositionTitle, strings.helpPosition),
            _Entry(strings.helpWrongLevelTitle, strings.helpWrongLevel),
            _Section(strings.helpSupportTitle),
            LinkTile(title: strings.issuesLabel, url: strings.issuesUrl),
          ],
        ),
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 12),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
    ),
  );
}

class _Entry extends StatelessWidget {
  const _Entry(this.title, this.text);

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.titleMedium),
          const SizedBox(height: 4),
          Text(text, style: theme.bodyLarge),
        ],
      ),
    );
  }
}
