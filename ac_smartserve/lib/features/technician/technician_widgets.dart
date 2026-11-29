import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/reports/create_service_report_screen.dart';

// =====================================================
// SMALL HELPERS SHARED BY ALL TECHNICIAN PAGES
//   * currentUid         the signed-in technician's uid
//   * LiveBuilder        keeps ONE stream alive and shows loading / error
//   * JobCard            one job in a list (code, status, time, chips)
//   * JobActions         the buttons a technician may press right now
// =====================================================

String get currentUid => FirebaseAuth.instance.currentUser?.uid ?? '';

/// Sorts jobs by their appointment (or preferred) time, earliest first.
/// Jobs with no time at all go to the end.
int compareByTime(ServiceRequest a, ServiceRequest b) {
  final x = a.returnVisitAt ?? a.appointmentOrPreferred, y = b.returnVisitAt ?? b.appointmentOrPreferred;
  if (x == null && y == null) return 0;
  if (x == null) return 1;
  if (y == null) return -1;
  return x.compareTo(y);
}

/// Creates the stream ONCE (in initState) so rebuilding the page, for
/// example when switching light / dark mode, does not start a new
/// Firestore listener every time.
class LiveBuilder<T> extends StatefulWidget {
  const LiveBuilder({super.key, required this.stream, required this.builder, this.onError, this.loading});

  final Stream<T> Function() stream;
  final Widget Function(BuildContext context, T data) builder;

  /// Optional custom error screen (default: ErrorState).
  final Widget Function(BuildContext context, Object error)? onError;

  /// Optional custom loading screen (default: LoadingView).
  final Widget Function(BuildContext context)? loading;

  @override
  State<LiveBuilder<T>> createState() => _LiveBuilderState<T>();
}

class _LiveBuilderState<T> extends State<LiveBuilder<T>> {
  late final Stream<T> _stream = widget.stream();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<T>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return widget.onError?.call(context, snap.error!) ?? ErrorState(snap.error);
        }
        if (!snap.hasData) return widget.loading?.call(context) ?? const LoadingView();
        return widget.builder(context, snap.data as T);
      },
    );
  }
}

/// Stream of MY jobs (all statuses). The security rules only allow this
/// exact query for technicians: where technicianId == my uid.
Stream<List<ServiceRequest>> myJobs() => RequestService.forTechnician(currentUid);

/// "Confirmed: ..." in green, or "Preferred: ... (not confirmed)" in orange.
class ScheduleLine extends StatelessWidget {
  const ScheduleLine(this.request, {super.key});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final confirmed = r.isConfirmed;
    final color = confirmed ? AppColors.success : AppColors.warning;
    final text = confirmed
        ? tr('Confirmed: {time}', {'time': formatDateTime(r.confirmedAt!)})
        : tr('Customer prefers: {time} • not confirmed yet', {'time': r.preferredLabel});
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(confirmed ? LucideIcons.calendarCheck : LucideIcons.calendarClock, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13))),
      ],
    );
  }
}

/// The little chips under a job title.
class JobChips extends StatelessWidget {
  const JobChips(this.request, {super.key});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        RequestCodeBadge(r),
        if (r.waitingForTechnicianAnswer)
          StatusBadge(tr('Needs your answer'), color: AppColors.warning, icon: LucideIcons.circleQuestionMark),
        if (r.isDelayed)
          StatusBadge(tr('Delayed • new ETA {time}', {'time': formatDateTime(r.delayedUntil!)}), color: AppColors.statusOnHold, icon: LucideIcons.clock),
        PlanBadge(planId: r.subscriberPlanId, planName: r.subscriberPlanName),
        if (r.visitCount > 1) StatusBadge(tr('Visit {n}', {'n': r.visitCount}), color: AppColors.statusAssigned, icon: LucideIcons.repeat),
        if (r.waitingForParts) StatusBadge(tr('Waiting for parts'), color: AppColors.statusOnHold, icon: LucideIcons.package),
        if (r.isRescheduled)
          StatusBadge(tr('Return visit {time}', {'time': formatDateTime(r.returnVisitAt!)}), color: AppColors.statusApproved, icon: LucideIcons.calendarSync)
        else if (r.isOnHold && r.expectedReturnAt != null)
          StatusBadge(tr('Expected return {date}', {'date': formatDate(r.expectedReturnAt!)}), color: AppColors.warning, icon: LucideIcons.calendar),
        if (r.isReService) StatusBadge(tr('Re-service'), color: AppColors.statusApproved, icon: LucideIcons.rotateCcw),
      ],
    );
  }
}

/// One job in a list.
class JobCard extends StatelessWidget {
  const JobCard({super.key, required this.request, this.onTap, this.footer});

  final ServiceRequest request;
  final VoidCallback? onTap;

  /// Optional extra content at the bottom (usually JobActions).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final g = context.palette;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: g.accent.withValues(alpha: 0.14),
                child: Icon(LucideIcons.snowflake, color: g.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr(r.issue),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(
                      r.location.isEmpty ? r.customerName : '${r.customerName} • ${r.location}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: g.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusBadge.request(r),
            ],
          ),
          const SizedBox(height: 12),
          JobChips(r),
          const SizedBox(height: 10),
          ScheduleLine(r),
          if (footer != null) ...[
            Divider(height: 24, color: g.border),
            footer!,
          ],
        ],
      ),
    );
  }
}

