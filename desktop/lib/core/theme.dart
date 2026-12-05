import 'package:flutter/material.dart';

class PixelTheme {
  static const seed = Color(0xFF0F9D8A);
  static ThemeData light() => ThemeData(useMaterial3: true, colorSchemeSeed: seed, brightness: Brightness.light,
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()));
  static ThemeData dark() => ThemeData(useMaterial3: true, colorSchemeSeed: seed, brightness: Brightness.dark,
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()));
}
