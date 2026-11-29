import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../i18n/translator.dart';
import '../models/care_plan.dart';
import '../models/quotation.dart';
import '../models/service_request.dart';
import '../models/service_visit.dart';
import '../services/photo_service.dart';
import '../services/request_service.dart';
import '../design/design.dart';
import '../utils/formatters.dart';
import 'service_photos_view.dart';

// =====================================================
// QUOTATION + VISIT HISTORY (viewing)
//   QuoteBreakdown     the charges, the plan benefits and the total,
//                      used by the technician (live preview while
//                      filling in the charges) and the customer
//   PaymentStatusChip  Pending Payment / Processing / Paid / Failed
//   VisitHistoryView   the unfinished visits of one request, with their
//                      reasons, missing parts, notes and photos
//   HoldSummary        why a job is On Hold and when the technician
//                      comes back
// =====================================================

class QuoteBreakdown extends StatelessWidget {
  const QuoteBreakdown({super.key, required this.quote, this.showNotes = true});

  final Quote quote;

  /// Show why benefits were (not) applied.
  final bool showNotes;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final q = quote;
    final muted = TextStyle(color: g.muted, fontSize: 12.5);

    Widget row(String label, String detail, int sen, {bool bold = false, Color? color}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.w500, color: color)),
                  if (detail.isNotEmpty) Text(detail, style: muted),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formatRM(sen),
              style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.w600, fontSize: bold ? 17 : 14, color: color),
            ),
          ],
        ),
      );
    }

    final lines = q.lines;
    final benefits = q.benefitLines;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lines.isEmpty) Text(tr('No charges.'), style: TextStyle(color: g.muted)),
        for (final l in lines) row(tr(l.label), l.detail, l.amountSen),
        Divider(color: g.border, height: 20),
        row(tr('Subtotal'), '', q.subtotalSen),
        if (benefits.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            q.planName.isEmpty ? tr('Benefits') : tr('{plan} benefits', {'plan': tr(q.planName)}),
            style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.success),
          ),
          for (final l in benefits) row(tr(l.label, {'p': q.discountPercent}), l.detail, l.amountSen, color: AppColors.success),
          if (q.discountSen > 0)
            Text(
              tr('The discount is on repair labour and spare parts only ({amount}).', {'amount': formatRM(q.eligibleSen)}),
              style: muted,
            ),
        ],
        Divider(color: g.border, height: 20),
        row(tr('Total to pay'), '', q.totalSen, bold: true, color: g.accent),
        if (q.freeService || q.reService) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (q.freeService)
                StatusBadge(tr('Free general service used'), color: AppColors.success, icon: LucideIcons.gift),
              if (q.reService)
                StatusBadge(tr('Workmanship re-service'), color: AppColors.statusApproved, icon: LucideIcons.rotateCcw),
            ],
          ),
        ],
        if (showNotes && q.notes.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final n in q.notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.info, size: 15, color: g.muted),
                  const SizedBox(width: 6),
                  Expanded(child: Text(tr(n), style: muted)),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// "Pending Payment", "Processing", "Paid", "Failed", "No Payment Needed".
class PaymentStatusChip extends StatelessWidget {
  const PaymentStatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) =>
      StatusBadge(status, color: RequestPayment.color(status), icon: RequestPayment.icon(status));
}

/// Unfinished visits of one request, oldest first. Nothing is shown
/// when the job was finished in one visit.
class VisitHistoryView extends StatelessWidget {
  const VisitHistoryView({super.key, required this.request});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ServiceVisit>>(
      stream: RequestService.watchVisits(request.id),
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final visits = snap.data!;
        if (visits.isEmpty) {
          return Text(tr('No unfinished visits. All the work was done in one visit.'),
              style: TextStyle(color: context.palette.muted));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final v in visits) _VisitCard(request: request, visit: v)],
        );
      },
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({required this.request, required this.visit});
  final ServiceRequest request;
  final ServiceVisit visit;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final v = visit;
    final reason = v.details.isEmpty ? tr(v.reason) : '${tr(v.reason)} – ${v.details}';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.statusOnHold.withValues(alpha: 0.35)),
        color: AppColors.statusOnHold.withValues(alpha: 0.05),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusBadge(tr('Visit {n}', {'n': v.visitNo}), color: AppColors.statusOnHold, icon: LucideIcons.circlePause),
              const Spacer(),
              if (v.createdAt != null) Text(formatDateTime(v.createdAt!), style: TextStyle(color: g.muted, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 8),
          InfoRow(icon: LucideIcons.circleQuestionMark, label: tr('Not finished because'), value: reason),
          if (v.progress.isNotEmpty) InfoRow(icon: LucideIcons.construction, label: tr('Work done so far'), value: v.progress),
          if (v.missingParts.isNotEmpty)
            InfoRow(
              icon: LucideIcons.package,
              label: tr('Missing spare parts'),
              value: v.missingParts.map((p) => p.label).join(', '),
            ),
          if (v.expectedReturnAt != null)
            InfoRow(icon: LucideIcons.calendar, label: tr('Expected return'), value: formatDate(v.expectedReturnAt!)),
          if (v.nextVisitNotes.isNotEmpty)
            InfoRow(icon: LucideIcons.stickyNote, label: tr('Notes for next visit'), value: v.nextVisitNotes),
          InfoRow(icon: LucideIcons.hardHat, label: tr('Technician'), value: v.technicianName),
          if (v.photoCount > 0) _VisitPhotos(requestId: request.id, visitId: v.id),
        ],
      ),
    );
  }
}