// =====================================================
// JOB ACTIONS
// Which buttons a technician sees depends on the job:
//   Assigned, not answered  -> Accept / Reject
//   Assigned, accepted      -> Start journey, Confirm time, Report delay, Reject
//   Assigned, On The Way    -> Start service, Confirm time, Report delay
//   In Progress             -> Finish service (Complete or Incomplete)
//   On Hold                 -> Resume work, Change expected return date
//   Completed / Cancelled   -> nothing
// Every change goes through RequestService (it checks the status
// again on the server side and writes the timeline + notifications).
// Technicians can NOT set "Completed" themselves: only by submitting
// the service report with the final quotation.
// =====================================================

enum JobAction { accept, reject, startJourney, startService, report, confirm, delay, resume, changeReturn }

const String onTheWayStage = 'On The Way';

List<JobAction> availableJobActions(ServiceRequest r) {
  if (r.technicianId != currentUid) return const [];
  if (r.status == RequestStatus.assigned) {
    if (r.waitingForTechnicianAnswer) return const [JobAction.accept, JobAction.reject];
    if (r.workStage == onTheWayStage) return const [JobAction.startService, JobAction.confirm, JobAction.delay];
    return const [JobAction.startJourney, JobAction.confirm, JobAction.delay, JobAction.reject];
  }
  if (r.status == RequestStatus.inProgress) return const [JobAction.report];
  if (r.status == RequestStatus.onHold) return const [JobAction.resume, JobAction.changeReturn];
  return const [];
}

/// Short text that tells the technician what to do next.
String nextStepText(ServiceRequest r) {
  switch (r.status) {
    case RequestStatus.assigned:
      if (r.waitingForTechnicianAnswer) return tr('Accept or reject this job first.');
      if (r.workStage == onTheWayStage) return tr('You are on the way. Tap "Start service" when you arrive.');
      return r.isConfirmed
          ? tr('Tap "Start journey" when you leave for the customer.')
          : tr('Confirm the appointment time, then tap "Start journey" when you leave.');
    case RequestStatus.inProgress:
      return tr('Service in progress. Open "Finish service" now to take the Before Service photo. When you are done, choose Complete Service (report + final quotation) or Incomplete Service (if you must come back).');
    case RequestStatus.onHold:
      if (r.isRescheduled) {
        return tr('On hold. Return visit confirmed for {time}. Tap "Resume work" when you are back at the customer.',
            {'time': formatDateTime(r.returnVisitAt!)});
      }
      return tr('On hold. The admin will confirm the return visit with the customer. Tap "Resume work" when you are back.');
    case RequestStatus.completed:
      return tr('This job is completed.');
    case RequestStatus.cancelled:
      return tr('This job was cancelled.');
    default:
      return tr('Waiting for the admin.');
  }
}

class JobActions extends StatefulWidget {
  const JobActions({
    super.key,
    required this.request,
    this.only,
    this.fullWidth = false,
    this.feedbackContext,
    this.onDone,
  });

  final ServiceRequest request;

  /// Show only these actions (when they are allowed right now).
  final Set<JobAction>? only;

  /// One full-width button per line (used on the job details page).
  final bool fullWidth;

  /// A context that stays on screen after the job leaves the list (for
  /// example after rejecting it), so the snackbar still appears.
  final BuildContext? feedbackContext;

  /// Called after an action worked.
  final void Function(JobAction action)? onDone;

  @override
  State<JobActions> createState() => _JobActionsState();
}

class _JobActionsState extends State<JobActions> {
  JobAction? _running;

  ServiceRequest get r => widget.request;

