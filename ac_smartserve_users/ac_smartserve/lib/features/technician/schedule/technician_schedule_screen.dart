import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/jobs/job_details_screen.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

// =====================================================
// SCHEDULING (technician shell page, content only)
// My active jobs grouped by day. The day comes from real dates
// (appointmentOrPreferred + isSameDay), not from comparing text.
//   * Overdue            confirmed for a day that has already passed
//   * Today              confirmed for today
//   * Upcoming           confirmed for a later day, one group per day
//   * Not yet confirmed  only the customer's PREFERRED time is known
// =====================================================

class TechnicianScheduleScreen extends StatelessWidget {
  const TechnicianScheduleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return LiveBuilder<List<ServiceRequest>>(
      stream: myJobs,
      builder: (context, jobs) {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final active = jobs.where((r) => r.isActive).toList()..sort(compareByTime);

        final confirmed = active.where((r) => r.isConfirmed).toList();
        final unconfirmed = active.where((r) => !r.isConfirmed).toList();

        final overdue = <ServiceRequest>[];
        final todays = <ServiceRequest>[];
        // Upcoming jobs, one list per day (kept in date order).
        final upcoming = <DateTime, List<ServiceRequest>>{};
        for (final r in confirmed) {
          final t = r.appointmentOrPreferred!;
          if (isSameDay(t, now)) {
            todays.add(r);
          } else if (t.isBefore(today)) {
            overdue.add(r);
          } else {
            upcoming.putIfAbsent(DateTime(t.year, t.month, t.day), () => []).add(r);
          }
        }

        return PageBody(
          children: [
            PageHeader(
              title: tr('Scheduling'),
              subtitle: tr('Today is {date}. {today} job(s) today, {waiting} waiting for a confirmed time.',
                  {'date': formatDate(now), 'today': todays.length, 'waiting': unconfirmed.length}),
            ),
            NoticeBox(
              text: tr('"Confirmed" is the agreed appointment. "Preferred" is only what the customer asked for – please confirm a time so the customer knows when you are coming.'),
            ),
            const SizedBox(height: 16),
            if (active.isEmpty)
              EmptyState(icon: LucideIcons.calendarCheck, title: tr('Nothing scheduled'), message: tr('You have no active jobs.'))
            else ...[
              if (overdue.isNotEmpty) ...[
                _sectionTitle(context, tr('Overdue'), tr('Confirmed for an earlier day but not finished'), AppColors.danger),
                for (final r in overdue) _job(context, r),
              ],
              _sectionTitle(context, tr('Today'), formatDate(now), AppColors.success),
              if (todays.isEmpty)
                _emptyLine(context, tr('No confirmed jobs today.'))
              else
                for (final r in todays) _job(context, r),
              _sectionTitle(context, tr('Upcoming'), tr('Confirmed for a later day'), context.palette.accent),
              if (upcoming.isEmpty)
                _emptyLine(context, tr('No upcoming confirmed jobs.'))
              else
                for (final day in upcoming.keys) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8, top: 4),
                    child: Text(_dayLabel(day, today), style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  for (final r in upcoming[day]!) _job(context, r),
                ],
              _sectionTitle(context, tr('Not yet confirmed'), tr('Only the customer\'s preferred time is known'), AppColors.warning),
              if (unconfirmed.isEmpty)
                _emptyLine(context, tr('Every active job has a confirmed time.'))
              else
                for (final r in unconfirmed) _job(context, r, showConfirm: true),
            ],
          ],
        );
      },
    );
  }

  static String _dayLabel(DateTime day, DateTime today) {
    const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final tomorrow = today.add(const Duration(days: 1));
    final name = isSameDay(day, tomorrow) ? tr('Tomorrow') : tr(weekdays[day.weekday - 1]);
    return '$name, ${formatDate(day)}';
  }

  Widget _sectionTitle(BuildContext context, String title, String subtitle, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 10),
      child: Row(
        children: [
          Container(width: 4, height: 34, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                Text(subtitle, style: TextStyle(color: context.palette.muted, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyLine(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12, left: 14),
        child: Text(text, style: TextStyle(color: context.palette.muted)),
      );

  Widget _job(BuildContext context, ServiceRequest r, {bool showConfirm = false}) {
    return JobCard(
      request: r,
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailsScreen(requestId: r.id))),
      footer: !showConfirm
          ? null
          : r.waitingForTechnicianAnswer
              ? Text(tr('Accept the job first, then confirm the time.'), style: TextStyle(color: context.palette.muted, fontSize: 13))
              : availableJobActions(r).contains(JobAction.confirm)
                  ? JobActions(request: r, only: const {JobAction.confirm}, feedbackContext: context)
                  : null,
    );
  }
}
