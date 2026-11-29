import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';


// Small building blocks used on many admin pages.

// ---------------- a button that cannot be pressed twice ----------------

enum BusyKind { filled, tonal, outlined, text }

/// Runs [onPressed] and shows a small spinner while it runs. The button
/// is disabled until it finishes, so a second click does nothing.
class BusyButton extends StatefulWidget {
  const BusyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.kind = BusyKind.outlined,
    this.color,
  });

  final String label;
  final IconData? icon;

  /// null = disabled.
  final Future<void> Function()? onPressed;
  final BusyKind kind;
  final Color? color;

  @override
  State<BusyButton> createState() => _BusyButtonState();
}

class _BusyButtonState extends State<BusyButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed!();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = widget.onPressed == null || _busy ? null : _run;
    final Widget? icon = _busy
        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : (widget.icon == null ? null : Icon(widget.icon, size: 18));
    final label = Text(widget.label);
    final c = widget.color;
    switch (widget.kind) {
      case BusyKind.filled:
        final style = c == null ? null : FilledButton.styleFrom(backgroundColor: c);
        return icon == null
            ? FilledButton(onPressed: onPressed, style: style, child: label)
            : FilledButton.icon(onPressed: onPressed, style: style, icon: icon, label: label);
      case BusyKind.tonal:
        return icon == null
            ? FilledButton.tonal(onPressed: onPressed, child: label)
            : FilledButton.tonalIcon(onPressed: onPressed, icon: icon, label: label);
      case BusyKind.outlined:
        final style = c == null ? null : OutlinedButton.styleFrom(foregroundColor: c);
        return icon == null
            ? OutlinedButton(onPressed: onPressed, style: style, child: label)
            : OutlinedButton.icon(onPressed: onPressed, style: style, icon: icon, label: label);
      case BusyKind.text:
        final style = c == null ? null : TextButton.styleFrom(foregroundColor: c);
        return icon == null
            ? TextButton(onPressed: onPressed, style: style, child: label)
            : TextButton.icon(onPressed: onPressed, style: style, icon: icon, label: label);
    }
  }
}

// ---------------- small layout helpers ----------------

/// Small "label: value" pair used in cards.
class FactChip extends StatelessWidget {
  const FactChip({super.key, required this.icon, required this.label, required this.value, this.color});

  final IconData icon;
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color ?? g.muted),
        const SizedBox(width: 4),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '$label: ', style: TextStyle(color: g.muted)),
                TextSpan(
                  text: value.isEmpty ? '—' : value,
                  style: TextStyle(fontWeight: FontWeight.w600, color: color),
                ),
              ],
            ),
            style: const TextStyle(fontSize: 13),
          ),
        ),
      ],
    );
  }
}

/// A rounded box with a title, like the sections in the request details.
class DetailSection extends StatelessWidget {
  const DetailSection({super.key, required this.title, required this.icon, required this.child, this.trailing});

  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: g.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: g.accent),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// A chip filter row: "Label (count)".
class CountChips extends StatelessWidget {
  const CountChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.countOf,
    this.labelOf,
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelected;
  final int Function(String option)? countOf;
  final String Function(String option)? labelOf;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          ChoiceChip(
            label: Text(countOf == null ? (labelOf?.call(o) ?? o) : '${labelOf?.call(o) ?? o} (${countOf!(o)})'),
            selected: selected == o,
            onSelected: (_) => onSelected(o),
          ),
      ],
    );
  }
}
