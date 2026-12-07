import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The web dashboard's colours are written in OKLCH; this keeps them identical.
Color oklch(double l, double c, double h, [double opacity = 1]) {
  final a = c * math.cos(h * math.pi / 180);
  final b = c * math.sin(h * math.pi / 180);
  num cube(num v) => v * v * v;
  final lms1 = cube(l + 0.3963377774 * a + 0.2158037573 * b);
  final lms2 = cube(l - 0.1055613458 * a - 0.0638541728 * b);
  final lms3 = cube(l - 0.0894841775 * a - 1.2914855480 * b);
  int channel(num x) {
    final v = x <= 0.0031308 ? 12.92 * x : 1.055 * math.pow(x, 1 / 2.4) - 0.055;
    return (v.clamp(0, 1) * 255).round();
  }

  return Color.fromRGBO(
    channel(4.0767416621 * lms1 - 3.3077115913 * lms2 + 0.2309699292 * lms3),
    channel(-1.2684380046 * lms1 + 2.6097574011 * lms2 - 0.3413193965 * lms3),
    channel(-0.0041960863 * lms1 - 0.7034186147 * lms2 + 1.7076147010 * lms3),
    opacity,
  );
}

final chartReceived = oklch(0.65, 0.15, 160);
final chartFiltered = oklch(0.78, 0.16, 80);
final chartTrap = oklch(0.6, 0.1, 250);
const star = Color(0xFFF59E0B);

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final primary = oklch(0.64, 0.19, 45);
  final surface = dark ? oklch(0.145, 0, 0) : Colors.white;
  final raised = dark ? oklch(0.205, 0, 0) : oklch(0.985, 0, 0);
  final muted = dark ? oklch(0.269, 0, 0) : oklch(0.95, 0, 0);
  final line = dark ? oklch(0.3, 0, 0) : oklch(0.91, 0, 0);
  final scheme =
      ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
        primary: primary,
        onPrimary: Colors.white,
        surface: surface,
        onSurface: dark ? oklch(0.985, 0, 0) : oklch(0.145, 0, 0),
        onSurfaceVariant: dark ? oklch(0.708, 0, 0) : oklch(0.5, 0, 0),
        surfaceContainerLowest: surface,
        surfaceContainerLow: raised,
        surfaceContainer: raised,
        surfaceContainerHigh: raised,
        surfaceContainerHighest: muted,
        secondaryContainer: muted,
        onSecondaryContainer: dark ? oklch(0.985, 0, 0) : oklch(0.205, 0, 0),
        outline: dark ? oklch(0.45, 0, 0) : oklch(0.78, 0, 0),
        outlineVariant: line,
      );
  final radius = BorderRadius.circular(10);
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: surface,
    dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      scrolledUnderElevation: 0,
      shape: Border(bottom: BorderSide(color: line)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: radius),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: line),
      ),
      isDense: true,
      helperMaxLines: 4,
      errorMaxLines: 4,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: surface,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.onSurface,
        shape: RoundedRectangleBorder(borderRadius: radius),
        side: BorderSide(color: line),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
