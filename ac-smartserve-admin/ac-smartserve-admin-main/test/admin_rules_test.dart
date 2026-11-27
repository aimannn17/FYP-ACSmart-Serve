import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/modules/dashboard/dashboard_page.dart';
import 'package:ac_smartserve/modules/service_reports/report_details.dart';
import 'package:ac_smartserve/modules/service_requests/request_widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

// Checks for the admin pages that need no Firebase connection: which
// status changes the dropdown offers, how a technician's report is read,
// and which failed payments the dashboard counts.

// Tiny stand-ins for Firestore documents (Firestore marks these classes
// "sealed"; a fake is fine in tests).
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

ServiceRequest _request(String status) => ServiceRequest.fromDoc(_FakeDoc('req1', {'status': status}));

Quotation _quote(String id, String status, int totalSen) =>
    Quotation.fromDoc(_FakeDoc(id, {'requestId': id, 'status': status, 'totalSen': totalSen}));

PaymentRecord _payment(
  String id, {
  required String status,
  String kind = PaymentKind.subscription,
  String customer = 'c1',
  DateTime? at,
  bool sandbox = false,
}) => PaymentRecord.fromDoc(
  _FakeDoc(id, {
    'kind': kind,
    'customerId': customer,
    'status': status,
    'sandbox': sandbox,
    if (at != null) 'createdAt': Timestamp.fromDate(at),
    if (at != null && status == PaymentState.paid) 'paidAt': Timestamp.fromDate(at),
  }),
);

void main() {
  group('status dropdown', () {
    test('open jobs move only between Pending, Assigned and In Progress', () {
      expect(adminStatusChoices(_request(RequestStatus.pending)), [
        RequestStatus.pending,
        RequestStatus.assigned,
        RequestStatus.inProgress,
        RequestStatus.cancelled, // opens the cancel dialog
      ]);
      expect(adminStatusChoices(_request(RequestStatus.inProgress)), [
        RequestStatus.pending,
        RequestStatus.assigned,
        RequestStatus.inProgress,
      ]);
      for (final s in [RequestStatus.pending, RequestStatus.assigned, RequestStatus.inProgress]) {
        final choices = adminStatusChoices(_request(s));
        expect(choices, isNot(contains(RequestStatus.completed)));
        expect(choices, isNot(contains(RequestStatus.onHold)));
        expect(statusReadOnlyHint(_request(s)), isEmpty);
      }
    });

    test('On Hold, Completed and Cancelled are read-only with a hint', () {
      for (final s in [RequestStatus.onHold, RequestStatus.completed, RequestStatus.cancelled]) {
        expect(adminStatusChoices(_request(s)), isEmpty);
        expect(statusReadOnlyHint(_request(s)), isNotEmpty);
      }
      expect(statusReadOnlyHint(_request(RequestStatus.onHold)), contains('Schedule return visit'));
    });
  });

  group('service report', () {
    test('reads what the technician app saves', () {
      final r = ServiceReport.fromFirestore('abcdefgh', {
        'requestId': 'req1',
        'service': 'Not cold',
        'workDone': 'Cleaned the filter and coil.',
        'findings': 'Fan motor bearing is noisy.',
        'partsUsed': ['Capacitor × 2', '', 'Drain pipe'],
        'gasCheck': {'pressurePsi': 120.0, 'result': 'No leak found', 'leak': false, 'note': 'OK'},
      });
      expect(r.repairWork, 'Cleaned the filter and coil.');
      expect(r.diagnosis, 'Fan motor bearing is noisy.');
      expect(r.partsUsed, ['Capacitor × 2', 'Drain pipe']);
      expect(r.gasCheck?.result, 'No leak found');
      expect(r.gasCheck?.leak, isFalse);
      expect(r.gasCheck?.pressureText, '120 psi');
      expect(r.gasCheck?.note, 'OK');
    });

    test('older reports with diagnosis / repairWork still show', () {
      final r = ServiceReport.fromFirestore('abcdefgh', {
        'diagnosis': 'Low gas.',
        'repairWork': 'Topped up gas.',
        'findings': '', // empty findings fall back to the old field
      });
      expect(r.diagnosis, 'Low gas.');
      expect(r.repairWork, 'Topped up gas.');
      expect(r.partsUsed, isEmpty);
      expect(r.gasCheck, isNull);
    });

    test('a leak and a missing pressure are read safely', () {
      final gas = ReportGasCheck.fromMap({'pressurePsi': null, 'result': 'Leak found', 'leak': true, 'note': ''});
      expect(gas?.leak, isTrue);
      expect(gas?.pressureText, isNull);
      expect(gas?.note, isNull);
      expect(ReportGasCheck.fromMap({'pressurePsi': 98.5})?.pressureText, '98.5 psi');
      expect(ReportGasCheck.fromMap('not a map'), isNull);
    });
  });

  group('dashboard failed payments', () {
    final day1 = DateTime(2026, 10, 1, 10);
    final day2 = DateTime(2026, 10, 2, 10);

    test('only unpaid failed jobs are counted, not other quotations', () {
      final quotes = [
        _quote('a', QuoteStatus.failed, 5000),
        _quote('b', QuoteStatus.pendingPayment, 5000),
        _quote('c', QuoteStatus.paid, 5000),
        _quote('d', QuoteStatus.failed, 0),
      ];
      final open = openFailedPayments(quotes, const []);
      expect(open.jobs.map((q) => q.id), ['a']);
      expect(open.plans, isEmpty);
      // The "Pending Service Payments" card counts unpaid AND failed jobs.
      expect(quotes.where((q) => q.needsPayment).map((q) => q.id), ['a', 'b']);
    });

    test('a failed plan payment that was paid later, or a test payment, is not a problem', () {
      final payments = [
        _payment('p1', status: PaymentState.failed, at: day1),
        _payment('p2', status: PaymentState.paid, at: day2), // retry worked
        _payment('p3', status: PaymentState.failed, customer: 'c2', at: day1, sandbox: true),
        _payment('p4', status: PaymentState.failed, customer: 'c3', at: day2),
        _payment('p5', status: PaymentState.paid, customer: 'c3', at: day1), // paid BEFORE the failure
        _payment('p6', status: PaymentState.failed, kind: PaymentKind.service, customer: 'c4', at: day1),
      ];
      final open = openFailedPayments(const [], payments);
      expect(open.plans.map((p) => p.id), ['p4']);
      expect(open.jobs, isEmpty);
    });
  });
}
