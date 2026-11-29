import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Colours that Flutter's ColorScheme does not have, for light and dark
/// mode. Read them in a widget with `context.palette.muted` etc.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.shadow,
    required this.text,
    required this.muted,
    required this.accent,
    required this.accentSoft,
    required this.navy,
    required this.success,
    required this.warning,
    required this.danger,
    required this.sidebar,
    required this.onSidebar,
  });

  /// Page background.
  final Color background;

  /// Cards, dialogs, app bars.
  final Color surface;

  /// Slightly tinted surface (inputs, inner panels, chat bubbles).
  final Color surfaceAlt;
  final Color border;
  final Color shadow;
  final Color text;

  /// Secondary text and icons.
  final Color muted;

  /// Primary blue.
  final Color accent;

  /// Light blue background for selected / highlighted things.
  final Color accentSoft;
  final Color navy;
  final Color success;
  final Color warning;
  final Color danger;

  /// Admin / desktop sidebar.
  final Color sidebar;
  final Color onSidebar;

  static const AppPalette light = AppPalette(
    background: AppColors.background,
    surface: AppColors.surface,
    surfaceAlt: AppColors.surfaceAlt,
    border: AppColors.border,
    shadow: Color(0x0F142D4E),
    text: AppColors.text,
    muted: AppColors.textMuted,
    accent: AppColors.primary,
    accentSoft: AppColors.lightBlue,
    navy: AppColors.navy,
    success: AppColors.success,
    warning: AppColors.warning,
    danger: AppColors.danger,
    sidebar: AppColors.navy,
    onSidebar: Colors.white,
  );

  static const AppPalette dark = AppPalette(
    background: AppColors.darkBackground,
    surface: AppColors.darkSurface,
    surfaceAlt: AppColors.darkSurfaceAlt,
    border: AppColors.darkBorder,
    shadow: Color(0x33000000),
    text: AppColors.darkText,
    muted: AppColors.darkTextMuted,
    accent: AppColors.darkPrimary,
    accentSoft: Color(0xFF16304F),
    navy: Color(0xFFBFD6F2),
    success: Color(0xFF2BBF83),
    warning: Color(0xFFF0AC45),
    danger: Color(0xFFEF6B6B),
    sidebar: AppColors.darkSidebar,
    onSidebar: AppColors.darkText,
  );

  @override
  AppPalette copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? border,
    Color? shadow,
    Color? text,
    Color? muted,
    Color? accent,
    Color? accentSoft,
    Color? navy,
    Color? success,
    Color? warning,
    Color? danger,
    Color? sidebar,
    Color? onSidebar,
  }) {
    return AppPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      border: border ?? this.border,
      shadow: shadow ?? this.shadow,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      navy: navy ?? this.navy,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      sidebar: sidebar ?? this.sidebar,
      onSidebar: onSidebar ?? this.onSidebar,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      background: mix(background, other.background),
      surface: mix(surface, other.surface),
      surfaceAlt: mix(surfaceAlt, other.surfaceAlt),
      border: mix(border, other.border),
      shadow: mix(shadow, other.shadow),
      text: mix(text, other.text),
      muted: mix(muted, other.muted),
      accent: mix(accent, other.accent),
      accentSoft: mix(accentSoft, other.accentSoft),
      navy: mix(navy, other.navy),
      success: mix(success, other.success),
      warning: mix(warning, other.warning),
      danger: mix(danger, other.danger),
      sidebar: mix(sidebar, other.sidebar),
      onSidebar: mix(onSidebar, other.onSidebar),
    );
  }
}

/// Shortcut: `context.palette.muted`.
extension PaletteContext on BuildContext {
  AppPalette get palette => Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}
