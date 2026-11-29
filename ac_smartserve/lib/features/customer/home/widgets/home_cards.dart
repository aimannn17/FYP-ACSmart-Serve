import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/services/widgets/request_progress.dart';

// Cards of the customer Home page (each reads data, none writes).

/// Square shortcut to another page.
class QuickActionTile extends StatelessWidget {
  const QuickActionTile({super.key, required this.icon, required this.label, required this.target, this.primary = false});

  final IconData icon;
  final String label;

  /// The page (CustomerMenu name) it opens.
  final String target;

  /// The main action gets the filled blue style.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
      color: primary ? p.accent : null,
      borderColor: primary ? p.accent : null,
      onTap: () => RoleShell.go(context, target),
      child: Column(
        children: [
          primary
              ? Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: Colors.white, size: 20),
                )
              : IconBox(icon),
          const SizedBox(height: 10),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: primary ? Colors.white : null),
          ),
        ],
      ),
    );
  }
}

/// The customer's AC Care plan at a glance, or an invitation to choose one.
class PlanSummaryCard extends StatelessWidget {
  const PlanSummaryCard({super.key, required this.settings, required this.sub});

  final CareSettings settings;
  final Subscription? sub;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final s = sub;
    final now = DateTime.now();
    final plan = s == null ? null : settings.plan(s.planId);
    final active = s != null && s.isActiveAt(now);

    if (active) {
      final left = plan == null ? 0 : s.coveredUnits.fold<int>(0, (sum, u) => sum + s.remainingFor(u.id, plan));
      // The earliest real due date; a unit that was never serviced has
      // no due date yet (its first free service can be booked any time).
      final dues = plan == null ? const <UnitMaintenanceDue>[] : MaintenanceService.unitDues(s, plan);
      DateTime? next;
      for (final d in dues) {
        if (!d.firstService && (next == null || d.dueDate.isBefore(next))) next = d.dueDate;
      }
      if (dues.isEmpty) next = s.nextService(plan);
      final firstOnly = next == null && dues.any((d) => d.firstService);
      final color = planColor(s.planId);

      return AppCard(
        onTap: () => RoleShell.go(context, CustomerMenu.subscription),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconBox(LucideIcons.crown, color: color),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr(s.planName), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                      Text(CareService.endsText(s, now), style: TextStyle(color: p.muted, fontSize: 13)),
                    ],
                  ),
                ),
                StatusBadge.status('Active'),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                if (plan != null && s.hasServerDates)
                  Expanded(child: _PlanFact(label: tr('Free services left'), value: '$left')),
                Expanded(
                  child: _PlanFact(
                    label: tr('Next maintenance'),
                    value: next != null ? formatDate(next) : (firstOnly ? tr('Any time') : '—'),
                  ),
                ),
                Expanded(child: _PlanFact(label: tr('AC units covered'), value: '${s.coveredUnits.length}')),
              ],
            ),
          ],
        ),
      );
    }

    final plans = settings.ordered;
    final from = plans.isEmpty ? null : plans.map((x) => x.priceSen).reduce((a, b) => a < b ? a : b);
    return AppCard(
      onTap: () => RoleShell.go(context, CustomerMenu.subscription),
      color: p.accentSoft,
      borderColor: p.accent.withValues(alpha: 0.25),
      child: Row(
        children: [
          IconBox(LucideIcons.crown, color: p.accent),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s == null ? tr('Get an AC Care plan') : tr('Your {plan} plan has ended', {'plan': tr(s.planName)}),
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                ),
                const SizedBox(height: 2),
                Text(
                  from == null
                      ? tr('Free general services, discounts and priority booking.')
                      : tr('From {price} a month per AC unit: free general services, discounts and priority booking.',
                          {'price': formatRMShort(from)}),
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          Icon(LucideIcons.chevronRight, color: p.muted, size: 18),
        ],
      ),
    );
  }
}

class _PlanFact extends StatelessWidget {
  const _PlanFact({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        Text(label, maxLines: 2, style: TextStyle(color: context.palette.muted, fontSize: 12)),
      ],
    );
  }
}

/// "Next AC service" card. Orange 7 days before and red when overdue.
/// A covered unit that was never serviced gets a friendly "book your
/// first included service" card instead (nothing is overdue yet).
class MaintenanceCard extends StatelessWidget {
  const MaintenanceCard(this.due, {super.key});
  final MaintenanceDue due;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final first = due.firstService;
    final days = due.daysLeft();
    final overdue = !first && days < 0;
    final soon = first || due.needsReminder();
    final color = overdue ? AppColors.danger : ((soon && !first) ? AppColors.warning : p.accent);

