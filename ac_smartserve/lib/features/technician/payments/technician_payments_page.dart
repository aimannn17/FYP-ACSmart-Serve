import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/jobs/job_details_screen.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

// =====================================================
// PAYMENTS (technician) – read-only
// The payment status of every job I completed (its final quotation /
// service report). Updated live: when the customer pays on ToyyibPay
// and the server confirms it, the job turns "Paid" here by itself.
// A technician can never change a payment or an amount (security rules).
// Same "where technicianId == me" query as the other technician pages.
// =====================================================

/// Groups of payment statuses shown as filter chips.
enum TechPaymentFilter { all, awaiting, paid, refunded }

bool _awaiting(ServiceRequest r) =>
    r.paymentStatus == RequestPayment.pending ||
    r.paymentStatus == RequestPayment.processing ||
    r.paymentStatus == RequestPayment.failed;

bool techPaymentMatches(ServiceRequest r, TechPaymentFilter f) => switch (f) {
      TechPaymentFilter.all => true,
      TechPaymentFilter.awaiting => _awaiting(r),
      TechPaymentFilter.paid => r.paymentStatus == RequestPayment.paid,
      TechPaymentFilter.refunded => r.paymentStatus == RequestPayment.refunded,
    };

class TechnicianPaymentsPage extends StatefulWidget {
  const TechnicianPaymentsPage({super.key, this.jobs});

  /// For tests only; the app reads Firestore.
  final Stream<List<ServiceRequest>> Function()? jobs;

  @override
  State<TechnicianPaymentsPage> createState() => _TechnicianPaymentsPageState();
}

class _TechnicianPaymentsPageState extends State<TechnicianPaymentsPage> {
  TechPaymentFilter _filter = TechPaymentFilter.all;

  @override
  Widget build(BuildContext context) {
    return LiveBuilder<List<ServiceRequest>>(
      stream: widget.jobs ?? myJobs,
      builder: (context, all) {
        final g = context.palette;
        final jobs = all
            .where((r) => r.status == RequestStatus.completed && r.paymentStatus.isNotEmpty && r.paymentStatus != RequestPayment.none)
            .toList()
          ..sort((a, b) => (b.completedAt ?? DateTime(2000)).compareTo(a.completedAt ?? DateTime(2000)));
        int sum(Iterable<ServiceRequest> l) => l.fold(0, (s, r) => s + (r.quotationTotalSen ?? 0));
        final paid = jobs.where((r) => r.paymentStatus == RequestPayment.paid);
        final waiting = jobs.where(_awaiting);
        final shown = jobs.where((r) => techPaymentMatches(r, _filter)).toList();
        String label(TechPaymentFilter f) => switch (f) {
              TechPaymentFilter.all => tr('All ({n})', {'n': jobs.length}),
              TechPaymentFilter.awaiting => tr('Awaiting payment ({n})', {'n': waiting.length}),
              TechPaymentFilter.paid => tr('Paid ({n})', {'n': paid.length}),
              TechPaymentFilter.refunded =>
                tr('Refunded ({n})', {'n': jobs.where((r) => r.paymentStatus == RequestPayment.refunded).length}),
            };

        return PageBody(
          children: [
            PageHeader(
              title: tr('Payments'),
              subtitle: tr('Payment status of the jobs you completed. It updates by itself when the customer pays.'),
            ),
            Row(
              children: [
                Expanded(child: _Total(title: tr('Paid'), amount: formatRM(sum(paid)), color: AppColors.success, icon: LucideIcons.badgeCheck)),
                const SizedBox(width: 10),
                Expanded(
                  child: _Total(
                    title: tr('Awaiting payment'),
                    amount: formatRM(sum(waiting)),
                    color: AppColors.warning,
                    icon: LucideIcons.hourglass,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in TechPaymentFilter.values)
                  ChoiceChip(label: Text(label(f)), selected: _filter == f, onSelected: (_) => setState(() => _filter = f)),
              ],
            ),
            const SizedBox(height: 14),
            if (shown.isEmpty)
              EmptyState(
                icon: LucideIcons.banknote,
                title: jobs.isEmpty ? tr('No payments yet') : tr('Nothing in this filter'),
                message: jobs.isEmpty ? tr('When you complete a job with charges, its payment status shows here.') : '',
              )
            else
              for (final r in shown)
                JobCard(
                  request: r,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailsScreen(requestId: r.id))),
                  footer: Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            if (r.quotationTotalSen != null) formatRM(r.quotationTotalSen!),
                            if (r.paidAt != null && r.paymentStatus == RequestPayment.paid)
                              tr('Paid {date}', {'date': formatDateTime(r.paidAt!)})
                            else if (r.completedAt != null)
                              tr('Completed {date}', {'date': formatDateTime(r.completedAt!)}),
                          ].join(' • '),
                          style: TextStyle(color: g.muted, fontSize: 13),
                        ),
                      ),
                      PaymentStatusChip(r.paymentStatus),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.title, required this.amount, required this.color, required this.icon});

  final String title;
  final String amount;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.palette.muted, fontSize: 12.5)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(amount, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
