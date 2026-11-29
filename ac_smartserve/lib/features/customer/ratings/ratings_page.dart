import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/ratings/widgets/rating_dialog.dart';

// =====================================================
// RATINGS / FEEDBACK
// My completed jobs, each with my rating (feedback/{requestId}) or a
// "Rate" button. One rating per job; it can be edited later.
// =====================================================

class RatingsPage extends StatefulWidget {
  const RatingsPage({super.key});

  @override
  State<RatingsPage> createState() => _RatingsPageState();
}

class _RatingsPageState extends State<RatingsPage> {
  late final Stream<List<ServiceRequest>> _requests = RequestService.forCustomer(currentUid);
  late final Stream<List<FeedbackEntry>> _feedback = FeedbackService.byCustomer(currentUid);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ServiceRequest>>(
      stream: _requests,
      builder: (context, reqSnap) {
        if (reqSnap.hasError) return ErrorState(reqSnap.error);
        if (!reqSnap.hasData) return const LoadingView();
        final completed = reqSnap.data!.where((r) => r.status == RequestStatus.completed).toList()
          ..sort((a, b) => (b.completedAt ?? b.createdAt ?? DateTime(2000)).compareTo(a.completedAt ?? a.createdAt ?? DateTime(2000)));

        return StreamBuilder<List<FeedbackEntry>>(
          stream: _feedback,
          builder: (context, fbSnap) {
            if (fbSnap.hasError) return ErrorState(fbSnap.error);
            if (!fbSnap.hasData) return const LoadingView();
            final byRequest = {for (final f in fbSnap.data!) f.requestId: f};
            final rateable = completed.where(canRate).toList();
            final rated = rateable.where((r) => byRequest.containsKey(r.id)).length;

            return PageBody(
              children: [
                PageHeader(
                  title: tr('Ratings / Feedback'),
                  subtitle: completed.isEmpty
                      ? tr('Rate your technician after a job is completed.')
                      : tr('You rated {rated} of {total} job(s).', {'rated': rated, 'total': rateable.length}),
                ),
                NoticeBox(
                  icon: LucideIcons.star,
                  text: '${tr(ratingPolicyText)} ${tr('Only completed jobs with a technician can be rated.')}',
                ),
                const SizedBox(height: 14),
                if (completed.isEmpty)
                  EmptyState(
                    icon: LucideIcons.star,
                    title: tr('Nothing to rate yet'),
                    message: tr('When a service is completed it will appear here so you can rate it.'),
                  )
                else
                  for (final r in completed) _tile(context, r, byRequest[r.id]),
              ],
            );
          },
        );
      },
    );
  }

  Widget _tile(BuildContext context, ServiceRequest r, FeedbackEntry? f) {
    final g = context.palette;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      onTap: () => openRequestDetails(context, r.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              RequestCodeBadge(r),
              const SizedBox(width: 8),
              Expanded(child: Text(tr(r.issue), style: const TextStyle(fontWeight: FontWeight.bold))),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              tr('Technician: {name}', {'name': r.technicianName ?? tr('none')}),
              if (r.completedAt != null) tr('Completed {date}', {'date': formatDate(r.completedAt!)}),
            ].join(' • '),
            style: TextStyle(color: g.muted, fontSize: 13),
          ),
          const SizedBox(height: 10),
          if (!canRate(r))
            Text(tr('This job had no technician, so it cannot be rated.'), style: TextStyle(color: g.muted, fontSize: 13))
          else if (f == null)
            FilledButton.icon(
              onPressed: () => showRatingDialog(context, r),
              icon: const Icon(LucideIcons.star),
              label: Text(tr('Rate')),
            )
          else ...[
            // Wrap (not Row) so it moves to a second line on small phones.
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                StarRating(value: f.rating, size: 22),
                if (f.edited) StatusBadge(tr('Edited'), icon: LucideIcons.pencil),
                TextButton.icon(
                  onPressed: () => showRatingDialog(context, r, existing: f),
                  icon: const Icon(LucideIcons.pencil, size: 18),
                  label: Text(tr('Edit')),
                ),
              ],
            ),
            if (f.comment.isNotEmpty) Text('"${f.comment}"', style: const TextStyle(fontStyle: FontStyle.italic)),
            Text(
              [
                if (f.createdAt != null) tr('Rated {date}', {'date': formatDate(f.createdAt!)}),
                if (f.editedAt != null) tr('edited {date}', {'date': formatDate(f.editedAt!)}),
              ].join(', '),
              style: TextStyle(color: g.muted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}
