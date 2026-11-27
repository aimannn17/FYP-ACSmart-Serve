import 'dart:convert';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:ac_smartserve/shared/admin_widgets.dart';
import 'package:ac_smartserve/modules/service_requests/request_care_sections.dart';

// =====================================================
// REQUEST BUILDING BLOCKS
// Used by the Service Requests, Scheduling, Dashboard and
// Notifications pages. Every change goes through RequestService,
// so the timeline and the customer / technician notifications are
// always written together with the change.
// =====================================================

/// '' in the technician dropdown means "nobody".
const String _noTechnician = '';

// ---------------- actions ----------------

/// The statuses the admin may move a request between with
/// RequestService.setStatus. Completed comes only from the technician's
/// report (Complete Service), On Hold only from the technician's Service
/// Incomplete form (and leaves it with Resume work), and Cancelled only
/// from Cancel, so a reason is saved.
const List<String> adminMovableStatuses = [RequestStatus.pending, RequestStatus.assigned, RequestStatus.inProgress];

/// The choices in the status dropdown of [r]. "Cancelled" opens the
/// cancel dialog (only while the job may still be cancelled). Empty =
/// the status is read-only for the admin (see [statusReadOnlyHint]).
List<String> adminStatusChoices(ServiceRequest r) {
  if (!adminMovableStatuses.contains(r.status)) return const [];
  return [...adminMovableStatuses, if (r.customerCanCancel) RequestStatus.cancelled];
}

/// Why the admin cannot change the status of [r] here ('' = they can).
String statusReadOnlyHint(ServiceRequest r) {
  switch (r.status) {
    case RequestStatus.onHold:
      return 'Use Schedule return visit. The technician continues with Resume work.';
    case RequestStatus.completed:
      return 'Completed by the technician\'s report.';
    case RequestStatus.cancelled:
      return 'A cancelled request cannot be changed.';
    default:
      return '';
  }
}

/// Status dropdown choice. "Cancelled" needs a reason, so it opens the
/// cancel dialog and uses RequestService.cancel instead of setStatus.
Future<void> changeRequestStatus(BuildContext context, ServiceRequest r, String newStatus) async {
  if (newStatus == r.status) return;
  if (!adminStatusChoices(r).contains(newStatus)) {
    final hint = statusReadOnlyHint(r);
    showSnack(context, hint.isEmpty ? 'That status change is not allowed.' : hint, error: true);
    return;
  }
  if (newStatus == RequestStatus.cancelled) {
    await cancelRequestWithReason(context, r);
    return;
  }
  final needsTech = newStatus == RequestStatus.assigned || newStatus == RequestStatus.inProgress;
  if (needsTech && r.technicianId == null) {
    showSnack(context, 'Please assign a technician to ${r.code} first.', error: true);
    return;
  }
  if (newStatus == RequestStatus.pending && r.technicianId != null) {
    final ok = await confirmDialog(
      context,
      title: 'Move ${r.code} back to Pending?',
      message: '${r.technicianName ?? 'The technician'} will be removed from this job.',
      confirmText: 'Move to Pending',
    );
    if (!ok || !context.mounted) return;
  }
  // RequestService checks the change again and its message is shown if
  // it refuses (for example when the job changed in the meantime).
  await asAdmin(
    context,
    (admin) => RequestService.setStatus(admin, r.id, newStatus),
    success: '${r.code} is now $newStatus',
  );
}

Future<void> cancelRequestWithReason(BuildContext context, ServiceRequest r) async {
  final result = await showCancelDialog(context, r);
  if (result == null || !context.mounted) return;
  await asAdmin(
    context,
    (admin) => RequestService.cancel(admin, r.id, reason: result.combined),
    success: '${r.code} cancelled. The customer and technician were notified.',
  );
}

/// "Confirm time": the customer's preferred time, or another one.
Future<void> confirmRequestTime(BuildContext context, ServiceRequest r) async {
  final at = await showConfirmAppointmentDialog(context, r);
  if (at == null || !context.mounted) return;
  await asAdmin(
    context,
    (admin) => RequestService.confirmAppointment(admin, r.id, at),
    success: 'Appointment for ${r.code} set to ${formatDateTime(at)}',
  );
}

/// true when [t] can take a new job. Busy / Off duty (anything that is
/// not "Available") cannot be assigned.
bool isTechnicianAvailable(TechnicianProfile t) => t.availability.trim().toLowerCase() == 'available';

