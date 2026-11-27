import 'package:ac_shared/ac_shared.dart';

// =====================================================
// PAYMENT REPORT: the numbers behind the admin Payments page
//
// Plain Dart (no widgets, no Firebase), so it can be tested on its own
// (test/payment_report_test.dart).
//
// Money rules:
//   * Revenue = PAID payments only, in sen (whole numbers, no rounding
//     errors). Test (sandbox) payments and duplicates waiting for a
//     refund are NOT counted. Refunded payments are not revenue.
//   * Outstanding = completed jobs whose final quotation is still
//     unpaid (Pending Payment, Processing or Failed).
// =====================================================

/// Which payments the table shows.
class PaymentFilter {
  const PaymentFilter({
    this.query = '',
    this.kind = PaymentFilter.allKinds,
    this.status = PaymentFilter.allStatuses,
    this.from,
    this.to,
    this.customerId = '',
  });

  static const String allKinds = 'all';
  static const String allStatuses = 'all';

  /// Special status filter: second payments for an already-paid job.
  static const String duplicates = 'duplicates';

  /// Customer name, transaction id, receipt, bill code, request number...
  final String query;

  /// [allKinds], PaymentKind.subscription or PaymentKind.service.
  final String kind;

  /// [allStatuses], [duplicates] or a PaymentState value.
  final String status;

  /// Inclusive day range (local dates). null = open.
  final DateTime? from;
  final DateTime? to;

  /// '' = every customer.
  final String customerId;

  PaymentFilter copyWith({
    String? query,
    String? kind,
    String? status,
    DateTime? from,
    DateTime? to,
    bool clearDates = false,
    String? customerId,
  }) =>
      PaymentFilter(
        query: query ?? this.query,
        kind: kind ?? this.kind,
        status: status ?? this.status,
        from: clearDates ? null : (from ?? this.from),
        to: clearDates ? null : (to ?? this.to),
        customerId: customerId ?? this.customerId,
      );

  bool kindOk(PaymentRecord p) => kind == allKinds || p.kind == kind;

  bool statusOk(PaymentRecord p) {
    if (status == allStatuses) return true;
    if (status == duplicates) return p.duplicateOf.isNotEmpty;
    if (status == PaymentState.pending) return !PaymentState.all.contains(p.status) || p.status == PaymentState.pending;
    return p.status == status;
  }

  bool dateOk(PaymentRecord p) {
    if (from == null && to == null) return true;
    final when = p.when;
    if (when == null) return false;
    final day = DateTime(when.year, when.month, when.day);
    if (from != null && day.isBefore(DateTime(from!.year, from!.month, from!.day))) return false;
    if (to != null && day.isAfter(DateTime(to!.year, to!.month, to!.day))) return false;
    return true;
  }

  bool searchOk(PaymentRecord p) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [
      p.id,
      p.customerName,
      p.transactionId,
      p.receiptNo,
      p.billCode,
      p.reference,
      p.requestCode,
      p.plan,
      p.refundReference,
    ].any((t) => t.toLowerCase().contains(q));
  }

  bool matches(PaymentRecord p) =>
      (customerId.isEmpty || p.customerId == customerId) && kindOk(p) && statusOk(p) && dateOk(p) && searchOk(p);
}

enum PaymentSort { newest, oldest, amountHigh, amountLow, customer }

extension PaymentSortLabel on PaymentSort {
  String get label => switch (this) {
        PaymentSort.newest => 'Newest first',
        PaymentSort.oldest => 'Oldest first',
        PaymentSort.amountHigh => 'Amount: high to low',
        PaymentSort.amountLow => 'Amount: low to high',
        PaymentSort.customer => 'Customer A–Z',
      };
}

List<PaymentRecord> sortPayments(Iterable<PaymentRecord> list, PaymentSort sort) {
  final out = list.toList();
  final old = DateTime(2000);
  int byDate(PaymentRecord a, PaymentRecord b) => (b.when ?? old).compareTo(a.when ?? old);
  switch (sort) {
    case PaymentSort.newest:
      out.sort(byDate);
    case PaymentSort.oldest:
      out.sort((a, b) => byDate(b, a));
    case PaymentSort.amountHigh:
      out.sort((a, b) => b.amountSen != a.amountSen ? b.amountSen.compareTo(a.amountSen) : byDate(a, b));
    case PaymentSort.amountLow:
      out.sort((a, b) => a.amountSen != b.amountSen ? a.amountSen.compareTo(b.amountSen) : byDate(a, b));
    case PaymentSort.customer:
      out.sort((a, b) {
        final c = a.customerName.toLowerCase().compareTo(b.customerName.toLowerCase());
        return c != 0 ? c : byDate(a, b);
      });
  }
  return out;
}

/// The eight summary cards.
class PaymentSummary {
  const PaymentSummary({
    required this.revenueSen,
    required this.transactions,
    required this.successful,
    required this.pending,
    required this.failed,
    required this.cancelled,
    required this.refunded,
    required this.subscriptionRevenueSen,
    required this.serviceRevenueSen,
    required this.outstandingSen,
    required this.outstandingJobs,
    required this.testPayments,
  });

  final int revenueSen;
  final int transactions;
  final int successful;
  final int pending;
  final int failed;
  final int cancelled;
  final int refunded;
  final int subscriptionRevenueSen;
  final int serviceRevenueSen;
  final int outstandingSen;
  final int outstandingJobs;

