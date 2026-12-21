import 'package:material_ui/material_ui.dart';

ThemeData buildMinimalDarkTheme() {
  const surface = Color(0xFF0E0E10);
  const card = Color(0xFF18181C);
  const accent = Color(0xFF34D399);

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: surface,
    colorScheme: const ColorScheme.dark(
      primary: accent,
      secondary: Color(0xFFF59E0B),
      surface: card,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: surface,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: const CardThemeData(
      color: card,
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
  );
}