class _VisitPhotos extends StatelessWidget {
  const _VisitPhotos({required this.requestId, required this.visitId});
  final String requestId;
  final String visitId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: PhotoService.watchVisitPhotos(requestId, visitId),
      builder: (context, snap) {
        if (snap.hasError) return Text(tr('Could not load the photos.'), style: const TextStyle(color: AppColors.danger));
        if (!snap.hasData) return const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator());
        final photos = snap.data!;
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < photos.length; i++)
                SizedBox(
                  width: 150,
                  height: 150,
                  child: photos[i].bytes == null
                      ? Center(child: Text(tr('Could not read this photo.')))
                      : InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => showPhotoViewer(context,
                              title: tr('Photo {n}', {'n': i + 1}), bytes: photos[i].bytes),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(photos[i].bytes!, fit: BoxFit.cover, gaplessPlayback: true),
                          ),
                        ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Why the job is On Hold, what is missing and when the technician
/// comes back. Same for the customer, the technician and the admin.
class HoldSummary extends StatelessWidget {
  const HoldSummary({super.key, required this.request});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final reason = r.holdDetails.isEmpty ? tr(r.holdReason) : '${tr(r.holdReason)} – ${r.holdDetails}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (r.holdReason.isNotEmpty) InfoRow(icon: LucideIcons.circleQuestionMark, label: tr('Not finished because'), value: reason),
        if (r.workProgress.isNotEmpty) InfoRow(icon: LucideIcons.construction, label: tr('Work done so far'), value: r.workProgress),
        if (r.missingParts.isNotEmpty)
          InfoRow(
            icon: LucideIcons.package,
            label: tr('Missing spare parts'),
            value: r.missingParts.map((p) => p.label).join(', '),
            valueColor: AppColors.statusOnHold,
          ),
        if (r.returnVisitAt != null)
          InfoRow(
            icon: LucideIcons.calendarCheck,
            label: tr('Return visit'),
            value: formatDateTime(r.returnVisitAt!),
            valueColor: AppColors.success,
          )
        else
          InfoRow(
            icon: LucideIcons.calendar,
            label: tr('Expected return'),
            value: r.expectedReturnAt == null
                ? tr('Not known yet. The admin will confirm the return visit.')
                : tr('{date} (not confirmed yet)', {'date': formatDate(r.expectedReturnAt!)}),
          ),
        if (asText(r.raw['returnVisitNote']).isNotEmpty)
          InfoRow(icon: LucideIcons.stickyNote, label: tr('Admin note'), value: asText(r.raw['returnVisitNote'])),
      ],
    );
  }
}

/// Plan colours: Premium gold, Standard blue, Basic teal.
Color planColor(String planId) {
  switch (planId) {
    case PlanIds.premium:
      return const Color(0xFFC9A227);
    case PlanIds.standard:
      return AppColors.primary;
    case PlanIds.basic:
      return AppColors.statusApproved;
    default:
      return Colors.grey;
  }
}

/// "Premium Care" badge for requests booked with a plan.
class PlanBadge extends StatelessWidget {
  const PlanBadge({super.key, required this.planId, required this.planName});
  final String planId;
  final String planName;

  @override
  Widget build(BuildContext context) {
    if (planName.isEmpty) return const SizedBox.shrink();
    return StatusBadge(planName, color: planColor(planId), icon: LucideIcons.crown);
  }
}
