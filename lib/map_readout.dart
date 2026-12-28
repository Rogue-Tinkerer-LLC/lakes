import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'info_button.dart';
import 'strings.dart' as strings;

/// What the app says of the depth here. Without a [shallow] value the
/// [text] says why there is no depth.
typedef Reading = ({String text, String? shallow, String? notice});

/// The depth here, for a corner of the map.
class MapReadout extends StatelessWidget {
  const MapReadout(this.reading, {super.key, required this.scale});

  final Reading reading;

  /// The most that the user's text size counts here, one of [scales].
  final double scale;

  /// Larger, it would take most of the map.
  static const maxScale = 1.5;

  /// From the best one down.
  static const scales = [maxScale, 1.4, 1.3, 1.2, 1.1, 1.0];

  static List<(String, TextStyle)> _lines(Reading reading) {
    final shallow = reading.shallow;
    return [
      (
        reading.text,
        TextStyle(
          fontSize: shallow == null ? 18 : 44,
          height: shallow == null ? null : 1.1,
          fontWeight: FontWeight.bold,
        ),
      ),
      if (shallow != null)
        ('${strings.shallowestLabel}: $shallow', const TextStyle(fontSize: 16)),
      if (reading.notice case final notice?)
        (notice, const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
    ];
  }

  /// The size it will have, for the map to be placed by.
  static Size sizeIn(
    BuildContext context,
    Reading reading,
    double maxWidth,
    double scale,
  ) {
    final sizes = [
      for (final (text, style) in _lines(reading))
        textSize(
          context,
          text,
          style,
          maxWidth: max(0, maxWidth - MapPlate.padding.horizontal),
          maxScale: scale,
        ),
    ];
    return MapPlate.padding.inflateSize(
      Size(
        sizes.map((size) => size.width).reduce(max),
        sizes.map((size) => size.height).reduce((a, b) => a + b),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: scale,
    child: MapPlate(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (text, style) in _lines(reading)) Text(text, style: style),
        ],
      ),
    ),
  );
}

/// A solid backing, so that what is on it reads over any shade.
class MapPlate extends StatelessWidget {
  const MapPlate({super.key, required this.child});

  final Widget child;

  static const padding = EdgeInsets.symmetric(horizontal: 6, vertical: 3);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.onSurface),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}
