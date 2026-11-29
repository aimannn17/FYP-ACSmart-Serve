import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/technician_widgets.dart';

/// "Customer Feedback" page inside the technician shell (content only).
/// Ratings customers gave me (feedback where technicianId == me),
/// with the average and how many of each star.
class CustomerFeedbackPage extends StatelessWidget {
  const CustomerFeedbackPage({super.key});

  @override
  Widget build(BuildContext context) {
    return LiveBuilder<List<FeedbackEntry>>(
      stream: () => FeedbackService.forTechnician(currentUid),
      builder: (context, list) {
        final summary = RatingSummary(list);
        return PageBody(
          children: [
            PageHeader(title: tr('Customer Feedback'), subtitle: tr('What customers said about your service.')),
            RatingSummaryCard(summary: summary),
            const SizedBox(height: 16),
            if (list.isEmpty)
              EmptyState(
                icon: LucideIcons.star,
                title: tr('No ratings yet'),
                message: tr('Customers can rate a job after you submit its service report.'),
              )
            else
              for (final f in list) _FeedbackTile(f),
          ],
        );
      },
    );
  }
}

/// Big average + a bar for each star (5 at the top).
class RatingSummaryCard extends StatelessWidget {
  const RatingSummaryCard({super.key, required this.summary});
  final RatingSummary summary;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final s = summary;
    return AppCard(
      hoverEffect: false,
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Column(
              children: [
                Text(s.averageLabel, style: const TextStyle(fontSize: 40, fontWeight: FontWeight.bold)),
                StarRating(value: s.average.round(), size: 18),
                const SizedBox(height: 4),
                Text(s.count == 1 ? tr('1 rating') : tr('{n} ratings', {'n': s.count}), style: TextStyle(color: g.muted, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              children: [
                for (var star = 5; star >= 1; star--)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        SizedBox(width: 14, child: Text('$star', style: const TextStyle(fontSize: 12))),
                        const Icon(Icons.star_rounded, size: 14, color: AppColors.warning),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              minHeight: 8,
                              value: s.count == 0 ? 0 : s.perStar[star - 1] / s.count,
                              color: AppColors.warning,
                              backgroundColor: g.border,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 24,
                          child: Text('${s.perStar[star - 1]}', textAlign: TextAlign.right, style: TextStyle(color: g.muted, fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedbackTile extends StatelessWidget {
  const _FeedbackTile(this.f);
  final FeedbackEntry f;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AppCard(
      hoverEffect: false,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StarRating(value: f.rating, size: 20),
              const Spacer(),
              if (f.edited)
                Tooltip(
                  message: f.editedAt == null ? tr('Edited') : tr('Edited {date}', {'date': formatDateTime(f.editedAt!)}),
                  child: StatusBadge(tr('Edited'), color: Colors.blueGrey, icon: LucideIcons.pencil),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            f.comment.isEmpty ? tr('No comment.') : '"${f.comment}"',
            style: TextStyle(height: 1.4, fontStyle: f.comment.isEmpty ? FontStyle.italic : FontStyle.normal, color: f.comment.isEmpty ? g.muted : null),
          ),
          const SizedBox(height: 8),
          Text(
            [
              f.customerName,
              tr(f.service),
              if (f.requestCode.isNotEmpty) f.requestCode,
              if (f.createdAt != null) formatDate(f.createdAt!),
            ].join(' • '),
            style: TextStyle(color: g.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
