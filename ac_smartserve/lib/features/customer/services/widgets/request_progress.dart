import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';


// -----------------------------------------------------
// PROGRESS of one request. Only the stages that really happen are shown:
//   Requested -> Technician assigned -> In Progress
//   [-> On Hold -> Rescheduled (return visit) -> Work resumed]
//   -> Completed [-> Pending Payment -> Paid]
// On Hold / Rescheduled / Work resumed only appear when the technician
// could not finish in one visit. The payment stages only appear when
// there is something to pay. A Cancelled request shows a banner instead.
// -----------------------------------------------------

enum StepGroup { request, work, done, payment }

class LifecycleStep {
  const LifecycleStep({
    required this.label,
    required this.icon,
    required this.reached,
    required this.group,
    this.detail = '',
    this.problem = false,
  });

  /// Already translated.
  final String label;
  final IconData icon;

  /// This stage has happened (or is happening now).
  final bool reached;
  final StepGroup group;

  /// Already translated (a date, a name or a reason).
  final String detail;

  /// Shown in red (payment failed).
  final bool problem;
}

/// The stages of [r], oldest first.
List<LifecycleStep> requestLifecycle(ServiceRequest r) {
  final st = r.status;
  final completed = st == RequestStatus.completed;
  final started = st == RequestStatus.inProgress || r.isOnHold || completed;
  final hadHold = r.isOnHold || r.visitCount > 1;
  final resumed = r.visitCount > 1 && !r.isOnHold;

  String techDetail() {
    if (r.technicianName == null) return '';
    if (st != RequestStatus.assigned) return r.technicianName!;
    final stage = r.workStage.isNotEmpty ? tr(r.workStage) : (r.isAccepted ? tr('Accepted') : tr('Waiting to accept'));
    return '${r.technicianName} – $stage';
  }

  final steps = <LifecycleStep>[
    LifecycleStep(
      label: tr('Requested'),
      icon: LucideIcons.send,
      reached: true,
      group: StepGroup.request,
      detail: r.createdAt == null ? '' : formatDateTime(r.createdAt!),
    ),
    LifecycleStep(
      label: tr('Technician assigned'),
      icon: LucideIcons.hardHat,
      reached: st != RequestStatus.pending,
      group: StepGroup.request,
      detail: st == RequestStatus.pending ? tr('The admin will choose a technician.') : techDetail(),
    ),
    LifecycleStep(
      label: tr('In Progress'),
      icon: LucideIcons.wrench,
      reached: started,
      group: StepGroup.work,
      detail: r.startedAt == null ? '' : formatDateTime(r.startedAt!),
    ),
  ];

  if (hadHold) {
    final unfinished = r.isOnHold ? r.visitCount : r.visitCount - 1;
    steps.add(LifecycleStep(
      label: tr('On Hold'),
      icon: LucideIcons.circlePause,
      reached: true,
      group: StepGroup.work,
      detail: r.isOnHold && r.holdReason.isNotEmpty
          ? tr(r.holdReason)
          : tr('Unfinished visits: {n}', {'n': unfinished}),
    ));
  }
  if (r.isOnHold || (hadHold && r.returnVisitAt != null)) {
    steps.add(LifecycleStep(
      label: tr('Rescheduled'),
      icon: LucideIcons.calendarSync,
      reached: r.returnVisitAt != null,
      group: StepGroup.work,
      detail: r.returnVisitAt != null
          ? tr('Return visit {date}', {'date': formatDateTime(r.returnVisitAt!)})
          : tr('The admin will set the return visit.'),
    ));
  }
  if (resumed) {
    steps.add(LifecycleStep(
      label: tr('Work resumed'),
      icon: LucideIcons.circlePlay,
      reached: true,
      group: StepGroup.work,
      detail: tr('Visit {n}', {'n': r.visitCount}),
    ));
  }

  final ps = r.paymentStatus;
  steps.add(LifecycleStep(
    label: tr('Completed'),
    icon: LucideIcons.circleCheckBig,
    reached: completed,
    group: StepGroup.done,
    detail: [
      if (r.completedAt != null) formatDateTime(r.completedAt!),
      if (completed && ps == RequestPayment.none) tr('No payment needed'),
    ].join(' · '),
  ));

  if (!completed) {
    steps.add(LifecycleStep(
      label: tr('Payment'),
      icon: LucideIcons.banknote,
      reached: false,
      group: StepGroup.payment,
      detail: tr('You pay only after the work is completed.'),
    ));
  } else if (ps.isNotEmpty && ps != RequestPayment.none) {
    final amount = r.quotationTotalSen == null ? '' : formatRM(r.quotationTotalSen!);
    final label = switch (ps) {
      RequestPayment.processing => tr('Payment processing'),
      RequestPayment.failed => tr('Payment failed'),
      RequestPayment.refunded => tr('Payment refunded'),
      _ => tr('Pending Payment'),
    };
    steps.add(LifecycleStep(
      label: label,
      icon: ps == RequestPayment.failed ? LucideIcons.circleAlert : LucideIcons.banknote,
      reached: true,
      problem: ps == RequestPayment.failed,
      group: StepGroup.payment,
      detail: ps == RequestPayment.failed ? tr('Please try again.') : amount,
    ));
    steps.add(LifecycleStep(
      label: tr('Paid'),
      icon: LucideIcons.badgeCheck,
      reached: ps == RequestPayment.paid,
      group: StepGroup.payment,
    ));
  }
  return steps;
}

