import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_notification.dart';
import '../models/care_plan.dart';
import '../models/payment_record.dart';
import '../models/quotation.dart';
import '../models/service_request.dart';
import 'actor.dart';
import 'notification_service.dart';
import 'request_service.dart' show ActionNotAllowed;

// =====================================================
// BILLING: final quotations and payments
//
//   quotations/{requestId}   written by the technician when the job is
//                            completed (RequestService.completeService)
//   payments/{id}            kind 'service' or 'subscription'
//
// A payment is marked Paid ONLY when
//   * the payment server (Cloud Function) has asked ToyyibPay and
//     ToyyibPay says it is paid, or
//   * the admin records money they really received (cash, bank
//     transfer...) - gateway 'Manual', saved with the admin's name.
// Pressing a button in the customer app never marks anything paid.
// =====================================================

class BillingService {
  BillingService._();

  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get quotations => _db.collection('quotations');
  static CollectionReference<Map<String, dynamic>> get payments => _db.collection('payments');

  // ---------------- reading ----------------

  static Stream<Quotation?> watchQuotation(String requestId) =>
      quotations.doc(requestId).snapshots().map((d) => d.exists ? Quotation.fromDoc(d) : null);

  static Stream<List<Quotation>> quotationsForCustomer(String uid) => quotations
      .where('customerId', isEqualTo: uid)
      .snapshots()
      .map((s) => _newestQuotes(s.docs.map(Quotation.fromDoc).toList()));

  /// Admin only.
  static Stream<List<Quotation>> allQuotations() =>
      quotations.snapshots().map((s) => _newestQuotes(s.docs.map(Quotation.fromDoc).toList()));

  static Stream<List<PaymentRecord>> paymentsForCustomer(String uid) => payments
      .where('customerId', isEqualTo: uid)
      .snapshots()
      .map((s) => _newestPayments(s.docs.map(PaymentRecord.fromDoc).toList()));

  /// Admin only.
  static Stream<List<PaymentRecord>> allPayments() =>
      payments.snapshots().map((s) => _newestPayments(s.docs.map(PaymentRecord.fromDoc).toList()));

  static Stream<PaymentRecord?> watchPayment(String id) =>
      payments.doc(id).snapshots().map((d) => d.exists ? PaymentRecord.fromDoc(d) : null);

  static List<Quotation> _newestQuotes(List<Quotation> list) =>
      list..sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));

  static List<PaymentRecord> _newestPayments(List<PaymentRecord> list) =>
      list..sort((a, b) => (b.when ?? DateTime(2000)).compareTo(a.when ?? DateTime(2000)));

  // ---------------- admin: money received outside ToyyibPay ----------------

  /// The admin received [method] (cash, bank transfer...) for a
  /// completed job. Saves a Paid payment, marks the quotation and the
  /// request Paid, and tells the customer - all in one transaction, so
  /// the same quotation can never be paid twice.
  static Future<void> recordServicePayment(
    Actor admin, {
    required String requestId,
    required String method,
    String reference = '',
  }) async {
    if (!admin.isAdmin) throw ActionNotAllowed('Only the admin can record payments.');
    if (!manualPaymentMethods.contains(method)) throw ActionNotAllowed('Choose how the customer paid.');
    final payRef = payments.doc();
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final qSnap = await tx.get(quotations.doc(requestId));
      if (!qSnap.exists) throw ActionNotAllowed('This job has no final quotation yet.');
      final q = Quotation.fromDoc(qSnap);
      final rSnap = await tx.get(_db.collection('serviceRequests').doc(requestId));
      if (!rSnap.exists) throw ActionNotAllowed('This request no longer exists.');
      final r = ServiceRequest.fromDoc(rSnap);
      if (r.status != RequestStatus.completed) throw ActionNotAllowed('Only completed jobs can be paid.');
      if (q.isPaid) throw ActionNotAllowed('This quotation is already paid.');
      // The customer is paying online right now: recording cash as well
      // could make them pay twice.
      if (q.status == QuoteStatus.processing) {
        throw ActionNotAllowed('An online payment is in progress for this job. '
            'Wait until it finishes or expires (within 2 days), then record the cash payment.');
      }
      if (q.totalSen <= 0) throw ActionNotAllowed('This job has nothing to pay.');
      tx.set(payRef, {
        'kind': PaymentKind.service,
        'customerId': q.customerId,
        'customerName': q.customerName,
        'requestId': requestId,
        'requestCode': q.requestCode,
        'amountSen': q.totalSen,
        'amount': q.totalSen / 100,
        'amountText': formatRM(q.totalSen),
        'gateway': 'Manual',
        'method': method,
        'reference': reference.trim(),
        'status': PaymentState.paid,
        'sandbox': false,
        'recordedBy': admin.uid,
        'recordedByName': admin.name,
        'createdAt': FieldValue.serverTimestamp(),
        'paidAt': FieldValue.serverTimestamp(),
      });
      tx.update(qSnap.reference, {
        'status': QuoteStatus.paid,
        'paymentId': payRef.id,
        'paidAt': FieldValue.serverTimestamp(),
        'paidVia': 'Manual ($method)',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.update(rSnap.reference, {
        'paymentStatus': RequestPayment.paid,
        'paymentId': payRef.id,
        'paidAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([
          {
            'action': 'Payment received',
            'byUid': admin.uid,
            'byName': admin.name,
            'byRole': admin.role,
            'at': Timestamp.now(),
            'note': '${formatRM(q.totalSen)} – $method${reference.trim().isEmpty ? '' : ' (${reference.trim()})'}',
          }
        ]),
      });
      NotificationService.addToTransaction(tx, eventId, admin.uid, [
        NotificationDraft(
          recipientId: q.customerId,
          title: 'Payment received for ${q.requestCode}',
          body: 'We received ${formatRM(q.totalSen)} ($method). Your receipt is in Payment History.',
          type: 'payment_paid',
          category: NotificationCategory.account,
          requestId: requestId,
          requestCode: q.requestCode,
        ),
        if (q.technicianId.isNotEmpty)
          NotificationDraft(
            recipientId: q.technicianId,
            title: 'Payment received for ${q.requestCode}',
            body: 'The customer paid ${formatRM(q.totalSen)}.',
            type: 'payment_paid',
            requestId: requestId,
            requestCode: q.requestCode,
          ),
      ]);
    });
  }
}
