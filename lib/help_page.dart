import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'lake.dart';
import 'link_tile.dart';
import 'selection_menu.dart';
import 'strings.dart' as strings;

class HelpPage extends StatelessWidget {
  const HelpPage({super.key, required this.lake});

  final LakeInfo lake;

  @override
  Widget build(BuildContext context) {
    final limit = formatLimit(lake.maxLevelAge);
    final agencies = [
      for (final gauge in lake.gaugeSources)
        switch (gauge) {
          UsgsGauge() => strings.usgs,
          StateGauge() => strings.state,
          UsaceGauge() => strings.usace,
        },
    ];
    return Scaffold(
      appBar: AppBar(title: const Text(strings.helpTitle)),
      body: SafeArea(
        child: SelectionArea(
          contextMenuBuilder: pageMenu,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            children: [
              const _Section(strings.helpLevelTitle),
              const _Entry(strings.helpAnchorTitle, strings.helpAnchor),
              _Entry(
                strings.helpGaugeTitle,
                strings.helpGauge(
                  agencies.first,
                  backup: agencies.elementAtOrNull(1),
                ),
              ),
              _Entry(strings.helpLookupTitle, strings.helpLookup(limit)),
              _Entry(
                strings.helpTypeTitle,
                strings.helpType(limit, onGauge: lake.gaugeZeroFt != null),
              ),
              const _Entry(strings.helpNoLevelTitle, strings.helpNoLevel),
              const _Section(strings.helpReadingsTitle),
              const _Entry(strings.helpDepthTitle, strings.helpDepth),
              const _Entry(strings.shallowestLabel, strings.shallowestInfo),
              const _Section(strings.helpMapTitle),
              const _Entry(strings.helpMapMoveTitle, strings.helpMapMove),
              const _Entry(strings.helpMapShadesTitle, strings.helpMapShades),
              const _Entry(strings.helpMapMarksTitle, strings.helpMapMarks),
              const _Entry(strings.helpMapBoatTitle, strings.helpMapBoat),
              const _Entry(strings.helpMapWrongTitle, strings.helpMapWrong),
              const _Entry(strings.helpBatteryTitle, strings.helpBattery),
              const _Section(strings.helpUnknownTitle),
              _Entry(
                strings.helpBottomTitle,
                strings.helpBottom(lake.surveyYear),
              ),
              const _Entry(strings.helpPositionTitle, strings.helpPosition),
              const _Entry(strings.helpWrongLevelTitle, strings.helpWrongLevel),
              const _Section(strings.helpSupportTitle),
              const LinkTile(
                title: strings.issuesLabel,
                url: strings.issuesUrl,
              ),
            ],
          ),
        ),
      ),
    );
  }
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