    final title = first
        ? tr('Book your first included service')
        : overdue
            ? tr('AC service overdue')
            : soon
                ? tr('AC service due soon')
                : tr('Next AC service');
    final when = first
        ? (due.unitName.isEmpty
            ? tr('Your AC Care plan includes a free general service.')
            : tr('Your AC Care plan includes a free general service for {unit}.', {'unit': due.unitName}))
        : overdue
            ? tr('Was due on {date} ({n} days ago).', {'date': formatDate(due.dueDate), 'n': -days})
            : days == 0
                ? tr('Due today.')
                : tr('Due on {date} (in {n} days).', {'date': formatDate(due.dueDate), 'n': days});
    final why = first
        ? tr('Book it any time while your plan is active.')
        : due.fromPlan
            ? tr('Based on your AC Care plan.')
            : tr('Recommended every 3 months. Your last service was on {date}.', {'date': formatDate(due.lastService!)});
    // Other covered units that also need a service now.
    final others = due.units.where((u) => u.unitId != due.unitId && u.needsReminder()).length;

    return AppCard(
      borderColor: color.withValues(alpha: 0.35),
      child: Row(
        children: [
          IconBox(overdue ? LucideIcons.triangleAlert : (first ? LucideIcons.gift : LucideIcons.calendarSync), color: color),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: color, fontSize: 15)),
                const SizedBox(height: 2),
                Text(when, style: const TextStyle(fontWeight: FontWeight.w500)),
                Text(why, style: TextStyle(color: p.muted, fontSize: 12)),
                if (others > 0)
                  Text(tr('{n} more AC unit(s) also need a service. See My Subscription.', {'n': others}),
                      style: TextStyle(color: p.muted, fontSize: 12)),
              ],
            ),
          ),
          if (soon) ...[
            const SizedBox(width: AppSpacing.sm),
            FilledButton(onPressed: () => RoleShell.go(context, CustomerMenu.book), child: Text(tr('Book'))),
          ],
        ],
      ),
    );
  }
}

/// The customer's current (active) request with its progress.
class ActiveRequestCard extends StatelessWidget {
  const ActiveRequestCard(this.r, {super.key});
  final ServiceRequest r;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      onTap: () => openRequestDetails(context, r.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              RequestCodeBadge(r),
              const SizedBox(width: AppSpacing.sm),
              StatusBadge.request(r),
              const Spacer(),
              Icon(LucideIcons.chevronRight, color: p.muted, size: 18),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(tr(r.issue), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: AppSpacing.lg),
          RequestProgress(r),
          const SizedBox(height: AppSpacing.md),
          if (r.isDelayed) ...[
            NoticeBox(
              icon: LucideIcons.clock,
              color: AppColors.warning,
              text: tr('Running late: {reason}. New arrival {date}.', {
                'reason': r.delayReason.isEmpty ? tr('no reason given') : tr(r.delayReason),
                'date': formatDateTime(r.delayedUntil!),
              }),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (r.status == RequestStatus.pending && r.lastRejectionReason.isNotEmpty) ...[
            NoticeBox(
              icon: LucideIcons.refreshCw,
              color: AppColors.warning,
              text: tr('Being reassigned: the previous technician could not take this job.'),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          InfoRow(
            icon: LucideIcons.hardHat,
            label: tr('Technician'),
            value: r.technicianName == null
                ? tr('Not assigned yet')
                : '${r.technicianName}${r.workStage.isNotEmpty && r.status == RequestStatus.assigned ? ' – ${tr(r.workStage)}' : ''}',
          ),
          ScheduleSummary(r),
        ],
      ),
    );
  }
}

/// One line of "Recent activity": a request and its status.
class ActivityRow extends StatelessWidget {
  const ActivityRow(this.r, {super.key});
  final ServiceRequest r;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final when = r.updatedAt ?? r.createdAt;
    return ListTile(
      onTap: () => openRequestDetails(context, r.id),
      leading: IconBox(RequestStatus.icon(r.status), color: RequestStatus.color(r.status), size: 38),
      title: Text(tr(r.issue), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(
        [r.code, if (when != null) timeAgo(when)].join(' • '),
        style: TextStyle(color: p.muted, fontSize: 12.5),
      ),
      trailing: StatusBadge.request(r, dense: true),
    );
  }
}

/// One notification line (tap opens its request and marks it read).
class NotificationRow extends StatelessWidget {
  const NotificationRow(this.n, {super.key});
  final AppNotification n;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ListTile(
      onTap: () {
        if (!n.read) NotificationService.markRead(n.id).catchError((_) {});
        if (n.requestId.isNotEmpty) openRequestDetails(context, n.requestId);
      },
      leading: IconBox(n.icon, color: n.color, size: 38),
      title: Text(
        n.shownTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: n.read ? FontWeight.w400 : FontWeight.w600),
      ),
      subtitle: Text(
        [if (n.body.isNotEmpty) n.body, if (n.createdAt != null) timeAgo(n.createdAt)].join(' • '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: p.muted, fontSize: 12.5),
      ),
      trailing: n.read ? null : Container(width: 8, height: 8, decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle)),
    );
  }
}
