import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/service_requests/request_widgets.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:ac_smartserve/shared/admin_widgets.dart';
import 'package:ac_smartserve/modules/payments/widgets/payment_widgets.dart';

// The final quotation of a job: breakdown, its payments, and the quotation dialog.

// ---------------- final quotation ----------------

/// The full breakdown of one final quotation: charges, plan benefits,
/// total, and why benefits were (not) applied.
class QuotationBreakdown extends StatelessWidget {
  const QuotationBreakdown({super.key, required this.quotation, this.showHeader = true});

  final Quotation quotation;

  /// Request number, customer, technician and date on top.
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final q = quotation;
    final g = context.palette;
    final header = Wrap(
      spacing: 18,
      runSpacing: 6,
      children: [
        FactChip(icon: LucideIcons.tag, label: 'Request', value: q.requestCode),
        FactChip(icon: LucideIcons.user, label: 'Customer', value: q.customerName),
        FactChip(icon: LucideIcons.hardHat, label: 'Technician', value: q.technicianName),
        if (q.acName.isNotEmpty) FactChip(icon: LucideIcons.snowflake, label: 'AC unit', value: q.acName),
        if (q.createdAt != null) FactChip(icon: LucideIcons.calendar, label: 'Made', value: formatDateTime(q.createdAt!)),
      ],
    );

    if (!q.isFinal) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showHeader) ...[header, const SizedBox(height: 12)],
          const NoticeBox(
            icon: LucideIcons.history,
            color: AppColors.warning,
            text:
                'This is an old quotation from before final quotations were added. It has no price breakdown, '
                'no plan benefits and is not linked to a payment.',
          ),
          const SizedBox(height: 8),
          InfoRow(icon: LucideIcons.banknote, label: 'Amount', value: q.legacyAmount),
          InfoRow(icon: LucideIcons.flag, label: 'Status', value: q.status),
        ],
      );
    }

    final quote = q.quote;
    final facts = <Widget>[
      if (quote.planName.isNotEmpty)
        PlanBadge(planId: quote.planId, planName: quote.planName)
      else
        const StatusBadge('No active plan', color: Colors.grey),
      if (quote.discountSen > 0)
        StatusBadge('Discount ${quote.discountPercent}%: ${formatRM(quote.discountSen)}', color: AppColors.success),
      if (quote.transportWaivedSen > 0)
        StatusBadge('Transport waived: ${formatRM(quote.transportWaivedSen)}', color: AppColors.success),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader) ...[header, const SizedBox(height: 14)],
        Wrap(spacing: 8, runSpacing: 8, children: facts),
        const SizedBox(height: 12),
        // Charges, plan benefits, total and the notes (shared widget, the
        // same the customer and technician see).
        QuoteBreakdown(quote: quote),
        if (quote.totalSen != q.totalSen)
          Text(
            'Amount saved on the quotation (this is what the customer pays): ${formatRM(q.totalSen)}',
            style: const TextStyle(color: AppColors.warning, fontSize: 12),
          ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text('Status: ', style: TextStyle(color: g.muted)),
            quoteStatusChip(q),
            if (q.paidAt != null) ...[
              const SizedBox(width: 10),
              Text('paid ${formatDateTime(q.paidAt!)}', style: TextStyle(color: g.muted, fontSize: 12)),
            ],
          ],
        ),
        if (q.reServiceUntil != null) ...[
          const SizedBox(height: 6),
          Text(
            'Free workmanship re-service until ${formatDate(q.reServiceUntil!)} (${quote.reServiceDays} days).',
            style: TextStyle(color: g.muted, fontSize: 13),
          ),
        ],
        if (q.note.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Technician note: ${q.note}', style: const TextStyle(fontSize: 13)),
        ],
      ],
    );
  }
}

// ---------------- payments of one job ----------------

/// Status of the payment, the payments made so far, and the
/// "Record payment received" button.
class QuotationPaymentPanel extends StatefulWidget {
  const QuotationPaymentPanel({super.key, required this.quotation, this.requestStatus});

  final Quotation quotation;

  /// The request's status when known. Payments can only be recorded for
  /// completed jobs (BillingService checks this again).
  final String? requestStatus;

