import 'package:flutter/material.dart';

/// Общий вид: цвета и размеры, одинаковые на всех экранах.
abstract final class Look {
  static const background = Color(0xFF0F0F0F), surface = Color(0xFF212121), quiet = Color(0xFFAAAAAA);

  /// Просмотренное красное, загруженное и скачанное синее.
  static const watched = Color(0xFFFF2B2B), loaded = Color(0xFF3EA6FF);
  static const mint = Color(0xFF62F0A8);

  static ThemeData get theme => ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: background,
    colorScheme: ColorScheme.fromSeed(seedColor: mint, brightness: Brightness.dark, surface: background),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: background, height: 64),
    appBarTheme: const AppBarTheme(backgroundColor: background, scrolledUnderElevation: 0),
  );
}
