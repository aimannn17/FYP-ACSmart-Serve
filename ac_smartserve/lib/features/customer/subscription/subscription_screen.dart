import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/my_ac/ac_service_history_screen.dart';
import 'package:ac_smartserve/features/customer/customer_navigation.dart' show CustomerMenu;
import 'package:ac_smartserve/features/customer/payments/payment_flow.dart';

// ===========================================================
// MY SUBSCRIPTION (AC Care plans)
//
//   settings/plans        prices and benefits (the admin edits them)
//   subscriptions/{uid}   this customer's plan
//
// Everything shown here comes from those two documents: plan, price,
// status, dates, covered AC units, free services used / left this
// year, discount, transport, next maintenance. Paying goes through the
// payment server (payment_flow.dart); the plan becomes active ONLY when
// the server has confirmed the payment with ToyyibPay (or the admin has
// recorded a cash / bank transfer payment). An expired or cancelled
// plan gives no benefits anywhere in the app (QuoteCalculator and the
// security rules check the dates).
// This page is shown inside the RoleShell, so it returns content only.
// ===========================================================

String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  late final Stream<CareSettings> _settings = CareService.watchSettings();
  late final Stream<Subscription?> _sub = CareService.watch(_uid);
  late final Stream<List<AcUnit>> _units = AcControlService.ownedBy(_uid);
  late final Stream<List<PaymentRecord>> _payments = BillingService.paymentsForCustomer(_uid);
  bool _reminded = false;
  bool _savingRenew = false;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<CareSettings>(
      stream: _settings,
      builder: (context, s) => StreamBuilder<Subscription?>(
        stream: _sub,
        builder: (context, sub) => StreamBuilder<List<AcUnit>>(
          stream: _units,
          builder: (context, units) => StreamBuilder<List<PaymentRecord>>(
            stream: _payments,
            builder: (context, pays) {
              final error = s.error ?? sub.error ?? units.error;
              if (error != null) return ErrorState(error);
              if (!s.hasData || sub.connectionState == ConnectionState.waiting || !units.hasData) return const LoadingView();
              final settings = s.data!;
              final current = sub.data;
              if (current != null && !_reminded) {
                _reminded = true;
                // Renewal soon / expired notice (once per date).
                CareService.remindIfNeeded(_uid, current).catchError((_) {});
              }
              final planPays = (pays.data ?? const <PaymentRecord>[]).where((p) => !p.isService).toList();
              final active = current != null && current.shownStatus() == SubscriptionStatus.active;
              return active
                  ? _activePlan(context, settings, current, units.data!, planPays)
                  : _noPlan(context, settings, current, units.data!, planPays);
            },
          ),
        ),
      ),
    );
  }

  // =========================================================
  // NO ACTIVE PLAN (never had one, expired or cancelled)
  // =========================================================
  Widget _noPlan(BuildContext context, CareSettings settings, Subscription? old, List<AcUnit> units, List<PaymentRecord> pays) {
    final g = context.palette;
    final ended = old?.expiresAt;
    return PageBody(
      maxWidth: 820,
      children: [
        const SizedBox(height: 10),
        Center(
          child: CircleAvatar(
            radius: 46,
            backgroundColor: g.accent.withValues(alpha: 0.14),
            child: Icon(LucideIcons.crown, size: 44, color: g.accent),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          old == null
              ? tr('No Active Subscription')
              : old.status == SubscriptionStatus.cancelled
                  ? tr('Your {plan} plan was cancelled', {'plan': tr(old.planName)})
                  : tr('Your {plan} plan has ended', {'plan': tr(old.planName)}),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          old == null
              ? tr('Choose an AC Care plan for free general services, repair discounts and reminders.')
              : ended == null
                  ? tr('Plan benefits are paused. Renew to use them again.')
                  : tr('It ended on {date}. Plan benefits are paused until you renew.', {'date': formatDate(ended)}),
          textAlign: TextAlign.center,
          style: TextStyle(color: g.muted, height: 1.5),
        ),
        const SizedBox(height: 22),
        if (!settings.exists)
          NoticeBox(
            icon: LucideIcons.settings,
            color: AppColors.warning,
            text: tr('The plans are not set up yet. Please try again later.'),
          )
        else
          PlanComparison(settings: settings, current: old, units: units),
        const SizedBox(height: 16),
        SectionCard(title: tr('Terms and Conditions'), child: TermsView(terms: settings.terms)),
        if (pays.isNotEmpty) ...[
          const SizedBox(height: 16),
          _paymentsCard(context, pays),
        ],
      ],
    );
  }

  // =========================================================
  // ACTIVE PLAN
  // =========================================================
  Widget _activePlan(BuildContext context, CareSettings settings, Subscription sub, List<AcUnit> units, List<PaymentRecord> pays) {
    final g = context.palette;
    final plan = settings.plan(sub.planId);
    final monthly = sub.monthlySen > 0 ? sub.monthlySen : (plan == null ? 0 : plan.priceSen * (sub.coveredUnits.isEmpty ? 1 : sub.coveredUnits.length));
    final now = DateTime.now();
    final unitNames = {for (final u in units) u.id: u.name};

    return PageBody(
      maxWidth: 820,
      children: [
        // The blue plan card looks the same in light and dark mode.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF2F80ED), Color(0xFF56A5F5)]),
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('ACTIVE PLAN'),
                      style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 1),
                    ),
                  ),
                  _whitePill(CareService.endsText(sub, now)),
                ],
              ),
              const SizedBox(height: 16),
              Text(tr(plan?.name ?? sub.planName), style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(formatRM(monthly), style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold)),
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 5),
                    child: Text(tr('/ month'), style: const TextStyle(color: Colors.white70)),
                  ),
                ],
              ),
              if (sub.coveredUnits.length > 1 && plan != null)
                Text(
                  tr('{price} × {n} AC units', {'price': formatRM(plan.priceSen), 'n': sub.coveredUnits.length}),
                  style: const TextStyle(color: Colors.white70),
                ),
              if (sub.sandbox) ...[
                const SizedBox(height: 10),
                _whitePill(tr('Paid with a test payment (sandbox)')),
              ],
            ],
          ),
        ),
        if (!sub.hasServerDates) ...[
          const SizedBox(height: 14),
          NoticeBox(
            icon: LucideIcons.hourglass,
            color: AppColors.warning,
            text: tr('Your plan is from an older version of the app. The admin needs to update it before discounts and free services can be used.'),
          ),
        ],
        const SizedBox(height: 18),

        // ---------------- details ----------------
        SectionCard(
          title: tr('Subscription Details'),
          child: Column(
            children: [
              InfoRow(icon: LucideIcons.badgeCheck, label: tr('Status'), value: tr(sub.shownStatus(now)), valueColor: AppColors.success),
              if (sub.startedAt != null) InfoRow(icon: LucideIcons.flag, label: tr('Member since'), value: formatDate(sub.startedAt!)),
              if (sub.periodStart != null && sub.expiresAt != null)
                InfoRow(
                  icon: LucideIcons.calendarRange,
                  label: tr('Paid month'),
                  value: '${formatDate(sub.periodStart!)} – ${formatDate(sub.expiresAt!)}',
                ),
              if (sub.expiresAt != null)
                InfoRow(icon: LucideIcons.calendarSync, label: tr('Renew by'), value: formatDate(sub.expiresAt!)),
              // The year in force today (it changes at the anniversary, even
              // in the middle of a paid month).
              if (sub.currentYearStart(now) != null && sub.currentYearEnd(now) != null)
                InfoRow(
                  icon: LucideIcons.calendarDays,
                  label: tr('Free services year'),
                  value: '${formatDate(sub.currentYearStart(now)!)} – ${formatDate(sub.currentYearEnd(now)!)}',
                ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: sub.autoRenew,
                onChanged: _savingRenew ? null : (v) => _setAutoRenew(v),
                title: Text(tr('Renewal reminders')),
                subtitle: Text(sub.autoRenew
                    ? tr('We remind you {n} days before the month ends. Nothing is charged automatically.', {'n': CareService.renewRemindDays})
                    : tr('Automatic renewal is off. Your plan ends on {date} unless you renew.',
                        {'date': sub.expiresAt == null ? '—' : formatDate(sub.expiresAt!)})),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // ---------------- covered units ----------------
        SectionCard(
          title: tr('Covered AC Units'),
          child: sub.coveredUnits.isEmpty
              ? NoticeBox(
                  icon: LucideIcons.snowflake,
                  color: AppColors.warning,
                  text: tr('No AC unit is covered yet, so free services cannot be used. Ask the admin to add your units, or choose them when you renew after this month ends.'),
                )
              : Column(
                  children: [
                    for (final u in sub.coveredUnits) _unitTile(context, sub, plan, u, unitNames[u.id], now),
                  ],
                ),
        ),
        const SizedBox(height: 16),

        // ---------------- benefits ----------------
        if (plan != null)
          SectionCard(
            title: tr('Your Plan Benefits'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final b in plan.benefits(settings)) _BenefitRow(text: tr(b.text, b.values)),
                if (plan.freeTransport)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      tr('Free transport area: {states}', {'states': settings.serviceAreaStates.join(', ')}),
                      style: TextStyle(color: g.muted, fontSize: 12.5),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 16),

        // ---------------- actions ----------------
        if (plan != null) ...[
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => PlanCheckoutScreen(planId: plan.id)),
            ),
            icon: const Icon(LucideIcons.refreshCw),
            label: Text(tr('Renew this plan')),
          ),
          const SizedBox(height: 10),
        ],
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SubscriptionPlansScreen())),
          icon: const Icon(LucideIcons.arrowUpDown),
          label: Text(tr('Compare plans / upgrade or downgrade')),
        ),
        const SizedBox(height: 16),
        _paymentsCard(context, pays),
        const SizedBox(height: 16),
        SectionCard(title: tr('Terms and Conditions'), child: TermsView(terms: settings.terms)),
      ],
    );
  }

  Widget _unitTile(BuildContext context, Subscription sub, CarePlan? plan, CoveredUnit u, String? currentName, DateTime now) {
    final g = context.palette;
    final used = sub.usedFor(u.id, now: now);
    final total = plan?.freeServicesPerYear ?? 0;
    final left = plan == null ? 0 : sub.remainingFor(u.id, plan, now: now);
    final next = plan == null ? null : sub.nextServiceFor(u.id, plan);
    final gone = currentName == null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: g.border)),
      child: Row(
        children: [
          CircleAvatar(radius: 20, backgroundColor: g.accent.withValues(alpha: 0.14), child: Icon(LucideIcons.snowflake, color: g.accent)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(currentName ?? u.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(
                  tr('Free services: {used} of {total} used this year • {left} left', {'used': used, 'total': total, 'left': left}),
                  style: TextStyle(color: g.muted, fontSize: 12.5),
                ),
                if (next != null)
                  Text(
                    sub.lastServiceAt[u.id] == null
                        ? tr('First free service: book it any time')
                        : tr('Next maintenance: {date}', {'date': formatDate(next)}),
                    style: TextStyle(color: g.muted, fontSize: 12.5),
                  ),
                if (gone)
                  Text(tr('This AC unit was removed from My Air Conditioners.'), style: const TextStyle(color: AppColors.warning, fontSize: 12.5)),
                // Plans with "detailed service history" (Premium by default).
                if (plan != null && plan.detailedHistory)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => AcServiceHistoryScreen(unitId: u.id, unitName: currentName ?? u.name)),
                      ),
                      icon: const Icon(LucideIcons.history, size: 18),
                      label: Text(tr('Service history')),
                    ),
                  ),
              ],
            ),
          ),
          StatusBadge(tr('{n} left', {'n': left}), color: left > 0 ? AppColors.success : Colors.grey),
        ],
      ),
    );
  }

  Widget _paymentsCard(BuildContext context, List<PaymentRecord> pays) {
    return SectionCard(
      title: tr('Plan Payments'),
      trailing: TextButton(onPressed: () => RoleNav.go(CustomerMenu.payments), child: Text(tr('See all'))),
      child: pays.isEmpty
          ? Text(tr('No plan payments yet.'), style: TextStyle(color: context.palette.muted))
          : Column(children: [for (final p in pays.take(3)) PaymentTile(payment: p)]),
    );
  }

  Future<void> _setAutoRenew(bool on) async {
    if (!on) {
      final ok = await confirmDialog(
        context,
        title: tr('Cancel automatic renewal?'),
        message: tr('You will not get renewal reminders. Your plan and its benefits stop when the paid month ends.'),
        confirmText: tr('Turn off'),
      );
      if (!ok || !mounted) return;
    }
    setState(() => _savingRenew = true);
    await runWithFeedback(
      context,
      () => CareService.setAutoRenew(_uid, on),
      success: on ? tr('Renewal reminders are on.') : tr('Automatic renewal is off.'),
    );
    if (mounted) setState(() => _savingRenew = false);
  }

  Widget _whitePill(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
      );
}

