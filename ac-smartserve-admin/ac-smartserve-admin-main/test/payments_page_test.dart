import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';
import 'package:ac_smartserve/modules/payments/widgets/payment_widgets.dart';
import 'package:ac_smartserve/modules/payments/payments_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// The admin Payments page with sample data (no Firebase): it must draw
// on a wide and a narrow window, filter, page and open a receipt.

PaymentEntry entry(String id, {String status = 'paid', int sen = 2500, String name = 'Aina', String kind = 'service', int day = 10}) {
  final p = PaymentRecord.fromMap(id, {
    'kind': kind,
    'status': status,
    'amountSen': sen,
    'customerName': name,
    'customerId': 'c_$name',
    'requestCode': 'SR-$id',
    'plan': 'Standard Care',
    'gateway': 'ToyyibPay',
    'channel': 'fpx',
    'createdAt': DateTime.now().subtract(Duration(days: day)),
    if (status == 'paid') 'paidAt': DateTime.now().subtract(Duration(days: day)),
  });
  return (payment: p, duplicateOf: '');
}

Widget app(List<PaymentEntry> data, Size size) => MediaQuery(
      data: MediaQueryData(size: size),
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: PaymentsView(
            paymentsStream: Stream.value(data),
            quotationsStream: Stream.value(const <Quotation>[]),
          ),
        ),
      ),
    );

void main() {
  final data = [
    for (var i = 0; i < 30; i++) entry('p$i', sen: 1000 + i, day: i),
    entry('f1', status: 'failed', name: 'Ben', day: 2),
    entry('s1', kind: 'subscription', name: 'Chong', sen: 4000, day: 40),
  ];

  for (final size in [const Size(1400, 1000), const Size(420, 900)]) {
    testWidgets('draws at ${size.width.toInt()} px wide, filters, pages and opens a receipt', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(data, size));
      await tester.pumpAndSettle();
      expect(find.text('Total Revenue'), findsOneWidget);
      expect(find.text('Outstanding Payments'), findsOneWidget);
      await tester.scrollUntilVisible(find.textContaining('Page 1 of 2'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Page 1 of 2'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Page 2 of 2'), findsOneWidget);

      await tester.scrollUntilVisible(find.byType(TextField).first, -300, scrollable: find.byType(Scrollable).first);
      await tester.enterText(find.byType(TextField).first, 'Ben');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('View').first, 300, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('1 shown'), findsOneWidget);

      await tester.ensureVisible(find.text('View').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('View').first);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Record refund'), findsNothing); // a failed payment cannot be refunded
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a paid payment offers "Record refund", and the dialog needs the confirmation tick', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(onPressed: () => showPaymentReceipt(context, data.first.payment), child: const Text('open')),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record refund'));
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Record refund'));
    expect(button.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}
