import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/dashboard/dashboard_page.dart';
import 'package:ac_smartserve/modules/payments/payment_report.dart';
import 'package:ac_smartserve/modules/payments/widgets/revenue_bars.dart';
import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';

/// The live data the dashboard panels share (null = still loading).
class DashboardData {
  DashboardData({this.requests, this.technicians, this.customers, this.payments, this.quotations});

  final List<ServiceRequest>? requests;
  final List<TechnicianProfile>? technicians;
  final List<CustomerAccount>? customers;
  final List<PaymentEntry>? payments;
  final List<Quotation>? quotations;

  List<ServiceRequest> get allRequests => requests ?? const [];
  int count(String status) => allRequests.where((r) => r.status == status).length;
  List<PaymentRecord> get paymentRecords => [for (final e in payments ?? const <PaymentEntry>[]) e.payment];
  List<Quotation> get finalQuotations => (quotations ?? const <Quotation>[]).where((q) => q.isFinal).toList();
}

/// Two panels side by side on wide screens, stacked on narrow ones.
class TwoColumns extends StatelessWidget {
  const TwoColumns({super.key, required this.left, required this.right, this.flexLeft = 1});

  final Widget left;
  final Widget right;
  final int flexLeft;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 900) return Column(children: [left, const SizedBox(height: AppSpacing.xl), right]);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: flexLeft, child: left),
          const SizedBox(width: AppSpacing.xl),
          Expanded(flex: 2, child: right),
        ],
      );
    });
  }
}

// ---------------------------------------------------------------------
// Key numbers
// ---------------------------------------------------------------------

class KpiGrid extends StatelessWidget {
  const KpiGrid(this.d, {super.key});
  final DashboardData d;

