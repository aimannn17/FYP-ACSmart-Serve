import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/jobs/job_details_screen.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

/// All jobs I have completed, newest first. Opened from Service Reports.
/// Uses the same "where technicianId == me" query as every other
/// technician page and filters / sorts in Dart (no orderBy, so no
/// composite index is needed).
class CompletedJobsScreen extends StatelessWidget {
  const CompletedJobsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: tr('Completed Jobs'),
      body: LiveBuilder<List<ServiceRequest>>(
        stream: myJobs,
        builder: (context, jobs) {
          final g = context.palette;
          final done = jobs.where((r) => r.status == RequestStatus.completed).toList()
            ..sort((a, b) => (b.completedAt ?? b.createdAt ?? DateTime(2000)).compareTo(a.completedAt ?? a.createdAt ?? DateTime(2000)));
          return PageBody(
            children: [
              PageHeader(title: tr('Completed Services'), subtitle: tr('{n} job(s) completed by you', {'n': done.length})),
              if (done.isEmpty)
                EmptyState(icon: LucideIcons.circleCheckBig, title: tr('No completed jobs yet'), message: tr('Jobs you finish will show up here.'))
              else
                for (final r in done)
                  AppCard(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(16),
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailsScreen(requestId: r.id))),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundColor: AppColors.success.withValues(alpha: 0.15),
                          child: const Icon(LucideIcons.circleCheck, color: AppColors.success),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tr(r.issue), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                              const SizedBox(height: 3),
                              Text('${r.code} • ${r.customerName}', style: TextStyle(color: g.muted, fontSize: 13)),
                              Text(
                                r.completedAt == null ? r.dateLabel : tr('Completed {date}', {'date': formatDateTime(r.completedAt!)}),
                                style: TextStyle(color: g.muted, fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        StatusBadge.request(r),
                      ],
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}
