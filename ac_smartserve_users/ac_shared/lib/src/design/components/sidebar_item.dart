import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_spacing.dart';

/// One item of the navy sidebar (admin app, and the customer /
/// technician app on wide screens).
/// compact: icon only (narrow windows).
class SidebarItem extends StatefulWidget {
  const SidebarItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
    this.color,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  /// Text / icon colour override (e.g. red for Logout).
  final Color? color;

  /// Number shown on the right (e.g. unread notifications). 0 = none.
  final int badge;

  @override
  State<SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final on = p.onSidebar;
    final fg = widget.color ?? (widget.selected ? on : on.withValues(alpha: 0.72));
    final bg = widget.selected
        ? on.withValues(alpha: 0.12)
        : (_hover ? on.withValues(alpha: 0.06) : Colors.transparent);

    final item = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          padding: EdgeInsets.symmetric(horizontal: widget.compact ? 0 : 12, vertical: 11),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.button - 2)),
          child: Row(
            mainAxisAlignment: widget.compact ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              Icon(widget.icon, color: widget.selected && widget.color == null ? const Color(0xFF8EC0FF) : fg, size: 19),
              if (!widget.compact) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 14,
                      fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (widget.badge > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(AppRadius.pill)),
                    child: Text(
                      widget.badge > 99 ? '99+' : '${widget.badge}',
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );

    return widget.compact ? Tooltip(message: widget.label, child: item) : item;
  }
}
