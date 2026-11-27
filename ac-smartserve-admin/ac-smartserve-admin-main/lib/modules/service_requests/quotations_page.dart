import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:ac_smartserve/shared/admin_widgets.dart';
import 'package:ac_smartserve/modules/service_requests/widgets/quotation_widgets.dart';

// =====================================================
// QUOTATIONS PAGE
// The final quotation of every completed job (quotations/{requestId}).
// The amounts are worked out by the system when the technician
// completes the job (and checked again by the security rules), so
// there is nothing to approve or reject here. Tap a row to see the
// full breakdown and the payments.
// =====================================================

class QuotationsView extends StatefulWidget {
  const QuotationsView({super.key});

  @override
  State<QuotationsView> createState() => _QuotationsViewState();
}

class _QuotationsViewState extends State<QuotationsView> {
  static const String _all = 'All';
  static const String _legacy = 'Old format';
  static const List<String> _filters = [
    _all,
    QuoteStatus.pendingPayment,
    QuoteStatus.processing,
    QuoteStatus.paid,
    QuoteStatus.failed,
    QuoteStatus.noPayment,
    _legacy,
  ];

  String _filter = _all;
  String _query = '';
  late final Stream<List<Quotation>> _quotes = BillingService.allQuotations();

  bool _matches(Quotation q, String f) {
    if (f == _all) return true;
    if (f == _legacy) return !q.isFinal;
    return q.isFinal && q.status == f;
  }

  bool _search(Quotation q) {
    final s = _query.trim().toLowerCase();
    if (s.isEmpty) return true;
    return q.requestCode.toLowerCase().contains(s) ||
        q.customerName.toLowerCase().contains(s) ||
        q.technicianName.toLowerCase().contains(s);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Quotation>>(
      stream: _quotes,
      builder: (context, snap) {
        final all = snap.data ?? const <Quotation>[];
        final shown = all.where((q) => _matches(q, _filter) && _search(q)).toList();
        final waiting = all.where((q) => q.isFinal && q.needsPayment).toList();

        Widget list;
        if (snap.hasError) {
          list = ErrorState(snap.error);
        } else if (!snap.hasData) {
          list = const LoadingView();
        } else if (all.isEmpty) {
          list = const AdminEmpty(
            'No quotations yet. A final quotation is made when a technician completes a job.',
            icon: LucideIcons.fileSpreadsheet,
          );
        } else if (shown.isEmpty) {
          list = const AdminEmpty('No quotations match your search / filter.', icon: LucideIcons.searchX);
        } else {
          list = ListView.builder(itemCount: shown.length, itemBuilder: (context, i) => _QuotationRow(quotation: shown[i]));
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminPageTitle(
              'Quotations',
              subtitle: waiting.isEmpty
                  ? 'Final quotations of completed jobs. The system works out every amount.'
                  : '${waiting.length} waiting for payment '
                        '(${formatRM(waiting.fold(0, (a, q) => a + q.totalSen))} in total).',
            ),
            TextField(
              decoration: const InputDecoration(
                isDense: true,
                prefixIcon: Icon(LucideIcons.search),
                hintText: 'Search by request number, customer or technician',
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            CountChips(
              options: _filters,
              selected: _filter,
              onSelected: (v) => setState(() => _filter = v),
              countOf: (f) => all.where((q) => _matches(q, f)).length,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: SectionCard(
                title: _filter == _all ? 'All Quotations' : '$_filter Quotations',
                expandChild: true,
                child: list,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QuotationRow extends StatelessWidget {
  const _QuotationRow({required this.quotation});
  final Quotation quotation;

  @override
  Widget build(BuildContext context) {
    final q = quotation;
    final quote = q.quote;
    final g = context.palette;
    final facts = <Widget>[
      FactChip(icon: LucideIcons.hardHat, label: 'Technician', value: q.technicianName),
      if (q.acName.isNotEmpty) FactChip(icon: LucideIcons.snowflake, label: 'AC unit', value: q.acName),
      if (q.isFinal && quote.discountSen > 0)
        FactChip(
          icon: LucideIcons.percent,
          label: 'Discount',
          value: '${formatRM(quote.discountSen)} (${quote.discountPercent}%)',
          color: AppColors.success,
        ),
      if (q.isFinal && quote.freeService)
        const FactChip(icon: LucideIcons.gift, label: 'Free service', value: 'Used', color: AppColors.success),
      if (q.isFinal && quote.transportWaivedSen > 0)
        FactChip(
          icon: LucideIcons.truck,
          label: 'Transport waived',
          value: formatRM(quote.transportWaivedSen),
          color: AppColors.success,
        ),
      if (q.createdAt != null) FactChip(icon: LucideIcons.calendar, label: 'Made', value: formatDateTime(q.createdAt!)),
    ];

    return AppCard(
      radius: 14,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      onTap: () => showQuotationDialog(context, q),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: g.accent.withValues(alpha: 0.15),
            child: Icon(LucideIcons.fileSpreadsheet, color: g.accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${q.requestCode.isEmpty ? q.id : q.requestCode}  •  ${q.customerName}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    if (q.isFinal && quote.planName.isNotEmpty) PlanBadge(planId: quote.planId, planName: quote.planName),
                    if (q.isFinal && quote.reService) const StatusBadge('Re-service', color: AppColors.statusApproved),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 16, runSpacing: 4, children: facts),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                q.isFinal ? formatRM(q.totalSen) : (q.legacyAmount.isEmpty ? '—' : q.legacyAmount),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              quoteStatusChip(q),
            ],
          ),
        ],
      ),
    );
  }
}
