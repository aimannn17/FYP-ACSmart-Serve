import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

// =====================================================
// SMALL HELPERS USED BY MANY ADMIN PAGES
// =====================================================

/// Lets any admin page jump to another sidebar page, for example
///   AdminNav.go(context, 'Technicians');
/// main.dart puts this around the page area.
class AdminNav extends InheritedWidget {
  const AdminNav({super.key, required this.onGo, required super.child});

  final void Function(String label) onGo;

  static void go(BuildContext context, String label) => context.getInheritedWidgetOfExactType<AdminNav>()?.onGo(label);

  @override
  bool updateShouldNotify(AdminNav oldWidget) => false;
}

/// The signed-in admin's uid ('' if somehow nobody is signed in).
String get adminUid => FirebaseAuth.instance.currentUser?.uid ?? '';

/// Runs an action as the signed-in admin and shows a success / error
/// snackbar. Every request / technician / feedback change goes through
/// the shared services, which need to know who is acting (Actor).
Future<bool> asAdmin(BuildContext context, Future<void> Function(Actor admin) action, {String? success}) {
  return runWithFeedback(context, () async => action(await Actor.current()), success: success);
}

/// Technicians that may receive jobs. Old technicians without an
/// approvalStatus are read as "approved" by TechnicianProfile.
List<TechnicianProfile> approvedTechnicians(List<TechnicianProfile> all) => all.where((t) => t.isApproved).toList();

/// Big page title used at the top of every admin page.
class AdminPageTitle extends StatelessWidget {
  const AdminPageTitle(this.title, {super.key, this.subtitle = '', this.trailing});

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
                Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: -0.3)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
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

/// Coloured pill with a small arrow. Tap it to pick a new value.
/// (Same look the admin pages always used for status changes.)
class StatusMenuBadge extends StatelessWidget {
  const StatusMenuBadge({
    super.key,
    required this.current,
    required this.options,
    required this.colorOf,
    required this.onChanged,
    this.tooltip = 'Change status',
  });

  final String current;
  final List<String> options;
  final Color Function(String) colorOf;

  /// null = read-only (no arrow, cannot be tapped).
  final ValueChanged<String>? onChanged;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final color = colorOf(current);
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            current,
            style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 13),
          ),
          if (onChanged != null) ...[const SizedBox(width: 4), Icon(LucideIcons.chevronDown, color: color, size: 18)],
        ],
      ),
    );
    if (onChanged == null) return pill;
    return PopupMenuButton<String>(
      tooltip: tooltip,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final opt in options)
          PopupMenuItem(
            value: opt,
            child: Row(
              children: [
                StatusDot(label: opt, color: colorOf(opt)),
              ],
            ),
          ),
      ],
      child: pill,
    );
  }
}

/// Muted centred message for empty lists.
class AdminEmpty extends StatelessWidget {
  const AdminEmpty(this.message, {super.key, this.icon = LucideIcons.inbox});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 30),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(color: g.accentSoft, shape: BoxShape.circle),
              child: Icon(icon, color: g.accent, size: 24),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: g.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a REQUIRED reason (used when rejecting a technician).
/// Returns null if the admin closes the dialog.
Future<String?> askRequiredReason(
  BuildContext context, {
  required String title,
  required String intro,
  String confirmText = 'Confirm',
  List<String> suggestions = const [],
  String requiredMessage = 'Please type a reason. The applicant will see it.',
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _RequiredReasonDialog(
      title: title,
      intro: intro,
      confirmText: confirmText,
      suggestions: suggestions,
      requiredMessage: requiredMessage,
    ),
  );
}

class _RequiredReasonDialog extends StatefulWidget {
  const _RequiredReasonDialog({
    required this.title,
    required this.intro,
    required this.confirmText,
    required this.suggestions,
    required this.requiredMessage,
  });

  final String title;
  final String intro;
  final String confirmText;
  final List<String> suggestions;
  final String requiredMessage;

  @override
  State<_RequiredReasonDialog> createState() => _RequiredReasonDialogState();
}

class _RequiredReasonDialogState extends State<_RequiredReasonDialog> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    if (_text.text.trim().isEmpty) {
      setState(() => _error = widget.requiredMessage);
      return;
    }
    Navigator.pop(context, _text.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.intro, style: TextStyle(color: context.palette.muted)),
            if (widget.suggestions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in widget.suggestions)
                    ActionChip(
                      label: Text(s),
                      onPressed: () => setState(() {
                        _text.text = s;
                        _error = null;
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              autofocus: true,
              maxLines: 3,
              maxLength: 300,
              decoration: InputDecoration(labelText: 'Reason (required)', errorText: _error),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: _submit,
          child: Text(widget.confirmText),
        ),
      ],
    );
  }
}
