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
