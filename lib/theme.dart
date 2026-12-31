import 'package:material_ui/material_ui.dart';

/// One corner radius for cards, sheets, fields and dialogs.
const kRadius = 16.0;
const kGap = 16.0;

const _corners = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(kRadius)),
);

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final accent = dark ? const Color(0xFF8CC2F0) : const Color(0xFF0B5FA5);
  final onAccent = dark ? const Color(0xFF06263F) : Colors.white;
  final surface = dark ? const Color(0xFF10171E) : const Color(0xFFF4F6F8);
  final card = dark ? const Color(0xFF1A242E) : Colors.white;
  final ink = dark ? const Color(0xFFE6ECF1) : const Color(0xFF14202B);
  final muted = dark ? const Color(0xFFADBAC6) : const Color(0xFF4A5A69);
  final line = dark ? const Color(0xFF33424F) : const Color(0xFFD5DDE4);
  final tint = dark ? const Color(0xFF17344C) : const Color(0xFFE1EEF8);

  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF0B5FA5),
        brightness: brightness,
      ).copyWith(
        primary: accent,
        onPrimary: onAccent,
        primaryContainer: tint,
        onPrimaryContainer: ink,
        surface: surface,
        onSurface: ink,
        onSurfaceVariant: muted,
        surfaceContainerLowest: card,
        surfaceContainerLow: card,
        surfaceContainer: card,
        surfaceContainerHigh: card,
        outline: muted,
        outlineVariant: line,
      );

  TextStyle style(
    double size,
    FontWeight weight, [
    double height = 1.3,
    Color? color,
  ]) => TextStyle(
    fontSize: size,
    fontWeight: weight,
    height: height,
    color: color ?? ink,
  );

  const buttonSize = Size(64, 52);
  const buttonPadding = EdgeInsets.symmetric(horizontal: 24, vertical: 14);
  final buttonText = style(17, FontWeight.w600);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: surface,
    textTheme: TextTheme(
      headlineMedium: style(28, FontWeight.w700, 1.2),
      titleLarge: style(22, FontWeight.w700, 1.25),
      titleMedium: style(18, FontWeight.w600),
      titleSmall: style(16, FontWeight.w600),
      bodyLarge: style(17, FontWeight.w400, 1.45),
      bodyMedium: style(15, FontWeight.w400, 1.45, muted),
      labelLarge: style(16, FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
      titleTextStyle: style(20, FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: _corners,
    ),
    dialogTheme: DialogThemeData(backgroundColor: card, shape: _corners),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadius)),
      ),
    ),
    dividerTheme: DividerThemeData(color: line, space: 1),
    inputDecorationTheme: const InputDecorationThemeData(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(kRadius)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: const StadiumBorder(),
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: const StadiumBorder(),
        side: BorderSide(color: line),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: const StadiumBorder(),
        textStyle: buttonText,
      ),
    ),
  );
}
