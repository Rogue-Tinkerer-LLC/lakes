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

/// The width [text] needs in [style] to stay on one line.
double textWidth(BuildContext context, String text, TextStyle? style) =>
    textSize(context, text, style).width;

/// The size of [text] in [style], wrapped to [maxWidth]. The user's text size
/// counts up to [maxScale].
Size textSize(
  BuildContext context,
  String text,
  TextStyle? style, {
  double maxWidth = double.infinity,
  double maxScale = double.infinity,
}) {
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
    textScaler: MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: maxScale),
  )..layout(maxWidth: maxWidth);
  final size = painter.size;
  painter.dispose();
  return size;
}

const _labelStyle = TextStyle(fontSize: 16);

/// The width [LabeledRow] needs for a label and its circled i. The icon leaves
/// its own gap before the value.
double labelWidth(BuildContext context, String label, {required bool info}) =>
    textWidth(context, label, _labelStyle) +
    (info ? kMinInteractiveDimension : 8);

/// The height of a [LabeledRow] with a circled i and its value below, [width]
/// wide, holding [value].
double stackedRowHeight(
  BuildContext context, {
  required String label,
  required String value,
  required TextStyle valueStyle,
  required double width,
}) =>
    max(
      kMinInteractiveDimension,
      textSize(context, label, _labelStyle).height,
    ) +
    _stackedSpacing +
    textSize(context, value, valueStyle, maxWidth: width).height +
    _stackedGap;

const _stackedSpacing = 4.0;
const _stackedGap = 16.0;

/// A label, with its [info] behind a circled i, and a value or a form field.
class LabeledRow extends StatelessWidget {
  const LabeledRow({
    super.key,
    required this.label,
    this.info,
    required this.labelWidth,
    required this.child,
    this.note,
  });

  final String label;
  final String? info;

  /// The room for the label, with the [child] to its right, or null to put the
  /// [child] below it.
  final double? labelWidth;
  final Widget child;

  /// A line under both.
  final Widget? note;

  @override
  Widget build(BuildContext context) {
    final info = this.info;
    final note = this.note;
    final name = Row(
      children: [
        Flexible(child: Text(label, style: _labelStyle)),
        if (info != null) InfoButton(label: label, text: info),
      ],
    );
    if (labelWidth case final width?) {
      // With or without a note, so that a field keeps its focus as one comes.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(width: width, child: name),
                Expanded(child: child),
              ],
            ),
          ),
          ?note,
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: _stackedGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: _stackedSpacing,
        children: [
          // As tall as a circled i, so that rows without one are spaced alike.
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            child: name,
          ),
          child,
          ?note,
        ],
      ),
    );
  }
}
