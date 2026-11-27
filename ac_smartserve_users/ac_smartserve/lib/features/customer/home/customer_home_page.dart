import 'dart:async';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/home/widgets/home_ac_card.dart';
import 'package:ac_smartserve/features/customer/home/widgets/home_cards.dart';
import 'package:ac_smartserve/features/customer/ratings/widgets/rating_dialog.dart';

// =====================================================
// CUSTOMER HOME
// Welcome, the customer's AC (status + quick control), shortcuts, the
// AC Care plan, the service due date, the current request, recent
// activity. Everything is live data.
// =====================================================

class CustomerHomePage extends StatefulWidget {
  const CustomerHomePage({super.key, required this.userName});

  final String userName;

  @override
  State<CustomerHomePage> createState() => _CustomerHomePageState();
}

class _CustomerHomePageState extends State<CustomerHomePage> {
  late final Stream<List<ServiceRequest>> _requests = RequestService.forCustomer(currentUid);
  late final Stream<List<AcUnit>> _units = AcControlService.ownedBy(currentUid);
  late final Stream<MaintenanceDue?> _due = MaintenanceService.watch(currentUid, RequestService.forCustomer(currentUid));
  late final Stream<Subscription?> _sub = CareService.watch(currentUid);
  late final Stream<CareSettings> _settings = CareService.watchSettings();
  StreamSubscription<MaintenanceDue?>? _dueSub;

  @override
  void initState() {
    super.initState();
    // Adds the "renew soon" / "expired" notification once per period.
    CareService.watch(currentUid).first.then((sub) {
      if (sub != null) return CareService.remindIfNeeded(currentUid, sub);
    }).catchError((_) {});
    // Adds the "AC service reminder" notification once per AC unit and
    // due date.
    _dueSub = _due.listen((due) {
      if (due == null || !due.anyNeedsReminder()) return;
      MaintenanceService.notifyIfDue(currentUid, due).catchError((_) {});
      _dueSub?.cancel();
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _dueSub?.cancel();
    super.dispose();
  }

  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return tr('Good morning');
    if (h < 18) return tr('Good afternoon');
    return tr('Good evening');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return StreamBuilder<List<ServiceRequest>>(
      stream: _requests,
      builder: (context, reqSnap) {
        final requests = reqSnap.data;
        final all = requests ?? const <ServiceRequest>[];
        final active = all.where((r) => r.isActive).toList();
        final recent = [...all]..sort((a, b) => (b.updatedAt ?? b.createdAt ?? DateTime(2000)).compareTo(a.updatedAt ?? a.createdAt ?? DateTime(2000)));
        final completed = all.where((r) => r.status == RequestStatus.completed).toList()
          ..sort((a, b) => (b.completedAt ?? b.createdAt ?? DateTime(2000)).compareTo(a.completedAt ?? a.createdAt ?? DateTime(2000)));

        return PageBody(
          children: [
            // ---------- welcome ----------
            Text('${_greeting()},', style: TextStyle(color: p.muted, fontSize: 15)),
            const SizedBox(height: 2),
            Text(widget.userName, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: -0.4)),
            const SizedBox(height: 2),
            Text(formatDate(DateTime.now()), style: TextStyle(color: p.muted, fontSize: 13)),
            const SizedBox(height: AppSpacing.lg),

            // ---------- my AC ----------
            StreamBuilder<List<AcUnit>>(
              stream: _units,
              builder: (context, acSnap) {
                if (acSnap.hasError) return ErrorState(acSnap.error);
                if (!acSnap.hasData) return const LoadingView();
                return HomeAcCard(units: acSnap.data!);
              },
            ),

            // ---------- shortcuts ----------
            SectionTitle(tr('Quick actions')),
            TileGrid(
              minTileWidth: 140,
              maxColumns: 4,
              children: [
                QuickActionTile(icon: LucideIcons.circlePlus, label: tr('Book Service'), target: CustomerMenu.book, primary: true),
                QuickActionTile(icon: LucideIcons.clipboardList, label: tr('My Requests'), target: CustomerMenu.requests),
                QuickActionTile(icon: LucideIcons.crown, label: tr('My Subscription'), target: CustomerMenu.subscription),
                QuickActionTile(icon: LucideIcons.history, label: tr('Service History'), target: CustomerMenu.history),
              ],
            ),

            // ---------- plan + maintenance ----------
            SectionTitle(tr('AC Care plan')),
            StreamBuilder<CareSettings>(
              stream: _settings,
              builder: (context, setSnap) => StreamBuilder<Subscription?>(
                stream: _sub,
                builder: (context, subSnap) {
                  if (!setSnap.hasData || subSnap.connectionState == ConnectionState.waiting) {
                    return const LoadingView();
                  }
                  return PlanSummaryCard(settings: setSnap.data!, sub: subSnap.data);
                },
              ),
            ),
            StreamBuilder<MaintenanceDue?>(
              stream: _due,
              builder: (context, snap) => snap.data == null
                  ? const SizedBox.shrink()
                  : Padding(padding: const EdgeInsets.only(top: AppSpacing.md), child: MaintenanceCard(snap.data!)),
            ),

            // ---------- current request ----------
            SectionTitle(
              tr('Current service'),
              action: active.length > 1 ? tr('See all') : null,
              onAction: () => RoleShell.go(context, CustomerMenu.requests),
            ),
            if (reqSnap.hasError)
              ErrorState(reqSnap.error)
            else if (requests == null)
              const LoadingView()
            else if (active.isEmpty)
              AppCard(
                onTap: () => RoleShell.go(context, CustomerMenu.book),
                child: Row(
                  children: [
                    IconBox(LucideIcons.calendarPlus, color: p.accent),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('No active service'), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text(tr('No active service right now. Tap to book one.'), style: TextStyle(color: p.muted, fontSize: 13)),
                        ],
                      ),
                    ),
                    Icon(LucideIcons.chevronRight, color: p.muted, size: 18),
                  ],
                ),
              )
            else
              ActiveRequestCard(active.first),

            // ---------- rate the last job ----------
            if (completed.isNotEmpty && canRate(completed.first)) ...[
              const SizedBox(height: AppSpacing.md),
              AppCard(
                child: Row(
                  children: [
                    const IconBox(LucideIcons.star, color: AppColors.warning),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr('Latest completed service'), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${completed.first.code} • ${tr(completed.first.issue)}', style: TextStyle(color: p.muted, fontSize: 13)),
                        ],
                      ),
                    ),
                    RateButton(request: completed.first),
                  ],
                ),
              ),
            ],

            // ---------- recent activity ----------
            SectionTitle(
              tr('Recent activity'),
              action: recent.isEmpty ? null : tr('See all'),
              onAction: () => RoleShell.go(context, CustomerMenu.requests),
            ),
            if (requests != null && recent.isEmpty)
              Text(tr('No service requests yet.'), style: TextStyle(color: p.muted))
            else if (recent.isNotEmpty)
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Column(
                  children: [
                    for (var i = 0; i < recent.length && i < 3; i++) ...[
                      if (i > 0) Divider(indent: 64, color: p.border),
                      ActivityRow(recent[i]),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
