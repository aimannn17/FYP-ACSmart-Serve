import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/iot_monitoring/iot_widgets.dart';
import 'package:ac_smartserve/modules/service_requests/request_widgets.dart';
import 'package:ac_smartserve/shared/admin_common.dart';

// =====================================================
// CUSTOMERS (read-only)
// Every customer profile with their plan, AC units and requests.
// Data: users (role customer), subscriptions, airConditioners and
// serviceRequests – all live from Firestore.
// =====================================================

/// Everything the page knows about one customer.
class CustomerOverview {
  CustomerOverview({required this.account, required this.subscription, required this.units, required this.requests});

  final CustomerAccount account;
  final Subscription? subscription;
  final List<AcUnit> units;
  final List<ServiceRequest> requests;

  bool get hasActivePlan => subscription != null && subscription!.isActiveAt(DateTime.now());
  int get activeRequests => requests.where((r) => r.isActive).length;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final a = account;
    return [a.name, a.email, a.phone, a.address.formatted].any((v) => v.toLowerCase().contains(q));
  }
}

/// Joins the four collections into one row per customer.
List<CustomerOverview> buildCustomerOverviews(
  List<CustomerAccount> customers,
  List<Subscription> subscriptions,
  List<AcUnit> units,
  List<ServiceRequest> requests,
) {
  final subsBy = {for (final s in subscriptions) s.uid: s};
  return [
    for (final c in customers)
      CustomerOverview(
        account: c,
        subscription: subsBy[c.uid],
        units: units.where((u) => u.ownerId == c.uid).toList(),
        requests: requests.where((r) => r.customerId == c.uid).toList(),
      ),
  ];
}

class CustomersView extends StatefulWidget {
  const CustomersView({super.key});

  @override
  State<CustomersView> createState() => _CustomersViewState();
}