Future<void> assignTechnician(BuildContext context, ServiceRequest r, TechnicianProfile? t) async {
  // Safety check: never hand a job to a busy / off-duty technician, even
  // if this is called from somewhere other than the dropdown. Keeping the
  // technician who already has this job is allowed.
  if (t != null && t.id != r.technicianId && !isTechnicianAvailable(t)) {
    showSnack(context, '${t.name} is ${t.availability.toLowerCase()} and cannot be assigned right now.', error: true);
    return;
  }
  await asAdmin(
    context,
    (admin) => RequestService.assign(admin, r.id, technicianId: t?.id, technicianName: t?.name),
    success: t == null ? 'Technician removed from ${r.code}' : '${r.code} assigned to ${t.name}',
  );
}

// ---------------- technician dropdown ----------------

/// Lists ONLY approved technicians. Busy / off-duty ones are still listed
/// but greyed out and cannot be picked (unless they already hold this job).
/// If the job is still held by someone
/// who is no longer approved (or was deleted) they are shown too, marked,
/// so the admin can see who has it and move it away.
class TechnicianPicker extends StatelessWidget {
  const TechnicianPicker({super.key, required this.request, required this.technicians, this.label});

  final ServiceRequest request;
  final List<TechnicianProfile> technicians; // all technicians
  final String? label;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final approved = approvedTechnicians(technicians);
    final current = r.technicianId ?? _noTechnician;
    final currentKnown = current == _noTechnician || approved.any((t) => t.id == current);
    final locked = r.status == RequestStatus.completed || r.status == RequestStatus.cancelled;

    final items = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: _noTechnician, child: Text('Not assigned')),
      if (!currentKnown)
        DropdownMenuItem(
          value: current,
          child: Text(
            '${r.technicianName ?? 'Technician'} (not approved)',
            style: const TextStyle(color: AppColors.warning),
          ),
        ),
      for (final t in approved)
        () {
          final available = isTechnicianAvailable(t);
          // The technician who already has this job stays selectable so the
          // field can still show them.
          final selectable = available || t.id == current;
          return DropdownMenuItem(
            value: t.id,
            enabled: selectable,
            child: Text(
              [
                t.name,
                if (!available) '(${t.availability.isEmpty ? 'Unavailable' : t.availability})',
                if (r.rejectedTechnicianIds.contains(t.id)) '– rejected this job before',
              ].join(' '),
              overflow: TextOverflow.ellipsis,
              style: selectable ? null : TextStyle(color: Theme.of(context).disabledColor),
            ),
          );
        }(),
    ];
    final availableCount = approved.where(isTechnicianAvailable).length;

    return DropdownButtonFormField<String>(
      // The key makes the field show the new value when Firestore changes it.
      key: ValueKey('tech-${r.id}-$current'),
      initialValue: current,
      isExpanded: true,
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        border: const OutlineInputBorder(),
        helperText: approved.isEmpty
            ? 'No approved technicians yet'
            : availableCount == 0
                ? 'No technician is available right now'
                : null,
      ),
      items: items,
      onChanged: locked
          ? null
          : (id) {
              if (id == null || id == current) return;
              final tech = id == _noTechnician ? null : approved.where((t) => t.id == id).firstOrNull;
              if (id != _noTechnician && tech == null) return;
              if (tech != null && !isTechnicianAvailable(tech)) return;
              assignTechnician(context, r, tech);
            },
    );
  }
}

// ---------------- status dropdown ----------------

/// Only offers the changes the admin may make (see [adminStatusChoices]).
/// On Hold, Completed and Cancelled jobs show their status read-only,
/// with a short hint on what to do instead.
class RequestStatusPicker extends StatelessWidget {
  const RequestStatusPicker({super.key, required this.request});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final choices = adminStatusChoices(r);
    final badge = StatusMenuBadge(
      current: r.status,
      options: choices,
      colorOf: RequestStatus.color,
      tooltip: 'Change status',
      onChanged: choices.isEmpty ? null : (s) => changeRequestStatus(context, r, s),
    );
    final hint = choices.isEmpty ? statusReadOnlyHint(r) : '';
    if (hint.isEmpty) return badge;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        badge,
        const SizedBox(height: 3),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 190),
          child: Text(
            hint,
            textAlign: TextAlign.right,
            style: TextStyle(color: context.palette.muted, fontSize: 11),
          ),
        ),
      ],
    );
  }
}

