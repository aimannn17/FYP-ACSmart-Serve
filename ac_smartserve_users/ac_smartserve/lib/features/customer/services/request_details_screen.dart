import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/tracking/customer_tracking_card.dart';
import 'package:ac_smartserve/widgets/request_image.dart';
import 'package:ac_smartserve/features/customer/services/change_address_screen.dart';
import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/services/widgets/request_progress.dart';
import 'package:ac_smartserve/features/customer/ratings/widgets/rating_dialog.dart';
import 'package:ac_smartserve/features/customer/history/digital_report_screen.dart';
import 'package:ac_smartserve/features/customer/payments/payment_flow.dart';
import 'package:ac_smartserve/features/customer/services/service_booking_screen.dart';

// =====================================================
// REQUEST DETAILS (customer)
// Live view of ONE request, read by its document id. Shows:
//   * the progress (only the stages that really happen, e.g. On Hold
//     and Rescheduled only when the job needed another visit)
//   * why the job is on hold and when the technician comes back
//   * schedule, technician, address, photo
//   * the unfinished visits (if any)
//   * the final quotation with the plan benefits, and Pay / Receipt
//     once the job is completed (never before)
//   * a free workmanship re-service while the plan allows it
// =====================================================

class RequestDetailsScreen extends StatefulWidget {
  const RequestDetailsScreen({super.key, required this.requestId});

  final String requestId;

  @override
  State<RequestDetailsScreen> createState() => _RequestDetailsScreenState();
}

class _RequestDetailsScreenState extends State<RequestDetailsScreen> {
  late final Stream<ServiceRequest?> _request = RequestService.watch(widget.requestId);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<ServiceRequest?>(
      stream: _request,
      builder: (context, snap) {
        final r = snap.data;
        return AppPage(
          title: r == null ? tr('Request') : tr('Request {code}', {'code': r.code}),
          body: snap.hasError
              ? ErrorState(snap.error)
              : !snap.hasData && snap.connectionState == ConnectionState.waiting
                  ? const LoadingView()
                  : r == null
                      ? EmptyState(
                          icon: LucideIcons.searchX,
                          title: tr('Request not found'),
                          message: tr('This request may have been removed.'),
                        )
                      : _Details(r),
        );
      },
    );
  }
}

class _Details extends StatelessWidget {
  const _Details(this.r);
  final ServiceRequest r;

