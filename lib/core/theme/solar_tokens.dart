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
