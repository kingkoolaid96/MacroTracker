import 'package:flutter/material.dart';

/// Stable palette and semantic nutrient colors for Nighttime Solarpunk.
abstract final class SolarColors {
  static const nightSky = Color(0xFF0F1C2E);
  static const deepTwilight = Color(0xFF13263A);
  static const glassCanopy = Color(0xFF193247);
  static const softHorizon = Color(0xFF24465C);
  static const skyGlow = Color(0xFF45C6F5);
  static const leafGreen = Color(0xFF7ED957);
  static const orbitLime = Color(0xFFB7F34A);
  static const solarGold = Color(0xFFFFC93D);
  static const moonCream = Color(0xFFF6F1E7);
  static const softCloud = Color(0xFFD9E7EF);
  static const mistBlue = Color(0xFF9BB6C5);
  static const softCoral = Color(0xFFFF7B7B);

  static const calories = skyGlow;
  static const protein = leafGreen;
  static const carbs = solarGold;
  static const fat = Color(0xFF74E0D5);
  static const fiber = orbitLime;

  // Concise aliases for surface and text roles.
  static const sky = nightSky;
  static const twilight = deepTwilight;
  static const card = glassCanopy;
  static const border = softHorizon;
  static const cyan = skyGlow;
  static const green = leafGreen;
  static const lime = orbitLime;
  static const gold = solarGold;
  static const text = moonCream;
  static const secondaryText = softCloud;
  static const mutedText = mistBlue;
  static const error = softCoral;
}

/// Immutable, interpolatable semantic colors for the active theme.
@immutable
class SolarPalette extends ThemeExtension<SolarPalette> {
  const SolarPalette({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.fiber,
    required this.sky,
    required this.twilight,
    required this.card,
    required this.border,
    required this.cyan,
    required this.green,
    required this.lime,
    required this.gold,
    required this.text,
    required this.secondaryText,
    required this.mutedText,
    required this.error,
  });

  final Color calories;
  final Color protein;
  final Color carbs;
  final Color fat;
  final Color fiber;
  final Color sky;
  final Color twilight;
  final Color card;
  final Color border;
  final Color cyan;
  final Color green;
  final Color lime;
  final Color gold;
  final Color text;
  final Color secondaryText;
  final Color mutedText;
  final Color error;

  static const nighttime = SolarPalette(
    calories: SolarColors.calories,
    protein: SolarColors.protein,
    carbs: SolarColors.carbs,
    fat: SolarColors.fat,
    fiber: SolarColors.fiber,
    sky: SolarColors.sky,
    twilight: SolarColors.twilight,
    card: SolarColors.card,
    border: SolarColors.border,
    cyan: SolarColors.cyan,
    green: SolarColors.green,
    lime: SolarColors.lime,
    gold: SolarColors.gold,
    text: SolarColors.text,
    secondaryText: SolarColors.secondaryText,
    mutedText: SolarColors.mutedText,
    error: SolarColors.error,
  );

  static const forestDusk = SolarPalette(
    calories: Color(0xFF77C9F1),
    protein: Color(0xFF94DF83),
    carbs: Color(0xFFFFD36A),
    fat: Color(0xFF85DFD3),
    fiber: Color(0xFFC8E97A),
    sky: Color(0xFF181B17),
    twilight: Color(0xFF20271F),
    card: Color(0xFF29342A),
    border: Color(0xFF445745),
    cyan: Color(0xFF77C9F1),
    green: Color(0xFF94DF83),
    lime: Color(0xFFC8E97A),
    gold: Color(0xFFFFD36A),
    text: Color(0xFFF7F2E6),
    secondaryText: Color(0xFFDFE9DA),
    mutedText: Color(0xFFB3C8AE),
    error: Color(0xFFFF9992),
  );

  static SolarPalette of(BuildContext context) =>
      Theme.of(context).extension<SolarPalette>() ?? nighttime;

  LinearGradient get skyGradient => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [twilight, sky],
  );
  LinearGradient get cardGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [card, twilight],
  );
  LinearGradient get accentGradient => LinearGradient(colors: [cyan, green]);

  @override
  SolarPalette copyWith({
    Color? calories,
    Color? protein,
    Color? carbs,
    Color? fat,
    Color? fiber,
    Color? sky,
    Color? twilight,
    Color? card,
    Color? border,
    Color? cyan,
    Color? green,
    Color? lime,
    Color? gold,
    Color? text,
    Color? secondaryText,
    Color? mutedText,
    Color? error,
  }) => SolarPalette(
    calories: calories ?? this.calories,
    protein: protein ?? this.protein,
    carbs: carbs ?? this.carbs,
    fat: fat ?? this.fat,
    fiber: fiber ?? this.fiber,
    sky: sky ?? this.sky,
    twilight: twilight ?? this.twilight,
    card: card ?? this.card,
    border: border ?? this.border,
    cyan: cyan ?? this.cyan,
    green: green ?? this.green,
    lime: lime ?? this.lime,
    gold: gold ?? this.gold,
    text: text ?? this.text,
    secondaryText: secondaryText ?? this.secondaryText,
    mutedText: mutedText ?? this.mutedText,
    error: error ?? this.error,
  );

  @override
  SolarPalette lerp(covariant SolarPalette? other, double t) {
    if (other == null) return this;
    return SolarPalette(
      calories: Color.lerp(calories, other.calories, t)!,
      protein: Color.lerp(protein, other.protein, t)!,
      carbs: Color.lerp(carbs, other.carbs, t)!,
      fat: Color.lerp(fat, other.fat, t)!,
      fiber: Color.lerp(fiber, other.fiber, t)!,
      sky: Color.lerp(sky, other.sky, t)!,
      twilight: Color.lerp(twilight, other.twilight, t)!,
      card: Color.lerp(card, other.card, t)!,
      border: Color.lerp(border, other.border, t)!,
      cyan: Color.lerp(cyan, other.cyan, t)!,
      green: Color.lerp(green, other.green, t)!,
      lime: Color.lerp(lime, other.lime, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
      text: Color.lerp(text, other.text, t)!,
      secondaryText: Color.lerp(secondaryText, other.secondaryText, t)!,
      mutedText: Color.lerp(mutedText, other.mutedText, t)!,
      error: Color.lerp(error, other.error, t)!,
    );
  }
}