  Future<void> _cancel(BuildContext context) async {
    final result = await showCancelDialog(context, r);
    if (result == null || !context.mounted) return;
    await runWithFeedback(
      context,
      () async => RequestService.cancel(await Actor.current(), r.id, reason: result.combined),
      success: tr('{code} was cancelled.', {'code': r.code}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return PageBody(
      children: [
        // ---------- header ----------
        AppCard(
          hoverEffect: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  RequestCodeBadge(r),
                  StatusBadge.request(r),
                  PlanBadge(planId: r.subscriberPlanId, planName: r.subscriberPlanName),
                  if (r.isReService)
                    StatusBadge(tr('Re-service'), color: AppColors.statusApproved, icon: LucideIcons.rotateCcw),
                  if (r.hasQuotation) PaymentStatusChip(r.paymentStatus),
                ],
              ),
              const SizedBox(height: 12),
              Text(tr(r.issue), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              if (r.createdAt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(tr('Booked {date}', {'date': formatDateTime(r.createdAt!)}), style: TextStyle(color: g.muted)),
                ),
            ],
          ),
        ),

        // ---------- notices ----------
        if (r.status == RequestStatus.pending && r.lastRejectionReason.isNotEmpty) ...[
          const SizedBox(height: 12),
          NoticeBox(
            icon: LucideIcons.refreshCw,
            color: AppColors.warning,
            text: tr('Your request is being reassigned. The technician who was given this job could not take it, so the admin will choose another technician.\nReason given: {reason}', {'reason': tr(r.lastRejectionReason)}),
          ),
        ],
        if (r.isDelayed) ...[
          const SizedBox(height: 12),
          NoticeBox(
            icon: LucideIcons.clock,
            color: AppColors.warning,
            text: tr('Your technician is running late: {reason}.\nNew arrival time: {date}', {
              'reason': r.delayReason.isEmpty ? tr('no reason given') : tr(r.delayReason),
              'date': formatDateTime(r.delayedUntil!),
            }),
          ),
        ],
        if (r.waitingForTechnicianAnswer) ...[
          const SizedBox(height: 12),
          NoticeBox(text: tr('A technician has been assigned and will accept the job soon.')),
        ],
        if (r.isOnHold) ...[
          const SizedBox(height: 12),
          NoticeBox(
            icon: LucideIcons.circlePause,
            color: AppColors.statusOnHold,
            text: r.returnVisitAt != null
                ? tr('The work is not finished yet. The technician will come back on {date}. You pay nothing until the job is completed.',
                    {'date': formatDateTime(r.returnVisitAt!)})
                : tr('The work is not finished yet. The admin will set a return visit and tell you. You pay nothing until the job is completed.'),
          ),
        ],
        if (r.needsPayment && r.quotationTotalSen != null) ...[
          const SizedBox(height: 12),
          NoticeBox(
            icon: LucideIcons.banknote,
            color: AppColors.warning,
            text: tr('The job is completed. Please pay {amount} in "Final quotation" below.', {'amount': formatRM(r.quotationTotalSen!)}),
          ),
        ],

        // ---------- progress ----------
        const SizedBox(height: 16),
        SectionCard(title: tr('Progress'), child: RequestLifecycle(r)),

        // ---------- live technician map (only while they are on the way) ----------
        CustomerTrackingCard(requestId: r.id),

        // ---------- on hold ----------
        if (r.isOnHold) ...[
          const SizedBox(height: 16),
          SectionCard(title: tr('Why the job is on hold'), child: HoldSummary(request: r)),
        ],

        // ---------- schedule ----------
        const SizedBox(height: 16),
        SectionCard(
          title: tr('Schedule'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ScheduleSummary(r),
              if (!r.isConfirmed && r.isActive)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr('The preferred time is what you asked for. The admin or technician will confirm the actual appointment.'),
                    style: TextStyle(color: g.muted, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),

        // ---------- technician + place ----------
        const SizedBox(height: 16),
        SectionCard(
          title: tr('Service Details'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InfoRow(
                icon: LucideIcons.hardHat,
                label: tr('Technician'),
                value: r.technicianName ?? tr('Not assigned yet'),
              ),
              if (r.technicianName != null)
                InfoRow(
                  icon: LucideIcons.car,
                  label: tr('Progress'),
                  value: r.status == RequestStatus.assigned
                      ? (r.workStage.isNotEmpty ? tr(r.workStage) : (r.isAccepted ? tr('Accepted') : tr('Waiting to accept')))
                      : tr(r.displayStatus),
                ),
              if (r.subscriberPlanName.isNotEmpty)
                InfoRow(icon: LucideIcons.crown, label: tr('AC Care plan'), value: tr(r.subscriberPlanName)),
              if (r.preferredTechnicianName.isNotEmpty && r.isActive)
                InfoRow(
                  icon: LucideIcons.userRound,
                  label: tr('Preferred technician'),
                  value: tr('{name} (when available)', {'name': r.preferredTechnicianName}),
                ),
              if (r.isReService)
                InfoRow(icon: LucideIcons.rotateCcw, label: tr('Re-service of'), value: r.reServiceOfCode),
              if (r.airConditionerName.isNotEmpty) InfoRow(icon: LucideIcons.snowflake, label: tr('AC unit'), value: r.airConditionerName),
              ServiceAddressView(address: ServiceAddress.fromRequest(r.raw)),
              if (r.status == RequestStatus.pending || r.status == RequestStatus.assigned)
                Padding(
                  padding: const EdgeInsets.only(left: 24),
                  child: TextButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => ChangeAddressScreen(request: r)),
                    ),
                    icon: const Icon(LucideIcons.mapPinPen, size: 18),
                    label: Text(tr('Change address')),
                  ),
                ),
              InfoRow(icon: LucideIcons.phone, label: tr('Phone'), value: r.phone),
              const SizedBox(height: 10),
              Text(tr('Description'), style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(r.description.isEmpty ? tr('No description.') : r.description, style: TextStyle(color: g.muted, height: 1.4)),
              RequestImage(data: r.raw),
            ],
          ),
        ),

        // ---------- final quotation + payment (only after completion) ----------
        if (r.hasQuotation) ...[
          const SizedBox(height: 16),
          _FinalBill(request: r),
        ],

        // ---------- unfinished visits ----------
        if (r.isOnHold || r.visitCount > 1) ...[
          const SizedBox(height: 16),
          SectionCard(title: tr('Visit history'), child: VisitHistoryView(request: r)),
        ],

        // ---------- actions ----------
        const SizedBox(height: 16),
        if (ChatService.hasChat(r)) ...[
          RequestChatButton(request: r, label: tr('Chat with technician')),
          const SizedBox(height: 10),
        ],
        if (r.customerCanCancel)
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger, minimumSize: const Size.fromHeight(48)),
            onPressed: () => _cancel(context),
            icon: const Icon(LucideIcons.circleX),
            label: Text(tr('Cancel request')),
          )
        else if (r.status == RequestStatus.inProgress || r.isOnHold)
          NoticeBox(text: tr('The technician has started the work, so this request can no longer be cancelled.')),
        if (r.status == RequestStatus.completed) ...[
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DigitalReportScreen(requestId: r.id))),
            icon: const Icon(LucideIcons.fileText),
            label: Text(tr('View report')),
          ),
          const SizedBox(height: 10),
          if (canRate(r))
            AppCard(
              hoverEffect: false,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(child: Text(tr('Your rating'), style: const TextStyle(fontWeight: FontWeight.w600))),
                  RateButton(request: r),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

// -----------------------------------------------------
// FINAL QUOTATION + PAY
// The amounts come from quotations/{requestId}, saved when the
// technician completed the job (the security rules checked the plan
// benefits). "Pay" asks the payment server to bill exactly that saved
// total; the job only shows "Paid" after the server has confirmed the
// payment with ToyyibPay.
// -----------------------------------------------------

class _FinalBill extends StatefulWidget {
  const _FinalBill({required this.request});
  final ServiceRequest request;

  @override
  State<_FinalBill> createState() => _FinalBillState();
}

class _FinalBillState extends State<_FinalBill> {
  late final Stream<Quotation?> _quote = BillingService.watchQuotation(widget.request.id);
  String _channel = 'fpx';
  bool _busy = false;

  Future<void> _pay(Quotation q) async {
    final r = widget.request;
    final method = _channel == 'card' ? tr('Debit / Credit Card') : tr('Online Banking (FPX)');
    final ok = await confirmDialog(
      context,
      title: tr('Pay {amount}?', {'amount': formatRM(q.totalSen)}),
      message: tr('You will pay {amount} for {code} by {method}. The payment page opens in your browser.',
          {'amount': formatRM(q.totalSen), 'code': r.code, 'method': method}),
      confirmText: tr('Continue to payment'),
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    await startPayment(
      context,
      function: 'createServiceBill',
      data: {'requestId': r.id, 'channel': _channel},
      title: r.code,
      kind: PaymentKind.service,
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final g = context.palette;
    return StreamBuilder<Quotation?>(
      stream: _quote,
      builder: (context, snap) {
        Widget body;
        if (snap.hasError) {
          body = ErrorState(snap.error);
        } else if (!snap.hasData) {
          body = snap.connectionState == ConnectionState.waiting
              ? const LoadingView()
              : Text(tr('The final quotation is not ready yet.'), style: TextStyle(color: g.muted));
        } else {
          body = _quotation(context, snap.data!);
        }
        return SectionCard(
          title: tr('Final quotation'),
          trailing: r.hasQuotation ? PaymentStatusChip(r.paymentStatus) : null,
          child: body,
        );
      },
    );
  }

  Widget _quotation(BuildContext context, Quotation q) {
    final r = widget.request;
    final g = context.palette;
    if (!q.isFinal) {
      // Old sample quotation from before this update.
      return Text(
        tr('Older quotation: {amount}. Please contact the admin about this job.', {'amount': q.legacyAmount}),
        style: TextStyle(color: g.muted),
      );
    }
    final processing = q.status == QuoteStatus.processing;
    final canPay = r.status == RequestStatus.completed && q.totalSen > 0 && !q.isPaid && (q.needsPayment || processing);
    final reServiceUntil = q.reServiceUntil;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QuoteBreakdown(quote: q.quote),
        if (q.note.isNotEmpty) ...[
          const SizedBox(height: 8),
          InfoRow(icon: LucideIcons.stickyNote, label: tr('Technician note'), value: q.note),
        ],
        if (q.isPaid && q.paidAt != null)
          InfoRow(icon: LucideIcons.badgeCheck, label: tr('Paid on'), value: formatDateTime(q.paidAt!), valueColor: AppColors.success),
        if (q.status == QuoteStatus.refunded)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: NoticeBox(
              icon: LucideIcons.undo2,
              color: AppColors.statusRefunded,
              text: tr('The payment for this job was refunded to you. Details are on the receipt.'),
            ),
          ),
        if (q.status == QuoteStatus.noPayment)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: NoticeBox(icon: LucideIcons.badgeCheck, color: AppColors.success, text: tr('Nothing to pay for this job.')),
          ),

        // ---------- pay ----------
        if (canPay) ...[
          const SizedBox(height: 14),
          if (processing)
            NoticeBox(
              icon: LucideIcons.hourglass,
              color: AppColors.primary,
              text: tr('A payment was started. If you have already paid, please wait a moment for the bank to confirm it. If not, you can continue the payment.'),
            ),
          if (q.status == QuoteStatus.failed)
            NoticeBox(
              icon: LucideIcons.circleAlert,
              color: AppColors.danger,
              text: tr('The last payment did not go through. No money was taken for it. You can try again.'),
            ),
          const SizedBox(height: 12),
          PaymentMethodPicker(value: _channel, onChanged: (v) => setState(() => _channel = v), enabled: !_busy),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _busy ? null : () => _pay(q),
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(LucideIcons.lock),
            label: Text(processing ? tr('Continue payment') : tr('Pay {amount}', {'amount': formatRM(q.totalSen)})),
          ),
        ],

        // ---------- receipt ----------
        if (q.paymentId.isNotEmpty) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReceiptScreen(paymentId: q.paymentId))),
            icon: const Icon(LucideIcons.receiptText),
            label: Text(tr('View receipt')),
          ),
        ],

        // ---------- free workmanship re-service ----------
        if (reServiceUntil != null && r.status == RequestStatus.completed) ...[
          const SizedBox(height: 14),
          _ReService(request: r, quotation: q),
        ],
      ],
    );
  }
}