  @override
  Widget build(BuildContext context) {
    String n(Object? ready, int value) => ready == null ? '…' : '$value';
    final now = DateTime.now();
    final techs = d.technicians ?? const <TechnicianProfile>[];
    final awaiting = techs.where((t) => t.isPending).length;
    final needsTech = d.allRequests.where((r) => r.status == RequestStatus.pending && r.technicianId == null).length;
    final onHold = d.count(RequestStatus.onHold);
    final revenue = d.paymentRecords.where((p) => p.countsAsRevenue);
    final thisMonth = revenue.where((p) {
      final w = p.paidAt ?? p.createdAt;
      return w != null && w.year == now.year && w.month == now.month;
    }).fold<int>(0, (s, p) => s + p.amountSen);
    final allTime = revenue.fold<int>(0, (s, p) => s + p.amountSen);

    return TileGrid(
      minTileWidth: 230,
      maxColumns: 4,
      children: [
        StatCard(
          title: 'Total Bookings',
          value: n(d.requests, d.allRequests.length),
          icon: LucideIcons.clipboardList,
          onTap: () => AdminNav.go(context, 'Service Requests'),
        ),
        StatCard(
          title: 'Pending Requests',
          value: n(d.requests, d.count(RequestStatus.pending)),
          icon: LucideIcons.hourglass,
          color: AppColors.statusPending,
          caption: needsTech == 0 ? 'waiting for the admin' : '$needsTech need a technician',
          onTap: () => AdminNav.go(context, 'Service Requests'),
        ),
        StatCard(
          title: 'Approved & Assigned',
          value: n(d.requests, d.count(RequestStatus.assigned)),
          icon: LucideIcons.badgeCheck,
          color: AppColors.statusAssigned,
          caption: 'technician assigned',
          onTap: () => AdminNav.go(context, 'Service Requests'),
        ),
        StatCard(
          title: 'In Progress',
          value: n(d.requests, d.count(RequestStatus.inProgress)),
          icon: LucideIcons.wrench,
          color: AppColors.statusInProgress,
          caption: onHold == 0 ? 'being worked on' : '+ $onHold on hold',
        ),
        StatCard(
          title: 'Completed Services',
          value: n(d.requests, d.count(RequestStatus.completed)),
          icon: LucideIcons.circleCheckBig,
          color: AppColors.statusCompleted,
          onTap: () => AdminNav.go(context, 'Service Reports'),
        ),
        StatCard(
          title: 'Total Customers',
          value: n(d.customers, d.customers?.length ?? 0),
          icon: LucideIcons.users,
          color: AppColors.statusApproved,
          onTap: () => AdminNav.go(context, 'Customers'),
        ),
        StatCard(
          title: 'Total Technicians',
          value: n(d.technicians, techs.where((t) => t.isApproved).length),
          icon: LucideIcons.hardHat,
          color: AppColors.navy,
          caption: awaiting == 0 ? 'approved' : '$awaiting awaiting approval',
          onTap: () => AdminNav.go(context, 'Technicians'),
        ),
        StatCard(
          title: 'Revenue This Month',
          value: d.payments == null ? '…' : formatRM(thisMonth),
          icon: LucideIcons.banknote,
          color: AppColors.success,
          caption: d.payments == null ? '' : '${formatRM(allTime)} all time',
          onTap: () => AdminNav.go(context, 'Payments'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Revenue + request status
// ---------------------------------------------------------------------

class RevenueOverviewCard extends StatelessWidget {
  const RevenueOverviewCard(this.d, {super.key});
  final DashboardData d;

  @override
  Widget build(BuildContext context) {
    final months = monthlyRevenue(d.paymentRecords);
    final total = months.fold<int>(0, (s, m) => s + m.totalSen);
    return SectionCard(
      title: 'Revenue Overview',
      icon: LucideIcons.chartColumn,
      subtitle: 'Paid payments, last 6 months',
      trailing: Text(d.payments == null ? '' : formatRM(total), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
      child: d.payments == null ? const LoadingView() : RevenueBars(months: months),
    );
  }
}

class RequestStatusCard extends StatelessWidget {
  const RequestStatusCard(this.d, {super.key});
  final DashboardData d;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final total = d.allRequests.length;
    return SectionCard(
      title: 'Requests by Status',
      icon: LucideIcons.chartPie,
      subtitle: '$total requests in total',
      child: d.requests == null
          ? const LoadingView()
          : Column(
              children: [
                for (final s in RequestStatus.all)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            StatusDot(label: s, color: RequestStatus.color(s)),
                            const Spacer(),
                            Text('${d.count(s)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: total == 0 ? 0 : d.count(s) / total,
                            minHeight: 6,
                            color: RequestStatus.color(s),
                            backgroundColor: p.surfaceAlt,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------
// Recent activity + needs attention
// ---------------------------------------------------------------------

class RecentActivityCard extends StatelessWidget {
  const RecentActivityCard(this.d, {super.key});
  final DashboardData d;

  @override
  Widget build(BuildContext context) {
    final old = DateTime(2000);
    final recent = [...d.allRequests]..sort((a, b) => (b.updatedAt ?? b.createdAt ?? old).compareTo(a.updatedAt ?? a.createdAt ?? old));
    return SectionCard(
      title: 'Recent Service Activity',
      icon: LucideIcons.history,
      trailing: TextButton(onPressed: () => AdminNav.go(context, 'Service Requests'), child: const Text('See all')),
      child: d.requests == null
          ? const LoadingView()
          : recent.isEmpty
              ? const AdminEmpty('No service requests yet.')
              : Column(children: [for (final r in recent.take(6)) RequestListTile(request: r)]),
    );
  }
}

class NeedsAttentionCard extends StatelessWidget {
  const NeedsAttentionCard(this.d, {super.key});
  final DashboardData d;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final requests = d.allRequests;
    final needsTech = requests.where((r) => r.status == RequestStatus.pending && r.technicianId == null).toList();
    final overdue = requests.where((r) => isOverdueAppointment(r, now)).toList()
      ..sort((a, b) => (a.confirmedAt ?? now).compareTo(b.confirmedAt ?? now));
    final needReturn = requests.where((r) => r.isOnHold && !r.isRescheduled).toList();
    final parts = requests.where((r) => r.waitingForParts).toList();
    final approvals = (d.technicians ?? const <TechnicianProfile>[]).where((t) => t.isPending).length;
    final quotes = d.finalQuotations;
    final toCollect = quotes.where((q) => q.needsPayment).toList();
    final failed = openFailedPayments(quotes, d.paymentRecords);
    final duplicates = (d.payments ?? const <PaymentEntry>[]).where((e) => e.duplicateOf.isNotEmpty).length;

    final items = [
      _AttentionItem(
        icon: LucideIcons.userPlus,
        label: 'Requests without a technician',
        count: needsTech.length,
        color: AppColors.statusPending,
        onTap: () => showRequestListDialog(context, 'Requests without a technician', needsTech),
      ),
      _AttentionItem(
        icon: LucideIcons.alarmClock,
        label: 'Overdue appointments',
        count: overdue.length,
        color: AppColors.danger,
        onTap: () => showRequestListDialog(context, 'Overdue appointments', overdue, empty: 'No overdue appointments.'),
      ),
      _AttentionItem(
        icon: LucideIcons.calendarSync,
        label: 'On hold – return visit needed',
        count: needReturn.length,
        color: AppColors.statusOnHold,
        onTap: () => showRequestListDialog(context, 'On hold – return visit needed', needReturn),
      ),
      _AttentionItem(
        icon: LucideIcons.package,
        label: 'Waiting for spare parts',
        count: parts.length,
        color: AppColors.statusOnHold,
        onTap: () => showRequestListDialog(context, 'Waiting for spare parts', parts),
      ),
      _AttentionItem(
        icon: LucideIcons.userCheck,
        label: 'Technician applications',
        count: approvals,
        color: AppColors.warning,
        onTap: () => AdminNav.go(context, 'Technicians'),
      ),
      _AttentionItem(
        icon: LucideIcons.banknote,
        label: 'Service payments to collect',
        count: toCollect.length,
        caption: toCollect.isEmpty ? '' : formatRM(toCollect.fold<int>(0, (s, q) => s + q.totalSen)),
        color: AppColors.warning,
        onTap: () => AdminNav.go(context, 'Quotations'),
      ),
      _AttentionItem(
        icon: LucideIcons.circleAlert,
        label: 'Failed payments (unpaid)',
        count: failed.jobs.length + failed.plans.length,
        color: AppColors.danger,
        onTap: () => AdminNav.go(context, 'Payments'),
      ),
      _AttentionItem(
        icon: LucideIcons.copy,
        label: 'Duplicate payments – refund needed',
        count: duplicates,
        color: AppColors.danger,
        onTap: () => AdminNav.go(context, 'Payments'),
      ),
    ];
    final open = items.where((i) => i.count > 0).length;

    return SectionCard(
      title: 'Needs Attention',
      icon: LucideIcons.triangleAlert,
      subtitle: open == 0 ? 'Everything is up to date' : '$open item${open == 1 ? '' : 's'} to check',
      child: d.requests == null ? const LoadingView() : Column(children: items),
    );
  }
}

class _AttentionItem extends StatelessWidget {
  const _AttentionItem({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
    required this.onTap,
    this.caption = '',
  });

  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final VoidCallback onTap;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final active = count > 0;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.button),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            IconBox(icon, color: active ? color : p.muted, size: 34),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontWeight: FontWeight.w500, color: active ? null : p.muted)),
                  if (caption.isNotEmpty) Text(caption, style: TextStyle(color: p.muted, fontSize: 12)),
                ],
              ),
            ),
            Container(
              constraints: const BoxConstraints(minWidth: 30),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: active ? color.withValues(alpha: 0.12) : p.surfaceAlt,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
              child: Text(
                '$count',
                textAlign: TextAlign.center,
                style: TextStyle(color: active ? color : p.muted, fontWeight: FontWeight.w600, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// AC Care plans
// ---------------------------------------------------------------------

class PlansOverviewCard extends StatelessWidget {
  const PlansOverviewCard({super.key, required this.settings, required this.subscriptions, required this.quotations});

  final CareSettings settings;
  final List<Subscription>? subscriptions;
  final List<Quotation>? quotations;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final now = DateTime.now();
    final active = (subscriptions ?? const <Subscription>[]).where((s) => s.isActiveAt(now)).toList();
    final quotes = (quotations ?? const <Quotation>[]).where((q) => q.isFinal).toList();
    final discounts = quotes.fold<int>(0, (a, q) => a + q.quote.discountSen);
    final freeUsed = quotes.where((q) => q.quote.freeService).length;

    return SectionCard(
      title: 'AC Care Plans',
      icon: LucideIcons.crown,
      trailing: TextButton(onPressed: () => AdminNav.go(context, 'Subscriptions'), child: const Text('Manage')),
      child: subscriptions == null
          ? const LoadingView()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${active.length}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.5)),
                Text('active subscribers', style: TextStyle(color: p.muted)),
                const SizedBox(height: AppSpacing.lg),
                for (final plan in settings.ordered)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        StatusDot(label: tierLabel(plan.id), color: planColor(plan.id)),
                        const Spacer(),
                        Text('${active.where((s) => s.planId == plan.id).length}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                Divider(height: 24, color: p.border),
                InfoRow(icon: LucideIcons.percent, label: 'Discounts given', value: formatRM(discounts)),
                InfoRow(icon: LucideIcons.gift, label: 'Free services used', value: '$freeUsed'),
              ],
            ),
    );
  }
}
