import 'dart:ui';
import 'package:flutter/material.dart';

class AppTheme {
  // Core Colors
  static const Color backgroundDark = Color(0xFF0F0F13);
  static const Color backgroundLight = Color(0xFF1E1E24);
  static const Color accentPrimary = Color(0xFFB130E0);
  static const Color accentSecondary = Color(0xFF5532F1);
  static const Color textPrimary = Colors.white;
  static const Color textSecondary = Colors.white70;
  static const Color textMuted = Colors.white38;

  // Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2A0845), Color(0xFF0D0D11)],
  );

  static const LinearGradient accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentSecondary, accentPrimary],
  );

  // Outfit is bundled with the app for fast, offline text rendering.
  static TextTheme textTheme = TextTheme(
    displayLarge: TextStyle(
      fontFamily: 'Outfit',
      fontSize: 32,
      fontWeight: FontWeight.bold,
      color: textPrimary,
      letterSpacing: -0.5,
    ),
    displayMedium: TextStyle(
      fontFamily: 'Outfit',
      fontSize: 28,
      fontWeight: FontWeight.bold,
      color: textPrimary,
      letterSpacing: -0.5,
    ),
    titleLarge: TextStyle(
      fontFamily: 'Outfit',
      fontSize: 22,
      fontWeight: FontWeight.w600,
      color: textPrimary,
    ),
    titleMedium: TextStyle(
      fontFamily: 'Outfit',
      fontSize: 18,
      fontWeight: FontWeight.w600,
      color: textPrimary,
    ),
    bodyLarge: TextStyle(
      fontFamily: 'Outfit',
      fontSize: 16,
      fontWeight: FontWeight.normal,
      color: textPrimary,
    ),
    bodyMedium: TextStyle(
      fontFamily: 'Outfit',
      fontSize: 14,
      fontWeight: FontWeight.normal,
      color: textSecondary,
    ),
    labelLarge: TextStyle(
      fontFamily: 'Outfit',
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: textPrimary,
    ),
  );

  // ThemeData
  static ThemeData get themeData {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: backgroundDark,
      primaryColor: accentPrimary,
      colorScheme: const ColorScheme.dark(
        primary: accentPrimary,
        secondary: accentSecondary,
        surface: backgroundDark,
        surfaceContainerHigh: backgroundLight,
      ),
      textTheme: textTheme,
      useMaterial3: true,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: textPrimary),
        titleTextStyle: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
      ),
      iconTheme: const IconThemeData(color: textPrimary),
    );
  }

  // Glassmorphic Decoration
  static BoxDecoration glassDecoration({
    double opacity = 0.05,
    double borderRadius = 16.0,
    Color? surfaceColor,
  }) {
    return BoxDecoration(
      color: surfaceColor ?? Colors.white.withValues(alpha: opacity),
      borderRadius: BorderRadius.circular(borderRadius),
      border: Border.all(
        color: Colors.white.withValues(alpha: 0.1),
        width: 1.0,
      ),
    );
  }

  // Glassmorphic Widget Builder
  static Widget buildGlassContainer({
    required Widget child,
    double opacity = 0.05,
    double blur = 0.0,
    double borderRadius = 16.0,
    EdgeInsetsGeometry? padding,
    EdgeInsetsGeometry? margin,
    Color? surfaceColor,
  }) {
    final surface = Container(
      padding: padding,
      decoration: glassDecoration(
        opacity: opacity,
        borderRadius: borderRadius,
        surfaceColor: surfaceColor,
      ),
      child: Material(color: Colors.transparent, child: child),
    );
    return Container(
      margin: margin,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: blur <= 0
            ? surface
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: surface,
              ),
      ),
    );
  }
}
