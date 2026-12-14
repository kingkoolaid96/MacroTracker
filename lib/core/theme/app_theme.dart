import 'package:flutter/material.dart';

import 'solar_tokens.dart';

export 'solar_tokens.dart';

abstract final class SolarDecorations {
  static const radiusSmall = 10.0;
  static const radiusMedium = 16.0;
  static const radiusLarge = 24.0;
  static const border = BorderSide(color: SolarColors.border);
  static const skyGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [SolarColors.twilight, SolarColors.sky],
  );
  static const cardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [SolarColors.card, SolarColors.twilight],
  );
  static const accentGradient = LinearGradient(
    colors: [SolarColors.cyan, SolarColors.green],
  );
  static const cardShadow = [
    BoxShadow(color: Color(0x40000A15), blurRadius: 16, offset: Offset(0, 6)),
  ];
}

abstract final class SolarTheme {
  static ThemeData build() {
    const scheme = ColorScheme.dark(
      primary: SolarColors.cyan,
      onPrimary: SolarColors.sky,
      secondary: SolarColors.green,
      onSecondary: SolarColors.sky,
      tertiary: SolarColors.gold,
      onTertiary: SolarColors.sky,
      error: SolarColors.error,
      onError: SolarColors.sky,
      surface: SolarColors.sky,
      onSurface: SolarColors.text,
      onSurfaceVariant: SolarColors.secondaryText,
      surfaceContainerLowest: SolarColors.sky,
      surfaceContainerLow: SolarColors.twilight,
      surfaceContainer: SolarColors.card,
      surfaceContainerHigh: SolarColors.card,
      surfaceContainerHighest: SolarColors.border,
      outline: SolarColors.mutedText,
      outlineVariant: SolarColors.border,
      primaryContainer: SolarColors.border,
      onPrimaryContainer: SolarColors.text,
      secondaryContainer: SolarColors.card,
      onSecondaryContainer: SolarColors.green,
    );
    final base = ThemeData(
      brightness: Brightness.dark,
      colorScheme: scheme,
      useMaterial3: true,
    );
    final typography = base.typography;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(
        Radius.circular(SolarDecorations.radiusMedium),
      ),
      side: SolarDecorations.border,
    );
    const fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(
        Radius.circular(SolarDecorations.radiusSmall),
      ),
      // Unlike decorative card borders, input boundaries must be legible.
      borderSide: BorderSide(color: SolarColors.mutedText),
    );
    return base.copyWith(
      scaffoldBackgroundColor: SolarColors.sky,
      typography: typography.copyWith(
        englishLike: _largerPrincipalText(typography.englishLike),
        dense: _largerPrincipalText(typography.dense),
        tall: _largerPrincipalText(typography.tall),
      ),
      cardTheme: const CardThemeData(
        color: SolarColors.card,
        elevation: 0,
        shape: shape,
        margin: EdgeInsets.all(4),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: SolarColors.card,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: SolarColors.twilight,
        foregroundColor: SolarColors.text,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: SolarColors.twilight,
        labelStyle: TextStyle(color: SolarColors.secondaryText),
        hintStyle: TextStyle(color: SolarColors.mutedText),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(SolarDecorations.radiusSmall),
          ),
          borderSide: BorderSide(color: SolarColors.cyan, width: 2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(SolarDecorations.radiusSmall),
          ),
          borderSide: BorderSide(color: SolarColors.error, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(SolarDecorations.radiusSmall),
          ),
          borderSide: BorderSide(color: SolarColors.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: SolarColors.cyan,
          foregroundColor: SolarColors.sky,
          shape: const StadiumBorder(),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SolarColors.cyan,
          foregroundColor: SolarColors.sky,
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: SolarColors.cyan,
          side: const BorderSide(color: SolarColors.cyan),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: SolarColors.cyan),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: SolarColors.twilight,
        indicatorColor: SolarColors.border,
        surfaceTintColor: Colors.transparent,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: SolarColors.twilight,
        selectedItemColor: SolarColors.cyan,
        unselectedItemColor: SolarColors.secondaryText,
      ),
      dividerTheme: const DividerThemeData(color: SolarColors.border),
    );
  }
}

// Preserve Material's locale-specific geometry and system text scaling.
TextTheme _largerPrincipalText(TextTheme text) => text.copyWith(
  bodySmall: text.bodySmall?.apply(fontSizeDelta: 1),
  bodyMedium: text.bodyMedium?.apply(fontSizeDelta: 1),
  bodyLarge: text.bodyLarge?.apply(fontSizeDelta: 1),
  labelSmall: text.labelSmall?.apply(fontSizeDelta: 1),
  labelMedium: text.labelMedium?.apply(fontSizeDelta: 1),
  labelLarge: text.labelLarge?.apply(fontSizeDelta: 1),
  titleSmall: text.titleSmall?.apply(fontSizeDelta: 1),
  titleMedium: text.titleMedium?.apply(fontSizeDelta: 1),
  titleLarge: text.titleLarge?.apply(fontSizeDelta: 1),
);
