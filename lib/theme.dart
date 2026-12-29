import 'package:material_ui/material_ui.dart';

/// Bundled with the app. The theme gives it to all text, and what is painted
/// takes its style from there.
const fontFamily = 'Inter';

ThemeData get lightTheme => _theme(
  const ColorScheme.light(
    primary: Colors.black,
    surface: Colors.white,
    onSurface: Colors.black,
    onSurfaceVariant: Colors.black,
    outline: Colors.black,
  ),
  hint: const Color(0xFF6E6E6E),
);

ThemeData get darkTheme => _theme(
  const ColorScheme.dark(
    primary: Colors.white,
    surface: Colors.black,
    onSurface: Colors.white,
    onSurfaceVariant: Colors.white,
    outline: Colors.white,
    // A menu or dialog must stand out from the black behind it.
    surfaceContainerLow: _nearBlack,
    surfaceContainerHigh: _nearBlack,
  ),
  hint: const Color(0xFF8A8A8A),
);

const _nearBlack = Color(0xFF262626);

/// The [hint] is a gray far enough in brightness from typed text to tell the
/// two apart, and from the background to read.
ThemeData _theme(ColorScheme colors, {required Color hint}) => ThemeData(
  fontFamily: fontFamily,
  colorScheme: colors,
  inputDecorationTheme: InputDecorationThemeData(
    hintStyle: TextStyle(color: hint),
  ),
);
