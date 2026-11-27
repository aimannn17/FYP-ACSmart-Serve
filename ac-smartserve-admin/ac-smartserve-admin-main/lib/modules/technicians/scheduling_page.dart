import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:ac_smartserve/shared/admin_widgets.dart';
import 'package:ac_smartserve/modules/service_requests/request_care_sections.dart';
import 'package:ac_smartserve/modules/service_requests/request_widgets.dart';

// =====================================================
// SCHEDULING PAGE
// Uses the real serviceRequests (not a separate list), so whatever is
// scheduled here is exactly what the customer and technician see.
//
// The customer's PREFERRED time is never overwritten. Setting a time
// here goes through RequestService.confirmAppointment, which saves
// confirmedAt (plus the old "date"/"time" text fields for older
// screens), adds a timeline line and notifies the customer and the
// technician.
//
// On Hold jobs (the technician must come back) are listed too. Their
// time is the RETURN VISIT (RequestService.scheduleReturnVisit), so the
// job stays the same request.
//
// Jobs without a time come first, by plan priority (Premium highest,
// the same order as the Service Requests page), then the soonest time.
// =====================================================

/// On Hold: the return visit counts as the time; otherwise the
/// confirmed appointment.
bool _hasTime(ServiceRequest r) => r.isOnHold ? r.isRescheduled : r.isConfirmed;

DateTime? _timeOf(ServiceRequest r) =>
    r.isOnHold ? (r.returnVisitAt ?? r.expectedReturnAt ?? r.heldAt) : r.appointmentOrPreferred;

/// Soonest first; jobs without any time last.
int _byTime(ServiceRequest a, ServiceRequest b) {
  final x = _timeOf(a), y = _timeOf(b);
  if (x == null && y == null) return 0;
  if (x == null) return 1;
  if (y == null) return -1;
  return x.compareTo(y);
}

class SchedulingView extends StatefulWidget {
  const SchedulingView({super.key});

  @override
  State<SchedulingView> createState() => _SchedulingViewState();
}