/// Banner for a cancelled request (null when it is not cancelled).
Widget? _cancelledBanner(ServiceRequest r) {
  if (r.status != RequestStatus.cancelled) return null;
  final who = r.cancelledByRole == 'customer' ? tr('you') : tr(r.cancelledByRole);
  final when = r.cancelledAt == null ? '' : formatDateTime(r.cancelledAt!);
  final String cancelled;
  if (r.cancelledByRole.isEmpty) {
    cancelled = when.isEmpty ? tr('This request was cancelled.') : tr('This request was cancelled on {date}.', {'date': when});
  } else {
    cancelled = when.isEmpty
        ? tr('This request was cancelled by {who}.', {'who': who})
        : tr('This request was cancelled by {who} on {date}.', {'who': who, 'date': when});
  }
  return NoticeBox(
    icon: LucideIcons.circleX,
    color: AppColors.danger,
    text: '$cancelled${r.cancelReason.isEmpty ? '' : '\n${tr('Reason: {reason}', {'reason': tr(r.cancelReason)})}'}',
  );
}

/// Short progress row for cards: one dot for the request, the work
/// (its latest stage), completion and payment.
class RequestProgress extends StatelessWidget {
  const RequestProgress(this.request, {super.key});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final g = context.palette;
    final banner = _cancelledBanner(r);
    if (banner != null) return banner;

    // Keep the request stages; for work and payment keep only the latest
    // stage reached (or the first one when none is reached yet).
    final all = requestLifecycle(r);
    final steps = <LifecycleStep>[];
    for (final group in StepGroup.values) {
      final inGroup = all.where((s) => s.group == group).toList();
      if (inGroup.isEmpty) continue;
      if (group == StepGroup.request) {
        steps.addAll(inGroup);
      } else {
        steps.add(inGroup.lastWhere((s) => s.reached, orElse: () => inGroup.first));
      }
    }
    final current = steps.lastIndexWhere((s) => s.reached);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++)
          Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Container(height: 3, color: i == 0 ? Colors.transparent : (i <= current ? g.accent : g.border)),
                    ),
                    _StepDot(step: steps[i], reached: i <= current, done: i < current, size: 38),
                    Expanded(
                      child: Container(
                        height: 3,
                        color: i == steps.length - 1 ? Colors.transparent : (i < current ? g.accent : g.border),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  steps[i].label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: i == current ? FontWeight.bold : FontWeight.w500,
                    color: steps[i].problem ? AppColors.danger : (i <= current ? null : g.muted),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Full progress list for the request details page, with dates and
/// reasons under each stage.
class RequestLifecycle extends StatelessWidget {
  const RequestLifecycle(this.request, {super.key});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final g = context.palette;
    final banner = _cancelledBanner(r);
    if (banner != null) return banner;

    final steps = requestLifecycle(r);
    final current = steps.lastIndexWhere((s) => s.reached);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < steps.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 34,
                  child: Column(
                    children: [
                      _StepDot(step: steps[i], reached: i <= current, done: i < current, size: 30),
                      if (i < steps.length - 1)
                        Expanded(
                          child: Container(width: 3, color: i < current ? g.accent : g.border),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          steps[i].label,
                          style: TextStyle(
                            fontWeight: i == current ? FontWeight.bold : FontWeight.w500,
                            color: steps[i].problem ? AppColors.danger : (i <= current ? null : g.muted),
                          ),
                        ),
                        if (steps[i].detail.isNotEmpty)
                          Text(steps[i].detail, style: TextStyle(color: g.muted, fontSize: 12.5)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _StepDot extends StatelessWidget {
  const _StepDot({required this.step, required this.reached, required this.done, required this.size});
  final LifecycleStep step;
  final bool reached;
  final bool done;
  final double size;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final color = step.problem ? AppColors.danger : g.accent;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: reached ? color : g.surfaceAlt,
        shape: BoxShape.circle,
        border: Border.all(color: reached ? color : g.border),
      ),
      child: Icon(done ? LucideIcons.check : step.icon, size: size / 2, color: reached ? Colors.white : g.muted),
    );
  }
}