// ---------------- rejection / delay / cancel info ----------------

class RequestNotices extends StatelessWidget {
  const RequestNotices({super.key, required this.request, this.settings, this.showHold = true});
  final ServiceRequest request;

  /// Plan settings, for the Premium "same or next day" target (optional).
  final CareSettings? settings;

  /// false in the details dialog, which has its own On Hold section.
  final bool showHold;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final boxes = <Widget>[];

    if (r.isOnHold && showHold) {
      final why = r.holdDetails.isEmpty ? r.holdReason : '${r.holdReason} – ${r.holdDetails}';
      boxes.add(
        _Note(
          icon: LucideIcons.circlePause,
          color: AppColors.statusOnHold,
          text: 'On hold: ${why.isEmpty ? 'no reason given' : why}'
              '${r.workProgress.isEmpty ? '' : '\nWork done so far: ${r.workProgress}'}',
        ),
      );
      if (r.missingParts.isNotEmpty) {
        boxes.add(
          _Note(
            icon: LucideIcons.package,
            color: AppColors.statusOnHold,
            text: 'Missing spare parts: ${r.missingParts.map((p) => p.label).join(', ')}',
          ),
        );
      }
      if (r.isRescheduled) {
        final note = returnVisitNoteOf(r);
        boxes.add(
          _Note(
            icon: LucideIcons.calendarCheck,
            color: AppColors.success,
            text: 'Rescheduled: return visit on ${formatDateTime(r.returnVisitAt!)}${note.isEmpty ? '' : ' – $note'}',
          ),
        );
      } else {
        boxes.add(
          _Note(
            icon: LucideIcons.calendarSync,
            color: AppColors.warning,
            text: r.expectedReturnAt == null
                ? 'Return visit not scheduled yet.'
                : 'Return visit not scheduled yet. Technician expects to return on ${formatDate(r.expectedReturnAt!)}.',
          ),
        );
      }
    }
    if (r.preferredTechnicianName.isNotEmpty && r.isActive) {
      final same = r.technicianId != null && r.technicianId == r.preferredTechnicianId;
      boxes.add(
        _Note(
          icon: LucideIcons.userRound,
          color: same ? AppColors.success : AppColors.primary,
          text: same
              ? 'Preferred technician: ${r.preferredTechnicianName} (same technician as last time)'
              : 'Preferred technician: ${r.preferredTechnicianName} (same technician where available)',
        ),
      );
    }
    final plan = settings?.plan(requestPlanId(r));
    if (plan != null && plan.fastVisitTarget && (r.status == RequestStatus.pending || r.status == RequestStatus.assigned)) {
      boxes.add(
        _Note(
          icon: LucideIcons.zap,
          color: planColor(plan.id),
          text: 'Target: same or next day if a technician is free',
        ),
      );
    }
    if (r.isReService && r.isActive) {
      boxes.add(
        _Note(
          icon: LucideIcons.rotateCcw,
          color: AppColors.statusApproved,
          text: 'Workmanship re-service of ${r.reServiceOfCode.isEmpty ? 'an earlier job' : r.reServiceOfCode}: '
              'no labour or service charge.',
        ),
      );
    }

