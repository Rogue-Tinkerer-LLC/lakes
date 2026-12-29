import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/map_bands.dart';
import 'package:lakes/map_colors.dart';
import 'package:lakes/theme.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return la > lb ? (la + 0.05) / (lb + 0.05) : (lb + 0.05) / (la + 0.05);
}

void main() {
  for (final (name, theme, map) in [
    ('light', lightTheme, MapColors.light),
    ('dark', darkTheme, MapColors.dark),
  ]) {
    final colors = theme.colorScheme;
    final hint = theme.inputDecorationTheme.hintStyle!.color!;

    test('the $name hint reads, but not like typed text', () {
      expect(_contrast(hint, colors.surface), greaterThan(4.5));
      expect(_contrast(hint, colors.onSurface), greaterThan(3));
    });

    test('the $name clear icon stands out from the field', () {
      expect(_contrast(colors.error, colors.surface), greaterThan(4.5));
    });

    test('the $name text over the map reads over all that it can show', () {
      final shades = MapColors.shadesOf(
        DepthBands.covering(
          near: (from: 40, to: 60),
          view: (from: 0, to: 147),
          deepest: 147,
        ),
      );
      for (final under in [
        // Before the first picture comes.
        colors.surface,
        map.ground,
        map.shore,
        ...shades,
        MapColors.hatch,
        MapColors.mark,
        MapColors.markEdge,
        MapColors.north,
      ]) {
        final backing = Color.alphaBlend(map.plate, under);
        expect(
          _contrast(colors.onSurface, backing),
          greaterThanOrEqualTo(7),
          reason: '$under',
        );
      }
    });

    test('the map shows through the $name plate', () {
      expect(map.plate.a, lessThan(0.8));
    });
  }
}