// ===========================================================
// COMPARE PLANS (pushed screen)
// ===========================================================
class SubscriptionPlansScreen extends StatelessWidget {
  const SubscriptionPlansScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: tr('AC Care Plans'),
      body: StreamBuilder<CareSettings>(
        stream: CareService.watchSettings(),
        builder: (context, s) => StreamBuilder<Subscription?>(
          stream: CareService.watch(_uid),
          builder: (context, sub) => StreamBuilder<List<AcUnit>>(
            stream: AcControlService.ownedBy(_uid),
            builder: (context, units) {
              final error = s.error ?? sub.error ?? units.error;
              if (error != null) return ErrorState(error);
              if (!s.hasData || sub.connectionState == ConnectionState.waiting || !units.hasData) return const LoadingView();
              return PageBody(
                maxWidth: 900,
                children: [
                  PageHeader(
                    title: tr('Choose Your AC Care Plan'),
                    subtitle: tr('Prices are per covered AC unit, per month. Benefits apply only while the plan is paid.'),
                  ),
                  PlanComparison(settings: s.data!, current: sub.data, units: units.data!),
                  const SizedBox(height: 16),
                  SectionCard(title: tr('Terms and Conditions'), child: TermsView(terms: s.data!.terms)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The three plan cards side by side (or one under the other on phones).
class PlanComparison extends StatelessWidget {
  const PlanComparison({super.key, required this.settings, required this.current, required this.units});

  final CareSettings settings;
  final Subscription? current;
  final List<AcUnit> units;

  @override
  Widget build(BuildContext context) {
    final plans = settings.ordered;
    final now = DateTime.now();
    final activeId = (current != null && current!.isActiveAt(now)) ? current!.planId : '';
    final activePrice = settings.plan(activeId)?.priceSen ?? 0;
    final cards = [
      for (final p in plans)
        _PlanCard(
          plan: p,
          settings: settings,
          isCurrent: p.id == activeId,
          action: p.id == activeId
              ? tr('Renew this plan')
              : activeId.isEmpty
                  ? tr('Choose {plan}', {'plan': tr(p.name)})
                  : p.priceSen > activePrice
                      ? tr('Upgrade to {plan}', {'plan': tr(p.name)})
                      : tr('Downgrade to {plan}', {'plan': tr(p.name)}),
          recommended: activeId.isEmpty && p.id == PlanIds.standard,
          onChoose: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PlanCheckoutScreen(planId: p.id))),
        ),
    ];
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 840) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: cards[i]),
            ],
          ],
        );
      }
      return Column(children: [for (final c in cards) Padding(padding: const EdgeInsets.only(bottom: 14), child: c)]);
    });
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.settings,
    required this.isCurrent,
    required this.action,
    required this.onChoose,
    this.recommended = false,
  });

  final CarePlan plan;
  final CareSettings settings;
  final bool isCurrent;
  final String action;
  final VoidCallback onChoose;
  final bool recommended;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AppCard(
      color: (recommended || isCurrent) ? g.accent.withValues(alpha: 0.10) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              PlanBadge(planId: plan.id, planName: plan.name),
              if (isCurrent) const StatusBadge('Your plan', color: AppColors.success, icon: LucideIcons.circleCheck),
              if (recommended) const StatusBadge('Recommended', icon: LucideIcons.thumbsUp),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(plan.priceText, style: TextStyle(color: g.accent, fontSize: 28, fontWeight: FontWeight.bold)),
              Padding(
                padding: const EdgeInsets.only(bottom: 4, left: 4),
                child: Text(tr('/ month per AC unit'), style: TextStyle(color: g.muted)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final b in plan.benefits(settings)) _BenefitRow(text: tr(b.text, b.values)),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onChoose,
              child: Text(action, style: const TextStyle(fontWeight: FontWeight.w600), textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
    );
  }
}

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(LucideIcons.circleCheck, color: AppColors.success, size: 19),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

