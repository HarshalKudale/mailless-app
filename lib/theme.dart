/// The website's colours and type (its `.public` pages), for the app's own
/// screens.
library;

import 'package:material_ui/material_ui.dart';

const sans = 'Geist';
const mono = 'GeistMono';

/// What Material's scheme has no name for, and the names the website uses.
class Paint$ extends ThemeExtension<Paint$> {
  const Paint$({
    required this.bg,
    required this.paper,
    required this.soft,
    required this.fg,
    required this.muted,
    required this.line,
    required this.primary,
    required this.onPrimary,
    required this.tint,
    required this.ink,
    required this.blue,
    required this.ok,
    required this.bad,
    required this.badTint,
  });

  /// The page, and the cards and fields on it.
  final Color bg, paper, soft, fg, muted, line;
  final Color primary, onPrimary, tint;

  /// The dark bands letters land on.
  final Color ink;

  /// The other colour of the airmail edge.
  final Color blue;
  final Color ok, bad, badTint;

  static const light = Paint$(
    bg: Color(0xFFF9F4EC),
    paper: Color(0xFFFFFDFA),
    soft: Color(0xFFF1ECE4),
    fg: Color(0xFF201914),
    muted: Color(0xFF60564E),
    line: Color(0x26201914),
    primary: Color(0xFFBC4602),
    onPrimary: Color(0xFFFFFFFF),
    tint: Color(0xFFFFE8D6),
    ink: Color(0xFF231B16),
    blue: Color(0xFF265085),
    ok: Color(0xFF246E3A),
    bad: Color(0xFFBE2323),
    badTint: Color(0xFFFFE2DE),
  );

  static const dark = Paint$(
    bg: Color(0xFF110F0D),
    paper: Color(0xFF1B1815),
    soft: Color(0xFF25211E),
    fg: Color(0xFFF1EEE9),
    muted: Color(0xFFAAA39D),
    line: Color(0x21FFFFFF),
    primary: Color(0xFFF68C36),
    onPrimary: Color(0xFF190F0A),
    tint: Color(0xFF311F13),
    ink: Color(0xFF0A0806),
    blue: Color(0xFF5F91D1),
    ok: Color(0xFF6FC884),
    bad: Color(0xFFFD736D),
    badTint: Color(0xFF3F1917),
  );

  @override
  Paint$ copyWith() => this;

  @override
  Paint$ lerp(Paint$? other, double t) => t < .5 ? this : other ?? this;
}

extension Painted on BuildContext {
  Paint$ get paint => Theme.of(this).extension<Paint$>() ?? Paint$.light;
}

/// A headline: big, heavy and drawn tight.
TextStyle headline(BuildContext context, [double size = 38]) => TextStyle(
  fontFamily: sans,
  fontSize: size,
  height: 1.06,
  fontWeight: FontWeight.w800,
  letterSpacing: size * -.04,
  color: context.paint.fg,
);

const corners = BorderRadius.all(Radius.circular(11));

ThemeData appTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? Paint$.dark : Paint$.light;
  const shape = RoundedRectangleBorder(borderRadius: corners);
  const label = TextStyle(
    fontFamily: sans,
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: corners,
        borderSide: BorderSide(color: color, width: width),
      );
  return ThemeData(
    brightness: brightness,
    fontFamily: sans,
    extensions: [p],
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: p.primary,
          brightness: brightness,
        ).copyWith(
          primary: p.primary,
          onPrimary: p.onPrimary,
          surface: p.bg,
          onSurface: p.fg,
          onSurfaceVariant: p.muted,
          outline: p.line,
          outlineVariant: p.line,
          error: p.bad,
        ),
    scaffoldBackgroundColor: p.bg,
    dividerColor: p.line,
    textTheme: Typography.material2021().black.apply(
      fontFamily: sans,
      bodyColor: p.fg,
      displayColor: p.fg,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.paper,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      hintStyle: TextStyle(color: p.muted.withValues(alpha: .75)),
      border: border(p.line),
      enabledBorder: border(p.line),
      focusedBorder: border(p.primary, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        minimumSize: const Size.fromHeight(50),
        shape: shape,
        textStyle: label,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: p.paper,
        foregroundColor: p.fg,
        minimumSize: const Size.fromHeight(50),
        side: BorderSide(color: p.line),
        shape: shape,
        textStyle: label,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.fg,
        minimumSize: const Size(44, 44),
        shape: shape,
        textStyle: label.copyWith(
          fontSize: 14,
          decoration: TextDecoration.underline,
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.onPrimary : p.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.primary : p.soft,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.primary : p.line,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.ink,
      contentTextStyle: const TextStyle(
        fontFamily: sans,
        color: Color(0xFFEFEAE2),
      ),
    ),
  );
}
