import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:ac_smartserve/shared/admin_widgets.dart';
import 'package:ac_smartserve/modules/payments/widgets/payment_widgets.dart';
import 'package:ac_smartserve/shared/csv_save/csv_save.dart';
import 'package:ac_smartserve/modules/payments/payment_report.dart';
import 'package:ac_smartserve/modules/payments/widgets/revenue_bars.dart';

// =====================================================
// PAYMENTS PAGE – transaction monitoring (collection: payments)
//   Service       the final quotation of a completed job (the DSR bill)
//   Subscription  an AC Care plan month
//
// Live: Firestore listeners, so a ToyyibPay payment confirmed by the
// server shows up here by itself.
//
// Read-only for money: payments are written only by the payment server
// (after it checked with ToyyibPay) or by the admin recording cash /
// bank transfer. Nobody can mark a ToyyibPay payment paid from here.
// The only change is "Record refund", done by the server.
// =====================================================

class PaymentsView extends StatefulWidget {
  const PaymentsView({super.key, this.paymentsStream, this.quotationsStream});

  /// For tests only; the app reads Firestore.
  final Stream<List<PaymentEntry>>? paymentsStream;
  final Stream<List<Quotation>>? quotationsStream;

  @override
  State<PaymentsView> createState() => _PaymentsViewState();
}

class _PaymentsViewState extends State<PaymentsView> {
  static const int _perPage = 25;
  static const List<String> _statusOptions = [
    PaymentFilter.allStatuses,
    PaymentState.paid,
    PaymentState.pending,
    PaymentState.failed,
    PaymentState.cancelled,
    PaymentState.refunded,
    PaymentFilter.duplicates,
  ];

  late final Stream<List<PaymentEntry>> _payments = widget.paymentsStream ?? allPaymentEntries();
  late final Stream<List<Quotation>> _quotations = widget.quotationsStream ?? BillingService.allQuotations();
  final _search = TextEditingController();

  PaymentFilter _filter = const PaymentFilter();
  PaymentSort _sort = PaymentSort.newest;
  int _page = 0;
  String _customerName = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _set(PaymentFilter f) => setState(() {
        _filter = f;
        _page = 0;
      });

  String _statusLabel(String s) => switch (s) {
        PaymentFilter.allStatuses => 'All',
        PaymentFilter.duplicates => 'Duplicate – refund needed',
        _ => PaymentState.label(s),
      };

