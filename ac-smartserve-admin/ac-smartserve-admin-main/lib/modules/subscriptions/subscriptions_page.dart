import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:ac_smartserve/shared/admin_widgets.dart';

// =====================================================
// SUBSCRIPTIONS PAGE (AC Care plans)
// subscriptions/{customer uid} together with the plan settings.
//
// A plan month is switched on ONLY after a payment:
//   * online: the payment server (Cloud Function) after ToyyibPay
//   * cash / bank transfer: "Record plan payment" here, which calls
//     CareService.activateManually (saves a Paid payment + the month)
// There is no button that just sets a plan to Active.
// =====================================================

class SubscriptionsView extends StatefulWidget {
  const SubscriptionsView({super.key});

  @override
  State<SubscriptionsView> createState() => _SubscriptionsViewState();
}

/// One customer account (users where role == 'customer').
typedef CustomerInfo = ({String id, String name, String email});

class _SubscriptionsViewState extends State<SubscriptionsView> {
  static const String _allStatuses = 'All';
  static const List<String> _statuses = [
    SubscriptionStatus.active,
    SubscriptionStatus.expired,
    SubscriptionStatus.cancelled,
    _allStatuses,
  ];
  static const String _allTiers = 'All plans';

  String _status = SubscriptionStatus.active;
  String _tier = _allTiers;
  String _query = '';

  // Created once, so typing in the search box does not re-subscribe.
  late final Stream<List<Subscription>> _subs = CareService.all();
  late final Stream<CareSettings> _settings = CareService.watchSettings();
  late final Stream<List<CustomerInfo>> _customers = FirebaseFirestore.instance
      .collection('users')
      .where('role', isEqualTo: 'customer')
      .snapshots()
      .map(
        (s) =>
            s.docs
                .map((d) => (id: d.id, name: asText(d.data()['name'], 'Customer'), email: asText(d.data()['email'])))
                .toList()
              ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      );

  static int _statusOrder(String s) => _statuses.indexOf(s);

