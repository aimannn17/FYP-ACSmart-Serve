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
//   * Recently completed my last finished jobs
// A "This week" strip on top shows how many jobs each of the next 7
// days has, so the page never looks empty.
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
        final done = jobs.where((r) => r.status == RequestStatus.completed).toList()
          ..sort((a, b) => (b.completedAt ?? b.updatedAt ?? DateTime(2000)).compareTo(a.completedAt ?? a.updatedAt ?? DateTime(2000)));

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
            _weekStrip(context, active, today),
            const SizedBox(height: 6),
            ...[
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
                _emptyLine(context, active.isEmpty ? tr('No jobs waiting for a time.') : tr('Every active job has a confirmed time.'))
              else
                for (final r in unconfirmed) _job(context, r, showConfirm: true),
              _sectionTitle(context, tr('Recently completed'), tr('Your last finished jobs'), AppColors.statusApproved),
              if (done.isEmpty)
                _emptyLine(context, tr('No completed jobs yet.'))
              else
                for (final r in done.take(3)) _job(context, r),
            ],
          ],
        );
      },
    );
  }

  /// The next 7 days, each with the number of my active jobs on that day
  /// (confirmed time, or the customer's preferred time).
  Widget _weekStrip(BuildContext context, List<ServiceRequest> active, DateTime today) {
    const short = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final p = context.palette;
    final days = [for (var i = 0; i < 7; i++) today.add(Duration(days: i))];
    int countOn(DateTime day) => active.where((r) {
          final t = r.appointmentOrPreferred;
          return t != null && isSameDay(t, day);
        }).length;
    final week = days.fold<int>(0, (sum, d) => sum + countOn(d));

    return AppCard(
      hoverEffect: false,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.calendarDays, color: p.accent, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(tr('This week'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
              Text(tr('{n} job(s)', {'n': week}), style: TextStyle(color: p.muted, fontSize: 13)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final d in days)
                Expanded(
                  child: Builder(builder: (context) {
                    final n = countOn(d);
                    final isToday = isSameDay(d, today);
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: isToday ? p.accent.withValues(alpha: 0.18) : p.border.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: isToday ? p.accent : Colors.transparent),
                      ),
                      child: Column(
                        children: [
                          Text(short[d.weekday - 1], style: TextStyle(fontSize: 11, color: p.muted)),
                          const SizedBox(height: 2),
                          Text('${d.day}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: isToday ? p.accent : null)),
                          const SizedBox(height: 4),
                          Container(
                            width: 20,
                            height: 20,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: n > 0 ? AppColors.success : Colors.transparent,
                            ),
                            child: Text(
                              n > 0 ? '$n' : '–',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: n > 0 ? Colors.white : p.muted),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
            ],
          ),
        ],
      ),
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
