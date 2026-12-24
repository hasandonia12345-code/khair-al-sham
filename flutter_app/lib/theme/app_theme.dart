import 'package:flutter/material.dart';

class AppTheme {
  static const Color primaryEmerald = Color(0xFF146C43);
  static const Color primaryEmeraldLight = Color(0xFF2EA067);

  // Neutral charcoal dark surfaces (no dark-green backgrounds)
  static const Color darkBg = Color(0xFF0F1117);
  static const Color darkSurface = Color(0xFF171A21);
  static const Color darkCard = Color(0xFF20242E);
  static const Color darkAppBar = Color(0xFF171B24);

  // Distinct harmonious accent colors for SYP price & worker name
  static const Color lightPriceColor = Color(0xFF0F766E);
  static const Color darkPriceColor = Color(0xFF34D399);
  static const Color lightWorkerColor = Color(0xFFB45309);
  static const Color darkWorkerColor = Color(0xFFFBBF24);

  static Color priceColor(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? darkPriceColor : lightPriceColor;
  }

  static Color workerColor(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? darkWorkerColor : lightWorkerColor;
  }

  static ThemeData light() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryEmerald,
      brightness: Brightness.light,
      primary: primaryEmerald,
      surface: Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFFF6F8F7),
      appBarTheme: const AppBarTheme(
        backgroundColor: primaryEmerald,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFE2E8E5)),
        ),
      ),
    );
  }

  static ThemeData dark() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: primaryEmeraldLight,
      brightness: Brightness.dark,
      primary: primaryEmeraldLight,
      surface: darkSurface,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: darkBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: darkAppBar,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: darkCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF2B303D)),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: darkSurface,
        indicatorColor: Color(0x332EA067),
      ),
    );
  }
}
