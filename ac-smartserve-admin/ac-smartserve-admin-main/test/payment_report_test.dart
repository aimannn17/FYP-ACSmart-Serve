import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/modules/payments/payment_report.dart';
import 'package:flutter_test/flutter_test.dart';

PaymentRecord pay(
  String id, {
  String kind = 'service',
  String status = 'paid',
  int sen = 10000,
  String name = 'Aina',
  String customerId = 'custA',
  DateTime? at,
  bool sandbox = false,
  String duplicateOf = '',
  String transactionId = '',
}) =>
    PaymentRecord.fromMap(id, {
      'kind': kind,
      'status': status,
      'amountSen': sen,
      'customerName': name,
      'customerId': customerId,
      'createdAt': at ?? DateTime(2026, 10, 10, 9),
      'paidAt': status == 'paid' || status == 'refunded' ? (at ?? DateTime(2026, 10, 10, 9)) : null,
      'sandbox': sandbox,
      'duplicateOf': duplicateOf,
      'requestCode': kind == 'service' ? 'SR-$id' : '',
      'plan': kind == 'subscription' ? 'Standard Care' : '',
      'gateway': 'ToyyibPay',
      'channel': 'fpx',
      if (transactionId.isNotEmpty) 'transactionId': transactionId,
    });

void main() {
  final list = [
    pay('p1', kind: 'subscription', sen: 2500, at: DateTime(2026, 9, 3)),
    pay('p2', sen: 13500, name: 'Ben', customerId: 'custB', at: DateTime(2026, 10, 2), transactionId: 'TP777'),
    pay('p3', status: 'pending', sen: 9000, at: DateTime(2026, 10, 5)),
    pay('p4', status: 'failed', sen: 9000, at: DateTime(2026, 10, 6)),
    pay('p5', status: 'cancelled', sen: 1500, kind: 'subscription', at: DateTime(2026, 8, 1)),
    pay('p6', status: 'refunded', sen: 4000, at: DateTime(2026, 10, 7)),
    pay('p7', sandbox: true, sen: 99900, at: DateTime(2026, 10, 8)),
    pay('p8', duplicateOf: 'p2', sen: 13500, name: 'Ben', customerId: 'custB', at: DateTime(2026, 10, 9)),
  ];

  test('revenue counts only real paid money, in sen', () {
    final s = PaymentSummary.of(list, const []);
    expect(s.revenueSen, 2500 + 13500); // no test, duplicate, refunded, pending
    expect(s.subscriptionRevenueSen, 2500);
    expect(s.serviceRevenueSen, 13500);
    expect(s.transactions, 8);
    expect(s.successful, 4); // p1, p2, p7, p8 are status paid
    expect(s.pending, 1);
    expect(s.failed, 1);
    expect(s.cancelled, 1);
    expect(s.refunded, 1);
    expect(s.testPayments, 1);
  });

  test('filters: status, type, dates, customer, search', () {
    List<String> ids(PaymentFilter f) => list.where(f.matches).map((p) => p.id).toList();
    expect(ids(const PaymentFilter(status: 'failed')), ['p4']);
    expect(ids(const PaymentFilter(status: PaymentFilter.duplicates)), ['p8']);
    expect(ids(const PaymentFilter(kind: 'subscription')), ['p1', 'p5']);
    expect(ids(PaymentFilter(from: DateTime(2026, 10, 6), to: DateTime(2026, 10, 7))), ['p4', 'p6']);
    expect(ids(const PaymentFilter(customerId: 'custB')), ['p2', 'p8']);
    expect(ids(const PaymentFilter(query: 'tp777')), ['p2']);
    expect(ids(const PaymentFilter(query: 'ben', status: 'paid')), ['p2', 'p8']);
  });

  test('sorting', () {
    expect(sortPayments(list, PaymentSort.newest).first.id, 'p8');
    expect(sortPayments(list, PaymentSort.oldest).first.id, 'p5');
    expect(sortPayments(list, PaymentSort.amountHigh).first.id, 'p7');
    expect(sortPayments(list, PaymentSort.amountLow).first.id, 'p5');
    expect(sortPayments(list, PaymentSort.customer).first.customerName, 'Aina');
  });

  test('monthly revenue keeps empty months and splits by type', () {
    final m = monthlyRevenue(list, now: DateTime(2026, 10, 21), months: 3);
    expect(m.map((r) => r.month.month).toList(), [8, 9, 10]);
    expect(m.map((r) => r.totalSen).toList(), [0, 2500, 13500]);
    expect(m[1].subscriptionSen, 2500);
    expect(m[2].serviceSen, 13500);
  });

  test('pages', () {
    final items = List.generate(51, (i) => i);
    expect(pageCount(51, 25), 3);
    expect(pageCount(0, 25), 1);
    expect(pageOf(items, 2, 25), [50]);
    expect(pageOf(items, 3, 25), isEmpty);
  });

  test('CSV: header, RM amounts from sen, quoting, no spreadsheet formulas', () {
    final csv = paymentsCsv([
      pay('x1', sen: 13550, name: 'Tan, "Ah" Kow'),
      pay('x2', sen: 5, name: '=HYPERLINK("http://evil")'),
    ]);
    final lines = csv.trim().split('\r\n');
    expect(lines.first, startsWith('Transaction ID,Payment ID,Customer'));
    expect(lines[1], contains('"Tan, ""Ah"" Kow"'));
    expect(lines[1], contains(',135.50,'));
    expect(lines[2], contains(',0.05,'));
    expect(lines[2], contains('"\'=HYPERLINK(""http://evil"")"'));
  });

  test('new statuses have labels and count as unpaid endings', () {
    expect(PaymentState.label('cancelled'), 'Cancelled');
    expect(PaymentState.label('refunded'), 'Refunded');
    expect(pay('a', status: 'cancelled').endedUnpaid, isTrue);
    expect(pay('b', status: 'refunded').endedUnpaid, isFalse);
    expect(pay('c', status: 'refunded').countsAsRevenue, isFalse);
  });
}
