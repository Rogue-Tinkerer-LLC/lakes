import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/theme.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return la > lb ? (la + 0.05) / (lb + 0.05) : (lb + 0.05) / (la + 0.05);
}

void main() {
  for (final (name, theme) in [('light', lightTheme), ('dark', darkTheme)]) {
    final colors = theme.colorScheme;
    final hint = theme.inputDecorationTheme.hintStyle!.color!;

    test('the $name hint reads, but not like typed text', () {
      expect(_contrast(hint, colors.surface), greaterThan(4.5));
      expect(_contrast(hint, colors.onSurface), greaterThan(3));
    });

    test('the $name clear icon stands out from the field', () {
      expect(_contrast(colors.error, colors.surface), greaterThan(4.5));
    });
  }
}
