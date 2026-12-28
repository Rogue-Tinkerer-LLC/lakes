import 'dart:math';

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

/// The width [text] needs in [style] so that none of its words breaks.
double wordWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style
          .merge(style)
          .merge(
            MediaQuery.boldTextOf(context)
                ? const TextStyle(fontWeight: FontWeight.bold)
                : null,
          ),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.minIntrinsicWidth;
  painter.dispose();
  return width;
}

/// A label on the left, with its [info] behind a circled i, and a value or a
/// form field on the right, or below where large text leaves no room there.
class LabeledRow extends StatelessWidget {
  const LabeledRow({
    super.key,
    required this.label,
    this.info,
    required this.valueWidth,
    required this.child,
  });

  final String label;
  final String? info;

  /// The least width that shows the [child] whole.
  final double Function(BuildContext context) valueWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: LayoutBuilder(
      builder: (context, constraints) {
        const style = TextStyle(fontSize: 16);
        final info = this.info;
        final name = Row(
          children: [
            Flexible(child: Text(label, style: style)),
            if (info != null) InfoButton(label: label, text: info),
          ],
        );
        // Two fifths, or a little more where the label needs it. The circled
        // i leaves its own gap before the value.
        final labelWidth = max(
          constraints.maxWidth * 2 / 5,
          wordWidth(context, label, style) +
              (info == null ? 8 : kMinInteractiveDimension),
        );
        if (valueWidth(context) > constraints.maxWidth - labelWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [name, child],
          );
        }
        return Row(
          children: [
            SizedBox(width: labelWidth, child: name),
            Expanded(child: child),
          ],
        );
      },
    ),
  );
}
