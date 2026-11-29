/// Spacing, corner radius and icon sizes used everywhere.
class AppSpacing {
  AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

class AppRadius {
  AppRadius._();

  /// Buttons, inputs, chips inside cards.
  static const double button = 12;

  /// Cards and panels.
  static const double card = 16;

  /// Dialogs, bottom sheets, large hero cards.
  static const double large = 20;

  /// Pills (status badges).
  static const double pill = 999;
}

class AppIconSize {
  AppIconSize._();

  static const double sm = 16;
  static const double md = 20;
  static const double lg = 24;
}

/// Screen widths where the layout changes.
class AppBreakpoints {
  AppBreakpoints._();

  /// From here on: centred content with more side padding.
  static const double tablet = 600;

  /// From here on: a sidebar instead of a bottom bar / drawer.
  static const double desktop = 900;
}
