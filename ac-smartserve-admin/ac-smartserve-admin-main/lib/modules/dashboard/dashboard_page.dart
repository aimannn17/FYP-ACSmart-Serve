import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/dashboard/dashboard_charts.dart';
import 'package:ac_smartserve/modules/dashboard/widgets/dashboard_panels.dart';
import 'package:ac_smartserve/modules/iot_monitoring/iot_widgets.dart';
import 'package:ac_smartserve/modules/service_requests/request_widgets.dart';
import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';

// =====================================================
// DASHBOARD
// Key numbers, revenue, request status, recent activity and the things
// that need the admin's attention. Every number is live from Firestore.
// =====================================================

/// The confirmed time (or the return visit of an On Hold job) has
/// passed, but the technician has not started yet. A reported delay
/// with a new arrival time moves the time forward.
bool isOverdueAppointment(ServiceRequest r, DateTime now) {
  DateTime? due;
  if (r.status == RequestStatus.onHold) {
    due = r.returnVisitAt;
  } else if (r.status == RequestStatus.pending || r.status == RequestStatus.assigned) {
    due = r.confirmedAt;
    final eta = r.isDelayed ? r.delayedUntil : null;
    if (eta != null && (due == null || eta.isAfter(due))) due = eta;
  }
  return due != null && due.isBefore(now);
}

/// Failed payments that still need the admin:
///   * jobs: unpaid jobs whose online payment failed (quotation Failed)
///   * plans: failed plan payments that were real (not a ToyyibPay
///     sandbox test) and were not followed by a paid plan payment of the
///     same customer later (a retry that worked solves it).
({List<Quotation> jobs, List<PaymentRecord> plans}) openFailedPayments(
  List<Quotation> quotes,
  List<PaymentRecord> payments,
) {
  final jobs = quotes.where((q) => q.isFinal && q.status == QuoteStatus.failed && q.totalSen > 0).toList();
  bool paidLater(PaymentRecord failed) {
    final failedAt = failed.createdAt ?? failed.when;
    return payments.any((p) {
      if (p.isService || !p.isPaid || failed.customerId.isEmpty || p.customerId != failed.customerId) return false;
      final paidAt = p.when;
      return failedAt == null || (paidAt != null && paidAt.isAfter(failedAt));
    });
  }

  final plans = payments.where((p) => !p.isService && p.status == PaymentState.failed && !p.sandbox && !paidLater(p)).toList();
  return (jobs: jobs, plans: plans);
}

/// A small list of requests (from a dashboard item). Tap one to open it.
Future<void> showRequestListDialog(BuildContext context, String title, List<ServiceRequest> list, {String empty = ''}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 560,
        height: 420,
        child: list.isEmpty
            ? AdminEmpty(empty.isEmpty ? 'Nothing here right now.' : empty)
            : ListView(children: [for (final r in list) RequestListTile(request: r)]),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );
}

/// One request in a dashboard list.
class RequestListTile extends StatelessWidget {
  const RequestListTile({super.key, required this.request, this.extra = ''});
  final ServiceRequest request;
  final String extra;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final p = context.palette;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      onTap: () => showRequestDetails(context, r.id),
      leading: IconBox(RequestStatus.icon(r.status), color: RequestStatus.color(r.status), size: 38),
      title: Row(
        children: [
          RequestCodeBadge(r),
          const SizedBox(width: 8),
          Flexible(
            child: Text(r.customerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          if (r.subscriberPlanName.isNotEmpty) ...[
            const SizedBox(width: 8),
            PlanBadge(planId: requestPlanId(r), planName: r.subscriberPlanName),
          ],
        ],
      ),
      subtitle: Text(
        [
          r.issue,
          if (extra.isNotEmpty) extra,
          if (r.technicianName != null) r.technicianName!,
          if (extra.isEmpty && (r.updatedAt ?? r.createdAt) != null) timeAgo(r.updatedAt ?? r.createdAt),
        ].join('  •  '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: p.muted, fontSize: 12.5),
      ),
      trailing: StatusBadge.request(r, dense: true),
    );
  }
}

class DashboardView extends StatefulWidget {
  const DashboardView({super.key});

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  late final Stream<List<ServiceRequest>> _requests = RequestService.all();
  late final Stream<List<TechnicianProfile>> _techs = TechnicianService.all();
  late final Stream<List<CustomerAccount>> _customers = AccountService.watchCustomers();
  late final Stream<List<PaymentEntry>> _payments = allPaymentEntries();
  late final Stream<List<Quotation>> _quotes = BillingService.allQuotations();
  late final Stream<List<Subscription>> _subs = CareService.all();
  late final Stream<CareSettings> _settings = CareService.watchSettings();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return StreamBuilder<List<ServiceRequest>>(
      stream: _requests,
      builder: (context, reqSnap) => StreamBuilder<List<TechnicianProfile>>(
        stream: _techs,
        builder: (context, techSnap) => StreamBuilder<List<CustomerAccount>>(
          stream: _customers,
          builder: (context, custSnap) => StreamBuilder<List<PaymentEntry>>(
            stream: _payments,
            builder: (context, paySnap) => StreamBuilder<List<Quotation>>(
              stream: _quotes,
              builder: (context, quoteSnap) {
                final error = reqSnap.error ?? techSnap.error;
                if (error != null) return ErrorState(error);
                final data = DashboardData(
                  requests: reqSnap.data,
                  technicians: techSnap.data,
                  customers: custSnap.data,
                  payments: paySnap.data,
                  quotations: quoteSnap.data,
                );

                return ListView(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
                  children: [
                    StreamBuilder<Map<String, dynamic>>(
                      stream: AccountService.watchUser(adminUid),
                      builder: (context, snap) => Text(
                        'Welcome back, ${asText(snap.data?['name'], 'Admin')}',
                        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: -0.4),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${formatDate(DateTime.now())} • Overview of service requests, customers, technicians and revenue.',
                      style: TextStyle(color: p.muted),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    KpiGrid(data),
                    const SizedBox(height: AppSpacing.xl),
                    TwoColumns(
                      flexLeft: 3,
                      left: RevenueOverviewCard(data),
                      right: RequestStatusCard(data),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    TwoColumns(
                      flexLeft: 3,
                      left: RecentActivityCard(data),
                      right: NeedsAttentionCard(data),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    TwoColumns(
                      flexLeft: 3,
                      left: const SectionCard(title: 'IoT Status', icon: LucideIcons.radioTower, child: IotStatusPreview()),
                      right: StreamBuilder<CareSettings>(
                        stream: _settings,
                        builder: (context, setSnap) => StreamBuilder<List<Subscription>>(
                          stream: _subs,
                          builder: (context, subSnap) => PlansOverviewCard(
                            settings: setSnap.data ?? CareSettings.defaults,
                            subscriptions: subSnap.data,
                            quotations: quoteSnap.data,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    const TwoColumns(flexLeft: 1, left: AirConditionersPieChartCard(), right: TechniciansPieChartCard()),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
