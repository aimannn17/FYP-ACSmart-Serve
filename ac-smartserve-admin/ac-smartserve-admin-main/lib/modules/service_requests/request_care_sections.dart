import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:ac_smartserve/shared/admin_widgets.dart';
import 'package:ac_smartserve/modules/service_requests/widgets/quotation_widgets.dart';

// =====================================================
// EXTRA PARTS OF THE REQUEST DETAILS
//   * AC Care plan of the booking (priority, same technician ...)
//   * On Hold info + "Schedule return visit"
//   * Visit history (every unfinished visit, with its photos)
//   * Final quotation + payment
// Every change goes through RequestService / BillingService.
// =====================================================

/// The note the admin typed when scheduling the return visit.
String returnVisitNoteOf(ServiceRequest r) => asText(r.raw['returnVisitNote']);

// ---------------- AC Care plan of the booking ----------------

class PlanInfoSection extends StatefulWidget {
  const PlanInfoSection({super.key, required this.request});
  final ServiceRequest request;

  /// Only shown when the booking has something plan related.
  static bool appliesTo(ServiceRequest r) =>
      r.subscriberPlanName.isNotEmpty || r.preferredTechnicianName.isNotEmpty || r.isReService;

  @override
  State<PlanInfoSection> createState() => _PlanInfoSectionState();
}

class _PlanInfoSectionState extends State<PlanInfoSection> {
  late final Stream<CareSettings> _settings = CareService.watchSettings();

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final g = context.palette;
    return StreamBuilder<CareSettings>(
      stream: _settings,
      builder: (context, snap) {
        final settings = snap.data;
        final planId = requestPlanId(r);
        final plan = settings?.plan(planId);
        return DetailSection(
          title: 'AC Care plan',
          icon: LucideIcons.crown,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (r.subscriberPlanName.isNotEmpty)
                    PlanBadge(planId: planId, planName: r.subscriberPlanName)
                  else
                    const StatusBadge('No plan when booked', color: Colors.grey),
                  if (plan != null) StatusBadge(priorityLabel(plan.priority), color: planColor(planId)),
                  if (r.isReService)
                    StatusBadge('Re-service of ${r.reServiceOfCode}', color: AppColors.statusApproved, icon: LucideIcons.rotateCcw),
                ],
              ),
              const SizedBox(height: 8),
              if (r.subscriberPlanName.isNotEmpty)
                Text(
                  'The customer had this plan when they booked. The final quotation checks the plan again '
                  'when the job is completed.',
                  style: TextStyle(color: g.muted, fontSize: 13),
                ),
              if (plan != null && plan.fastVisitTarget && r.isActive)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Target: same or next day if a technician is free (a target, not a promise).',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              if (r.preferredTechnicianName.isNotEmpty)
                InfoRow(
                  icon: LucideIcons.userRound,
                  label: 'Preferred technician',
                  value: '${r.preferredTechnicianName} (same technician where available)',
                ),
              if (r.isReService)
                Text(
                  'Workmanship re-service: labour and service charges are covered. Spare parts and gas are still charged.',
                  style: TextStyle(color: g.muted, fontSize: 13),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------- On Hold ----------------

class HoldInfoSection extends StatelessWidget {
  const HoldInfoSection({super.key, required this.request});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final note = returnVisitNoteOf(r);
    return DetailSection(
      title: r.isRescheduled ? 'On hold – return visit scheduled' : 'On hold – return visit needed',
      icon: LucideIcons.circlePause,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InfoRow(icon: LucideIcons.circleQuestionMark, label: 'Reason', value: r.holdReason, valueColor: AppColors.statusOnHold),
          if (r.holdDetails.isNotEmpty) InfoRow(icon: LucideIcons.notepadText, label: 'Details', value: r.holdDetails),
          if (r.workProgress.isNotEmpty) InfoRow(icon: LucideIcons.construction, label: 'Work done so far', value: r.workProgress),
          if (r.missingParts.isNotEmpty)
            InfoRow(
              icon: LucideIcons.package,
              label: 'Missing parts',
              value: r.missingParts.map((p) => p.label).join('\n'),
              valueColor: AppColors.statusOnHold,
            ),
          InfoRow(
            icon: LucideIcons.calendarSync,
            label: 'Expected return',
            value: r.expectedReturnAt == null ? 'Not given by the technician' : formatDate(r.expectedReturnAt!),
          ),
          InfoRow(
            icon: r.isRescheduled ? LucideIcons.calendarCheck : LucideIcons.calendarX,
            label: 'Return visit',
            value: r.returnVisitAt == null ? 'Not scheduled yet' : formatDateTime(r.returnVisitAt!),
            valueColor: r.isRescheduled ? AppColors.success : AppColors.warning,
          ),
          if (note.isNotEmpty) InfoRow(icon: LucideIcons.stickyNote, label: 'Return note', value: note),
          if (r.heldAt != null) InfoRow(icon: LucideIcons.clock, label: 'On hold since', value: formatDateTime(r.heldAt!)),
          InfoRow(icon: LucideIcons.repeat, label: 'Visits so far', value: '${r.visitCount}'),
          const SizedBox(height: 8),
          if (r.technicianId == null)
            const NoticeBox(
              icon: LucideIcons.hardHat,
              color: AppColors.warning,
              text: 'Assign a technician first. Then you can schedule the return visit.',
            )
          else
            Align(
              alignment: Alignment.centerRight,
              child: BusyButton(
                kind: BusyKind.filled,
                icon: LucideIcons.calendarSync,
                label: r.returnVisitAt == null ? 'Schedule return visit' : 'Change return visit',
                onPressed: () => scheduleReturnVisit(context, r),
              ),
            ),
        ],
      ),
    );
  }
}

