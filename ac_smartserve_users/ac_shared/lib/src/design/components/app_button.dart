import 'package:flutter/material.dart';

import '../app_palette.dart';

enum AppButtonVariant { primary, secondary, danger, text }

/// One button for the whole app. Shows a spinner while [loading].
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = AppButtonVariant.primary,
    this.loading = false,
    this.expand = false,
  });

  const AppButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
  }) : variant = AppButtonVariant.secondary;

  const AppButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
  }) : variant = AppButtonVariant.danger;

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AppButtonVariant variant;
  final bool loading;

  /// Full width.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final action = loading ? null : onPressed;
    final spinnerColor = variant == AppButtonVariant.primary || variant == AppButtonVariant.danger ? Colors.white : p.accent;
    final Widget leading = loading
        ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: spinnerColor))
        : (icon != null ? Icon(icon, size: 18) : const SizedBox.shrink());
    final hasLeading = loading || icon != null;
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);

    final Widget button = switch (variant) {
      AppButtonVariant.primary => hasLeading
          ? FilledButton.icon(onPressed: action, icon: leading, label: text)
          : FilledButton(onPressed: action, child: text),
      AppButtonVariant.danger => hasLeading
          ? FilledButton.icon(
              onPressed: action,
              icon: leading,
              label: text,
              style: FilledButton.styleFrom(backgroundColor: p.danger),
            )
          : FilledButton(onPressed: action, style: FilledButton.styleFrom(backgroundColor: p.danger), child: text),
      AppButtonVariant.secondary => hasLeading
          ? OutlinedButton.icon(onPressed: action, icon: leading, label: text)
          : OutlinedButton(onPressed: action, child: text),
      AppButtonVariant.text => hasLeading
          ? TextButton.icon(onPressed: action, icon: leading, label: text)
          : TextButton(onPressed: action, child: text),
    };
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}
