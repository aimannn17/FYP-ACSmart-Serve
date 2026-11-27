import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ac_smartserve/features/technician/payments/technician_payments_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// ignore: subtype_of_sealed_class
class _Ref extends Fake implements DocumentReference<Map<String, dynamic>> {
  _Ref(this.id);
  @override
  final String id;
}

// ignore: subtype_of_sealed_class
class _Doc extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _Doc(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;
  @override
  DocumentReference<Map<String, dynamic>> get reference => _Ref(id);
  @override
  Map<String, dynamic> data() => _data;
  @override
  bool get exists => true;
}

ServiceRequest job(String id, String paymentStatus, int sen) => ServiceRequest.fromDoc(_Doc('job$id', {
      'requestCode': 'SR-$id',
      'customerName': 'Aina',
      'issue': 'Repair',
      'status': 'Completed',
      'technicianId': 'tech1',
      'paymentStatus': paymentStatus,
      'quotationTotalSen': sen,
      'completedAt': DateTime(2026, 10, 20),
    }));

void main() {
  setUpAll(LanguageController.useTestStorage);

  testWidgets('technician sees paid and awaiting totals, and can filter (read-only)', (tester) async {
    final jobs = [
      job('1001', RequestPayment.paid, 13500),
      job('1002', RequestPayment.pending, 9000),
      job('1003', RequestPayment.failed, 1000),
      job('1004', RequestPayment.refunded, 4000),
      job('1005', RequestPayment.none, 0),
    ];
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(body: TechnicianPaymentsPage(jobs: () => Stream.value(jobs))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('RM135.00'), findsWidgets);
    expect(find.text('RM100.00'), findsOneWidget); // awaiting: 90 + 10
    expect(find.text('All (4)'), findsOneWidget); // "no payment needed" is not listed
    await tester.tap(find.text('Refunded (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SR-1004'), findsWidgets);
    expect(find.textContaining('SR-1001'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