class _CustomersViewState extends State<CustomersView> {
  final _search = TextEditingController();
  late final Stream<List<CustomerAccount>> _customers = AccountService.watchCustomers();
  late final Stream<List<Subscription>> _subs = CareService.all();
  late final Stream<List<AcUnit>> _units = AcControlService.all();
  late final Stream<List<ServiceRequest>> _requests = RequestService.all();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<CustomerAccount>>(
      stream: _customers,
      builder: (context, cSnap) => StreamBuilder<List<Subscription>>(
        stream: _subs,
        builder: (context, sSnap) => StreamBuilder<List<AcUnit>>(
          stream: _units,
          builder: (context, uSnap) => StreamBuilder<List<ServiceRequest>>(
            stream: _requests,
            builder: (context, rSnap) {
              final error = cSnap.error ?? sSnap.error ?? uSnap.error ?? rSnap.error;
              if (error != null) return ErrorState(error);
              if (!cSnap.hasData) return const LoadingView();

              final all = buildCustomerOverviews(
                cSnap.data!,
                sSnap.data ?? const [],
                uSnap.data ?? const [],
                rSnap.data ?? const [],
              );
              final shown = all.where((c) => c.matches(_search.text)).toList();

              return ListView(
                children: [
                  const AdminPageTitle('Customers', subtitle: 'Customer profiles, their AC Care plans, AC units and service requests.'),
                  TileGrid(
                    minTileWidth: 220,
                    maxColumns: 4,
                    children: [
                      StatCard(title: 'Total Customers', value: '${all.length}', icon: LucideIcons.users),
                      StatCard(
                        title: 'With an Active Plan',
                        value: '${all.where((c) => c.hasActivePlan).length}',
                        icon: LucideIcons.crown,
                        color: AppColors.statusApproved,
                      ),
                      StatCard(
                        title: 'AC Units Registered',
                        value: '${all.fold<int>(0, (n, c) => n + c.units.length)}',
                        icon: LucideIcons.airVent,
                      ),
                      StatCard(
                        title: 'With Active Requests',
                        value: '${all.where((c) => c.activeRequests > 0).length}',
                        icon: LucideIcons.clipboardClock,
                        color: AppColors.warning,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.lg),
                          child: Row(
                            children: [
                              const Expanded(
                                child: Text('All customers', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                              ),
                              SizedBox(
                                width: 300,
                                child: TextField(
                                  controller: _search,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    hintText: 'Search name, email, phone or address',
                                    prefixIcon: Icon(LucideIcons.search, size: 18),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const _TableHeader(),
                        if (shown.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(AppSpacing.xl),
                            child: EmptyState(
                              icon: LucideIcons.users,
                              title: all.isEmpty ? 'No customers yet' : 'No customer matches your search',
                              message: all.isEmpty ? 'Customers appear here after they register in the phone app.' : '',
                            ),
                          )
                        else
                          for (final c in shown) _CustomerRow(c),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// Column widths of the customer table (flex values).
const _colName = 4, _colPhone = 2, _colPlan = 2, _colUnits = 1, _colRequests = 2, _colJoined = 2;

class _TableHeader extends StatelessWidget {
  const _TableHeader();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget cell(String text, int flex) => Expanded(
          flex: flex,
          child: Text(text, style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.3)),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 10),
      decoration: BoxDecoration(
        color: p.surfaceAlt,
        border: Border.symmetric(horizontal: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          cell('CUSTOMER', _colName),
          cell('PHONE', _colPhone),
          cell('PLAN', _colPlan),
          cell('ACs', _colUnits),
          cell('REQUESTS', _colRequests),
          cell('JOINED', _colJoined),
        ],
      ),
    );
  }
}

class _CustomerRow extends StatelessWidget {
  const _CustomerRow(this.c);
  final CustomerOverview c;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final a = c.account;
    final sub = c.subscription;
    return InkWell(
      onTap: () => showCustomerDetails(context, c),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
        child: Row(
          children: [
            Expanded(
              flex: _colName,
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: p.accentSoft,
                    child: Text(
                      a.name.isEmpty ? '?' : a.name[0].toUpperCase(),
                      style: TextStyle(color: p.accent, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(a.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12.5)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(flex: _colPhone, child: Text(a.phone.isEmpty ? '—' : a.phone, maxLines: 1, overflow: TextOverflow.ellipsis)),
            Expanded(
              flex: _colPlan,
              child: Align(
                alignment: Alignment.centerLeft,
                child: c.hasActivePlan
                    ? StatusBadge(sub!.planName, color: planColor(sub.planId), icon: LucideIcons.crown, dense: true)
                    : Text(sub == null ? 'No plan' : 'Ended', style: TextStyle(color: p.muted)),
              ),
            ),
            Expanded(flex: _colUnits, child: Text('${c.units.length}')),
            Expanded(
              flex: _colRequests,
              child: Text(
                c.activeRequests > 0 ? '${c.requests.length} (${c.activeRequests} active)' : '${c.requests.length}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Expanded(
              flex: _colJoined,
              child: Text(a.createdAt == null ? '—' : formatDate(a.createdAt!), style: TextStyle(color: p.muted)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Profile, plan, AC units and requests of one customer.
Future<void> showCustomerDetails(BuildContext context, CustomerOverview c) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final p = ctx.palette;
      final a = c.account;
      final sub = c.subscription;
      final requests = [...c.requests]
        ..sort((x, y) => (y.createdAt ?? DateTime(2000)).compareTo(x.createdAt ?? DateTime(2000)));
      return AlertDialog(
        title: Row(
          children: [
            const IconBox(LucideIcons.user),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: Text(a.name)),
          ],
        ),
        content: SizedBox(
          width: 640,
          height: 520,
          child: ListView(
            children: [
              InfoRow(icon: LucideIcons.mail, label: 'Email', value: a.email),
              InfoRow(icon: LucideIcons.phone, label: 'Phone', value: a.phone),
              InfoRow(icon: LucideIcons.mapPin, label: 'Address', value: a.address.formatted),
              InfoRow(icon: LucideIcons.calendar, label: 'Joined', value: a.createdAt == null ? '' : formatDate(a.createdAt!)),
              InfoRow(
                icon: LucideIcons.crown,
                label: 'AC Care plan',
                value: sub == null
                    ? 'No plan'
                    : '${sub.planName} • ${c.hasActivePlan ? CareService.endsText(sub, DateTime.now()) : 'not active'}',
                valueColor: c.hasActivePlan ? planColor(sub!.planId) : p.muted,
              ),
              const SectionTitle('AC units'),
              if (c.units.isEmpty)
                Text('No AC units added yet.', style: TextStyle(color: p.muted))
              else
                for (final u in c.units) AcUnitRow(unit: u, editable: false),
              SectionTitle('Service requests (${requests.length})'),
              if (requests.isEmpty)
                Text('No service requests yet.', style: TextStyle(color: p.muted))
              else
                for (final r in requests)
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    onTap: () => showRequestDetails(ctx, r.id),
                    leading: IconBox(RequestStatus.icon(r.status), color: RequestStatus.color(r.status), size: 36),
                    title: Text('${r.code} • ${r.issue}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(r.createdAt == null ? '' : formatDateTime(r.createdAt!)),
                    trailing: StatusBadge.request(r, dense: true),
                  ),
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      );
    },
  );
}