/// "Same problem again?" — a free workmanship re-service of this job while
/// the plan's re-service period lasts. Only one open re-service at a time.
class _ReService extends StatefulWidget {
  const _ReService({required this.request, required this.quotation});
  final ServiceRequest request;
  final Quotation quotation;

  @override
  State<_ReService> createState() => _ReServiceState();
}

class _ReServiceState extends State<_ReService> {
  late final Stream<List<ServiceRequest>> _mine = RequestService.forCustomer(widget.request.customerId);

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final q = widget.quotation;
    final g = context.palette;
    final until = q.reServiceUntil!;
    if (!q.canReServiceAt(DateTime.now())) {
      return Text(tr('The free re-service period ended on {date}.', {'date': formatDate(until)}),
          style: TextStyle(color: g.muted, fontSize: 12.5));
    }
    return StreamBuilder<List<ServiceRequest>>(
      stream: _mine,
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final open = snap.data!.where((x) => x.reServiceOf == r.id && x.isActive).firstOrNull;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Same problem again? Your plan gives a free workmanship re-service until {date}. Labour and the general service are free; new spare parts are still charged.',
                  {'date': formatDate(until)}),
              style: TextStyle(color: g.muted, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            if (open != null)
              OutlinedButton.icon(
                onPressed: () => openRequestDetails(context, open.id),
                icon: const Icon(LucideIcons.externalLink),
                label: Text(tr('Re-service already booked: {code}', {'code': open.code})),
              )
            else
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.statusApproved, minimumSize: const Size.fromHeight(46)),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AppPage(title: tr('Book re-service'), body: ServiceBookingScreen(reServiceOf: r)),
                  ),
                ),
                icon: const Icon(LucideIcons.rotateCcw),
                label: Text(tr('Book a free re-service')),
              ),
          ],
        );
      },
    );
  }
}
