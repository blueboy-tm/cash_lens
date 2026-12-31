import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;

abstract final class CashLensTheme {
  static const accent = Color(0xff175e59);
  static const deep = Color(0xff174f4a);
  static const ink = Color(0xff172f2c);
  static const muted = Color(0xff667773);
  static const background = Color(0xfff6f8f6);
  static const outline = Color(0xffe1e7e3);
  static const tint = Color(0xffe6f0ec);
  static const positive = Color(0xff237657);
  static const negative = Color(0xffad5554);

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(seedColor: accent).copyWith(
      surface: Colors.white,
      onSurface: ink,
      onSurfaceVariant: muted,
      outline: outline,
    );
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Estedad',
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: background,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: Color(0xffdceee8),
        height: 72,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        alignLabelWithHint: true,
        floatingLabelAlignment: FloatingLabelAlignment.start,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: outline)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: accent, width: 1.5)),
      ),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: shape,
      )),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        elevation: 0,
        shape: shape,
      )),
      dividerTheme: const DividerThemeData(color: outline),
    );
  }

  /// A restrained graphite/blue palette, with distinct surface levels and
  /// legible contrast for financial information on dark backgrounds.
  static ThemeData dark() {
    const bg = Color(0xff121418);
    const chrome = Color(0xff181b21);
    const surface = Color(0xff1e2229);
    const field = Color(0xff272c35);
    const border = Color(0xff383e49);
    const text = Color(0xffe9edf4);
    const mutedText = Color(0xffb1bac8);
    const blue = Color(0xffa9bdf8);
    const onAccent = Color(0xff18243f);
    const selected = Color(0xff34415e);
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xff8fa8ed),
      brightness: Brightness.dark,
    ).copyWith(
      primary: blue,
      onPrimary: onAccent,
      primaryContainer: selected,
      onPrimaryContainer: text,
      secondary: const Color(0xffbdc6d7),
      onSecondary: const Color(0xff232c3b),
      secondaryContainer: selected,
      onSecondaryContainer: text,
      tertiary: const Color(0xffbec3eb),
      onTertiary: const Color(0xff232a44),
      surface: surface,
      surfaceDim: bg,
      surfaceBright: field,
      surfaceContainerLowest: bg,
      surfaceContainerLow: chrome,
      surfaceContainer: field,
      surfaceContainerHigh: const Color(0xff303640),
      surfaceContainerHighest: const Color(0xff3a414d),
      onSurface: text,
      onSurfaceVariant: mutedText,
      outline: const Color(0xff747e8e),
      outlineVariant: border,
      surfaceTint: Colors.transparent,
      error: const Color(0xffffacaa),
      onError: const Color(0xff4e191c),
      errorContainer: const Color(0xff512d32),
      onErrorContainer: const Color(0xffffd9d7),
    );
    final buttonShape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));
    final inputShape = BorderRadius.circular(14);
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Estedad',
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: surface,
      appBarTheme: const AppBarTheme(
        centerTitle: false,
        backgroundColor: chrome,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: chrome,
        indicatorColor: selected,
        surfaceTintColor: Colors.transparent,
        height: 72,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: field,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        alignLabelWithHint: true,
        floatingLabelAlignment: FloatingLabelAlignment.start,
        border: OutlineInputBorder(borderRadius: inputShape),
        enabledBorder: OutlineInputBorder(
            borderRadius: inputShape,
            borderSide: const BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(
            borderRadius: inputShape,
            borderSide: const BorderSide(color: blue, width: 1.5)),
      ),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: buttonShape,
      )),
      elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
        backgroundColor: blue,
        foregroundColor: onAccent,
        minimumSize: const Size(48, 48),
        elevation: 0,
        shape: buttonShape,
      )),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: border),
        shape: buttonShape,
      )),
      dividerTheme: const DividerThemeData(color: border),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: blue,
        selectionColor: selected,
        selectionHandleColor: blue,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: field,
        contentTextStyle: TextStyle(color: text),
        actionTextColor: blue,
      ),
    );
  }

  static BoxDecoration card({double radius = 20}) => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: outline),
      );

  static String formatAmount(BuildContext context, num amount) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    return (intl.NumberFormat.decimalPattern(locale)..maximumFractionDigits = 8)
        .format(amount);
  }
}
