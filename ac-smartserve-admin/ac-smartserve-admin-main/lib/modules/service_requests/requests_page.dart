import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:ac_smartserve/shared/admin_widgets.dart';
import 'package:ac_smartserve/modules/service_requests/request_care_sections.dart';
import 'package:ac_smartserve/modules/service_requests/request_widgets.dart';

// =====================================================
// SERVICE REQUESTS PAGE
// Every request from the customer app.
//  * search by request number, customer or issue
//  * filter by status and by AC Care plan (chips with counts)
//  * sort by plan priority (default) or newest first
//  * assign an APPROVED technician, change status, confirm the time,
//    schedule the return visit of an On Hold job
// =====================================================

class ServiceRequestsView extends StatefulWidget {
  const ServiceRequestsView({super.key});

  @override
  State<ServiceRequestsView> createState() => _ServiceRequestsViewState();
}

class _ServiceRequestsViewState extends State<ServiceRequestsView> {
  static const String _all = 'All';
  static const String _needsTech = 'Needs technician';
  static const String _allPlans = 'All plans';
  static const String _noPlan = 'none';
  static const String _sortPriority = 'Priority';
  static const String _sortNewest = 'Newest';

  String _filter = _all;
  String _plan = _allPlans;
  String _sort = _sortPriority;
  String _query = '';

  // Created once: typing in the search box calls setState, and new
  // streams on every key press would re-subscribe both collections.
  late final Stream<List<TechnicianProfile>> _technicians = TechnicianService.all();
  late final Stream<List<ServiceRequest>> _requests = RequestService.all();
  late final Stream<CareSettings> _settings = CareService.watchSettings();

  bool _matchesPlan(ServiceRequest r, String plan) {
    if (plan == _allPlans) return true;
    final id = requestPlanId(r);
    if (plan == _noPlan) return id.isEmpty;
    return id == plan;
  }

  /// Priority: open jobs first, then the plan priority (Premium highest),
  /// then the oldest booking first (first come, first served).
  List<ServiceRequest> _sorted(List<ServiceRequest> list, CareSettings? settings) {
    final out = [...list];
    if (_sort == _sortNewest) return sortNewestFirst(out);
    int created(ServiceRequest a, ServiceRequest b) {
      final x = a.createdAt, y = b.createdAt;
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return x.compareTo(y);
    }

    out.sort((a, b) {
      final open = (b.isActive ? 1 : 0).compareTo(a.isActive ? 1 : 0);
      if (open != 0) return open;
      final p = requestPriority(b, settings).compareTo(requestPriority(a, settings));
      if (p != 0) return p;
      return created(a, b);
    });
    return out;
  }

  bool _matchesFilter(ServiceRequest r, String filter) {
    if (filter == _all) return true;
    if (filter == _needsTech) return r.status == RequestStatus.pending && r.technicianId == null;
    return r.status == filter;
  }

