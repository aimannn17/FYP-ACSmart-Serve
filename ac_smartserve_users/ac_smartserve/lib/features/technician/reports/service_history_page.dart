import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/jobs/job_details_screen.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

// =====================================================
// SERVICE HISTORY (technician)
// Every job I worked on that is finished or paused: completed jobs
// (with their payment status), jobs On Hold, and jobs that needed a
// return visit. Tap one for its details, visits, report and quotation.
// Same "where technicianId == me" query as the other technician pages.
// =====================================================

class TechnicianServiceHistoryPage extends StatefulWidget {
  const TechnicianServiceHistoryPage({super.key});

  @override
  State<TechnicianServiceHistoryPage> createState() => _TechnicianServiceHistoryPageState();
}

class _TechnicianServiceHistoryPageState extends State<TechnicianServiceHistoryPage> {
  // 'all' | 'completed' | 'hold' | 'return'
  String _filter = 'all';

  DateTime _when(ServiceRequest r) => r.completedAt ?? r.heldAt ?? r.updatedAt ?? r.createdAt ?? DateTime(2000);

  @override
  Widget build(BuildContext context) {
    return LiveBuilder<List<ServiceRequest>>(
      stream: myJobs,
      builder: (context, jobs) {
        final g = context.palette;
        final history = jobs.where((r) => r.status == RequestStatus.completed || r.isOnHold || r.visitCount > 1).toList()
          ..sort((a, b) => _when(b).compareTo(_when(a)));
        final completed = history.where((r) => r.status == RequestStatus.completed).length;
        final onHold = history.where((r) => r.isOnHold).length;
        final returns = history.where((r) => r.visitCount > 1).length;
        final shown = history.where((r) {
          if (_filter == 'completed') return r.status == RequestStatus.completed;
          if (_filter == 'hold') return r.isOnHold;
          if (_filter == 'return') return r.visitCount > 1;
          return true;
        }).toList();

        return PageBody(
          children: [
            PageHeader(
              title: tr('Service History'),
              subtitle: tr('Completed jobs, jobs on hold and return visits.'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(label: Text(tr('All ({n})', {'n': history.length})), selected: _filter == 'all', onSelected: (_) => setState(() => _filter = 'all')),
                ChoiceChip(
                  label: Text(tr('Completed ({n})', {'n': completed})),
                  selected: _filter == 'completed',
                  onSelected: (_) => setState(() => _filter = 'completed'),
                ),
                ChoiceChip(label: Text(tr('On hold ({n})', {'n': onHold})), selected: _filter == 'hold', onSelected: (_) => setState(() => _filter = 'hold')),
                ChoiceChip(
                  label: Text(tr('Return visits ({n})', {'n': returns})),
                  selected: _filter == 'return',
                  onSelected: (_) => setState(() => _filter = 'return'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (shown.isEmpty)
              EmptyState(
                icon: LucideIcons.history,
                title: history.isEmpty ? tr('No service history yet') : tr('Nothing in this filter'),
                message: history.isEmpty ? tr('Jobs you complete or put on hold will show up here.') : '',
              )
            else
              for (final r in shown)
                JobCard(
                  request: r,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailsScreen(requestId: r.id))),
                  footer: Row(
                    children: [
                      Expanded(
                        child: Text(
                          r.status == RequestStatus.completed && r.completedAt != null
                              ? tr('Completed {date}', {'date': formatDateTime(r.completedAt!)})
                              : r.isOnHold && r.holdReason.isNotEmpty
                                  ? tr('On hold: {reason}', {'reason': tr(r.holdReason)})
                                  : tr('Visit {n}', {'n': r.visitCount}),
                          style: TextStyle(color: g.muted, fontSize: 13),
                        ),
                      ),
                      if (r.paymentStatus.isNotEmpty) PaymentStatusChip(r.paymentStatus),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}
