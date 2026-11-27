import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/tracking/technician_tracking_card.dart';
import 'package:ac_smartserve/widgets/request_image.dart';
import 'package:ac_smartserve/features/technician/jobs/customer_questionnaire_view_screen.dart';
import 'package:ac_smartserve/features/technician/reports/service_reports_page.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

// =====================================================
// JOB DETAILS (technician)
// Streams ONE request by its document id, so the page is always up to
// date (e.g. the customer cancels, or the admin moves the job to
// someone else). All buttons come from JobActions, which only shows
// what is allowed for the job's current state.
// =====================================================

/// Full screen (opened with Navigator.push).
class JobDetailsScreen extends StatelessWidget {
  const JobDetailsScreen({super.key, required this.requestId});

  /// serviceRequests document id.
  final String requestId;

  @override
  Widget build(BuildContext context) {
    return AppPage(title: tr('Job Details'), body: JobDetailsView(requestId: requestId, popWhenGone: true));
  }
}

/// The page content of one job.
class JobDetailsView extends StatelessWidget {
  const JobDetailsView({super.key, required this.requestId, this.header = const [], this.popWhenGone = false});

  final String requestId;

  /// Extra widgets shown at the top (used by the shell page).
  final List<Widget> header;

  /// Close this screen after the technician rejects the job.
  final bool popWhenGone;

  @override
  Widget build(BuildContext context) {
    // This outer context stays on screen even when the job disappears,
    // so action messages are still shown.
    final pageContext = context;
    return LiveBuilder<ServiceRequest?>(
      key: ValueKey(requestId),
      stream: () => RequestService.watch(requestId),
      onError: (context, e) {
        final denied = e.toString().contains('permission-denied') || e.toString().contains('PERMISSION_DENIED');
        return denied ? _gone(context) : ErrorState(e);
      },
      builder: (context, r) {
        if (r == null) {
          return _message(context, LucideIcons.searchX, tr('Request not found'), tr('This request no longer exists.'));
        }
        // Still readable but given to someone else (or sent back to the admin).
        if (r.technicianId != currentUid) return _gone(context);
        return _details(pageContext, context, r);
      },
    );
  }

  Widget _gone(BuildContext context) => _message(
        context,
        LucideIcons.clipboardX,
        tr('This job is no longer assigned to you'),
        tr('It was reassigned to another technician, sent back to the admin, or cancelled. Check your notifications for details.'),
      );

  Widget _message(BuildContext context, IconData icon, String title, String message) {
    return PageBody(
      children: [
        ...header,
        EmptyState(
          icon: icon,
          title: title,
          message: message,
          action: Navigator.canPop(context)
              ? OutlinedButton.icon(onPressed: () => Navigator.pop(context), icon: const Icon(LucideIcons.arrowLeft), label: Text(tr('Back')))
              : null,
        ),
      ],
    );
  }

