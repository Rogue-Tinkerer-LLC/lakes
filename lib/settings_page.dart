import 'package:material_ui/material_ui.dart';

import 'phone_height.dart';
import 'strings.dart' as strings;

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.phoneHeightFt,
    required this.onPhoneHeightChanged,
  });

  final double phoneHeightFt;
  final ValueChanged<double> onPhoneHeightChanged;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text(strings.settingsTitle)),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PhoneHeightField(
            feet: phoneHeightFt,
            onChanged: onPhoneHeightChanged,
          ),
        ],
      ),
    ),
  );
}
