import 'package:material_ui/material_ui.dart';

import 'keep_screen_on.dart';
import 'strings.dart' as strings;

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.keepScreenOn});

  final KeepScreenOn keepScreenOn;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(strings.settingsTitle)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 32),
        children: [
          ValueListenableBuilder(
            valueListenable: keepScreenOn.always,
            builder: (_, on, _) => SwitchListTile(
              title: const Text(strings.keepScreenOnTitle),
              subtitle: const Text(strings.keepScreenOnCost),
              value: on,
              onChanged: (on) => keepScreenOn.always.value = on,
            ),
          ),
          ValueListenableBuilder(
            valueListenable: keepScreenOn.whileCharging,
            builder: (_, on, _) => SwitchListTile(
              title: const Text(strings.keepScreenOnChargingTitle),
              value: on,
              onChanged: (on) => keepScreenOn.whileCharging.value = on,
            ),
          ),
        ],
      ),
    ),
  );
}