  Future<void> _pickDates() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _filter.from != null && _filter.to != null ? DateTimeRange(start: _filter.from!, end: _filter.to!) : null,
      helpText: 'Show payments from … to …',
    );
    if (picked != null) _set(_filter.copyWith(from: picked.start, to: picked.end));
  }

  void _showCustomer(PaymentRecord p) {
    _customerName = p.customerName;
    _set(_filter.copyWith(customerId: p.customerId));
  }

  Future<void> _export(List<PaymentRecord> shown) async {
    if (shown.isEmpty) {
      showSnack(context, 'Nothing to export: no payments match the filters.', error: true);
      return;
    }
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final name = 'payments_${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}.csv';
    final csv = paymentsCsv(shown);
    try {
      final where = await saveCsvFile(name, csv);
      if (mounted) showSnack(context, '${shown.length} payments exported to $where');
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) showSnack(context, 'Could not save the file, so the CSV was copied. Paste it into Excel.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Quotation>>(
      stream: _quotations,
      builder: (context, quoteSnap) => StreamBuilder<List<PaymentEntry>>(
        stream: _payments,
        builder: (context, snap) {
          if (snap.hasError) return ErrorState(snap.error);
          if (!snap.hasData) return const LoadingView();
          final all = [for (final e in snap.data!) e.payment];
          final shown = sortPayments(all.where(_filter.matches), _sort);
          // Cards and chart follow the date range and type (not the
          // status or search), so "Pending" still counts pending ones.
          final scope = all.where((p) =>
              _filter.dateOk(p) && _filter.kindOk(p) && (_filter.customerId.isEmpty || p.customerId == _filter.customerId));
          final summary = PaymentSummary.of(scope, quoteSnap.data ?? const []);
          final pages = pageCount(shown.length, _perPage);
          final page = _page.clamp(0, pages - 1);
          final dupCount = all.where((p) => p.duplicateOf.isNotEmpty && p.isPaid).length;

          return ListView(
            children: [
              AdminPageTitle(
                'Payments',
                subtitle: 'Every ToyyibPay and recorded payment, live. Test (sandbox) payments are never counted as revenue.',
                trailing: FilledButton.icon(
                  onPressed: () => _export(shown),
                  icon: const Icon(LucideIcons.download),
                  label: Text('Export CSV (${shown.length})'),
                ),
              ),
              if (dupCount > 0) ...[
                NoticeBox(
                  icon: LucideIcons.copy,
                  color: AppColors.danger,
                  text: '$dupCount payment${dupCount == 1 ? ' was' : 's were'} made for a job that was already paid. '
                      'Refund ${dupCount == 1 ? 'it' : 'them'} outside the app, then open the payment and press "Record refund".',
                ),
                const SizedBox(height: 12),
              ],
              _SummaryCards(summary: summary, dated: _filter.from != null),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Revenue, last 6 months',
                child: RevenueBars(months: monthlyRevenue(all.where((p) => _filter.kindOk(p)))),
              ),
              const SizedBox(height: 16),
              _filters(all),
              const SizedBox(height: 12),
              SectionCard(
                title: _filter.customerId.isEmpty ? 'Transactions' : 'Payment history: $_customerName',
                trailing: Text('${shown.length} shown', style: TextStyle(color: context.palette.muted)),
                child: shown.isEmpty
                    ? AdminEmpty(
                        all.isEmpty
                            ? 'No payments yet. They appear here when a customer pays online or you record a payment.'
                            : 'No payments match your search / filters.',
                        icon: all.isEmpty ? LucideIcons.banknote : LucideIcons.searchX,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _TransactionTable(
                            rows: pageOf(shown, page, _perPage),
                            onView: (p) => showPaymentReceipt(context, p, duplicateOf: p.duplicateOf),
                            onCustomer: _showCustomer,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Page ${page + 1} of $pages  •  '
                                '${page * _perPage + 1}–${(page * _perPage + _perPage).clamp(0, shown.length)} of ${shown.length}',
                                style: TextStyle(color: context.palette.muted),
                              ),
                              IconButton(
                                tooltip: 'Previous page',
                                onPressed: page > 0 ? () => setState(() => _page = page - 1) : null,
                                icon: const Icon(LucideIcons.chevronLeft),
                              ),
                              IconButton(
                                tooltip: 'Next page',
                                onPressed: page < pages - 1 ? () => setState(() => _page = page + 1) : null,
                                icon: const Icon(LucideIcons.chevronRight),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 20),
            ],
          );
        },
      ),
    );
  }

  Widget _filters(List<PaymentRecord> all) {
    final f = _filter;
    final dates = f.from == null ? 'All dates' : '${formatDate(f.from!)} – ${formatDate(f.to ?? f.from!)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _search,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(LucideIcons.search),
            hintText: 'Search by customer name, transaction ID, receipt, bill code or request number',
            suffixIcon: f.query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(LucideIcons.x),
                    onPressed: () {
                      _search.clear();
                      _set(f.copyWith(query: ''));
                    },
                  ),
          ),
          onChanged: (v) => _set(f.copyWith(query: v)),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: PaymentFilter.allKinds, label: Text('All types')),
                ButtonSegment(
                  value: PaymentKind.subscription,
                  icon: Icon(LucideIcons.crown, size: 18),
                  label: Text('Subscription'),
                ),
                ButtonSegment(value: PaymentKind.service, icon: Icon(LucideIcons.wrench, size: 18), label: Text('Service (DSR)')),
              ],
              selected: {f.kind},
              onSelectionChanged: (v) => _set(f.copyWith(kind: v.first)),
            ),
            OutlinedButton.icon(onPressed: _pickDates, icon: const Icon(LucideIcons.calendarRange), label: Text(dates)),
            if (f.from != null)
              IconButton(
                tooltip: 'All dates',
                onPressed: () => _set(f.copyWith(clearDates: true)),
                icon: const Icon(LucideIcons.calendarX),
              ),
            DropdownButton<PaymentSort>(
              value: _sort,
              underline: const SizedBox.shrink(),
              items: [for (final s in PaymentSort.values) DropdownMenuItem(value: s, child: Text(s.label))],
              onChanged: (s) => setState(() {
                _sort = s ?? _sort;
                _page = 0;
              }),
            ),
            if (f.customerId.isNotEmpty)
              InputChip(
                avatar: const Icon(LucideIcons.user, size: 18),
                label: Text('Only $_customerName'),
                onDeleted: () => _set(f.copyWith(customerId: '')),
              ),
          ],
        ),
        const SizedBox(height: 10),
        CountChips(
          options: _statusOptions,
          selected: f.status,
          onSelected: (v) => _set(f.copyWith(status: v)),
          labelOf: _statusLabel,
          countOf: (s) => all.where((p) => f.copyWith(status: s).matches(p)).length,
        ),
      ],
    );
  }
}