  bool _matchesSearch(ServiceRequest r) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return r.code.toLowerCase().contains(q) ||
        r.customerName.toLowerCase().contains(q) ||
        r.issue.toLowerCase().contains(q) ||
        r.id.toLowerCase().startsWith(q);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<CareSettings>(
      stream: _settings,
      builder: (context, settingsSnap) => _page(context, settingsSnap.data),
    );
  }

  Widget _page(BuildContext context, CareSettings? settings) {
    return StreamBuilder<List<TechnicianProfile>>(
      stream: _technicians,
      builder: (context, techSnap) {
        final technicians = techSnap.data ?? const <TechnicianProfile>[];
        return StreamBuilder<List<ServiceRequest>>(
          stream: _requests,
          builder: (context, snap) {
            final all = snap.data ?? const <ServiceRequest>[];
            final shown = _sorted(
              all.where((r) => _matchesFilter(r, _filter) && _matchesPlan(r, _plan) && _matchesSearch(r)).toList(),
              settings,
            );

            Widget list;
            if (snap.hasError) {
              list = ErrorState(snap.error);
            } else if (!snap.hasData) {
              list = const LoadingView();
            } else if (all.isEmpty) {
              list = const AdminEmpty('No service requests yet.');
            } else if (shown.isEmpty) {
              list = const AdminEmpty('No requests match your search / filter.', icon: LucideIcons.searchX);
            } else {
              list = ListView.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) =>
                    RequestCard(request: shown[i], technicians: technicians, settings: settings),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AdminPageTitle('Service Requests'),
                TextField(
                  decoration: const InputDecoration(
                    isDense: true,
                    prefixIcon: Icon(LucideIcons.search),
                    hintText: 'Search by request number (SR-1042), customer or issue',
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in [_all, _needsTech, ...RequestStatus.all])
                      ChoiceChip(
                        label: Text('$f (${all.where((r) => _matchesFilter(r, f)).length})'),
                        selected: _filter == f,
                        onSelected: (_) => setState(() => _filter = f),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final p in [_allPlans, PlanIds.premium, PlanIds.standard, PlanIds.basic, _noPlan])
                      ChoiceChip(
                        avatar: p == _allPlans || p == _noPlan ? null : Icon(planIcon(p), size: 16, color: planColor(p)),
                        label: Text(
                          '${p == _allPlans ? _allPlans : tierLabel(p == _noPlan ? '' : p)} '
                          '(${all.where((r) => _matchesFilter(r, _filter) && _matchesPlan(r, p)).length})',
                        ),
                        selected: _plan == p,
                        onSelected: (_) => setState(() => _plan = p),
                      ),
                    const SizedBox(width: 12),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: _sortPriority,
                          icon: Icon(LucideIcons.arrowDownWideNarrow, size: 18),
                          label: Text('Priority'),
                        ),
                        ButtonSegment(value: _sortNewest, icon: Icon(LucideIcons.clock, size: 18), label: Text('Newest')),
                      ],
                      selected: {_sort},
                      onSelectionChanged: (v) => setState(() => _sort = v.first),
                    ),
                  ],
                ),
                if (_sort == _sortPriority) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Open jobs first, then Premium, Standard, Basic / no plan, then the oldest booking. '
                    'Priority decides booking order only: technician capacity, urgent cases, location and '
                    'appointment times still apply.',
                    style: TextStyle(color: context.palette.muted, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                Expanded(
                  child: SectionCard(
                    title: _filter == _all ? 'All Requests' : '$_filter Requests',
                    expandChild: true,
                    child: list,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

// =====================================================
// ONE REQUEST CARD
// =====================================================

class RequestCard extends StatelessWidget {
  const RequestCard({super.key, required this.request, required this.technicians, this.settings});

  final ServiceRequest request;
  final List<TechnicianProfile> technicians;
  final CareSettings? settings;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final g = context.palette;
    final color = RequestStatus.color(r.status);

    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (r.isOnHold)
          BusyButton(
            icon: LucideIcons.calendarSync,
            label: r.returnVisitAt == null ? 'Schedule return visit' : 'Change return visit',
            onPressed: r.technicianId == null ? null : () => scheduleReturnVisit(context, r),
          )
        else if (r.isActive)
          OutlinedButton.icon(
            onPressed: () => confirmRequestTime(context, r),
            icon: const Icon(LucideIcons.calendarCheck, size: 18),
            label: Text(r.isConfirmed ? 'Change time' : 'Confirm time'),
          ),
        const SizedBox(width: 8),
        TextButton.icon(
          onPressed: () => showRequestDetails(context, r.id),
          icon: const Icon(LucideIcons.eye, size: 18),
          label: const Text('Details'),
        ),
      ],
    );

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
                backgroundColor: color.withValues(alpha: 0.15),
                child: Icon(RequestStatus.icon(r.status), color: color),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        RequestCodeBadge(r),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            r.customerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                        ),
                        if (r.subscriberPlanName.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          PlanBadge(planId: requestPlanId(r), planName: r.subscriberPlanName),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(r.issue, style: TextStyle(color: g.muted)),
                    if (r.location.isNotEmpty || r.createdAt != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (r.location.isNotEmpty) r.location,
                          if (r.createdAt != null) 'booked ${timeAgo(r.createdAt)}',
                        ].join('  •  '),
                        style: TextStyle(color: g.muted, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  RequestStatusPicker(request: r),
                  if (r.workStage.isNotEmpty && r.status == RequestStatus.assigned) ...[
                    const SizedBox(height: 4),
                    Text(r.workStage, style: TextStyle(color: g.muted, fontSize: 12)),
                  ],
                  if (r.isRescheduled) ...[
                    const SizedBox(height: 6),
                    const StatusBadge('Rescheduled', color: AppColors.success, icon: LucideIcons.calendarCheck),
                  ],
                  if (r.status == RequestStatus.completed && r.paymentStatus.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    StatusBadge(
                      r.quotationTotalSen == null || r.paymentStatus == RequestPayment.none
                          ? r.paymentStatus
                          : '${r.paymentStatus} • ${formatRM(r.quotationTotalSen!)}',
                      color: RequestPayment.color(r.paymentStatus),
                      icon: RequestPayment.icon(r.paymentStatus),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          RequestTimes(request: r),
          RequestNotices(request: r, settings: settings),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, c) {
              final picker = TechnicianPicker(request: r, technicians: technicians);
              if (c.maxWidth < 640) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [picker, const SizedBox(height: 8), actions],
                );
              }
              return Row(
                children: [
                  Icon(LucideIcons.hardHat, size: 18, color: g.muted),
                  const SizedBox(width: 8),
                  Text('Technician:', style: TextStyle(color: g.muted)),
                  const SizedBox(width: 10),
                  Expanded(child: picker),
                  const SizedBox(width: 12),
                  actions,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
