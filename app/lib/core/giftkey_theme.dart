import 'package:flutter/material.dart';

abstract final class GiftKeyColors {
  static const coral = Color(0xFFF35B5B);
  static const coralDark = Color(0xFFCB343B);
  static const ink = Color(0xFF201C24);
  static const porcelain = Color(0xFFFAF9FC);
  static const mist = Color(0xFFF1EFF5);
  static const warmPink = Color(0xFFFFE1DE);
  static const amber = Color(0xFFF3A33B);
  static const sage = Color(0xFF5F7D69);
}

ThemeData buildGiftKeyTheme() {
  const scheme = ColorScheme.light(
    primary: GiftKeyColors.coral,
    onPrimary: Colors.white,
    secondary: GiftKeyColors.sage,
    onSecondary: Colors.white,
    surface: Colors.white,
    onSurface: GiftKeyColors.ink,
    error: GiftKeyColors.coralDark,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: GiftKeyColors.porcelain,
    fontFamily: 'PingFang SC',
    fontFamilyFallback: const ['SF Pro Text', 'Microsoft YaHei', 'sans-serif'],
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontSize: 28,
        height: 1.25,
        fontWeight: FontWeight.w800,
      ),
      headlineMedium: TextStyle(
        fontSize: 22,
        height: 1.3,
        fontWeight: FontWeight.w800,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        height: 1.35,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        height: 1.35,
        fontWeight: FontWeight.w700,
      ),
      bodyLarge: TextStyle(fontSize: 16, height: 1.55),
      bodyMedium: TextStyle(fontSize: 14, height: 1.5),
      labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    ),
    cardTheme: const CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: GiftKeyColors.coral, width: 1.4),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      height: 68,
      backgroundColor: Colors.white,
      indicatorColor: GiftKeyColors.warmPink,
      labelTextStyle: WidgetStatePropertyAll(
        TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: GiftKeyColors.ink,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
    ),
  );
}
