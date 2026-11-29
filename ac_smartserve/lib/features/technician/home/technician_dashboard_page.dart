import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/jobs/job_details_screen.dart';
import 'package:ac_smartserve/features/technician/reports/customer_feedback_page.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

/// Technician "Dashboard" (shell page, content only):
/// counts, my average rating, the next job and quick links.
class TechnicianDashboardPage extends StatelessWidget {
  const TechnicianDashboardPage({super.key, required this.userName});

  final String userName;

  static String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return tr('Good morning');
    if (h < 18) return tr('Good afternoon');
    return tr('Good evening');
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder<List<ServiceRequest>>(
      stream: myJobs,
      builder: (context, jobs) {
        final g = context.palette;
        final now = DateTime.now();
        final active = jobs.where((r) => r.isActive).toList()..sort(compareByTime);
        final today = active.where((r) {
          final t = r.appointmentOrPreferred;
          return t != null && isSameDay(t, now);
        }).length;
        final completed = jobs.where((r) => r.status == RequestStatus.completed).length;

        // The next job: a job already being worked on first, otherwise
        // the earliest appointment (or preferred time).
        final working = active.where((r) => r.status == RequestStatus.inProgress).toList();
        final next = working.isNotEmpty ? working.first : (active.isEmpty ? null : active.first);

        return PageBody(
          children: [
            PageHeader(title: '${_greeting()}, ${userName.split(' ').first}', subtitle: tr('Here is your work for {date}.', {'date': formatDate(now)})),
            TileGrid(
              minTileWidth: 150,
              children: [
                StatCard(
                  title: tr('Active jobs'),
                  value: '${active.length}',
                  icon: LucideIcons.clipboardList,
                  color: AppColors.statusAssigned,
                  onTap: () => RoleShell.go(context, 'My Jobs'),
                ),
                StatCard(
                  title: tr('Today'),
                  value: '$today',
                  icon: LucideIcons.calendarCheck,
                  color: AppColors.statusApproved,
                  onTap: () => RoleShell.go(context, 'Scheduling'),
                ),
                StatCard(
                  title: tr('Completed'),
                  value: '$completed',
                  icon: LucideIcons.circleCheckBig,
                  color: AppColors.success,
                  onTap: () => RoleShell.go(context, 'History'),
                ),
                LiveBuilder<List<FeedbackEntry>>(
                  stream: () => FeedbackService.forTechnician(currentUid),
                  onError: (context, e) => StatCard(title: tr('My rating'), value: '–', icon: Icons.star_rounded, color: AppColors.warning),
                  builder: (context, list) {
                    final s = RatingSummary(list);
                    return StatCard(
                      title: s.count == 0 ? tr('My rating (none yet)') : tr('My rating ({n})', {'n': s.count}),
                      value: s.count == 0 ? '–' : '${s.averageLabel} ★',
                      icon: Icons.star_rounded,
                      color: Colors.amber.shade700,
                      // Straight to the Customer Feedback page (not Settings first).
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => AppPage(title: tr('Customer Feedback'), body: const CustomerFeedbackPage())),
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(child: Text(tr('Next job'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
                TextButton(onPressed: () => RoleShell.go(context, 'My Jobs'), child: Text(tr('View all'))),
              ],
            ),
            const SizedBox(height: 8),
            if (next == null)
              AppCard(
                hoverEffect: false,
                child: Row(
                  children: [
                    Icon(LucideIcons.coffee, color: g.muted),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(tr('No active jobs right now. New jobs from the admin will show up here.'), style: TextStyle(color: g.muted)),
                    ),
                  ],
                ),
              )
            else
              JobCard(
                request: next,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailsScreen(requestId: next.id))),
                footer: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(nextStepText(next), style: TextStyle(color: g.muted, fontSize: 13)),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailsScreen(requestId: next.id))),
                      icon: const Icon(LucideIcons.externalLink),
                      label: Text(tr('Open job')),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 24),
            Text(tr('Quick links'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TileGrid(
              minTileWidth: 150,
              children: [
                _QuickLink(icon: LucideIcons.calendarDays, label: 'Scheduling'),
                _QuickLink(icon: LucideIcons.clipboardList, label: 'My Jobs'),
                _QuickLink(icon: LucideIcons.banknote, label: 'Payments'),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _QuickLink extends StatelessWidget {
  const _QuickLink({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      onTap: () => RoleShell.go(context, label),
      child: Row(
        children: [
          Icon(icon, color: g.accent),
          const SizedBox(width: 10),
          // label is the menu ID (English); only the shown text is translated.
          Expanded(child: Text(tr(label), style: const TextStyle(fontWeight: FontWeight.w600))),
          Icon(LucideIcons.chevronRight, color: g.muted, size: 20),
        ],
      ),
    );
  }
}
