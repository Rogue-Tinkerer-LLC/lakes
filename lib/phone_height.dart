import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'info_button.dart';
import 'level.dart';
import 'strings.dart' as strings;

// Provisional.
const defaultPhoneHeightFt = 3.0;
const minPhoneHeightFt = 0.0;
const maxPhoneHeightFt = 30.0;

const _key = 'phone_height_ft';

Future<double> loadPhoneHeight() async =>
    await SharedPreferencesAsync().getDouble(_key) ?? defaultPhoneHeightFt;

Future<void> savePhoneHeight(double feet) =>
    SharedPreferencesAsync().setDouble(_key, feet);

/// How high the phone is above the water. Takes effect with each keystroke.
class PhoneHeightField extends StatefulWidget {
  const PhoneHeightField({
    super.key,
    required this.feet,
    required this.onChanged,
  });

  final double feet;
  final ValueChanged<double> onChanged;

  @override
  State<PhoneHeightField> createState() => _PhoneHeightFieldState();
}

class _PhoneHeightFieldState extends State<PhoneHeightField> {
  late final _field = TextEditingController(
    text: widget.feet.toStringAsFixed(1),
  );
  late double _inUseFt = widget.feet;
  bool _outOfRange = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _onTyped(String text) {
    // A height never has a thousands separator, so a comma is a decimal one.
    final feet = parseFeet(
      text.replaceAll(',', '.'),
      minPhoneHeightFt,
      maxPhoneHeightFt,
    );
    setState(() {
      _outOfRange = feet == null;
      _inUseFt = feet ?? _inUseFt;
    });
    if (feet != null) widget.onChanged(feet);
  }

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 18);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledRow(
          label: strings.phoneHeightLabel,
          info: strings.phoneHeightInfo,
          child: Semantics(
            container: true,
            label: strings.phoneHeightLabel,
            child: TextField(
              controller: _field,
              style: style,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: _onTyped,
              // The iPhone's number pad has no key that closes it.
              // Not the scope's unfocus, which remembers the field and hands
              // it back when a dialog closes.
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
        ),
        if (_outOfRange)
          Text(
            strings.phoneHeightOutOfRange(
              minPhoneHeightFt.toStringAsFixed(0),
              maxPhoneHeightFt.toStringAsFixed(0),
              _inUseFt.toStringAsFixed(1),
            ),
            style: style,
          ),
      ],
    );
  }
}
