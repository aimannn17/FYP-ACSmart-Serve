import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/features/customer/services/widgets/request_progress.dart';
import 'package:ac_smartserve/features/technician/reports/charges_form.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

// Tests for the AC Care update in the phone app:
//  - the customer's progress shows only the stages that really happen
//  - the technician's money boxes turn "45.50" into 4550 sen
//  - the charges form gives QuoteCalculator the right numbers

// ignore: subtype_of_sealed_class
class _FakeRef extends Fake implements DocumentReference<Map<String, dynamic>> {
  _FakeRef(this.id);
  @override
  final String id;
}

// ignore: subtype_of_sealed_class
class _FakeDoc extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDoc(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;
  @override
  DocumentReference<Map<String, dynamic>> get reference => _FakeRef(id);
  @override
  Map<String, dynamic> data() => _data;
  @override
  bool get exists => true;
}

ServiceRequest _request(Map<String, dynamic> data) => ServiceRequest.fromDoc(_FakeDoc('abcdefghij', {
      'requestCode': 'SR-1042',
      'customerId': 'c1',
      'issue': 'Repair',
      'technicianId': 't1',
      'technicianName': 'Ali',
      'technicianResponse': 'Accepted',
      ...data,
    }));

List<String> _labels(ServiceRequest r) => requestLifecycle(r).map((s) => s.label).toList();
List<String> _reached(ServiceRequest r) => requestLifecycle(r).where((s) => s.reached).map((s) => s.label).toList();

void main() {
  setUpAll(LanguageController.useTestStorage);

  group('customer progress', () {
    test('a new request: requested, then the rest still to come', () {
      final r = _request({'status': 'Pending', 'technicianId': null, 'technicianName': null, 'technicianResponse': ''});
      expect(_labels(r), ['Requested', 'Technician assigned', 'In Progress', 'Completed', 'Payment']);
      expect(_reached(r), ['Requested']);
    });

    test('a job finished in one visit has no On Hold / Rescheduled stage', () {
      final r = _request({'status': 'Completed', 'paymentStatus': 'Pending Payment', 'quotationTotalSen': 4550});
      expect(_labels(r), ['Requested', 'Technician assigned', 'In Progress', 'Completed', 'Pending Payment', 'Paid']);
      expect(_reached(r), ['Requested', 'Technician assigned', 'In Progress', 'Completed', 'Pending Payment']);
    });

    test('on hold without a return date: Rescheduled is still to come', () {
      final r = _request({'status': 'On Hold', 'holdReason': 'Waiting for spare parts', 'visitCount': 1});
      expect(_labels(r), ['Requested', 'Technician assigned', 'In Progress', 'On Hold', 'Rescheduled', 'Completed', 'Payment']);
      expect(_reached(r).last, 'On Hold');
    });

    test('on hold with a confirmed return visit: Rescheduled is reached', () {
      final r = _request({
        'status': 'On Hold',
        'holdReason': 'Waiting for spare parts',
        'returnVisitAt': Timestamp.fromDate(DateTime(2026, 10, 20, 10)),
      });
      expect(r.isRescheduled, isTrue);
      expect(_reached(r).last, 'Rescheduled');
    });

    test('work resumed on the return visit', () {
      final r = _request({
        'status': 'In Progress',
        'visitCount': 2,
        'returnVisitAt': Timestamp.fromDate(DateTime(2026, 10, 20, 10)),
      });
      expect(_labels(r), contains('Work resumed'));
      expect(_reached(r).last, 'Work resumed');
      expect(_labels(r).last, 'Payment');
    });

    test('paid job: every stage reached', () {
      final r = _request({'status': 'Completed', 'paymentStatus': 'Paid', 'quotationTotalSen': 4550});
      final steps = requestLifecycle(r);
      expect(steps.every((s) => s.reached), isTrue);
      expect(steps.last.label, 'Paid');
    });

    test('nothing to pay: no payment stages at all', () {
      final r = _request({'status': 'Completed', 'paymentStatus': 'No Payment Needed', 'quotationTotalSen': 0});
      expect(_labels(r).last, 'Completed');
      expect(_labels(r), isNot(contains('Paid')));
    });

    test('failed payment is shown as a problem', () {
      final r = _request({'status': 'Completed', 'paymentStatus': 'Failed', 'quotationTotalSen': 4550});
      final failed = requestLifecycle(r).firstWhere((s) => s.label == 'Payment failed');
      expect(failed.problem, isTrue);
      expect(requestLifecycle(r).last.reached, isFalse);
    });

    test('old completed job without a quotation: no payment stages', () {
      final r = _request({'status': 'Completed'});
      expect(r.hasQuotation, isFalse);
      expect(_labels(r).last, 'Completed');
    });
  });

  group('money boxes', () {
    test('parseRM', () {
      expect(parseRM(''), 0);
      expect(parseRM('45'), 4500);
      expect(parseRM('45.5'), 4550);
      expect(parseRM('45.50'), 4550);
      expect(parseRM('RM12.05'), 1205);
      expect(parseRM('1,250'), 125000);
      expect(parseRM('12.345'), isNull);
      expect(parseRM('abc'), isNull);
      expect(parseRM('-5'), isNull);
    });

    test('charges become a QuoteInput with the admin price for the general service', () {
      final c = ChargesController();
      addTearDown(c.dispose);
      c.generalQty = 2;
      c.labour.text = '60';
      c.gas.text = '120.50';
      c.transport = true;
      c.addPart();
      expect(c.numberProblems(), isEmpty);
      final input = c.input(8000);
      expect(input.generalQty, 2);
      expect(input.generalUnitSen, 8000);
      expect(input.labourSen, 6000);
      expect(input.gasSen, 12050);
      expect(input.transportApplies, isTrue);
      expect(input.parts, hasLength(1));
    });

    test('a bad amount is reported', () {
      final c = ChargesController();
      addTearDown(c.dispose);
      c.labour.text = '1.234';
      expect(c.numberProblems(), isNotEmpty);
    });
  });
}
