import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/features/customer/payments/receipt_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the receipt PDF is made for a paid service and a refunded plan payment', () async {
    for (final data in [
      {'kind': 'service', 'status': 'paid', 'amountSen': 13550, 'requestCode': 'SR-1042', 'transactionId': 'TP123', 'sandbox': true},
      {'kind': 'subscription', 'status': 'refunded', 'amountSen': 2500, 'plan': 'Standard Care', 'unitCount': 2, 'refundedAt': DateTime(2026, 10, 20)},
    ]) {
      final p = PaymentRecord.fromMap('pay123456789', {
        'customerName': 'Aina',
        'gateway': 'ToyyibPay',
        'channel': 'fpx',
        'paidAt': DateTime(2026, 10, 19, 10, 30),
        ...data,
      });
      final bytes = await buildReceiptPdf(p);
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(1000));
    }
  });
}
