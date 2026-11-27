import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_spacing.dart';

/// The basic card: white surface, rounded corners, thin border and a very
/// soft shadow. When [onTap] is set it shows a ripple and, on a computer,
/// a blue border on hover.
class AppCard extends StatefulWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg + 4),
    this.margin = EdgeInsets.zero,
    this.radius = AppRadius.card,
    this.onTap,
    this.color,
    this.borderColor,
    this.hoverEffect = true,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;
  final VoidCallback? onTap;

  /// Background (default: the surface colour).
  final Color? color;
  final Color? borderColor;

  /// Hover highlight for tappable cards on a computer.
  final bool hoverEffect;
  final bool shadow;

  @override
  State<AppCard> createState() => _AppCardState();
}

class _AppCardState extends State<AppCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.circular(widget.radius);
    final highlighted = _hover && widget.hoverEffect && widget.onTap != null;

    Widget content = Padding(padding: widget.padding, child: widget.child);
    if (widget.onTap != null) {
      content = InkWell(
        borderRadius: radius,
        onTap: widget.onTap,
        onHover: (h) => setState(() => _hover = h),
        child: content,
      );
    }

    return Padding(
      padding: widget.margin,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: widget.shadow
              ? [BoxShadow(color: p.shadow, blurRadius: highlighted ? 18 : 12, offset: const Offset(0, 4))]
              : null,
        ),
        child: Material(
          color: widget.color ?? p.surface,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: highlighted ? p.accent.withValues(alpha: 0.5) : (widget.borderColor ?? p.border)),
          ),
          clipBehavior: Clip.antiAlias,
          child: content,
        ),
      ),
    );
  }
}

/// A card with a title row (and optional icon / trailing widget).
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.subtitle = '',
    this.trailing,
    this.expandChild = false,
    this.padding = const EdgeInsets.all(AppSpacing.lg + 4),
  });

  final String title;
  final Widget child;
  final IconData? icon;
  final String subtitle;
  final Widget? trailing;
  final bool expandChild;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: expandChild ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: AppIconSize.md, color: p.accent),
                const SizedBox(width: AppSpacing.sm + 2),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    if (subtitle.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle, style: TextStyle(color: p.muted, fontSize: 13)),
                      ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          if (expandChild) Expanded(child: child) else child,
        ],
      ),
    );
  }
}

/// A rounded square with a tinted icon (used in lists, stats and tiles).
class IconBox extends StatelessWidget {
  const IconBox(this.icon, {super.key, this.color, this.size = 40, this.iconSize});

  final IconData icon;
  final Color? color;
  final double size;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.palette.accent;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, color: c, size: iconSize ?? size * 0.5),
    );
  }
}
