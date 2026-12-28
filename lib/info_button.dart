import 'package:material_ui/material_ui.dart';

import 'strings.dart' as strings;

/// A circled i that explains [label] when tapped.
class InfoButton extends StatelessWidget {
  const InfoButton({super.key, required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.info_outline, size: 22),
    tooltip: strings.explain(label),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(label),
        content: Text(text, style: const TextStyle(fontSize: 18)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(strings.close, style: TextStyle(fontSize: 18)),
          ),
        ],
      ),
    ),
  );
}

/// A label on the left, with its [info] behind a circled i, and a value or a
/// form field on the right.
class LabeledRow extends StatelessWidget {
  const LabeledRow({
    super.key,
    required this.label,
    this.info,
    required this.child,
  });

  final String label;
  final String? info;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          flex: 5,
          child: Row(
            children: [
              Flexible(
                child: Text(label, style: const TextStyle(fontSize: 16)),
              ),
              if (info case final info?) InfoButton(label: label, text: info),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(flex: 6, child: child),
      ],
    ),
  );
}
