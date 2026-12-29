import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../settings/settings.dart';

/// Цвета темы. Значения взяты из версии для iPhone.
@immutable
class Look extends ThemeExtension<Look> {
  const Look({
    required this.background,
    required this.elevated,
    required this.chip,
    required this.chipSelected,
    required this.chipSelectedText,
    required this.primary,
    required this.secondary,
    required this.placeholder,
    required this.divider,
    required this.accent,
    required this.track,
    this.previewTitle = Colors.white,
    this.isDark = true,
    this.isMatrix = false,
    this.hasGreenCovers = false,
  });

  static const dark = Look(
    background: Color(0xFF0F0F0F),
    elevated: Color(0xFF212121),
    chip: Color(0xFF272727),
    chipSelected: Color(0xFFF1F1F1),
    chipSelectedText: Color(0xFF0F0F0F),
    primary: Color(0xFFF1F1F1),
    secondary: Color(0xFFAAAAAA),
    placeholder: Color(0xFF272727),
    divider: Color(0xFF3F3F3F),
    accent: Color(0xFF3EA6FF),
    track: Color(0xFF3F3F3F),
  );

  /// Карточка-кадр поверх обложки в светлой теме: тёмная, но с яркой картинкой.
  static const frame = Look(
    background: Color(0xFF0F0F0F),
    elevated: Color(0xFF212121),
    chip: Color(0xFF272727),
    chipSelected: Color(0xFFF1F1F1),
    chipSelectedText: Color(0xFF0F0F0F),
    primary: Color(0xFFFFFFFF),
    secondary: Color(0xFFD0D0D0),
    placeholder: Color(0xFF272727),
    divider: Color(0x00000000),
    accent: Color(0xFF5AB4FF),
    track: Color(0xFF5A5A5A),
  );

  static const light = Look(
    background: Color(0xFFFFFFFF),
    elevated: Color(0xFFFFFFFF),
    chip: Color(0xFFF2F2F2),
    chipSelected: Color(0xFF0F0F0F),
    chipSelectedText: Color(0xFFFFFFFF),
    primary: Color(0xFF0F0F0F),
    secondary: Color(0xFF606060),
    placeholder: Color(0xFFE5E5E5),
    divider: Color(0xFFE5E5E5),
    accent: Color(0xFF065FD4),
    track: Color(0xFFD9D9D9),
    isDark: false,
  );

  static Look matrix({required bool greenCovers}) => Look(
    background: const Color(0xFF010504),
    elevated: const Color(0xFF05110B),
    chip: const Color(0xFF05110B),
    chipSelected: const Color(0xFF4FFF94),
    chipSelectedText: const Color(0xFF00170A),
    primary: const Color(0xFF96F5AE),
    secondary: const Color(0xFF83C697),
    placeholder: const Color(0xFF05110B),
    divider: const Color(0xFF1F5A34),
    accent: const Color(0xFF4FFF94),
    track: const Color(0xFF3F3F3F),
    previewTitle: const Color(0xFF96F5AE),
    isMatrix: true,
    hasGreenCovers: greenCovers,
  );

  /// Просмотренное красное, скачанное синее — во всех темах.
  static const played = Color(0xFFFF0000), cached = Color(0xFF3EA6FF);
  static const brandRed = Color(0xFFFF0000), liveRed = Color(0xFFCC0000);

  static const _avatars = [
    Color(0xFF5E35B1), Color(0xFF00897B), Color(0xFFD81B60), Color(0xFF3949AB), //
    Color(0xFFF4511E), Color(0xFF7CB342), Color(0xFF8E24AA), Color(0xFF039BE5),
  ];

  /// Постоянный цвет кружка с буквой, пока нет картинки канала.
  static Color avatar(String title) => _avatars[title.runes.fold(0, (sum, rune) => sum + rune) % _avatars.length];

  final Color background, elevated, chip, chipSelected, chipSelectedText;
  final Color primary, secondary, placeholder, divider, accent, track;

  /// Название поверх обложки.
  final Color previewTitle;
  final bool isDark, isMatrix, hasGreenCovers;

  /// Пояснение под строкой настроек: у iPhone оно светлее обычного второго цвета.
  Color get note => isMatrix ? secondary : (isDark ? const Color(0x99EBEBF5) : const Color(0x993C3C43));

  /// Тень поверх пустой обложки, пока картинка не пришла.
  Color get emptyCover => isDark ? const Color(0x17EBEBF5) : const Color(0x173C3C43);

  static Look of(BuildContext context) => Theme.of(context).extension<Look>()!;

  /// Без явного выбора приложение берёт тему телефона.
  static Look choose(Settings settings, Brightness phone) => switch (settings.appearance) {
    Appearance.light => light,
    Appearance.dark => dark,
    Appearance.matrix => matrix(greenCovers: settings.greenCovers),
    null => phone == Brightness.dark ? dark : light,
  };

  ThemeData get theme {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final base = ThemeData(
      brightness: brightness,
      scaffoldBackgroundColor: background,
      canvasColor: background,
      dividerColor: divider,
      typography: _typography,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      colorScheme: ColorScheme.fromSeed(
        seedColor: accent,
        brightness: brightness,
        surface: background,
        primary: accent,
        onPrimary: chipSelectedText,
        onSurface: primary,
        onSurfaceVariant: secondary,
        surfaceContainerHigh: elevated,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: primary,
        scrolledUnderElevation: 0,
        centerTitle: true,
      ),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: elevated, surfaceTintColor: Colors.transparent),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: secondary, strokeWidth: 2.5),
      extensions: [this],
    );
    return base.copyWith(
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle: base.textTheme.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w600, color: primary),
      ),
      textTheme: base.textTheme.apply(bodyColor: primary, displayColor: primary),
    );
  }

  /// Material раздвигает буквы и строки. Здесь надписи стоят так, как их задумал шрифт телефона, и как в версии на Swift.
  static Typography get _typography =>
      Typography.material2021(platform: defaultTargetPlatform, englishLike: _plain, dense: _plain, tall: _plain);
  static final _plain = () {
    TextStyle style(double size, [FontWeight weight = FontWeight.normal]) => TextStyle(
      inherit: false,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: 0,
      textBaseline: TextBaseline.alphabetic,
    );
    return TextTheme(
      displayLarge: style(57),
      displayMedium: style(45),
      displaySmall: style(36), //
      headlineLarge: style(32),
      headlineMedium: style(28),
      headlineSmall: style(24),
      titleLarge: style(22),
      titleMedium: style(16, FontWeight.w500),
      titleSmall: style(14, FontWeight.w500),
      bodyLarge: style(16),
      bodyMedium: style(14),
      bodySmall: style(12),
      labelLarge: style(14, FontWeight.w500),
      labelMedium: style(12, FontWeight.w500),
      labelSmall: style(11, FontWeight.w500),
    );
  }();

  @override
  Look copyWith() => this;

  /// Тема меняется сразу, без промежуточных цветов.
  @override
  Look lerp(ThemeExtension<Look>? other, double t) => other is Look && t > 0 ? other : this;
}