  @override
  State<QuotationPaymentPanel> createState() => _QuotationPaymentPanelState();
}

class _QuotationPaymentPanelState extends State<QuotationPaymentPanel> {
  late final String _requestId = widget.quotation.requestId.isNotEmpty ? widget.quotation.requestId : widget.quotation.id;
  late final Stream<List<PaymentEntry>> _payments = paymentEntriesForRequest(_requestId);

  @override
  Widget build(BuildContext context) {
    final q = widget.quotation;
    final g = context.palette;
    final completed = widget.requestStatus == null || widget.requestStatus == RequestStatus.completed;
    // While an online payment is in progress cash cannot be recorded
    // (BillingService refuses it too), so the customer never pays twice.
    final onlineInProgress = q.isFinal && q.status == QuoteStatus.processing && !q.isPaid;
    final canRecord = q.isFinal && !q.isPaid && q.totalSen > 0 && completed && !onlineInProgress;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Payment', style: TextStyle(fontWeight: FontWeight.bold))),
            quoteStatusChip(q),
          ],
        ),
        const SizedBox(height: 8),
        if (onlineInProgress) ...[
          const NoticeBox(
            icon: LucideIcons.hourglass,
            color: AppColors.primary,
            text:
                'An online payment is in progress for this job, so a cash payment cannot be recorded now '
                '(the customer must not pay twice). If the customer does not finish it, it is cancelled '
                'automatically within 2 days. Then you can record the cash payment here.',
          ),
          const SizedBox(height: 8),
        ],
        StreamBuilder<List<PaymentEntry>>(
          stream: _payments,
          builder: (context, snap) {
            if (snap.hasError) return Text(friendlyError(snap.error!), style: const TextStyle(color: AppColors.danger));
            if (!snap.hasData) return const LinearProgressIndicator(minHeight: 2);
            final list = snap.data!;
            if (list.isEmpty) {
              return Text(
                q.totalSen <= 0 && q.isFinal ? 'Nothing to pay for this job.' : 'No payment yet.',
                style: TextStyle(color: g.muted),
              );
            }
            return Column(
              children: [for (final e in list) PaymentTile(payment: e.payment, duplicateOf: e.duplicateOf, dense: true)],
            );
          },
        ),
        if (canRecord) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: BusyButton(
              kind: BusyKind.filled,
              icon: LucideIcons.receipt,
              label: 'Record payment received',
              onPressed: () => recordServicePayment(context, q),
            ),
          ),
        ] else if (q.isFinal && !q.isPaid && q.totalSen > 0 && !completed) ...[
          const SizedBox(height: 8),
          Text('A payment can be recorded once the job is completed.', style: TextStyle(color: g.muted, fontSize: 12)),
        ],
      ],
    );
  }
}


/// Full quotation with payments, for the Quotations page.
Future<void> showQuotationDialog(BuildContext context, Quotation q) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    builder: (ctx) {
      final g = ctx.palette;
      return Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 30),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: AppCard(
            hoverEffect: false,
            radius: 24,
            padding: EdgeInsets.zero,
            color: g.surface,
            child: StreamBuilder<Quotation?>(
              // Live, so a payment recorded here shows straight away.
              stream: BillingService.watchQuotation(q.id),
              initialData: q,
              builder: (context, snap) {
                final current = snap.data ?? q;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Final quotation ${current.requestCode}',
                              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            icon: const Icon(LucideIcons.x),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: g.border),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            QuotationBreakdown(quotation: current),
                            if (current.isFinal) ...[
                              const SizedBox(height: 16),
                              QuotationPaymentPanel(quotation: current),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Divider(height: 1, color: g.border),
                    Padding(
                      padding: const EdgeInsets.all(14),
                      child: Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 10,
                        children: [
                          if (current.isFinal)
                            OutlinedButton.icon(
                              onPressed: () {
                                Navigator.pop(ctx);
                                showRequestDetails(context, current.requestId.isNotEmpty ? current.requestId : current.id);
                              },
                              icon: const Icon(LucideIcons.externalLink, size: 18),
                              label: const Text('Open request'),
                            ),
                          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );
}