/// Pick the date + time (and an optional note) of the return visit,
/// then save it with RequestService.scheduleReturnVisit.
Future<void> scheduleReturnVisit(BuildContext context, ServiceRequest r) async {
  if (!r.isOnHold) {
    showSnack(context, 'Only a job that is on hold needs a return visit.', error: true);
    return;
  }
  if (r.technicianId == null) {
    showSnack(context, 'Assign a technician to ${r.code} first.', error: true);
    return;
  }
  final at = await showDialog<DateTime>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ReturnVisitDialog(request: r),
  );
  if (at != null && context.mounted) {
    showSnack(context, 'Return visit for ${r.code} set to ${formatDateTime(at)}. The customer and technician were notified.');
  }
}

class _ReturnVisitDialog extends StatefulWidget {
  const _ReturnVisitDialog({required this.request});
  final ServiceRequest request;

  @override
  State<_ReturnVisitDialog> createState() => _ReturnVisitDialogState();
}

class _ReturnVisitDialogState extends State<_ReturnVisitDialog> {
  late final _note = TextEditingController(text: returnVisitNoteOf(widget.request));
  DateTime? _at;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final current = widget.request.returnVisitAt;
    if (current != null && current.isAfter(DateTime.now())) _at = current;
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final r = widget.request;
    final picked = await pickFutureDateTime(
      context,
      initial: _at ?? r.returnVisitAt ?? r.expectedReturnAt,
      helpText: 'Return visit for ${r.code}',
      minLead: const Duration(minutes: 15),
    );
    if (picked != null && mounted) {
      setState(() {
        _at = picked;
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    final at = _at;
    if (at == null) {
      setState(() => _error = 'Choose the date and time first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final admin = await Actor.current();
      await RequestService.scheduleReturnVisit(admin, widget.request.id, at, note: _note.text);
      if (mounted) Navigator.pop(context, at);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final g = context.palette;
    return AlertDialog(
      title: Text(r.returnVisitAt == null ? 'Schedule return visit' : 'Change return visit'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${r.code}  •  ${r.customerName}  •  ${r.technicianName ?? 'Technician'}',
              style: TextStyle(color: g.muted),
            ),
            const SizedBox(height: 10),
            if (r.expectedReturnAt != null)
              Text('The technician expects to return on ${formatDate(r.expectedReturnAt!)}.'),
            if (r.missingParts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Waiting for: ${r.missingParts.map((p) => p.label).join(', ')}',
                  style: const TextStyle(color: AppColors.statusOnHold),
                ),
              ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pick,
              icon: const Icon(LucideIcons.calendarDays, size: 18),
              label: Text(_at == null ? 'Choose date & time' : formatDateTime(_at!)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              enabled: !_busy,
              maxLines: 2,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Note for the customer and technician (optional)',
                hintText: 'e.g. The new compressor has arrived.',
              ),
            ),
            Text(
              'This stays the same request. The customer pays only when the job is completed.',
              style: TextStyle(color: g.muted, fontSize: 12),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _busy || _at == null ? null : _save,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(LucideIcons.check, size: 18),
          label: const Text('Save return visit'),
        ),
      ],
    );
  }
}

// ---------------- visit history ----------------

/// Every unfinished visit of the job (reason, progress, missing parts,
/// notes, technician, date and photos), using the shared
/// VisitHistoryView. Shown only for jobs that were ever left unfinished.
class VisitHistorySection extends StatelessWidget {
  const VisitHistorySection({super.key, required this.request});
  final ServiceRequest request;

  static bool appliesTo(ServiceRequest r) => r.isOnHold || r.lastVisitId.isNotEmpty || r.visitCount > 1;

  @override
  Widget build(BuildContext context) {
    return DetailSection(
      title: 'Visit history',
      icon: LucideIcons.history,
      child: VisitHistoryView(request: request),
    );
  }
}

// ---------------- final quotation + payment ----------------

class RequestQuotationSection extends StatefulWidget {
  const RequestQuotationSection({super.key, required this.request});
  final ServiceRequest request;

  @override
  State<RequestQuotationSection> createState() => _RequestQuotationSectionState();
}

class _RequestQuotationSectionState extends State<RequestQuotationSection> {
  late final Stream<Quotation?> _quote = BillingService.watchQuotation(widget.request.id);

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final g = context.palette;
    return StreamBuilder<Quotation?>(
      stream: _quote,
      builder: (context, snap) {
        Widget child;
        if (snap.hasError) {
          child = ErrorState(snap.error);
        } else if (!snap.hasData && snap.connectionState == ConnectionState.waiting) {
          child = const LinearProgressIndicator(minHeight: 2);
        } else if (snap.data == null) {
          if (r.status != RequestStatus.completed) {
            // Active jobs: the technician makes it when the job is done.
            return const SizedBox.shrink();
          }
          child = Text(
            'This job has no final quotation. It was completed without a service report, '
            'or before final quotations were added.',
            style: TextStyle(color: g.muted),
          );
        } else {
          final q = snap.data!;
          child = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              QuotationBreakdown(quotation: q, showHeader: false),
              if (q.isFinal) ...[
                const SizedBox(height: 14),
                Divider(color: g.border),
                const SizedBox(height: 6),
                QuotationPaymentPanel(quotation: q, requestStatus: r.status),
              ],
            ],
          );
        }
        return DetailSection(title: 'Final quotation & payment', icon: LucideIcons.fileSpreadsheet, child: child);
      },
    );
  }
}
