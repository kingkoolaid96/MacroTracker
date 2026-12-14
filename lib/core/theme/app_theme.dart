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
  static ThemeData build({bool forestDusk = false}) {
    final palette = forestDusk
        ? SolarPalette.forestDusk
        : SolarPalette.nighttime;
    final scheme = ColorScheme.dark(
      primary: palette.cyan,
      onPrimary: palette.sky,
      secondary: palette.green,
      onSecondary: palette.sky,
      tertiary: palette.gold,
      onTertiary: palette.sky,
      error: palette.error,
      onError: palette.sky,
      surface: palette.sky,
      onSurface: palette.text,
      onSurfaceVariant: palette.secondaryText,
      surfaceContainerLowest: palette.sky,
      surfaceContainerLow: palette.twilight,
      surfaceContainer: palette.card,
      surfaceContainerHigh: palette.card,
      surfaceContainerHighest: palette.border,
      outline: palette.mutedText,
      outlineVariant: palette.border,
      primaryContainer: palette.border,
      onPrimaryContainer: palette.text,
      secondaryContainer: palette.card,
      onSecondaryContainer: palette.green,
    );
    final base = ThemeData(
      brightness: Brightness.dark,
      colorScheme: scheme,
      useMaterial3: true,
    );
    final typography = base.typography;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(
        Radius.circular(SolarDecorations.radiusMedium),
      ),
      side: BorderSide(color: palette.border),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(
        Radius.circular(SolarDecorations.radiusSmall),
      ),
      // Unlike decorative card borders, input boundaries must be legible.
      borderSide: BorderSide(color: palette.mutedText),
    );
    return base.copyWith(
      extensions: [palette],
      scaffoldBackgroundColor: palette.sky,
      typography: typography.copyWith(
        englishLike: _largerPrincipalText(typography.englishLike),
        dense: _largerPrincipalText(typography.dense),
        tall: _largerPrincipalText(typography.tall),
      ),
      cardTheme: CardThemeData(
        color: palette.card,
        elevation: 0,
        shape: shape,
        margin: EdgeInsets.all(4),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.twilight,
        foregroundColor: palette.text,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.twilight,
        labelStyle: TextStyle(color: palette.secondaryText),
        hintStyle: TextStyle(color: palette.mutedText),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(SolarDecorations.radiusSmall),
          ),
          borderSide: BorderSide(color: palette.cyan, width: 2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(SolarDecorations.radiusSmall),
          ),
          borderSide: BorderSide(color: palette.error, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(
            Radius.circular(SolarDecorations.radiusSmall),
          ),
          borderSide: BorderSide(color: palette.error),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: palette.cyan,
          foregroundColor: palette.sky,
          shape: const StadiumBorder(),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: palette.cyan,
          foregroundColor: palette.sky,
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: palette.cyan,
          side: BorderSide(color: palette.cyan),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: palette.cyan),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: palette.twilight,
        indicatorColor: palette.border,
        surfaceTintColor: Colors.transparent,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: palette.twilight,
        selectedItemColor: palette.cyan,
        unselectedItemColor: palette.secondaryText,
      ),
      dividerTheme: DividerThemeData(color: palette.border),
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
