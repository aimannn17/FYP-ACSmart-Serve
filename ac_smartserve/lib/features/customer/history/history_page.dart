import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/services/widgets/request_card.dart';
import 'package:ac_smartserve/features/customer/ratings/widgets/rating_dialog.dart';
import 'package:ac_smartserve/features/customer/history/digital_report_history_screen.dart';
import 'package:ac_smartserve/features/customer/history/digital_report_screen.dart';

// =====================================================
// HISTORY / REPORTS
//  * Past services: my completed and cancelled requests, plus a
//    "Return visits" filter for jobs that needed more than one visit
//    (including jobs on hold right now)
//  * Digital reports: the reports technicians wrote for me
// =====================================================

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  bool _showReports = false;

  @override
  Widget build(BuildContext context) {
    return PageBody(
      children: [
        PageHeader(title: tr('History / Reports'), subtitle: tr('Your past services and their digital reports.')),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(tr('Past services')), icon: const Icon(LucideIcons.history)),
              ButtonSegment(value: true, label: Text(tr('Digital reports')), icon: const Icon(LucideIcons.fileText)),
            ],
            selected: {_showReports},
            onSelectionChanged: (s) => setState(() => _showReports = s.first),
          ),
        ),
        const SizedBox(height: 16),
        if (_showReports) const DigitalReportHistoryScreen() else const _PastServices(),
      ],
    );
  }
}

class _PastServices extends StatefulWidget {
  const _PastServices();

  @override
  State<_PastServices> createState() => _PastServicesState();
}

class _PastServicesState extends State<_PastServices> {
  late final Stream<List<ServiceRequest>> _requests = RequestService.forCustomer(currentUid);
  late final Stream<List<ReportDoc>> _reports = CustomerReports.mine(currentUid);

  /// 'all' (completed + cancelled), 'completed', 'visits', 'cancelled'
  String _filter = 'all';

  bool _matches(ServiceRequest r) {
    switch (_filter) {
      case 'completed':
        return r.status == RequestStatus.completed;
      case 'visits':
        return r.isOnHold || r.visitCount > 1;
      case 'cancelled':
        return r.status == RequestStatus.cancelled;
      default:
        return !r.isActive;
    }
  }

  Widget _filters() {
    final options = [
      ('all', tr('All')),
      ('completed', tr('Completed')),
      ('visits', tr('Return visits')),
      ('cancelled', tr('Cancelled')),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final o in options)
            ChoiceChip(label: Text(o.$2), selected: _filter == o.$1, onSelected: (_) => setState(() => _filter = o.$1)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return StreamBuilder<List<ServiceRequest>>(
      stream: _requests,
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final past = snap.data!.where(_matches).toList();
        if (past.isEmpty) {
          return Column(
            children: [
              _filters(),
              _filter == 'visits'
                  ? EmptyState(
                      icon: LucideIcons.calendarSync,
                      title: tr('No return visits'),
                      message: tr('Jobs that needed more than one visit appear here.'),
                    )
                  : EmptyState(
                      icon: LucideIcons.history,
                      title: tr('No past services yet'),
                      message: tr('Completed and cancelled requests appear here.'),
                    ),
            ],
          );
        }
        // Which completed requests have a report I can read?
        return StreamBuilder<List<ReportDoc>>(
          stream: _reports,
          builder: (context, repSnap) {
            final linked = {for (final rep in repSnap.data ?? const <ReportDoc>[]) rep.requestId};
            return Column(
              children: [
                _filters(),
                for (final r in past)
                  RequestCard(
                    request: r,
                    footer: r.status != RequestStatus.completed
                        ? (r.visitCount > 1 || r.isOnHold ? _visitsLine(context, r) : null)
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (r.visitCount > 1) _visitsLine(context, r),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () => Navigator.push(
                                      context,
                                      MaterialPageRoute(builder: (_) => DigitalReportScreen(requestId: r.id)),
                                    ),
                                    icon: const Icon(LucideIcons.fileText, size: 18),
                                    label: Text(tr('View report')),
                                  ),
                                  RateButton(request: r),
                                ],
                              ),
                              if (repSnap.hasData && !linked.contains(r.id))
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    tr('No report linked to your account for this job. If it was completed before the app update, ask the admin to link old reports.'),
                                    style: TextStyle(color: g.muted, fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _visitsLine(BuildContext context, ServiceRequest r) {
    final visits = r.visitCount;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          const Icon(LucideIcons.calendarSync, size: 16, color: AppColors.statusOnHold),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              r.isOnHold
                  ? tr('On hold after visit {n}. Open the request to see why.', {'n': visits})
                  : tr('Finished in {n} visits. Open the request to see each visit.', {'n': visits}),
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}
