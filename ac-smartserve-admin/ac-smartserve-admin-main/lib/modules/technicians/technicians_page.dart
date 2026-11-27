import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/admin_common.dart';

// =====================================================
// TECHNICIANS PAGE
//  1. Pending approval: new technicians who registered in the app.
//     Approve -> they can receive jobs. Reject -> a reason is required
//     and sent to them, so they know what to fix.
//  2. All technicians with approval, availability, skills, areas and
//     their average rating.
// =====================================================

const List<String> _rejectSuggestions = [
  'Please add your skills and service areas',
  'Phone number could not be verified',
  'Not enough experience yet',
  'Duplicate account',
];

class TechniciansView extends StatelessWidget {
  const TechniciansView({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FeedbackEntry>>(
      stream: FeedbackService.all(),
      builder: (context, fbSnap) {
        final feedback = fbSnap.data ?? const <FeedbackEntry>[];
        return StreamBuilder<List<TechnicianProfile>>(
          stream: TechnicianService.all(),
          builder: (context, snap) {
            if (snap.hasError) return ErrorState(snap.error);
            if (!snap.hasData) return const LoadingView();
            final all = snap.data!;
            final pending = all.where((t) => t.isPending).toList()
              ..sort((a, b) => (a.appliedAt ?? DateTime(2000)).compareTo(b.appliedAt ?? DateTime(2000)));

            return ListView(
              children: [
                AdminPageTitle(
                  'Technicians',
                  subtitle:
                      '${all.where((t) => t.isApproved).length} approved  •  ${pending.length} waiting for approval  •  '
                      '${all.where((t) => t.isRejected).length} rejected',
                ),
                SectionCard(
                  title: 'Pending approval (${pending.length})',
                  child: pending.isEmpty
                      ? const AdminEmpty(
                          'No applications waiting. New technician sign-ups will appear here.',
                          icon: LucideIcons.userCheck,
                        )
                      : Column(children: [for (final t in pending) _PendingCard(tech: t)]),
                ),
                const SizedBox(height: 20),
                SectionCard(
                  title: 'All Technicians (${all.length})',
                  child: all.isEmpty
                      ? const AdminEmpty('No technicians yet.')
                      : Column(
                          children: [
                            for (final t in all)
                              _TechnicianRow(
                                tech: t,
                                rating: RatingSummary(feedback.where((f) => f.technicianId == t.id).toList()),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 10),
              ],
            );
          },
        );
      },
    );
  }
}

Future<void> rejectTechnician(BuildContext context, TechnicianProfile t) async {
  final reason = await askRequiredReason(
    context,
    title: 'Reject ${t.name}?',
    intro: '${t.name} will see this reason in the app and can fix their profile and apply again.',
    confirmText: 'Reject application',
    suggestions: _rejectSuggestions,
  );
  if (reason == null || !context.mounted) return;
  await asAdmin(context, (admin) => TechnicianService.reject(admin, t, reason), success: '${t.name} was not approved.');
}

Future<void> approveTechnician(BuildContext context, TechnicianProfile t) {
  return asAdmin(
    context,
    (admin) => TechnicianService.approve(admin, t),
    success: '${t.name} is approved and can now receive jobs.',
  );
}

Widget _chipList(BuildContext context, IconData icon, String label, List<String> values) {
  final g = context.palette;
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: g.muted),
        const SizedBox(width: 6),
        SizedBox(
          width: 60,
          child: Text(label, style: TextStyle(color: g.muted, fontSize: 13)),
        ),
        Expanded(
          child: values.isEmpty
              ? Text(
                  'Not filled in',
                  style: TextStyle(color: g.muted, fontSize: 13, fontStyle: FontStyle.italic),
                )
              : Wrap(spacing: 6, runSpacing: 6, children: [for (final v in values) StatusBadge(v, color: g.accent)]),
        ),
      ],
    ),
  );
}

class _PendingCard extends StatelessWidget {
  const _PendingCard({required this.tech});
  final TechnicianProfile tech;

  @override
  Widget build(BuildContext context) {
    final t = tech;
    final g = context.palette;
    return AppCard(
      radius: 14,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      color: AppColors.warning.withValues(alpha: 0.06),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.warning.withValues(alpha: 0.15),
                child: const Icon(LucideIcons.userPlus, color: AppColors.warning),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    Text(
                      [
                        if (t.email.isNotEmpty) t.email,
                        if (t.phone.isNotEmpty) t.phone,
                        t.appliedAt == null ? 'applied (date unknown)' : 'applied ${formatDateTime(t.appliedAt!)}',
                      ].join('  •  '),
                      style: TextStyle(color: g.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
          _chipList(context, LucideIcons.hammer, 'Skills', t.skills),
          _chipList(context, LucideIcons.map, 'Areas', t.serviceAreas),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () => rejectTechnician(context, t),
                icon: const Icon(LucideIcons.x, size: 18),
                label: const Text('Reject'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.success),
                onPressed: () => approveTechnician(context, t),
                icon: const Icon(LucideIcons.check, size: 18),
                label: const Text('Approve'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TechnicianRow extends StatelessWidget {
  const _TechnicianRow({required this.tech, required this.rating});
  final TechnicianProfile tech;
  final RatingSummary rating;

  @override
  Widget build(BuildContext context) {
    final t = tech;
    final g = context.palette;

    final StatusBadge approvalChip;
    if (t.isPending) {
      approvalChip = const StatusBadge('Pending approval', color: AppColors.warning, icon: LucideIcons.hourglass);
    } else if (t.isRejected) {
      approvalChip = const StatusBadge('Rejected', color: AppColors.danger, icon: LucideIcons.ban);
    } else {
      approvalChip = const StatusBadge('Approved', color: AppColors.success, icon: LucideIcons.badgeCheck);
    }

    return AppCard(
      radius: 14,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CircleAvatar(child: Icon(LucideIcons.user)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(t.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        approvalChip,
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [t.role, if (t.email.isNotEmpty) t.email, if (t.phone.isNotEmpty) t.phone].join('  •  '),
                      style: TextStyle(color: g.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        StarRating(value: rating.average.round(), size: 16),
                        const SizedBox(width: 6),
                        Text(
                          rating.count == 0
                              ? 'No ratings yet'
                              : '${rating.averageLabel} average  •  ${rating.count} rating${rating.count == 1 ? '' : 's'}',
                          style: TextStyle(color: g.muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Availability: admin may change it directly.
              StatusMenuBadge(
                current: t.availability,
                options: technicianAvailability,
                colorOf: availabilityColor,
                tooltip: 'Change availability',
                onChanged: (s) => runWithFeedback(
                  context,
                  () => TechnicianService.updateWorkProfile(t.id, availability: s),
                  success: '${t.name} is now $s',
                ),
              ),
            ],
          ),
          if (t.isRejected && t.approvalReason.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Rejection reason: ${t.approvalReason}',
                style: const TextStyle(color: AppColors.danger, fontSize: 13),
              ),
            ),
          _chipList(context, LucideIcons.hammer, 'Skills', t.skills),
          _chipList(context, LucideIcons.map, 'Areas', t.serviceAreas),
          if (!t.isApproved)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (t.isPending)
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                        onPressed: () => rejectTechnician(context, t),
                        child: const Text('Reject'),
                      ),
                    TextButton.icon(
                      onPressed: () => approveTechnician(context, t),
                      icon: const Icon(LucideIcons.check, size: 18),
                      label: Text(t.isRejected ? 'Approve after all' : 'Approve'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
