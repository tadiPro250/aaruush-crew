import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Brand colours, sampled from the official Aaruush mark and the '26 site.
const orange = Color(0xFFF26722);
const sunYellow = Color(0xFFFFE400);
const ember = Color(0xFF7A1E08);
const night = Color(0xFF0B0706);
const cream = Color(0xFFFFF4E8);

/// Colours the Material scheme has no slot for.
class Tones extends ThemeExtension<Tones> {
  const Tones({required this.accentText, required this.card, required this.line, required this.good, required this.bad});

  /// Brand orange is too pale to read as small text on white, so text uses this.
  final Color accentText;
  final Color card, line, good, bad;

  @override
  Tones copyWith() => this;
  @override
  Tones lerp(Tones? o, double t) => o == null
      ? this
      : Tones(
          accentText: Color.lerp(accentText, o.accentText, t)!,
          card: Color.lerp(card, o.card, t)!,
          line: Color.lerp(line, o.line, t)!,
          good: Color.lerp(good, o.good, t)!,
          bad: Color.lerp(bad, o.bad, t)!);
}

extension Look on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  Tones get tones => Theme.of(this).extension<Tones>()!;
  bool get dark => Theme.of(this).brightness == Brightness.dark;

  /// Zero when the phone asks for less motion.
  Duration motion(int ms) => MediaQuery.disableAnimationsOf(this) ? Duration.zero : Duration(milliseconds: ms);
}

/// Status and navigation bar icons that can be read: light ones over a sky, otherwise whatever the theme needs.
/// A page that sets nothing would keep the icons of the page before it.
SystemUiOverlayStyle bars(BuildContext context, {bool sky = false}) {
  final top = sky || context.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: top ? Brightness.light : Brightness.dark,
    statusBarBrightness: top ? Brightness.dark : Brightness.light, // iPhones ask about the background instead
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: context.dark ? Brightness.light : Brightness.dark,
  );
}

const _tabular = [FontFeature.tabularFigures()];

/// The whole type scale. Everything on screen uses one of these.
abstract final class T {
  static const display = TextStyle(fontSize: 34, height: 1.1, fontWeight: FontWeight.w700, letterSpacing: -1.1, fontFeatures: _tabular);
  static const title = TextStyle(fontSize: 26, height: 1.18, fontWeight: FontWeight.w700, letterSpacing: -.7);
  static const heading = TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w700, letterSpacing: -.3);
  static const strong = TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w600, letterSpacing: -.1);
  static const body = TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w500);
  static const small = TextStyle(fontSize: 13, height: 1.4, fontWeight: FontWeight.w500, fontFeatures: _tabular);
  static const tiny = TextStyle(fontSize: 11.5, height: 1.3, fontWeight: FontWeight.w600, fontFeatures: _tabular);
}

ThemeData appTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final tones = dark
      ? const Tones(
          accentText: Color(0xFFFF9156), card: Color(0xFF1A1311), line: Color(0xFF2E2420), good: Color(0xFF7BD88F), bad: Color(0xFFFF8A7A))
      : const Tones(
          accentText: Color(0xFFB4420C), card: Color(0xFFF7F3F0), line: Color(0xFFE9E1DB), good: Color(0xFF1B7A3D), bad: Color(0xFFB3261E));
  final scheme = ColorScheme.fromSeed(seedColor: orange, brightness: b).copyWith(
    primary: orange,
    onPrimary: night,
    secondaryContainer: dark ? const Color(0xFF3B1B0D) : const Color(0xFFFFE5D6),
    onSecondaryContainer: dark ? const Color(0xFFFFD9C4) : const Color(0xFF5E2405),
    surface: dark ? night : Colors.white,
    onSurface: dark ? cream : const Color(0xFF1C1310),
    onSurfaceVariant: dark ? const Color(0xFFB9A89D) : const Color(0xFF6B5B52),
    surfaceContainerLow: tones.card,
    surfaceContainer: tones.card,
    surfaceContainerHigh: dark ? const Color(0xFF241A17) : const Color(0xFFF1EBE6),
    surfaceContainerHighest: dark ? const Color(0xFF2E2420) : const Color(0xFFE9E1DB),
    outline: dark ? const Color(0xFF6E5E55) : const Color(0xFFA5958B),
    outlineVariant: tones.line,
    error: tones.bad,
    surfaceTint: Colors.transparent,
  );
  final radius = BorderRadius.circular(14);
  OutlineInputBorder border([BorderSide side = BorderSide.none]) => OutlineInputBorder(borderRadius: radius, borderSide: side);
  return ThemeData(
    colorScheme: scheme,
    extensions: [tones],
    fontFamily: 'Montserrat',
    scaffoldBackgroundColor: scheme.surface,
    splashFactory: InkSparkle.splashFactory,
    textTheme: const TextTheme(bodyMedium: T.body, bodyLarge: T.body, titleMedium: T.strong),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 4,
      titleTextStyle: T.heading.copyWith(fontFamily: 'Montserrat', color: scheme.onSurface),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: tones.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15), // the border adds 4 more each side
      hintStyle: T.body.copyWith(color: scheme.onSurfaceVariant),
      border: border(),
      enabledBorder: border(BorderSide(color: tones.line)),
      focusedBorder: border(const BorderSide(color: orange, width: 1.6)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: const StadiumBorder(),
        textStyle: T.strong.copyWith(fontFamily: 'Montserrat', fontWeight: FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
          foregroundColor: tones.accentText, textStyle: T.small.copyWith(fontFamily: 'Montserrat', fontWeight: FontWeight.w700, fontSize: 14)),
    ),
    dividerTheme: DividerThemeData(color: tones.line, space: 1, thickness: 1),
    datePickerTheme: DatePickerThemeData(
        backgroundColor: scheme.surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)), headerForegroundColor: scheme.onSurface),
    timePickerTheme: TimePickerThemeData(
      backgroundColor: scheme.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      dialBackgroundColor: tones.card,
      hourMinuteColor: WidgetStateColor.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.secondaryContainer : tones.card),
    ),
  );
}
