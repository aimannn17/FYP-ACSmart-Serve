import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';

// -----------------------------------------------------
// REQUEST CARD (used in My Requests, Dashboard, History)
// -----------------------------------------------------

class RequestCard extends StatelessWidget {
  const RequestCard({super.key, required this.request, this.trailing, this.footer});

  final ServiceRequest request;

  /// Optional extra widget on the right of the title (e.g. a button).
  final Widget? trailing;

  /// Optional row of buttons under the card content.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final r = request;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      onTap: () => openRequestDetails(context, r.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              RequestCodeBadge(r),
              const SizedBox(width: 8),
              StatusBadge.request(r),
              const Spacer(),
              trailing ?? Icon(LucideIcons.chevronRight, color: g.muted),
            ],
          ),
          const SizedBox(height: 10),
          Text(tr(r.issue), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          if (r.airConditionerName.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(tr('AC: {name}', {'name': r.airConditionerName}), style: TextStyle(color: g.muted, fontSize: 13)),
            ),
          if (r.subscriberPlanName.isNotEmpty || r.hasQuotation || r.isReService)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  PlanBadge(planId: r.subscriberPlanId, planName: r.subscriberPlanName),
                  if (r.isReService)
                    StatusBadge(tr('Re-service'), color: AppColors.statusApproved, icon: LucideIcons.rotateCcw),
                  if (r.hasQuotation) PaymentStatusChip(r.paymentStatus),
                ],
              ),
            ),
          const SizedBox(height: 8),
          _line(context, LucideIcons.calendarClock, tr('Preferred'), tr(r.preferredLabel)),
          _line(
            context,
            r.isConfirmed ? LucideIcons.calendarCheck : LucideIcons.calendarX,
            tr('Confirmed'),
            tr(r.confirmedLabel),
            color: r.isConfirmed ? AppColors.success : AppColors.warning,
          ),
          if (r.technicianName != null) _line(context, LucideIcons.hardHat, tr('Technician'), r.technicianName!),
          if (r.isDelayed)
            _line(context, LucideIcons.clock, tr('Delayed'), tr('New ETA {date}', {'date': formatDateTime(r.delayedUntil!)}), color: AppColors.warning),
          if (r.isOnHold)
            _line(
              context,
              LucideIcons.calendarSync,
              tr('Return visit'),
              r.returnVisitAt != null
                  ? formatDateTime(r.returnVisitAt!)
                  : r.expectedReturnAt != null
                      ? tr('{date} (not confirmed yet)', {'date': formatDate(r.expectedReturnAt!)})
                      : tr('Not set yet'),
              color: r.returnVisitAt != null ? AppColors.success : AppColors.statusOnHold,
            ),
          if (r.hasQuotation && r.quotationTotalSen != null)
            _line(
              context,
              LucideIcons.banknote,
              tr('Total'),
              formatRM(r.quotationTotalSen!),
              color: r.needsPayment ? AppColors.warning : null,
            ),
          if (r.status == RequestStatus.cancelled && r.cancelReason.isNotEmpty)
            _line(context, LucideIcons.info, tr('Reason'), tr(r.cancelReason), color: g.muted),
          if (footer != null) ...[const SizedBox(height: 10), footer!],
        ],
      ),
    );
  }

  Widget _line(BuildContext context, IconData icon, String label, String value, {Color? color}) {
    final g = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color ?? g.accent),
          const SizedBox(width: 6),
          SizedBox(width: 82, child: Text(label, style: TextStyle(color: g.muted, fontSize: 13))),
          Expanded(
            child: Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color)),
          ),
        ],
      ),
    );
  }
}