class _SchedulingViewState extends State<SchedulingView> {
  // Created once, so a rebuild does not re-subscribe.
  late final Stream<List<TechnicianProfile>> _technicians = TechnicianService.all();
  late final Stream<List<ServiceRequest>> _requests = RequestService.all();
  late final Stream<CareSettings> _settings = CareService.watchSettings();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<CareSettings>(
      stream: _settings,
      builder: (context, settingsSnap) => _page(context, settingsSnap.data),
    );
  }

  Widget _page(BuildContext context, CareSettings? settings) {
    return StreamBuilder<List<TechnicianProfile>>(
      stream: _technicians,
      builder: (context, techSnap) {
        final technicians = techSnap.data ?? const <TechnicianProfile>[];
        return StreamBuilder<List<ServiceRequest>>(
          stream: _requests,
          builder: (context, snap) {
            Widget list;
            var waiting = 0;
            if (snap.hasError) {
              list = ErrorState(snap.error);
            } else if (!snap.hasData) {
              list = const LoadingView();
            } else {
              // Only jobs that still need doing. Not-yet-confirmed first
              // (highest plan priority first), then by the time we know
              // about (soonest first).
              final jobs =
                  snap.data!
                      .where(
                        (r) =>
                            r.status == RequestStatus.pending ||
                            r.status == RequestStatus.assigned ||
                            r.status == RequestStatus.onHold,
                      )
                      .toList()
                    ..sort((a, b) {
                      final c = (_hasTime(a) ? 1 : 0).compareTo(_hasTime(b) ? 1 : 0);
                      if (c != 0) return c;
                      if (!_hasTime(a)) {
                        final p = requestPriority(b, settings).compareTo(requestPriority(a, settings));
                        if (p != 0) return p;
                      }
                      return _byTime(a, b);
                    });
              waiting = jobs.where((r) => !_hasTime(r)).length;
              list = jobs.isEmpty
                  ? const AdminEmpty('No jobs to schedule. Every request is in progress, done or cancelled.')
                  : ListView.builder(
                      itemCount: jobs.length,
                      itemBuilder: (context, i) =>
                          _ScheduleCard(request: jobs[i], technicians: technicians, settings: settings),
                    );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AdminPageTitle(
                  'Service Scheduling',
                  subtitle: snap.hasData
                      ? (waiting == 0
                            ? 'Every open job has a confirmed time.'
                            : '$waiting job(s) still waiting for a confirmed time.')
                      : '',
                ),
                Expanded(
                  child: SectionCard(title: 'Jobs To Schedule', expandChild: true, child: list),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({required this.request, required this.technicians, this.settings});

  final ServiceRequest request;
  final List<TechnicianProfile> technicians;

  /// Plan settings, for the Premium "same or next day" target note.
  final CareSettings? settings;

  Future<void> _setTime(BuildContext context, DateTime at) {
    return asAdmin(
      context,
      (admin) => RequestService.confirmAppointment(admin, request.id, at),
      success: 'Appointment for ${request.code} set to ${formatDateTime(at)}',
    );
  }

  Future<void> _pickOther(BuildContext context) async {
    final r = request;
    final at = await pickFutureDateTime(
      context,
      initial: r.confirmedAt ?? r.preferredAt,
      helpText: 'Appointment date for ${r.code}',
      minLead: const Duration(minutes: 15),
    );
    if (at == null || !context.mounted) return;
    await _setTime(context, at);
  }

  /// The time box + buttons of an On Hold job (return visit).
  Widget _returnVisitBody(BuildContext context) {
    final r = request;
    final g = context.palette;
    final timeBox = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: g.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Technician expects to return', style: TextStyle(color: g.muted, fontSize: 12)),
          Text(
            r.expectedReturnAt == null ? 'No date given' : formatDate(r.expectedReturnAt!),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Text('Return visit', style: TextStyle(color: g.muted, fontSize: 12)),
          Text(
            r.returnVisitAt == null ? 'Not scheduled yet' : formatDateTime(r.returnVisitAt!),
            style: TextStyle(fontWeight: FontWeight.bold, color: r.isRescheduled ? AppColors.success : AppColors.warning),
          ),
        ],
      ),
    );
    final buttons = Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        BusyButton(
          kind: BusyKind.filled,
          icon: LucideIcons.calendarSync,
          label: r.returnVisitAt == null ? 'Schedule return visit' : 'Change return visit',
          onPressed: r.technicianId == null ? null : () => scheduleReturnVisit(context, r),
        ),
        TextButton(onPressed: () => showRequestDetails(context, r.id), child: const Text('Details')),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) {
        final picker = TechnicianPicker(request: r, technicians: technicians, label: 'Technician');
        final right = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            picker,
            if (r.technicianId == null) ...[
              const SizedBox(height: 6),
              const Text('Assign a technician first.', style: TextStyle(color: AppColors.warning, fontSize: 12)),
            ],
            const SizedBox(height: 12),
            buttons,
          ],
        );
        if (c.maxWidth < 700) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [timeBox, const SizedBox(height: 10), right],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: timeBox),
            const SizedBox(width: 14),
            Expanded(child: right),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = request;
    final g = context.palette;
    final preferredUsable = r.preferredAt != null && r.preferredAt!.isAfter(DateTime.now());
    final preferredAlreadyChosen =
        r.preferredAt != null && r.confirmedAt != null && r.preferredAt!.isAtSameMomentAs(r.confirmedAt!);

    final timeBox = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: g.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Customer asked for', style: TextStyle(color: g.muted, fontSize: 12)),
          Text(r.preferredLabel, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (r.preferredNote.isNotEmpty) Text('"${r.preferredNote}"', style: TextStyle(color: g.muted, fontSize: 12)),
          if (r.preferredAt != null && !preferredUsable)
            const Text('This time has already passed.', style: TextStyle(color: AppColors.warning, fontSize: 12)),
          const SizedBox(height: 10),
          Text('Confirmed appointment', style: TextStyle(color: g.muted, fontSize: 12)),
          Text(
            r.confirmedLabel,
            style: TextStyle(fontWeight: FontWeight.bold, color: r.isConfirmed ? AppColors.success : AppColors.warning),
          ),
          if (r.isConfirmed && r.confirmedByRole.isNotEmpty)
            Text('set by ${r.confirmedByRole}', style: TextStyle(color: g.muted, fontSize: 12)),
        ],
      ),
    );

    final buttons = Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        if (preferredUsable && !preferredAlreadyChosen)
          FilledButton.icon(
            onPressed: () => _setTime(context, r.preferredAt!),
            icon: const Icon(LucideIcons.check, size: 18),
            label: const Text('Use preferred time'),
          ),
        OutlinedButton.icon(
          onPressed: () => _pickOther(context),
          icon: const Icon(LucideIcons.calendarDays, size: 18),
          label: Text(r.isConfirmed ? 'Change date & time' : 'Pick date & time'),
        ),
        TextButton(onPressed: () => showRequestDetails(context, r.id), child: const Text('Details')),
      ],
    );

    return AppCard(
      radius: 14,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RequestCodeBadge(r),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(r.customerName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        if (r.subscriberPlanName.isNotEmpty)
                          PlanBadge(planId: requestPlanId(r), planName: r.subscriberPlanName),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [r.issue, if (r.location.isNotEmpty) r.location].join('  •  '),
                      style: TextStyle(color: g.muted),
                    ),
                  ],
                ),
              ),
              StatusBadge.request(r),
            ],
          ),
          RequestNotices(request: r, settings: settings),
          const SizedBox(height: 12),
          if (r.isOnHold)
            _returnVisitBody(context)
          else
            LayoutBuilder(
              builder: (context, c) {
                final picker = TechnicianPicker(request: r, technicians: technicians, label: 'Technician');
                if (c.maxWidth < 700) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [timeBox, const SizedBox(height: 10), picker, const SizedBox(height: 10), buttons],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: timeBox),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [picker, const SizedBox(height: 12), buttons],
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
