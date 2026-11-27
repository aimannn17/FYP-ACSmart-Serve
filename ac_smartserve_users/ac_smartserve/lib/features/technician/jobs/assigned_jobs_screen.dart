import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/jobs/job_details_screen.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

/// "My Jobs" page inside the technician shell (content only).
/// Tap a job to open Job Details: Accept / Reject is at the top there,
/// so the technician reads the details first, and Update Status is
/// there too.
/// Shows my ACTIVE jobs (Assigned / On The Way / In Progress / On Hold):
/// jobs that still need my answer first, then the rest by appointment
/// time (an On Hold job by its return visit).
class AssignedJobsScreen extends StatefulWidget {
  const AssignedJobsScreen({super.key});

  @override
  State<AssignedJobsScreen> createState() => _AssignedJobsScreenState();
}

class _AssignedJobsScreenState extends State<AssignedJobsScreen> {
  // 'all' | 'answer' | 'progress' | 'hold'
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    return LiveBuilder<List<ServiceRequest>>(
      stream: myJobs,
      builder: (context, jobs) {
        final active = jobs.where((r) => r.isActive).toList()
          ..sort((a, b) {
            // Jobs waiting for my answer go to the top.
            if (a.waitingForTechnicianAnswer != b.waitingForTechnicianAnswer) {
              return a.waitingForTechnicianAnswer ? -1 : 1;
            }
            return compareByTime(a, b);
          });
        final answerCount = active.where((r) => r.waitingForTechnicianAnswer).length;
        final progressCount = active.where((r) => r.status == RequestStatus.inProgress).length;
        final holdCount = active.where((r) => r.isOnHold).length;
        final shown = active.where((r) {
          if (_filter == 'answer') return r.waitingForTechnicianAnswer;
          if (_filter == 'progress') return r.status == RequestStatus.inProgress;
          if (_filter == 'hold') return r.isOnHold;
          return true;
        }).toList();

        return PageBody(
          children: [
            PageHeader(
              title: tr('My Jobs'),
              subtitle: active.isEmpty ? tr('No active jobs right now.') : tr('{n} active job(s). Tap one to see the details, accept or reject it, or update its status.', {'n': active.length}),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(label: Text(tr('All ({n})', {'n': active.length})), selected: _filter == 'all', onSelected: (_) => setState(() => _filter = 'all')),
                ChoiceChip(
                  label: Text(tr('Needs your answer ({n})', {'n': answerCount})),
                  selected: _filter == 'answer',
                  onSelected: (_) => setState(() => _filter = 'answer'),
                ),
                ChoiceChip(
                  label: Text(tr('In progress ({n})', {'n': progressCount})),
                  selected: _filter == 'progress',
                  onSelected: (_) => setState(() => _filter = 'progress'),
                ),
                ChoiceChip(
                  label: Text(tr('On hold ({n})', {'n': holdCount})),
                  selected: _filter == 'hold',
                  onSelected: (_) => setState(() => _filter = 'hold'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (shown.isEmpty)
              EmptyState(
                icon: LucideIcons.clipboardList,
                title: active.isEmpty ? tr('No jobs assigned to you') : tr('Nothing in this filter'),
                message: active.isEmpty ? tr('When the admin gives you a job, it appears here and you get a notification.') : '',
              )
            else
              for (final r in shown)
                JobCard(
                  request: r,
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailsScreen(requestId: r.id))),
                ),
          ],
        );
      },
    );
  }
}
