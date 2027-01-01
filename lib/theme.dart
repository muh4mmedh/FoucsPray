import 'package:material_ui/material_ui.dart';

/// Corner radii: the panel's top, cards and dialogs, icon tiles.
const kPanelRadius = 28.0;
const kRadius = 20.0;
const kTileRadius = 14.0;
const kGap = 16.0;

/// How strongly the smaller words on the accent colour are drawn.
const quietSoft = 0.85;

/// Panel changes: short and easing out.
const kMotion = Duration(milliseconds: 240);

/// Zero when the phone asks for less motion.
Duration motion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : kMotion;

/// One soft green shadow per floating element.
const kFloatingShadow = [
  BoxShadow(
    color: Color(0x730E3C34),
    offset: Offset(0, 6),
    blurRadius: 16,
    spreadRadius: -8,
  ),
];
const kPanelShadow = [
  BoxShadow(
    color: Color(0x660E3C34),
    offset: Offset(0, -10),
    blurRadius: 34,
    spreadRadius: -16,
  ),
];

const _corners = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(kRadius)),
);

/// Large titles are big to begin with, so they grow less than other text.
/// Everything else follows the phone's setting in full.
class LargeTitle extends StatelessWidget {
  const LargeTitle(this.words, this.style, {super.key});

  final String words;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: Text(words, style: style),
  );
}

/// A religion's or a setting's icon on the tint colour.
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.size = 42});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(kTileRadius),
      ),
      child: Icon(icon, size: size * 0.55, color: colors.primary),
    );
  }
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final accent = Color(dark ? 0xFF86D9C6 : 0xFF0E5A4F);
  final onAccent = Color(dark ? 0xFF0B2B2A : 0xFFFFFFFF);
  final tint = Color(dark ? 0xFF2A3A50 : 0xFFE2F0EC);
  final ink = Color(dark ? 0xFFEAF0F4 : 0xFF14211E);
  final muted = Color(dark ? 0xFFAEBBCB : 0xFF52635E);
  final card = Color(dark ? 0xFF1C2536 : 0xFFFFFFFF);
  final line = Color(dark ? 0xFF323E54 : 0xFFE3E9E7);
  final page = Color(dark ? 0xFF151C2A : 0xFFF2F5F4);

  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xFF0E5A4F),
        brightness: brightness,
      ).copyWith(
        primary: accent,
        onPrimary: onAccent,
        primaryContainer: tint,
        onPrimaryContainer: ink,
        secondaryContainer: tint,
        onSecondaryContainer: accent,
        surface: page,
        onSurface: ink,
        onSurfaceVariant: muted,
        surfaceContainerLowest: card,
        surfaceContainerLow: card,
        surfaceContainer: card,
        surfaceContainerHigh: card,
        surfaceContainerHighest: tint,
        outline: muted,
        outlineVariant: line,
      );

  TextStyle style(
    double size,
    FontWeight weight, [
    double height = 1.3,
    Color? color,
  ]) => TextStyle(
    fontFamily: 'Figtree',
    fontSize: size,
    fontWeight: weight,
    height: height,
    color: color ?? ink,
    // Large titles sit a little tighter.
    letterSpacing: size >= 22 ? size * -0.02 : 0,
  );

  const buttonSize = Size(64, 52);
  const buttonPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 12);
  final buttonText = style(17, FontWeight.w600);

  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Figtree',
    colorScheme: scheme,
    scaffoldBackgroundColor: page,
    textTheme: TextTheme(
      displaySmall: style(30, FontWeight.w700, 1.15),
      headlineMedium: style(28, FontWeight.w700, 1.15),
      headlineSmall: style(26, FontWeight.w700, 1.15),
      titleLarge: style(22, FontWeight.w700, 1.25),
      titleMedium: style(17, FontWeight.w600, 1.25),
      titleSmall: style(16, FontWeight.w600),
      bodyLarge: style(17, FontWeight.w400, 1.45),
      bodyMedium: style(15, FontWeight.w400, 1.4, muted),
      labelLarge: style(16, FontWeight.w600),
      labelMedium: style(14, FontWeight.w500, 1.3, muted),
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const Icon(Icons.arrow_back_rounded),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: page,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: style(22, FontWeight.w700),
    ),
    cardTheme: CardThemeData(
      color: card,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: _corners,
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: kGap),
      titleTextStyle: style(17, FontWeight.w600, 1.3),
      subtitleTextStyle: style(15, FontWeight.w400, 1.4, muted),
      minVerticalPadding: 12,
    ),
    dialogTheme: DialogThemeData(backgroundColor: card, shape: _corners),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
    inputDecorationTheme: const InputDecorationThemeData(
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(kTileRadius)),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Colors.transparent : muted,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      inactiveTrackColor: accent.withValues(alpha: 0.24),
      thumbColor: accent,
      activeTickMarkColor: Colors.transparent,
      inactiveTickMarkColor: Colors.transparent,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: const StadiumBorder(),
        textStyle: buttonText,
        iconSize: 20,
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