  Future<void> _run(JobAction action) async {
    final fb = widget.feedbackContext ?? context;
    late final Future<void> Function() work;
    String? success;

    // 1. Ask for the extra information first (reason, time...).
    switch (action) {
      case JobAction.accept:
        work = () async => RequestService.accept(await Actor.current(), r.id);
        success = tr('You accepted {code}.', {'code': r.code});
      case JobAction.reject:
        final res = await showRejectDialog(context, r);
        if (res == null) return;
        work = () async => RequestService.reject(await Actor.current(), r.id, reason: res.reason, details: res.details);
        success = tr('You rejected {code}. The admin will give it to another technician.', {'code': r.code});
      case JobAction.confirm:
        final at = await showConfirmAppointmentDialog(context, r);
        if (at == null) return;
        work = () async => RequestService.confirmAppointment(await Actor.current(), r.id, at);
        success = tr('Appointment confirmed for {time}. The customer has been told.', {'time': formatDateTime(at)});
      case JobAction.delay:
        final res = await showDelayDialog(context, r);
        if (res == null || res.when == null) return;
        work = () async => RequestService.reportDelay(await Actor.current(), r.id,
            reason: res.reason, details: res.details, newEta: res.when!);
        success = tr('Delay sent. The customer and admin can see your new arrival time.');
      case JobAction.startJourney:
        work = () async => RequestService.setWorkStage(await Actor.current(), r.id, onTheWayStage);
        success = tr('Journey started. The customer can see you are on the way.');
      case JobAction.startService:
        final ok = await confirmDialog(context,
            title: tr('Start service?'),
            message: tr('The customer will see that the work on {code} has started.', {'code': r.code}),
            confirmText: tr('Start'));
        if (!ok) return;
        work = () async => RequestService.setStatus(await Actor.current(), r.id, RequestStatus.inProgress);
        success = tr('Service started for {code}.', {'code': r.code});
      case JobAction.report:
        await Navigator.push(context, MaterialPageRoute(builder: (_) => CreateServiceReportScreen(requestId: r.id)));
        return;
      case JobAction.resume:
        final ok = await confirmDialog(context,
            title: tr('Resume work?'),
            message: tr('{code} goes back to In Progress as visit {n}. The customer and the admin will be told.',
                {'code': r.code, 'n': r.visitCount + 1}),
            confirmText: tr('Resume'));
        if (!ok) return;
        work = () async => RequestService.resume(await Actor.current(), r.id);
        success = tr('Work resumed for {code}.', {'code': r.code});
      case JobAction.changeReturn:
        final now = DateTime.now();
        final tomorrow = DateTime(now.year, now.month, now.day + 1);
        final current = r.expectedReturnAt;
        final picked = await showDatePicker(
          context: context,
          initialDate: current != null && current.isAfter(tomorrow) ? current : tomorrow,
          firstDate: tomorrow,
          lastDate: now.add(const Duration(days: 90)),
          helpText: tr('Expected return date'),
        );
        if (picked == null) return;
        final at = DateTime(picked.year, picked.month, picked.day, 9);
        work = () async => RequestService.updateExpectedReturn(await Actor.current(), r.id, at);
        success = tr('Expected return date sent to the admin: {date}.', {'date': formatDate(at)});
    }

    if (!mounted || !fb.mounted) return;

    // 2. Do the change, with the buttons disabled meanwhile.
    setState(() => _running = action);
    final ok = await runWithFeedback(fb, work, success: success);
    if (mounted) setState(() => _running = null);
    if (ok) widget.onDone?.call(action);
  }

  String _label(JobAction a) {
    switch (a) {
      case JobAction.accept:
        return tr('Accept job');
      case JobAction.reject:
        return tr('Reject');
      case JobAction.startJourney:
        return tr('Start journey');
      case JobAction.startService:
        return tr('Start service');
      case JobAction.report:
        return tr('Finish service');
      case JobAction.resume:
        return tr('Resume work');
      case JobAction.changeReturn:
        return r.expectedReturnAt == null ? tr('Set expected return date') : tr('Change expected return date');
      case JobAction.confirm:
        return r.isConfirmed ? tr('Change appointment') : tr('Confirm appointment');
      case JobAction.delay:
        return tr('Report delay');
    }
  }

  IconData _icon(JobAction a) {
    switch (a) {
      case JobAction.accept:
        return LucideIcons.circleCheck;
      case JobAction.reject:
        return LucideIcons.ban;
      case JobAction.startJourney:
        return LucideIcons.car;
      case JobAction.startService:
        return LucideIcons.play;
      case JobAction.report:
        return LucideIcons.clipboardCheck;
      case JobAction.resume:
        return LucideIcons.circlePlay;
      case JobAction.changeReturn:
        return LucideIcons.calendar;
      case JobAction.confirm:
        return LucideIcons.calendarCheck;
      case JobAction.delay:
        return LucideIcons.clock;
    }
  }

  bool _isPrimary(JobAction a) =>
      a == JobAction.accept ||
      a == JobAction.startJourney ||
      a == JobAction.startService ||
      a == JobAction.report ||
      a == JobAction.resume;

  Widget _button(JobAction a) {
    final busy = _running != null;
    final icon = _running == a
        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
        : Icon(_icon(a));
    final onPressed = busy ? null : () => _run(a);
    final label = Text(_label(a), style: const TextStyle(fontWeight: FontWeight.w600));
    final size = widget.fullWidth ? const Size(double.infinity, 48) : null;

    if (_isPrimary(a)) {
      return FilledButton.icon(
        onPressed: onPressed,
        icon: icon,
        label: label,
        style: FilledButton.styleFrom(minimumSize: size),
      );
    }
    final danger = a == JobAction.reject;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: icon,
      label: label,
      style: OutlinedButton.styleFrom(
        minimumSize: size,
        foregroundColor: danger ? AppColors.danger : null,
        side: danger ? BorderSide(color: AppColors.danger.withValues(alpha: 0.5)) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actions = availableJobActions(r).where((a) => widget.only == null || widget.only!.contains(a)).toList();
    if (actions.isEmpty) return const SizedBox.shrink();

    if (widget.fullWidth) {
      return Column(
        children: [
          for (final a in actions) Padding(padding: const EdgeInsets.only(bottom: 10), child: _button(a)),
        ],
      );
    }
    return Wrap(spacing: 8, runSpacing: 8, children: [for (final a in actions) _button(a)]);
  }
}
