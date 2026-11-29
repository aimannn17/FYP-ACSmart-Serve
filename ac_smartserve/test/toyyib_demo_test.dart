import 'package:ac_smartserve/features/customer/payments/toyyib_demo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('demo mode is off unless the app is started with the sandbox key', () {
    expect(ToyyibDemo.enabled, isFalse);
    expect(ToyyibDemo.baseUrl, 'https://dev.toyyibpay.com');
  });

  test('bill names keep only what ToyyibPay accepts', () {
    expect(ToyyibDemo.clean('AC Smart SR-1042 (Aina)!', 30), 'AC Smart SR1042 Aina');
    expect(ToyyibDemo.clean('x' * 40, 30).length, 30);
  });

  test('paid details come from the ToyyibPay transaction', () {
    final d = ToyyibDemo.paidDetails({'billpaymentInvoiceNo': 'TP123', 'billpaymentChannel': 'FPX', 'billPaymentDate': '15-11-2026 10:00:00'});
    expect(d['transactionId'], 'TP123');
    expect(d['paymentMethod'], 'FPX');
  });
}