/// The plan terms the admin wrote (settings/plans.terms), one
/// expandable section each.
class TermsView extends StatelessWidget {
  const TermsView({super.key, required this.terms});
  final CareTerms terms;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final s in terms.sections)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 12),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            title: Text(tr(s.key), style: const TextStyle(fontWeight: FontWeight.w600)),
            children: [Text(tr(s.value), style: const TextStyle(height: 1.5))],
          ),
      ],
    );
  }
}

// ===========================================================
// CHECKOUT: choose the AC units, agree to the terms, pay
// ===========================================================
class PlanCheckoutScreen extends StatefulWidget {
  const PlanCheckoutScreen({super.key, required this.planId});
  final String planId;

  @override
  State<PlanCheckoutScreen> createState() => _PlanCheckoutScreenState();
}

class _PlanCheckoutScreenState extends State<PlanCheckoutScreen> {
  late final Stream<CareSettings> _settings = CareService.watchSettings();
  late final Stream<Subscription?> _sub = CareService.watch(_uid);
  late final Stream<List<AcUnit>> _units = AcControlService.ownedBy(_uid);

  Set<String>? _chosen;
  bool _agreed = false;
  String _method = 'fpx';
  bool _paying = false;

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: tr('Payment'),
      body: StreamBuilder<CareSettings>(
        stream: _settings,
        builder: (context, s) => StreamBuilder<Subscription?>(
          stream: _sub,
          builder: (context, sub) => StreamBuilder<List<AcUnit>>(
            stream: _units,
            builder: (context, units) {
              final error = s.error ?? sub.error ?? units.error;
              if (error != null) return ErrorState(error);
              if (!s.hasData || sub.connectionState == ConnectionState.waiting || !units.hasData) return const LoadingView();
              final plan = s.data!.plan(widget.planId);
              if (plan == null) return EmptyState(icon: LucideIcons.searchX, title: tr('Plan not found'));
              return _content(context, s.data!, plan, sub.data, units.data!);
            },
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, CareSettings settings, CarePlan plan, Subscription? sub, List<AcUnit> units) {
    final g = context.palette;
    if (units.isEmpty) {
      return EmptyState(
        icon: LucideIcons.snowflake,
        title: tr('Add your AC unit first'),
        message: tr('A plan covers the AC units saved in My Air Conditioners. Add at least one, then come back.'),
        action: FilledButton.icon(
          onPressed: () => RoleNav.go(CustomerMenu.myAcs),
          icon: const Icon(LucideIcons.plus),
          label: Text(tr('Go to My Air Conditioners')),
        ),
      );
    }
    final now = DateTime.now();
    final activeSame = CareService.isSameActive(sub, plan.id, now);
    final activeOther = sub != null && sub.isActiveAt(now) && sub.planId != plan.id;
    // Renewing the same plan early adds a month AFTER the current one, so
    // it keeps the same AC units (the payment server refuses others).
    // Changing plan, or renewing after the month ended, can pick any units.
    final locked = activeSame ? {for (final u in sub!.coveredUnits) u.id} : null;
    // A covered unit that was removed from My Air Conditioners (or no
    // unit at all) cannot be paid for again: only the admin can fix it.
    final lockedBroken = locked != null && (locked.isEmpty || locked.any((id) => !units.any((x) => x.id == id)));
    if (locked != null) {
      _chosen = {...locked};
    } else {
      // First time: the units already covered (that still exist), else the first unit.
      _chosen ??= {
        for (final u in sub?.coveredUnits ?? const <CoveredUnit>[])
          if (units.any((x) => x.id == u.id)) u.id,
      };
      if (_chosen!.isEmpty) _chosen!.add(units.first.id);
    }

    final count = _chosen!.length;
    final total = plan.priceSen * count;
    final tooMany = count > settings.maxUnits;

    return PageBody(
      maxWidth: 700,
      children: [
        SectionCard(
          title: tr('Plan'),
          trailing: PlanBadge(planId: plan.id, planName: plan.name),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('{price} per AC unit, per month', {'price': formatRM(plan.priceSen)}), style: TextStyle(color: g.muted)),
              const SizedBox(height: 10),
              Text(tr('Which AC units should the plan cover?'), style: const TextStyle(fontWeight: FontWeight.w600)),
              for (final u in units)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _chosen!.contains(u.id),
                  onChanged: (_paying || locked != null)
                      ? null
                      : (v) => setState(() => v == true ? _chosen!.add(u.id) : _chosen!.remove(u.id)),
                  title: Text(u.name),
                  subtitle: u.location.isEmpty ? null : Text(u.location),
                ),
              if (locked != null) ...[
                const SizedBox(height: 6),
                NoticeBox(
                  icon: lockedBroken ? LucideIcons.triangleAlert : LucideIcons.lock,
                  color: lockedBroken ? AppColors.warning : null,
                  text: lockedBroken
                      ? tr('Your plan covers an AC unit that is no longer in My Air Conditioners, or no unit at all, so it cannot be renewed early. Ask the admin to change the covered units, or renew after this month ends on {date}.',
                          {'date': formatDate(sub!.expiresAt!)})
                      : tr('You are renewing your current plan early, so it keeps the same AC units. To change them, wait until this month ends on {date}, or ask the admin to change the covered units.',
                          {'date': formatDate(sub!.expiresAt!)}),
                ),
              ],
              if (tooMany)
                Text(tr('A plan can cover at most {n} AC units.', {'n': settings.maxUnits}), style: const TextStyle(color: AppColors.danger)),
              Divider(color: g.border, height: 24),
              Row(
                children: [
                  Expanded(
                    child: Text(tr('{price} × {n} AC unit(s)', {'price': formatRM(plan.priceSen), 'n': count}),
                        style: TextStyle(color: g.muted)),
                  ),
                  Text(formatRM(total), style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: g.accent)),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                activeSame
                    ? tr('This payment adds one month after your current month ends on {date}.', {'date': formatDate(sub!.expiresAt!)})
                    : activeOther
                        ? tr('Your new plan starts as soon as the payment is confirmed. The unused days of your {plan} plan are not refunded.',
                            {'plan': tr(sub.planName)})
                        : tr('Your plan starts as soon as the payment is confirmed and lasts {n} days.', {'n': settings.renewDays}),
                style: TextStyle(color: g.muted, fontSize: 13, height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(title: tr('Terms and Conditions'), child: TermsView(terms: settings.terms)),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _agreed,
          onChanged: _paying ? null : (v) => setState(() => _agreed = v ?? false),
          title: Text(tr('I have read and agree to the plan terms.')),
        ),
        const SizedBox(height: 10),
        Text(tr('Payment Method'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        PaymentMethodPicker(value: _method, enabled: !_paying, onChanged: (v) => setState(() => _method = v)),
        const SizedBox(height: 22),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: (_paying || !_agreed || count == 0 || tooMany || lockedBroken) ? null : () => _pay(plan),
          child: _paying
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
              : Text(tr('Pay {price}', {'price': formatRM(total)}), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        ),
        const SizedBox(height: 12),
        Text(
          tr('You will be taken to the secure ToyyibPay page. Your plan turns on only after ToyyibPay confirms the payment.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: g.muted, fontSize: 12),
        ),
      ],
    );
  }

  Future<void> _pay(CarePlan plan) async {
    setState(() => _paying = true);
    await startPayment(
      context,
      function: 'createToyyibBill',
      data: {'planId': plan.id, 'unitIds': _chosen!.toList(), 'channel': _method},
      title: plan.name,
      kind: PaymentKind.subscription,
    );
    if (mounted) setState(() => _paying = false);
  }
}
