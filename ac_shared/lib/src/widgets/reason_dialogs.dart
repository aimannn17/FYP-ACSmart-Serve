import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../i18n/translator.dart';
import '../models/service_request.dart';
import '../design/design.dart';
import '../utils/formatters.dart';
import 'date_time_picker.dart';

// =====================================================
// REASON DIALOGS
// Cancel  (customer) : confirmation + OPTIONAL reason
// Reject  (technician): REQUIRED reason, "Other" needs details
// Delay   (technician): REQUIRED reason + new arrival time
// Each returns null when the user closes the dialog.
// =====================================================

class ReasonResult {
  const ReasonResult(this.reason, this.details, {this.when});
  final String reason;
  final String details;
  final DateTime? when;

  String get combined => details.trim().isEmpty ? reason : (reason.isEmpty ? details.trim() : '$reason – ${details.trim()}');
}

Future<ReasonResult?> showCancelDialog(BuildContext context, ServiceRequest r) {
  return showDialog<ReasonResult>(
    context: context,
    builder: (_) => _ReasonDialog(
      title: tr('Cancel {code}?', {'code': r.code}),
      intro: tr('The request for "{issue}" will be cancelled. It is not deleted: it stays in the history with the reason.', {'issue': r.issue}),
      reasons: cancelReasons,
      reasonRequired: false,
      confirmText: tr('Cancel request'),
      danger: true,
    ),
  );
}

Future<ReasonResult?> showRejectDialog(BuildContext context, ServiceRequest r) {
  return showDialog<ReasonResult>(
    context: context,
    builder: (_) => _ReasonDialog(
      title: tr('Reject {code}?', {'code': r.code}),
      intro: tr('The job goes back to the admin to give to another technician. Please tell them why.'),
      reasons: rejectReasons,
      reasonRequired: true,
      confirmText: tr('Reject job'),
      danger: true,
    ),
  );
}

Future<ReasonResult?> showDelayDialog(BuildContext context, ServiceRequest r) {
  return showDialog<ReasonResult>(
    context: context,
    builder: (_) => _ReasonDialog(
      title: tr('Report a delay for {code}', {'code': r.code}),
      intro: tr('The customer and admin will see the reason and your new arrival time.'),
      reasons: delayReasons,
      reasonRequired: true,
      askForTime: true,
      initialTime: r.delayedUntil ?? r.confirmedAt,
      confirmText: tr('Send delay'),
    ),
  );
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({
    required this.title,
    required this.intro,
    required this.reasons,
    required this.reasonRequired,
    required this.confirmText,
    this.danger = false,
    this.askForTime = false,
    this.initialTime,
  });

  final String title;
  final String intro;
  final List<String> reasons;
  final bool reasonRequired;
  final String confirmText;
  final bool danger;
  final bool askForTime;
  final DateTime? initialTime;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  String? _reason;
  final _details = TextEditingController();
  DateTime? _when;
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.reasonRequired && _reason == null) {
      setState(() => _error = tr('Please choose a reason.'));
      return;
    }
    if (_reason == 'Other' && _details.text.trim().isEmpty) {
      setState(() => _error = tr('Please type the reason in the box.'));
      return;
    }
    if (widget.askForTime && (_when == null || !_when!.isAfter(DateTime.now()))) {
      setState(() => _error = tr('Please choose your new arrival time (in the future).'));
      return;
    }
    Navigator.pop(context, ReasonResult(_reason ?? '', _details.text.trim(), when: _when));
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.intro, style: TextStyle(color: g.muted)),
              const SizedBox(height: 14),
              Text(widget.reasonRequired ? tr('Reason (required)') : tr('Reason (optional)'),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in widget.reasons)
                    // Shown translated; the value (and the saved reason) stays English.
                    ChoiceChip(
                      label: Text(tr(r)),
                      selected: _reason == r,
                      onSelected: (on) => setState(() {
                        _reason = on ? r : null;
                        _error = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _details,
                maxLines: 3,
                maxLength: 300,
                decoration: InputDecoration(
                  labelText: _reason == 'Other' ? tr('Please explain (required)') : tr('More details (optional)'),
                ),
              ),
              if (widget.askForTime) ...[
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.clock),
                  label: Text(_when == null ? tr('Choose new arrival time') : tr('New ETA: {date}', {'date': formatDateTime(_when!)})),
                  onPressed: () async {
                    final picked = await pickFutureDateTime(
                      context,
                      initial: widget.initialTime,
                      helpText: tr('New arrival date'),
                      minLead: const Duration(minutes: 5),
                      maxDaysAhead: 30,
                    );
                    if (picked != null) setState(() => _when = picked);
                  },
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: AppColors.danger)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Back'))),
        FilledButton(
          style: widget.danger ? FilledButton.styleFrom(backgroundColor: AppColors.danger) : null,
          onPressed: _submit,
          child: Text(widget.confirmText),
        ),
      ],
    );
  }
}

/// Small helper so screens can show "pick a time" without the
/// whole reason dialog (used for confirming appointments).
Future<DateTime?> showConfirmAppointmentDialog(BuildContext context, ServiceRequest r) async {
  final usePreferred = r.preferredAt != null && r.preferredAt!.isAfter(DateTime.now());
  final choice = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Confirm appointment for {code}', {'code': r.code})),
      content: Text(usePreferred
          ? tr('The customer asked for {date}.', {'date': formatDateTime(r.preferredAt!)})
          : r.preferredAt == null
              ? tr('The customer did not give a preferred time.')
              : tr('The customer\'s preferred time ({date}) has already passed. Please choose a new time.', {'date': formatDateTime(r.preferredAt!)})),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Back'))),
        OutlinedButton(onPressed: () => Navigator.pop(ctx, 'other'), child: Text(tr('Choose another time'))),
        if (usePreferred) FilledButton(onPressed: () => Navigator.pop(ctx, 'preferred'), child: Text(tr('Use preferred time'))),
      ],
    ),
  );
  if (choice == null || !context.mounted) return null;
  if (choice == 'preferred') return r.preferredAt;
  return pickFutureDateTime(context, initial: r.confirmedAt ?? r.preferredAt, helpText: tr('Appointment date'), minLead: const Duration(minutes: 15));
}
