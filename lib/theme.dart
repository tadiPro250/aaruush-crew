import 'package:flutter/material.dart';

/// Colours taken from aaruush.org.
const orange = Color(0xFFEF6522);
const ink = Color(0xFF121110);
const cream = Color(0xFFEFE9E0);

/// Brand orange is too pale to read as small text on a light background, so text uses this.
Color accentText(BuildContext c) => _accent(Theme.of(c).brightness);
Color _accent(Brightness b) => b == Brightness.dark ? const Color(0xFFFF8A52) : const Color(0xFFB5420E);

ThemeData appTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: orange, brightness: b).copyWith(
    primary: orange,
    onPrimary: ink,
    secondaryContainer: dark ? const Color(0xFF4A2412) : const Color(0xFFFFDCCB),
    onSecondaryContainer: dark ? const Color(0xFFFFD9C7) : const Color(0xFF5A2106),
    surface: dark ? ink : const Color(0xFFFBFAF8),
    onSurface: dark ? cream : ink,
    onSurfaceVariant: dark ? const Color(0xFFB5ADA3) : const Color(0xFF625B54),
    surfaceContainer: dark ? const Color(0xFF1C1A18) : const Color(0xFFF1EEE9),
    surfaceContainerHigh: dark ? const Color(0xFF272421) : const Color(0xFFE8E3DC),
    outlineVariant: dark ? const Color(0xFF38342F) : const Color(0xFFDDD7CF),
  );
  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Montserrat',
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontFamily: 'Montserrat', fontSize: 20, fontWeight: FontWeight.w700, color: scheme.onSurface),
    ),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: scheme.surfaceContainer, indicatorColor: scheme.secondaryContainer),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainer,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontFamily: 'Montserrat', fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: _accent(b))),
    tabBarTheme: TabBarThemeData(labelColor: _accent(b), indicatorColor: orange),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
  );
}