    if (r.lastRejectionReason.isNotEmpty) {
      final waiting = r.technicianId == null && r.status == RequestStatus.pending;
      final by = r.lastRejectionBy.isEmpty ? 'technician' : r.lastRejectionBy;
      boxes.add(
        _Note(
          icon: LucideIcons.ban,
          color: waiting ? AppColors.danger : Colors.grey,
          text: waiting
              ? 'Rejected by $by: ${r.lastRejectionReason} – needs a new technician'
              : 'Earlier rejected by $by: ${r.lastRejectionReason}',
        ),
      );
    }
    if (r.isDelayed) {
      boxes.add(
        _Note(
          icon: LucideIcons.clock,
          color: AppColors.warning,
          text:
              'Delayed${r.delayReason.isEmpty ? '' : ': ${r.delayReason}'}. New ETA ${formatDateTime(r.delayedUntil!)}'
              '${r.delayCount > 1 ? ' (delay #${r.delayCount})' : ''}',
        ),
      );
    }
    if (r.status == RequestStatus.cancelled) {
      final who = r.cancelledByRole.isEmpty ? '' : ' by ${r.cancelledByRole}';
      final when = r.cancelledAt == null ? '' : ' on ${formatDateTime(r.cancelledAt!)}';
      boxes.add(
        _Note(
          icon: LucideIcons.circleX,
          color: Colors.grey,
          text: 'Cancelled$who$when${r.cancelReason.isEmpty ? '' : ' – ${r.cancelReason}'}',
        ),
      );
    }
    if (r.waitingForTechnicianAnswer) {
      boxes.add(
        _Note(
          icon: LucideIcons.hourglass,
          color: AppColors.statusAssigned,
          text: 'Waiting for ${r.technicianName ?? 'the technician'} to accept or reject.',
        ),
      );
    }

    if (boxes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(children: boxes),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}

/// "Preferred: ...   Confirmed: ..." on one or two lines.
class RequestTimes extends StatelessWidget {
  const RequestTimes({super.key, required this.request});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final g = context.palette;
    return Wrap(
      spacing: 18,
      runSpacing: 4,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.calendarClock, size: 16, color: g.muted),
            const SizedBox(width: 4),
            Text('Preferred: ${r.preferredLabel}', style: TextStyle(color: g.muted, fontSize: 13)),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              r.isConfirmed ? LucideIcons.calendarCheck : LucideIcons.calendarX,
              size: 16,
              color: r.isConfirmed ? AppColors.success : AppColors.warning,
            ),
            const SizedBox(width: 4),
            Text(
              'Confirmed: ${r.confirmedLabel}',
              style: TextStyle(
                color: r.isConfirmed ? AppColors.success : AppColors.warning,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------- details dialog ----------------

/// Opens the full details of one request (live: it updates while open).
Future<void> showRequestDetails(BuildContext context, String requestId) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (_) => _RequestDetailsDialog(requestId: requestId),
  );
}

class _RequestDetailsDialog extends StatelessWidget {
  const _RequestDetailsDialog({required this.requestId});
  final String requestId;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 30),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: AppCard(
          hoverEffect: false,
          radius: 24,
          padding: EdgeInsets.zero,
          color: g.surface,
          child: StreamBuilder<ServiceRequest?>(
            stream: RequestService.watch(requestId),
            builder: (context, snap) {
              if (snap.hasError) return SizedBox(height: 260, child: ErrorState(snap.error));
              if (!snap.hasData && snap.connectionState == ConnectionState.waiting) {
                return const SizedBox(height: 260, child: LoadingView());
              }
              final r = snap.data;
              if (r == null) {
                return SizedBox(
                  height: 260,
                  child: EmptyState(
                    icon: LucideIcons.searchX,
                    title: 'Request not found',
                    message: 'It may have been deleted.',
                    action: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                  ),
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _header(context, r),
                  Divider(height: 1, color: g.border),
                  Flexible(
                    child: SingleChildScrollView(padding: const EdgeInsets.all(22), child: _body(context, r)),
                  ),
                  Divider(height: 1, color: g.border),
                  _footer(context, r),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, ServiceRequest r) {
    final g = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
      child: Row(
        children: [
          RequestCodeBadge(r),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.issue,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                ),
                Text(
                  [r.customerName, if (r.createdAt != null) 'booked ${formatDateTime(r.createdAt!)}'].join('  •  '),
                  style: TextStyle(color: g.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          if (r.subscriberPlanName.isNotEmpty) ...[
            PlanBadge(planId: requestPlanId(r), planName: r.subscriberPlanName),
            const SizedBox(width: 8),
          ],
          if (r.isRescheduled) ...[
            const StatusBadge('Rescheduled', color: AppColors.success, icon: LucideIcons.calendarCheck),
            const SizedBox(width: 8),
          ],
          RequestStatusPicker(request: r),
          const SizedBox(width: 6),
          IconButton(tooltip: 'Close', icon: const Icon(LucideIcons.x), onPressed: () => Navigator.pop(context)),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title, IconData icon, Widget child) =>
      DetailSection(title: title, icon: icon, child: child);

  Widget _body(BuildContext context, ServiceRequest r) {
    final g = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RequestNotices(request: r, showHold: false),
        const SizedBox(height: 6),
        if (r.isOnHold) HoldInfoSection(request: r),
        _section(
          context,
          'Customer',
          LucideIcons.user,
          Column(
            children: [
              InfoRow(icon: LucideIcons.user, label: 'Name', value: r.customerName),
              InfoRow(icon: LucideIcons.phone, label: 'Phone', value: r.phone),
              ServiceAddressView(address: ServiceAddress.fromRequest(r.raw), label: 'Location'),
              if (r.airConditionerName.isNotEmpty)
                InfoRow(icon: LucideIcons.snowflake, label: 'AC unit', value: r.airConditionerName),
            ],
          ),
        ),
        _section(
          context,
          'Technician',
          LucideIcons.hardHat,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StreamBuilder<List<TechnicianProfile>>(
                stream: TechnicianService.all(),
                builder: (context, snap) => Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 4),
                  child: TechnicianPicker(request: r, technicians: snap.data ?? const [], label: 'Assigned technician'),
                ),
              ),
              if (r.technicianId != null)
                InfoRow(
                  icon: LucideIcons.userCheck,
                  label: 'Answer',
                  value: r.isAccepted ? 'Accepted' : 'Not answered yet',
                  valueColor: r.isAccepted ? AppColors.success : AppColors.warning,
                ),
              if (r.workStage.isNotEmpty)
                InfoRow(icon: LucideIcons.car, label: 'Stage', value: r.workStage),
            ],
          ),
        ),
        if (PlanInfoSection.appliesTo(r)) PlanInfoSection(request: r),
        _section(context, 'Schedule', LucideIcons.calendar, ScheduleSummary(r)),
        _section(
          context,
          'Problem description',
          LucideIcons.fileText,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.description.isEmpty ? 'No description given.' : r.description,
                style: TextStyle(height: 1.45, color: r.description.isEmpty ? g.muted : null),
              ),
              _RequestPhoto(request: r),
            ],
          ),
        ),
        // Before / After Service photos: appear live while the
        // technician takes them, and stay with the job afterwards.
        if (r.status == RequestStatus.inProgress || r.status == RequestStatus.onHold || r.status == RequestStatus.completed)
          _section(context, 'Service photos', LucideIcons.images, ServicePhotosView(requestId: r.id)),
        // Every unfinished visit (only for jobs that were ever on hold).
        if (VisitHistorySection.appliesTo(r)) VisitHistorySection(request: r),
        // Final quotation + payment (completed jobs).
        RequestQuotationSection(request: r),
        _section(context, 'History', LucideIcons.history, RequestTimeline(r)),
      ],
    );
  }

  Widget _footer(BuildContext context, ServiceRequest r) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: 10,
        runSpacing: 8,
        children: [
          if (r.customerCanCancel)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () => cancelRequestWithReason(context, r),
              icon: const Icon(LucideIcons.circleX, size: 18),
              label: const Text('Cancel request'),
            ),
          if (ChatService.hasChat(r))
            OutlinedButton.icon(
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RequestChatScreen(requestId: r.id))),
              icon: const Icon(LucideIcons.messageCircle, size: 18),
              label: const Text('Chat'),
            ),
          // On Hold jobs get a return visit instead of a new appointment.
          if (r.isActive && !r.isOnHold)
            OutlinedButton.icon(
              onPressed: () => confirmRequestTime(context, r),
              icon: const Icon(LucideIcons.calendarCheck, size: 18),
              label: Text(r.isConfirmed ? 'Change time' : 'Confirm time'),
            ),
          if (r.isOnHold && r.technicianId != null)
            BusyButton(
              icon: LucideIcons.calendarSync,
              label: r.returnVisitAt == null ? 'Schedule return visit' : 'Change return visit',
              onPressed: () => scheduleReturnVisit(context, r),
            ),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }
}

/// The customer's photo (base64 in the document, or a link).
class _RequestPhoto extends StatelessWidget {
  const _RequestPhoto({required this.request});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    Widget? image;
    if (r.imageBase64.isNotEmpty) {
      try {
        // Some older uploads were saved as "data:image/jpeg;base64,...."
        final raw = r.imageBase64.contains(',') ? r.imageBase64.split(',').last : r.imageBase64;
        image = Image.memory(
          base64Decode(raw),
          height: 220,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const Text('The photo could not be shown.'),
        );
      } catch (_) {
        image = const Text('The photo could not be shown.');
      }
    } else if (r.imageUrl.isNotEmpty) {
      image = Image.network(
        r.imageUrl,
        height: 220,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Text('The photo could not be loaded.'),
      );
    }
    if (image == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ClipRRect(borderRadius: BorderRadius.circular(12), child: image),
    );
  }
}
