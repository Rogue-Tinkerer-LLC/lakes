import 'package:material_ui/material_ui.dart';

import 'strings.dart' as strings;

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.keepScreenOn});

  final ValueNotifier<bool> keepScreenOn;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(strings.settingsTitle)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 32),
        children: [
          ValueListenableBuilder(
            valueListenable: keepScreenOn,
            builder: (_, on, _) => SwitchListTile(
              title: const Text(strings.keepScreenOnTitle),
              subtitle: const Text(strings.keepScreenOnCost),
              value: on,
              onChanged: (on) => keepScreenOn.value = on,
            ),
          ),
        ],
      ),
    ),
  );
}
