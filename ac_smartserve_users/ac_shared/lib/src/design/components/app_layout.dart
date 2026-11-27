import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_spacing.dart';

/// Paints the page background colour behind [child].
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(color: context.palette.background, child: child);
}

/// Page title + optional subtitle and trailing widget (e.g. a button).
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle = '', this.trailing});

  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.3)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(subtitle, style: TextStyle(color: context.palette.muted)),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Scrolling page content, centred and width-limited on tablets / PCs.
class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children, this.maxWidth = 820, this.padding});

  final List<Widget> children;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.tablet;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ListView(
          padding: padding ?? EdgeInsets.fromLTRB(wide ? 28 : 16, 16, wide ? 28 : 16, 32),
          children: children,
        ),
      ),
    );
  }
}

/// Small heading above a group of cards, with an optional action.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction, this.trailing});

  final String text;

  /// A text button on the right ("See all").
  final String? action;
  final VoidCallback? onAction;

  /// Any other widget on the right (instead of [action]).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, AppSpacing.xl - 4, 2, AppSpacing.sm + 2),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          if (action != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 32)),
              child: Text(action!),
            ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Lays children out in as many equal columns as fit (2 on phones).
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children, this.minTileWidth = 160, this.spacing = AppSpacing.md, this.maxColumns = 6});

  final List<Widget> children;
  final double minTileWidth;
  final double spacing;
  final int maxColumns;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = (c.maxWidth / (minTileWidth + spacing)).floor().clamp(1, maxColumns);
      final w = (c.maxWidth - spacing * (cols - 1)) / cols;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [for (final child in children) SizedBox(width: w, child: child)],
      );
    });
  }
}