// ---------------- summary cards ----------------

class _SummaryCards extends StatelessWidget {
  const _SummaryCards({required this.summary, required this.dated});

  final PaymentSummary summary;
  final bool dated;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final period = dated ? 'in the chosen dates' : 'all time';
    final cards = [
      _Card('Total Revenue', formatRM(s.revenueSen), LucideIcons.wallet, AppColors.success,
          'paid, $period${s.testPayments > 0 ? ' • ${s.testPayments} test not counted' : ''}'),
      _Card('Total Transactions', '${s.transactions}', LucideIcons.receiptText, AppColors.primary, period),
      _Card('Successful Payments', '${s.successful}', LucideIcons.badgeCheck, AppColors.success,
          s.refunded > 0 ? '${s.refunded} refunded' : 'verified with ToyyibPay or recorded'),
      _Card('Pending Payments', '${s.pending}', LucideIcons.hourglass, AppColors.primary, 'customer still on ToyyibPay'),
      _Card('Failed Payments', '${s.failed}', LucideIcons.circleAlert, AppColors.danger, '${s.cancelled} cancelled / expired'),
      _Card('Subscription Revenue', formatRM(s.subscriptionRevenueSen), LucideIcons.crown, AppColors.statusApproved,
          'AC Care plan months'),
      _Card('Service (DSR) Revenue', formatRM(s.serviceRevenueSen), LucideIcons.wrench, AppColors.statusAssigned, 'completed jobs'),
      _Card('Outstanding Payments', formatRM(s.outstandingSen), LucideIcons.clipboardClock, AppColors.warning,
          '${s.outstandingJobs} completed job${s.outstandingJobs == 1 ? '' : 's'} unpaid'),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        const spacing = 12.0;
        final columns = ((c.maxWidth + spacing) / (220 + spacing)).floor().clamp(1, 4).toInt();
        final w = (c.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [for (final card in cards) SizedBox(width: w, child: card)],
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.title, this.value, this.icon, this.color, this.note);

  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final String note;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          CircleAvatar(radius: 22, backgroundColor: color.withValues(alpha: 0.15), child: Icon(icon, color: color)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: g.muted)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                ),
                Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: g.muted, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- revenue chart ----------------

// ---------------- the table ----------------

class _TransactionTable extends StatelessWidget {
  const _TransactionTable({required this.rows, required this.onView, required this.onCustomer});

  final List<PaymentRecord> rows;
  final ValueChanged<PaymentRecord> onView;
  final ValueChanged<PaymentRecord> onCustomer;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: c.maxWidth),
          child: DataTable(
            columnSpacing: 20,
            headingTextStyle: const TextStyle(fontWeight: FontWeight.bold),
            columns: const [
              DataColumn(label: Text('Transaction ID')),
              DataColumn(label: Text('User')),
              DataColumn(label: Text('Payment Type')),
              DataColumn(label: Text('Amount'), numeric: true),
              DataColumn(label: Text('Payment Method')),
              DataColumn(label: Text('Status')),
              DataColumn(label: Text('Date')),
              DataColumn(label: Text('Action')),
            ],
            rows: [
              for (final p in rows)
                DataRow(
                  cells: [
                    DataCell(SelectableText(transactionIdOf(p), style: const TextStyle(fontFamily: 'monospace', fontSize: 13))),
                    DataCell(
                      Tooltip(
                        message: 'Show only ${p.customerName}',
                        child: InkWell(
                          onTap: () => onCustomer(p),
                          child: Text(p.customerName,
                              style: TextStyle(color: context.palette.accent, decoration: TextDecoration.underline)),
                        ),
                      ),
                    ),
                    DataCell(Text(p.isService ? 'Service ${p.requestCode}' : 'Subscription • ${p.plan}')),
                    DataCell(Text(formatRM(p.amountSen), style: const TextStyle(fontWeight: FontWeight.w600))),
                    DataCell(Text(p.methodLabel)),
                    DataCell(Wrap(
                      spacing: 4,
                      children: [
                        StatusBadge(PaymentState.label(p.status), color: PaymentState.color(p.status)),
                        if (p.sandbox) testPaymentChip,
                        if (p.duplicateOf.isNotEmpty && p.isPaid) duplicatePaymentChip,
                      ],
                    )),
                    DataCell(Text(p.when == null ? '—' : formatDateTime(p.when!))),
                    DataCell(TextButton(onPressed: () => onView(p), child: const Text('View'))),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