  Future<void> _startPlan(List<CustomerInfo> withoutPlan, CareSettings settings) async {
    final customer = await showDialog<CustomerInfo>(
      context: context,
      builder: (_) => _PickCustomerDialog(customers: withoutPlan),
    );
    if (customer == null || !mounted) return;
    await showPlanPaymentDialog(
      context,
      customerId: customer.id,
      customerName: customer.name,
      existing: null,
      settings: settings,
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<CareSettings>(
      stream: _settings,
      builder: (context, settingsSnap) => StreamBuilder<List<CustomerInfo>>(
        stream: _customers,
        builder: (context, customerSnap) => StreamBuilder<List<Subscription>>(
          stream: _subs,
          builder: (context, snap) => _page(context, settingsSnap, customerSnap, snap),
        ),
      ),
    );
  }

  Widget _page(
    BuildContext context,
    AsyncSnapshot<CareSettings> settingsSnap,
    AsyncSnapshot<List<CustomerInfo>> customerSnap,
    AsyncSnapshot<List<Subscription>> snap,
  ) {
    final g = context.palette;
    final settings = settingsSnap.data;
    final customers = customerSnap.data ?? const <CustomerInfo>[];
    final names = {for (final c in customers) c.id: c.name};
    final now = DateTime.now();
    final all = [...(snap.data ?? const <Subscription>[])]
      ..sort((a, b) {
        final c = _statusOrder(a.shownStatus(now)).compareTo(_statusOrder(b.shownStatus(now)));
        if (c != 0) return c;
        return (names[a.uid] ?? a.customerName).toLowerCase().compareTo((names[b.uid] ?? b.customerName).toLowerCase());
      });
    final withSub = {for (final s in all) s.uid};
    final withoutPlan = customers.where((c) => !withSub.contains(c.id)).toList();

    bool statusOk(Subscription s, String f) => f == _allStatuses || s.shownStatus(now) == f;
    bool tierOk(Subscription s, String t) => t == _allTiers || s.planId == t;
    bool searchOk(Subscription s) {
      final q = _query.trim().toLowerCase();
      if (q.isEmpty) return true;
      return (names[s.uid] ?? s.customerName).toLowerCase().contains(q) || s.planName.toLowerCase().contains(q);
    }

    final shown = all.where((s) => statusOk(s, _status) && tierOk(s, _tier) && searchOk(s)).toList();
    final oldFormat = all.where((s) => !s.hasServerDates && s.status != SubscriptionStatus.cancelled).length;

    Widget list;
    if (snap.hasError) {
      list = ErrorState(snap.error);
    } else if (!snap.hasData || settings == null) {
      list = const LoadingView();
    } else if (all.isEmpty) {
      list = const AdminEmpty(
        'No subscriptions yet. A plan starts when a customer pays online, or when you record a cash / '
        'bank transfer payment with "Start a plan".',
        icon: LucideIcons.crown,
      );
    } else if (shown.isEmpty) {
      list = const AdminEmpty('No subscriptions match your search / filter.', icon: LucideIcons.searchX);
    } else {
      list = ListView.builder(
        itemCount: shown.length,
        itemBuilder: (context, i) => _SubscriptionCard(
          sub: shown[i],
          settings: settings,
          customerName: names[shown[i].uid] ?? shown[i].customerName,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminPageTitle(
          'Subscription Management',
          subtitle: 'AC Care plans. A plan month only starts after a real payment (online, or recorded by you).',
          trailing: BusyButton(
            kind: BusyKind.filled,
            icon: LucideIcons.plus,
            label: 'Start a plan',
            onPressed: settings == null || !customerSnap.hasData ? null : () => _startPlan(withoutPlan, settings),
          ),
        ),
        TextField(
          decoration: const InputDecoration(
            isDense: true,
            prefixIcon: Icon(LucideIcons.search),
            hintText: 'Search by customer or plan',
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: 12),
        CountChips(
          options: _statuses,
          selected: _status,
          onSelected: (v) => setState(() => _status = v),
          countOf: (f) => all.where((s) => statusOk(s, f) && tierOk(s, _tier)).length,
        ),
        const SizedBox(height: 8),
        CountChips(
          options: const [_allTiers, PlanIds.premium, PlanIds.standard, PlanIds.basic],
          selected: _tier,
          onSelected: (v) => setState(() => _tier = v),
          labelOf: (t) => t == _allTiers ? _allTiers : (settings?.plan(t)?.name ?? tierLabel(t)),
          countOf: (t) => all.where((s) => statusOk(s, _status) && tierOk(s, t)).length,
        ),
        if (oldFormat > 0) ...[
          const SizedBox(height: 10),
          NoticeBox(
            icon: LucideIcons.clockArrowUp,
            color: AppColors.warning,
            text:
                '$oldFormat old subscription${oldFormat == 1 ? ' has' : 's have'} no real expiry date yet, so plan '
                'benefits cannot be checked. Go to Settings → Data Tools → "Update old subscriptions".',
          ),
        ],
        const SizedBox(height: 12),
        Expanded(
          child: SectionCard(
            title: 'Customer Subscriptions',
            expandChild: true,
            trailing: settings == null
                ? null
                : Text(
                    settings.ordered.map((p) => '${p.name} ${p.priceText}').join('  •  '),
                    style: TextStyle(color: g.muted, fontSize: 12),
                  ),
            child: list,
          ),
        ),
      ],
    );
  }
}

// =====================================================
// ONE SUBSCRIPTION
// =====================================================

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({required this.sub, required this.settings, required this.customerName});

  final Subscription sub;
  final CareSettings settings;
  final String customerName;

  Future<void> _cancel(BuildContext context) async {
    final reason = await askRequiredReason(
      context,
      title: 'Cancel $customerName\'s plan now?',
      intro:
          'The ${sub.planName} plan ends straight away and its benefits (free services, discount, priority) stop now. '
          'The app does not refund money. The customer will see the reason.',
      confirmText: 'Cancel plan now',
      requiredMessage: 'Please type a reason. The customer will see it.',
    );
    if (reason == null || !context.mounted) return;
    await asAdmin(
      context,
      (admin) => CareService.cancelNow(admin, sub, reason),
      success: '$customerName\'s plan was cancelled. The customer was notified.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final now = DateTime.now();
    final status = sub.shownStatus(now);
    final plan = settings.plan(sub.planId);
    final price = sub.monthlySen > 0 ? formatRM(sub.monthlySen) : (sub.priceText.isEmpty ? '—' : sub.priceText);
    final next = sub.nextService(plan);
    // The year free services are counted in now: it moves on at the
    // anniversary, even inside a paid month.
    final yearStart = sub.currentYearStart(now);
    final yearEnd = sub.currentYearEnd(now);
    final cancelReason = asText(sub.raw['cancelReason']);
    final cancelledAt = asDateTime(sub.raw['cancelledAt']);

    return AppCard(
      radius: 14,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: planColor(sub.planId).withValues(alpha: 0.15),
                child: Icon(planIcon(sub.planId), color: planColor(sub.planId)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(customerName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        PlanBadge(planId: sub.planId, planName: sub.planName),
                        StatusBadge(status, color: subscriptionColor(status)),
                        if (sub.sandbox) testPaymentChip,
                        if (!sub.hasServerDates && sub.status != SubscriptionStatus.cancelled)
                          const StatusBadge('Old format – needs update', color: AppColors.warning, icon: LucideIcons.clockArrowUp),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(price, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  Text('per month', style: TextStyle(color: g.muted, fontSize: 12)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            children: [
              FactChip(
                icon: LucideIcons.circlePlay,
                label: 'Started',
                value: sub.startedAt == null ? '' : formatDate(sub.startedAt!),
              ),
              FactChip(
                icon: LucideIcons.calendarRange,
                label: 'Paid period',
                value: [
                  if (sub.periodStart != null) formatDate(sub.periodStart!),
                  if (sub.expiresAt != null) formatDate(sub.expiresAt!),
                ].join(' – '),
              ),
              FactChip(
                icon: LucideIcons.calendar,
                label: status == SubscriptionStatus.active ? 'Renewal date' : 'Ended',
                value: sub.expiresAt == null ? '' : '${formatDate(sub.expiresAt!)} (${CareService.endsText(sub, now)})',
                color: status == SubscriptionStatus.active ? null : AppColors.warning,
              ),
              FactChip(
                icon: LucideIcons.bellRing,
                label: 'Renewal reminders',
                value: sub.autoRenew ? 'On' : 'Off (ends with the paid month)',
              ),
              if (sub.paidVia.isNotEmpty) FactChip(icon: LucideIcons.banknote, label: 'Paid via', value: sub.paidVia),
              if (yearStart != null && yearEnd != null)
                FactChip(
                  icon: LucideIcons.calendar,
                  label: 'Subscription year',
                  value: '${formatDate(yearStart)} – ${formatDate(yearEnd)}',
                ),
              FactChip(
                icon: LucideIcons.wrench,
                label: 'Next maintenance',
                value: next == null ? '' : formatDate(next),
              ),
            ],
          ),
          if (status == SubscriptionStatus.cancelled && (cancelReason.isNotEmpty || cancelledAt != null)) ...[
            const SizedBox(height: 8),
            Text(
              'Cancelled${cancelledAt == null ? '' : ' on ${formatDateTime(cancelledAt)}'}'
              '${cancelReason.isEmpty ? '' : ' – $cancelReason'}',
              style: const TextStyle(color: AppColors.danger, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Covered AC units (${sub.coveredUnits.length})',
            style: TextStyle(color: g.muted, fontWeight: FontWeight.bold, fontSize: 12),
          ),
          const SizedBox(height: 4),
          if (sub.coveredUnits.isEmpty)
            const Text(
              'No AC units are covered yet, so no free services can be used. Use "Change covered units".',
              style: TextStyle(color: AppColors.warning, fontSize: 13),
            )
          else
            for (final u in sub.coveredUnits) _CoveredUnitRow(sub: sub, unit: u, plan: plan),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 8,
            children: [
              BusyButton(
                kind: BusyKind.filled,
                icon: LucideIcons.receipt,
                label: 'Record plan payment',
                onPressed: () => showPlanPaymentDialog(
                  context,
                  customerId: sub.uid,
                  customerName: customerName,
                  existing: sub,
                  settings: settings,
                ),
              ),
              BusyButton(
                icon: LucideIcons.snowflake,
                label: 'Change covered units',
                onPressed: () => showCoveredUnitsDialog(context, sub: sub, customerName: customerName, settings: settings),
              ),
              if (status == SubscriptionStatus.active)
                BusyButton(
                  icon: LucideIcons.circleX,
                  label: 'Cancel now',
                  color: AppColors.danger,
                  onPressed: () => _cancel(context),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CoveredUnitRow extends StatelessWidget {
  const _CoveredUnitRow({required this.sub, required this.unit, required this.plan});

  final Subscription sub;
  final CoveredUnit unit;
  final CarePlan? plan;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final p = plan;
    final used = sub.usedFor(unit.id);
    final next = p == null ? null : sub.nextServiceFor(unit.id, p);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(LucideIcons.snowflake, size: 16, color: g.accent),
          const SizedBox(width: 6),
          Expanded(flex: 3, child: Text(unit.name, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(
            flex: 4,
            child: Text(
              p == null
                  ? 'Free services: $used used'
                  : 'Free services this year: $used of ${p.freeServicesPerYear} used, '
                        '${sub.remainingFor(unit.id, p)} left',
              style: TextStyle(color: g.muted, fontSize: 13),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              next == null ? '' : 'Next service: ${formatDate(next)}',
              textAlign: TextAlign.right,
              style: TextStyle(color: g.muted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================
// PICK A CUSTOMER (for "Start a plan")
// =====================================================

class _PickCustomerDialog extends StatefulWidget {
  const _PickCustomerDialog({required this.customers});
  final List<CustomerInfo> customers;

  @override
  State<_PickCustomerDialog> createState() => _PickCustomerDialogState();
}

class _PickCustomerDialogState extends State<_PickCustomerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final q = _query.trim().toLowerCase();
    final list = widget.customers
        .where((c) => q.isEmpty || c.name.toLowerCase().contains(q) || c.email.toLowerCase().contains(q))
        .toList();
    return AlertDialog(
      title: const Text('Start a plan for a customer'),
      content: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Customers who have never had a plan. (Customers with a plan are renewed from their row.)',
              style: TextStyle(color: g.muted, fontSize: 13),
            ),
            const SizedBox(height: 10),
            TextField(
              autofocus: true,
              decoration: const InputDecoration(isDense: true, prefixIcon: Icon(LucideIcons.search), hintText: 'Name or email'),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: widget.customers.isEmpty
                  ? const AdminEmpty('Every customer already has a subscription.', icon: LucideIcons.users)
                  : list.isEmpty
                  ? const AdminEmpty('No customer matches your search.', icon: LucideIcons.searchX)
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, i) => ListTile(
                        dense: true,
                        leading: const CircleAvatar(child: Icon(LucideIcons.user)),
                        title: Text(list[i].name),
                        subtitle: list[i].email.isEmpty ? null : Text(list[i].email),
                        onTap: () => Navigator.pop(context, list[i]),
                      ),
                    ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
    );
  }
}

// =====================================================
// AC UNIT CHECKLIST (the customer's own AC units)
// =====================================================

/// The customer's AC units, plus units the plan already covers that are
/// no longer in their list (so they can be removed).
List<CoveredUnit> _unitChoices(List<AcUnit> owned, Subscription? existing) {
  final out = [for (final u in owned) CoveredUnit(id: u.id, name: u.name)];
  for (final c in existing?.coveredUnits ?? const <CoveredUnit>[]) {
    if (!out.any((u) => u.id == c.id)) out.add(c);
  }
  return out;
}

class _UnitChecklist extends StatelessWidget {
  const _UnitChecklist({
    required this.owned,
    required this.choices,
    required this.selected,
    required this.maxUnits,
    required this.enabled,
    required this.onChanged,
    this.showOnlySelected = false,
  });

  final List<AcUnit> owned;
  final List<CoveredUnit> choices;
  final Set<String> selected;
  final int maxUnits;
  final bool enabled;
  final void Function(String id, bool on) onChanged;

  /// true = list only the selected units (a locked renewal).
  final bool showOnlySelected;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    if (choices.isEmpty) {
      return const NoticeBox(
        icon: LucideIcons.snowflake,
        color: AppColors.warning,
        text:
            'This customer has not added any AC units in the app yet. A plan must cover at least one AC unit, '
            'so ask the customer to add their AC units first (My AC Units).',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final u in choices.where((c) => !showOnlySelected || selected.contains(c.id)))
          Builder(
            builder: (context) {
              final unit = owned.where((o) => o.id == u.id).firstOrNull;
              final on = selected.contains(u.id);
              final full = !on && selected.length >= maxUnits;
              return CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: on,
                onChanged: !enabled || full ? null : (v) => onChanged(u.id, v == true),
                title: Text(u.name),
                subtitle: Text(
                  unit == null
                      ? 'No longer in the customer\'s AC list'
                      : [unit.location, unit.brand].where((t) => t.isNotEmpty).join('  •  '),
                  style: TextStyle(color: unit == null ? AppColors.warning : g.muted, fontSize: 12),
                ),
              );
            },
          ),
        Text('A plan can cover up to $maxUnits AC units.', style: TextStyle(color: g.muted, fontSize: 12)),
      ],
    );
  }
}

// =====================================================
// RECORD PLAN PAYMENT (cash / bank transfer ...)
// =====================================================

Future<void> showPlanPaymentDialog(
  BuildContext context, {
  required String customerId,
  required String customerName,
  required Subscription? existing,
  required CareSettings settings,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PlanPaymentDialog(
      customerId: customerId,
      customerName: customerName,
      existing: existing,
      settings: settings,
    ),
  );
  if (ok == true && context.mounted) {
    showSnack(context, 'Plan payment recorded for $customerName. The plan is active and the customer was notified.');
  }
}

class _PlanPaymentDialog extends StatefulWidget {
  const _PlanPaymentDialog({
    required this.customerId,
    required this.customerName,
    required this.existing,
    required this.settings,
  });

  final String customerId;
  final String customerName;
  final Subscription? existing;
  final CareSettings settings;

  @override
  State<_PlanPaymentDialog> createState() => _PlanPaymentDialogState();
}

class _PlanPaymentDialogState extends State<_PlanPaymentDialog> {
  late final Stream<List<AcUnit>> _units = AcControlService.ownedBy(widget.customerId);
  late final Set<String> _selected = {for (final u in widget.existing?.coveredUnits ?? const <CoveredUnit>[]) u.id};
  late String? _planId = widget.settings.plan(widget.existing?.planId ?? '') == null ? null : widget.existing!.planId;
  final _reference = TextEditingController();
  String? _method;
  bool _received = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _submit(List<CoveredUnit> units) async {
    final plan = widget.settings.plan(_planId ?? '');
    String? problem;
    if (plan == null) {
      problem = 'Choose a plan.';
    } else if (units.isEmpty) {
      problem = 'Choose at least one AC unit for the plan.';
    } else if (units.length > widget.settings.maxUnits) {
      problem = 'A plan can cover at most ${widget.settings.maxUnits} AC units.';
    } else if (_method == null) {
      problem = 'Choose how the customer paid.';
    } else if (!_received) {
      problem = 'Tick the box to confirm you really received the money.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final admin = await Actor.current();
      await CareService.activateManually(
        admin,
        customerId: widget.customerId,
        customerName: widget.customerName,
        planId: plan!.id,
        units: units,
        method: _method!,
        reference: _reference.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final s = widget.settings;
    final existing = widget.existing;
    return StreamBuilder<List<AcUnit>>(
      stream: _units,
      builder: (context, snap) {
        final owned = snap.data ?? const <AcUnit>[];
        final choices = _unitChoices(owned, existing);
        final plan = s.plan(_planId ?? '');
        final now = DateTime.now();
        // Paying early for the SAME active plan adds a month after the
        // current one, so it must cover the same AC units
        // (CareService.activateManually refuses other units).
        final sameRenewal = plan != null && CareService.isSameActive(existing, plan.id, now);
        final selected = sameRenewal ? {for (final u in existing!.coveredUnits) u.id} : _selected;
        final units = choices.where((u) => selected.contains(u.id)).toList();
        final amount = plan == null ? 0 : plan.priceSen * units.length;
        DateTime? start, end;
        if (plan != null && units.isNotEmpty) {
          final period = CareService.nextPeriod(existing: existing, plan: plan, units: units, now: now, settings: s);
          start = (period['periodStart'] as Timestamp).toDate();
          end = (period['expiresAt'] as Timestamp).toDate();
        }
        final activeNow = existing != null && existing.isActiveAt(now);
        final ready = plan != null && units.isNotEmpty && _method != null && _received && snap.hasData;

        return AlertDialog(
          title: Text(
            existing == null ? 'Start a plan – ${widget.customerName}' : 'Record plan payment – ${widget.customerName}',
          ),
          content: SizedBox(
            width: 540,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Use this only when the customer paid you directly (cash, bank transfer ...). '
                    'Online payments switch the plan on automatically.',
                    style: TextStyle(color: g.muted, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  const Text('1. Plan', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in s.ordered)
                        ChoiceChip(
                          avatar: Icon(planIcon(p.id), size: 16, color: planColor(p.id)),
                          label: Text('${p.name} – ${p.priceText} per AC unit / month'),
                          selected: _planId == p.id,
                          onSelected: _busy ? null : (_) => setState(() => _planId = p.id),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text('2. AC units covered', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  if (snap.hasError)
                    Text(friendlyError(snap.error!), style: const TextStyle(color: AppColors.danger))
                  else if (!snap.hasData)
                    const LinearProgressIndicator(minHeight: 2)
                  else
                    _UnitChecklist(
                      owned: owned,
                      choices: choices,
                      selected: selected,
                      maxUnits: s.maxUnits,
                      enabled: !_busy && !sameRenewal,
                      showOnlySelected: sameRenewal,
                      onChanged: (id, on) => setState(() => on ? _selected.add(id) : _selected.remove(id)),
                    ),
                  if (sameRenewal) ...[
                    const SizedBox(height: 6),
                    NoticeBox(
                      icon: LucideIcons.lock,
                      color: AppColors.primary,
                      text:
                          'Early renewal of the current ${plan.name} plan (active until '
                          '${formatDate(existing!.expiresAt!)}): it covers the same AC units'
                          '${existing.coveredUnits.isEmpty ? ', but none are covered yet' : ''}. To change the covered '
                          'units, close this and use "Change covered units" first, or record the payment after the '
                          'current month ends.',
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Text('3. How did the customer pay?', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in manualPaymentMethods)
                        ChoiceChip(
                          label: Text(m),
                          selected: _method == m,
                          onSelected: _busy ? null : (_) => setState(() => _method = m),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _reference,
                    enabled: !_busy,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Reference (optional)',
                      hintText: 'e.g. bank transfer reference or receipt book number',
                    ),
                  ),
                  if (plan != null && units.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: g.accent.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: g.accent.withValues(alpha: 0.25)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(formatRM(amount), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                          Text(
                            '${plan.priceText} × ${units.length} AC unit${units.length == 1 ? '' : 's'} for one month',
                            style: TextStyle(color: g.muted, fontSize: 13),
                          ),
                          if (start != null && end != null)
                            Text('Paid period: ${formatDateTime(start)} – ${formatDateTime(end)}'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (sameRenewal)
                      Text(
                        'Renewal: the new month starts when the current month ends, so no days are lost.',
                        style: TextStyle(color: g.muted, fontSize: 13),
                      )
                    else if (activeNow && existing.planId != plan.id)
                      const Text(
                        'Changing to another plan starts a new month on the new plan now. '
                        'The unused days of the current plan are not refunded.',
                        style: TextStyle(color: AppColors.warning, fontSize: 13),
                      ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _received,
                      onChanged: _busy ? null : (v) => setState(() => _received = v == true),
                      title: Text('I really received ${formatRM(amount)} from the customer.'),
                    ),
                  ],
                  if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.danger)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton.icon(
              onPressed: _busy || !ready ? null : () => _submit(units),
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(LucideIcons.check, size: 18),
              label: Text(plan == null || units.isEmpty ? 'Record payment' : 'Record ${formatRM(amount)}'),
            ),
          ],
        );
      },
    );
  }
}

// =====================================================
// CHANGE COVERED UNITS
// =====================================================

Future<void> showCoveredUnitsDialog(
  BuildContext context, {
  required Subscription sub,
  required String customerName,
  required CareSettings settings,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CoveredUnitsDialog(sub: sub, customerName: customerName, settings: settings),
  );
  if (ok == true && context.mounted) showSnack(context, 'Covered AC units saved for $customerName.');
}

class _CoveredUnitsDialog extends StatefulWidget {
  const _CoveredUnitsDialog({required this.sub, required this.customerName, required this.settings});

  final Subscription sub;
  final String customerName;
  final CareSettings settings;

  @override
  State<_CoveredUnitsDialog> createState() => _CoveredUnitsDialogState();
}

class _CoveredUnitsDialogState extends State<_CoveredUnitsDialog> {
  late final Stream<List<AcUnit>> _units = AcControlService.ownedBy(widget.sub.uid);
  late final Set<String> _selected = {for (final u in widget.sub.coveredUnits) u.id};
  bool _busy = false;
  String? _error;

  Future<void> _save(List<CoveredUnit> units) async {
    if (units.isEmpty) {
      setState(() => _error = 'Choose at least one AC unit.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final admin = await Actor.current();
      await CareService.setCoveredUnits(admin, widget.sub.uid, units);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final sub = widget.sub;
    return StreamBuilder<List<AcUnit>>(
      stream: _units,
      builder: (context, snap) {
        final owned = snap.data ?? const <AcUnit>[];
        final choices = _unitChoices(owned, sub);
        final units = choices.where((u) => _selected.contains(u.id)).toList();
        final more = sub.isActive && units.length > sub.coveredUnits.length && sub.coveredUnits.isNotEmpty;
        return AlertDialog(
          title: Text('Covered AC units – ${widget.customerName}'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Free general services are counted for each covered AC unit. The monthly price is not changed '
                    'now: it changes at the next payment.',
                    style: TextStyle(color: g.muted, fontSize: 13),
                  ),
                  const SizedBox(height: 10),
                  if (snap.hasError)
                    Text(friendlyError(snap.error!), style: const TextStyle(color: AppColors.danger))
                  else if (!snap.hasData)
                    const LinearProgressIndicator(minHeight: 2)
                  else
                    _UnitChecklist(
                      owned: owned,
                      choices: choices,
                      selected: _selected,
                      maxUnits: widget.settings.maxUnits,
                      enabled: !_busy,
                      onChanged: (id, on) => setState(() => on ? _selected.add(id) : _selected.remove(id)),
                    ),
                  if (more) ...[
                    const SizedBox(height: 8),
                    const NoticeBox(
                      icon: LucideIcons.triangleAlert,
                      color: AppColors.warning,
                      text:
                          'You are covering more AC units than the customer paid for this month. The extra units get '
                          'free services straight away. To charge for them, use "Record plan payment" instead.',
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(_error!, style: const TextStyle(color: AppColors.danger)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton.icon(
              onPressed: _busy || !snap.hasData || units.isEmpty ? null : () => _save(units),
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(LucideIcons.save, size: 18),
              label: const Text('Save covered units'),
            ),
          ],
        );
      },
    );
  }
}