  Widget _details(BuildContext pageContext, BuildContext context, ServiceRequest r) {
    final g = context.palette;
    final hasActions = availableJobActions(r).isNotEmpty;

    return PageBody(
      children: [
        ...header,

        // ---------------- accept / reject  or  update status ----------------
        // At the very top, so the technician can act right away. A new
        // job shows Accept / Reject; the details below help decide.
        if (hasActions) ...[
          SectionCard(
            title: r.waitingForTechnicianAnswer ? tr('Accept or reject this job') : tr('Update Status'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (r.waitingForTechnicianAnswer)
                  Text(
                    tr('Read the job details below, then accept it or reject it with a reason so the admin can give it to another technician.'),
                    style: TextStyle(color: g.muted, fontSize: 13),
                  )
                else ...[
                  _StageSteps(r),
                  const SizedBox(height: 12),
                  Text(nextStepText(r), style: TextStyle(color: g.muted, fontSize: 13)),
                ],
                const SizedBox(height: 12),
                JobActions(
                  request: r,
                  fullWidth: true,
                  feedbackContext: pageContext,
                  onDone: (action) {
                    if (action == JobAction.reject && popWhenGone && pageContext.mounted && Navigator.canPop(pageContext)) {
                      Navigator.pop(pageContext);
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        // ---------------- title ----------------
        AppCard(
          hoverEffect: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: g.accent.withValues(alpha: 0.14),
                    child: Icon(LucideIcons.snowflake, color: g.accent),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr(r.issue), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                        if (r.createdAt != null)
                          Text(tr('Booked {date}', {'date': formatDateTime(r.createdAt!)}), style: TextStyle(color: g.muted, fontSize: 13)),
                      ],
                    ),
                  ),
                  StatusBadge.request(r),
                ],
              ),
              const SizedBox(height: 12),
              JobChips(r),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ---------------- what happens now ----------------
        if (r.status == RequestStatus.cancelled)
          NoticeBox(
            icon: LucideIcons.circleX,
            color: AppColors.danger,
            text: '${r.cancelledByRole.isEmpty ? tr('This job was cancelled') : tr('This job was cancelled by the {role}', {'role': tr(r.cancelledByRole)})}'
                '${r.cancelledAt == null ? '' : ' ${tr('on {date}', {'date': formatDateTime(r.cancelledAt!)})}'}.'
                '${r.cancelReason.isEmpty ? '' : ' ${tr('Reason: {reason}', {'reason': tr(r.cancelReason)})}'}',
          )
        else if (r.status == RequestStatus.completed)
          NoticeBox(
            icon: LucideIcons.circleCheckBig,
            color: AppColors.success,
            text: r.completedAt == null
                ? tr('Completed. The customer can now see your report and rate the service.')
                : tr('Completed on {date}. The customer can now see your report and rate the service.',
                    {'date': formatDateTime(r.completedAt!)}),
          )
        else if (!hasActions)
          NoticeBox(text: nextStepText(r), color: r.isOnHold ? AppColors.statusOnHold : null),
        if (!r.isActive || !hasActions) const SizedBox(height: 14),

        // ---------------- on hold (unfinished visit) ----------------
        if (r.isOnHold) ...[
          SectionCard(title: tr('On Hold'), child: HoldSummary(request: r)),
          const SizedBox(height: 14),
        ],

        if (r.status == RequestStatus.completed) ...[
          // Jobs completed before the quotation update have no quotation
          // document (reading a missing one is refused by the rules).
          if (r.hasQuotation) ...[
            _FinalQuotation(request: r),
            const SizedBox(height: 14),
          ],
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ServiceReportViewScreen(requestId: r.id)),
            ),
            icon: const Icon(LucideIcons.fileText),
            label: Text(tr('View my service report')),
          ),
          const SizedBox(height: 14),
        ],

        // ---------------- live tracking: "I'm on the way" ----------------
        // Shows only for an accepted job (Assigned) or during a trip.
        TechnicianTrackingCard(requestId: r.id, technicianName: r.technicianName ?? ''),
        const SizedBox(height: 14),

        // ---------------- customer ----------------
        SectionCard(
          title: tr('Customer'),
          child: Column(
            children: [
              InfoRow(icon: LucideIcons.user, label: tr('Name'), value: r.customerName),
              InfoRow(icon: LucideIcons.phone, label: tr('Phone'), value: r.phone.isEmpty ? tr('Not given') : r.phone),
              ServiceAddressView(address: ServiceAddress.fromRequest(r.raw)),
              if (r.airConditionerName.isNotEmpty) InfoRow(icon: LucideIcons.snowflake, label: tr('AC unit'), value: r.airConditionerName),
              if (ChatService.hasChat(r)) ...[
                const SizedBox(height: 10),
                RequestChatButton(request: r, label: tr('Chat with customer')),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ---------------- schedule ----------------
        SectionCard(title: tr('Schedule'), child: ScheduleSummary(r)),
        const SizedBox(height: 14),

        // ---------------- problem ----------------
        SectionCard(
          title: tr('Customer description'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.description.isEmpty ? tr('The customer did not write a description.') : r.description,
                style: const TextStyle(height: 1.5),
              ),
              RequestImage(data: r.raw),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 46)),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => CustomerQuestionnaireViewScreen(requestId: r.id)),
                ),
                icon: const Icon(LucideIcons.clipboardList),
                label: Text(tr('View customer questionnaire')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // ---------------- earlier visits ----------------
        if (r.visitCount > 1 || r.isOnHold) ...[
          SectionCard(title: tr('Visit History'), child: VisitHistoryView(request: r)),
          const SizedBox(height: 14),
        ],

        // ---------------- history ----------------
        SectionCard(title: tr('History'), child: RequestTimeline(r)),
      ],
    );
  }
}

/// The final quotation of a completed job and whether it is paid.
class _FinalQuotation extends StatelessWidget {
  const _FinalQuotation({required this.request});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: tr('Final Quotation'),
      trailing: request.paymentStatus.isEmpty ? null : PaymentStatusChip(request.paymentStatus),
      child: LiveBuilder<Quotation?>(
        stream: () => BillingService.watchQuotation(request.id),
        builder: (context, q) {
          if (q == null || !q.isFinal) {
            return Text(tr('This job has no final quotation.'), style: TextStyle(color: context.palette.muted));
          }
          return QuoteBreakdown(quote: q.quote, showNotes: false);
        },
      ),
    );
  }
}

/// Four dots: Assigned • On The Way • In Progress • Completed.
/// On Hold jobs show On Hold (or Rescheduled) as the third dot.
class _StageSteps extends StatelessWidget {
  const _StageSteps(this.r);
  final ServiceRequest r;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final onHold = r.status == RequestStatus.onHold;
    final labels = ['Assigned', 'On The Way', onHold ? (r.isRescheduled ? 'Rescheduled' : 'On Hold') : 'In Progress', 'Completed'];
    final reached = switch (r.status) {
      RequestStatus.completed => 3,
      RequestStatus.inProgress || RequestStatus.onHold => 2,
      _ => r.workStage == onTheWayStage ? 1 : 0,
    };
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          Expanded(
            child: Column(
              children: [
                CircleAvatar(
                  radius: 11,
                  backgroundColor: i <= reached ? (onHold && i == reached ? RequestStatus.color(RequestStatus.onHold) : g.accent) : g.border,
                  child: i < reached
                      ? const Icon(LucideIcons.check, size: 13, color: Colors.white)
                      : onHold && i == reached
                          ? const Icon(LucideIcons.pause, size: 13, color: Colors.white)
                          : Text('${i + 1}', style: TextStyle(fontSize: 11, color: i <= reached ? Colors.white : g.muted)),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(labels[i]),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11,
                    color: i <= reached ? null : g.muted,
                    fontWeight: i == reached ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