  /// Paid in the ToyyibPay sandbox: shown, never counted as revenue.
  final int testPayments;

  factory PaymentSummary.of(Iterable<PaymentRecord> payments, Iterable<Quotation> quotations) {
    var revenue = 0, sub = 0, service = 0;
    var successful = 0, pending = 0, failed = 0, cancelled = 0, refunded = 0, tests = 0, count = 0;
    for (final p in payments) {
      count++;
      switch (p.status) {
        case PaymentState.paid:
          successful++;
        case PaymentState.failed:
          failed++;
        case PaymentState.cancelled:
          cancelled++;
        case PaymentState.refunded:
          refunded++;
        default:
          pending++;
      }
      if (p.isPaid && p.sandbox) tests++;
      if (!p.countsAsRevenue) continue;
      revenue += p.amountSen;
      if (p.isService) {
        service += p.amountSen;
      } else {
        sub += p.amountSen;
      }
    }
    var outstanding = 0, jobs = 0;
    for (final q in quotations) {
      if (!q.isFinal || q.totalSen <= 0) continue;
      if (q.needsPayment || q.status == QuoteStatus.processing) {
        outstanding += q.totalSen;
        jobs++;
      }
    }
    return PaymentSummary(
      revenueSen: revenue,
      transactions: count,
      successful: successful,
      pending: pending,
      failed: failed,
      cancelled: cancelled,
      refunded: refunded,
      subscriptionRevenueSen: sub,
      serviceRevenueSen: service,
      outstandingSen: outstanding,
      outstandingJobs: jobs,
      testPayments: tests,
    );
  }
}

/// Revenue of one month, split by kind (for the bar chart).
class MonthRevenue {
  const MonthRevenue(this.month, this.subscriptionSen, this.serviceSen);
  final DateTime month;
  final int subscriptionSen;
  final int serviceSen;
  int get totalSen => subscriptionSen + serviceSen;
}

/// The last [months] calendar months up to [now], oldest first. Months
/// without revenue are kept (as 0) so the chart has no gaps.
List<MonthRevenue> monthlyRevenue(Iterable<PaymentRecord> payments, {DateTime? now, int months = 6}) {
  final end = now ?? DateTime.now();
  final starts = [for (var i = months - 1; i >= 0; i--) DateTime(end.year, end.month - i)];
  final sub = List<int>.filled(months, 0);
  final service = List<int>.filled(months, 0);
  for (final p in payments) {
    if (!p.countsAsRevenue) continue;
    final when = p.paidAt ?? p.createdAt;
    if (when == null) continue;
    final i = starts.indexWhere((m) => m.year == when.year && m.month == when.month);
    if (i < 0) continue;
    if (p.isService) {
      service[i] += p.amountSen;
    } else {
      sub[i] += p.amountSen;
    }
  }
  return [for (var i = 0; i < months; i++) MonthRevenue(starts[i], sub[i], service[i])];
}

/// One page of a list. [page] starts at 0.
List<T> pageOf<T>(List<T> list, int page, int perPage) {
  final start = page * perPage;
  if (start >= list.length) return const [];
  return list.sublist(start, (start + perPage).clamp(0, list.length));
}

int pageCount(int items, int perPage) => items == 0 ? 1 : ((items + perPage - 1) ~/ perPage);

/// Transaction id people quote: ToyyibPay's, else our receipt number.
String transactionIdOf(PaymentRecord p) => p.transactionId.isNotEmpty ? p.transactionId : p.receiptNo;

String paymentTypeLabel(PaymentRecord p) => p.isService ? 'Service (DSR)' : 'Subscription';

// ---------------- CSV ----------------

String _csvCell(Object? v) {
  final s = (v ?? '').toString();
  if (s.contains(RegExp(r'[",\n\r]')) || s.startsWith(RegExp(r'[=+\-@]'))) {
    // Quote it, and stop spreadsheet formulas (=, +, -, @) from running.
    final safe = s.startsWith(RegExp(r'[=+\-@]')) ? "'$s" : s;
    return '"${safe.replaceAll('"', '""')}"';
  }
  return s;
}

String _isoDate(DateTime? d) {
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

/// The shown transactions as CSV (opens in Excel). Amounts in RM with
/// two decimals, worked out from sen.
String paymentsCsv(Iterable<PaymentRecord> payments) {
  const header = [
    'Transaction ID',
    'Payment ID',
    'Customer',
    'Customer ID',
    'Payment Type',
    'For',
    'Amount (RM)',
    'Payment Method',
    'Gateway',
    'Status',
    'Test payment',
    'Duplicate of',
    'Bill code',
    'Created',
    'Paid',
    'Refund reference',
  ];
  final rows = <String>[header.map(_csvCell).join(',')];
  for (final p in payments) {
    rows.add([
      transactionIdOf(p),
      p.id,
      p.customerName,
      p.customerId,
      paymentTypeLabel(p),
      p.isService ? p.requestCode : p.plan,
      '${p.amountSen ~/ 100}.${(p.amountSen % 100).toString().padLeft(2, '0')}',
      p.methodLabel,
      p.gateway,
      PaymentState.label(p.status),
      p.sandbox ? 'yes' : 'no',
      p.duplicateOf,
      p.billCode,
      _isoDate(p.createdAt),
      _isoDate(p.paidAt),
      p.refundReference,
    ].map(_csvCell).join(','));
  }
  return '${rows.join('\r\n')}\r\n';
}
