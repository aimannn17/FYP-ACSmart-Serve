import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/modules/service_requests/request_widgets.dart';

// =====================================================
// RATINGS & FEEDBACK PAGE
// Customers rate a job once it is completed (one rating per job, they
// may edit it later -> "Edited"). The admin can read everything and
// delete an entry (for example an abusive comment). Nobody else can.
// =====================================================

class RatingsView extends StatefulWidget {
  const RatingsView({super.key});

  @override
  State<RatingsView> createState() => _RatingsViewState();
}

class _RatingsViewState extends State<RatingsView> {
  /// '' = all technicians.
  String _techFilter = '';

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FeedbackEntry>>(
      stream: FeedbackService.all(),
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final all = snap.data!;
        final overall = RatingSummary(all);

        // Group by technician.
        final byTech = <String, List<FeedbackEntry>>{};
        for (final f in all) {
          byTech.putIfAbsent(f.technicianId, () => []).add(f);
        }
        final techRows = byTech.entries.toList()
          ..sort((a, b) => RatingSummary(b.value).average.compareTo(RatingSummary(a.value).average));

        final shown = _techFilter.isEmpty ? all : all.where((f) => f.technicianId == _techFilter).toList();

        return ListView(
          children: [
            const AdminPageTitle('Ratings & Feedback', subtitle: 'What customers said after each completed job.'),
            TileGrid(
              minTileWidth: 210,
              children: [
                StatCard(
                  title: 'Average rating',
                  value: '${overall.averageLabel} ★',
                  icon: Icons.star_rounded,
                  color: Colors.amber.shade700,
                ),
                StatCard(title: 'Ratings received', value: '${overall.count}', icon: LucideIcons.messageSquareText),
                StatCard(title: 'Technicians rated', value: '${byTech.length}', icon: LucideIcons.hardHat),
                StatCard(
                  title: 'Low ratings (1–2★)',
                  value: '${overall.perStar[0] + overall.perStar[1]}',
                  icon: LucideIcons.frown,
                  color: (overall.perStar[0] + overall.perStar[1]) > 0 ? AppColors.danger : null,
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (all.isEmpty)
              const SectionCard(
                title: 'Feedback',
                child: AdminEmpty(
                  'No ratings yet. Customers can rate a job after it is completed.',
                  icon: LucideIcons.star,
                ),
              )
            else ...[
              LayoutBuilder(
                builder: (context, c) {
                  final dist = SectionCard(
                    title: 'Star breakdown',
                    child: _StarBars(summary: overall),
                  );
                  final table = SectionCard(title: 'Per technician', child: _techTable(context, techRows));
                  if (c.maxWidth < 800) return Column(children: [dist, const SizedBox(height: 20), table]);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: dist),
                      const SizedBox(width: 20),
                      Expanded(flex: 3, child: table),
                    ],
                  );
                },
              ),
              const SizedBox(height: 20),
              SectionCard(
                title: _techFilter.isEmpty
                    ? 'All feedback (${shown.length})'
                    : 'Feedback for ${shown.isEmpty ? 'technician' : shown.first.technicianName} (${shown.length})',
                trailing: _techFilter.isEmpty
                    ? null
                    : TextButton.icon(
                        onPressed: () => setState(() => _techFilter = ''),
                        icon: const Icon(LucideIcons.x, size: 18),
                        label: const Text('Show all'),
                      ),
                child: Column(children: [for (final f in shown) _FeedbackTile(entry: f)]),
              ),
            ],
            const SizedBox(height: 10),
          ],
        );
      },
    );
  }

  Widget _techTable(BuildContext context, List<MapEntry<String, List<FeedbackEntry>>> rows) {
    final g = context.palette;
    final head = TextStyle(fontSize: 12, color: g.muted, fontWeight: FontWeight.bold);
    return Column(
      children: [
        Row(
          children: [
            Expanded(flex: 4, child: Text('Technician', style: head)),
            Expanded(flex: 3, child: Text('Average', style: head)),
            Expanded(
              flex: 2,
              child: Text('Ratings', style: head, textAlign: TextAlign.right),
            ),
          ],
        ),
        Divider(color: g.border),
        for (final e in rows)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _techFilter = e.key),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      e.value.first.technicianName,
                      style: TextStyle(fontWeight: FontWeight.w600, color: _techFilter == e.key ? g.accent : null),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        const Icon(Icons.star_rounded, color: AppColors.warning, size: 18),
                        const SizedBox(width: 4),
                        Text(RatingSummary(e.value).averageLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  Expanded(flex: 2, child: Text('${e.value.length}', textAlign: TextAlign.right)),
                ],
              ),
            ),
          ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: Text('Tap a technician to see only their feedback.', style: TextStyle(color: g.muted, fontSize: 12)),
        ),
      ],
    );
  }
}

class _StarBars extends StatelessWidget {
  const _StarBars({required this.summary});
  final RatingSummary summary;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final max = summary.perStar.fold<int>(0, (a, b) => a > b ? a : b);
    return Column(
      children: [
        for (var star = 5; star >= 1; star--)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 34,
                  child: Text('$star★', style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      minHeight: 10,
                      value: max == 0 ? 0 : summary.perStar[star - 1] / max,
                      backgroundColor: g.border,
                      color: AppColors.warning,
                    ),
                  ),
                ),
                SizedBox(width: 36, child: Text('${summary.perStar[star - 1]}', textAlign: TextAlign.right)),
              ],
            ),
          ),
      ],
    );
  }
}

class _FeedbackTile extends StatelessWidget {
  const _FeedbackTile({required this.entry});
  final FeedbackEntry entry;

  Future<void> _delete(BuildContext context) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete this rating?',
      message:
          '${entry.rating}★ from ${entry.customerName} for ${entry.technicianName}'
          '${entry.requestCode.isEmpty ? '' : ' (${entry.requestCode})'} will be removed for good. '
          'The technician\'s average will change. This cannot be undone.',
      confirmText: 'Delete',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    await runWithFeedback(context, () => FeedbackService.delete(entry.id), success: 'Rating deleted');
  }

  @override
  Widget build(BuildContext context) {
    final f = entry;
    final g = context.palette;
    return AppCard(
      radius: 14,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StarRating(value: f.rating, size: 18),
                    if (f.requestCode.isNotEmpty)
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(LucideIcons.clipboardList, size: 16),
                        label: Text(f.requestCode),
                        tooltip: 'Open the request',
                        onPressed: () => showRequestDetails(context, f.requestId),
                      ),
                    if (f.edited)
                      Tooltip(
                        message: 'Edited ${formatDateTime(f.editedAt!)}',
                        child: const StatusBadge('Edited', color: Colors.grey, icon: LucideIcons.pencil),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  f.comment.isEmpty ? 'No comment.' : '"${f.comment}"',
                  style: TextStyle(
                    fontStyle: f.comment.isEmpty ? FontStyle.italic : null,
                    color: f.comment.isEmpty ? g.muted : null,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    'by ${f.customerName}',
                    'for ${f.technicianName}',
                    f.service,
                    if (f.createdAt != null) formatDateTime(f.createdAt!),
                  ].join('  •  '),
                  style: TextStyle(color: g.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Delete rating',
            icon: const Icon(LucideIcons.trash2, color: AppColors.danger),
            onPressed: () => _delete(context),
          ),
        ],
      ),
    );
  }
}
