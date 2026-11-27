import 'dart:convert';

import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

// =====================================================
// TOYYIBPAY DEMO MODE (no Cloud Functions, no Blaze plan)
//
// FOR A DEMO ONLY. The app talks to the ToyyibPay SANDBOX
// (dev.toyyibpay.com) itself, instead of going through our Cloud
// Functions. No real money can move: the address below is fixed to the
// sandbox.
//
// Turned on only when the app is started with the sandbox key:
//
//   flutter run --dart-define=TOYYIB_SECRET=<sandbox key> --dart-define=TOYYIB_CATEGORY=poz8vmm9
//
// The key is NOT written in the code, but it is inside the app that is
// built with it, and the demo security rules (DEMO_PAYMENT_RULES.txt)
// let a customer write their own payment. That is fine for a sandbox
// demo and NOT safe for real money: for real payments, start the app
// without --dart-define (it then uses the Cloud Functions), remove the
// demo rules and follow the ToyyibPay setup guide.
//
// Same results as the Cloud Function: a payments/{id} record, the plan
// month switched on (CareService.nextPeriod) or the job marked Paid,
// and notifications. A payment only turns Paid after ToyyibPay's
// getBillTransactions says it is paid, for the right amount.
// =====================================================

class ToyyibDemo {
  ToyyibDemo._();

  static const String secretKey = String.fromEnvironment('TOYYIB_SECRET');
  static const String categoryCode = String.fromEnvironment('TOYYIB_CATEGORY', defaultValue: 'poz8vmm9');

  /// Always the sandbox: this mode can never take real money.
  static const String baseUrl = 'https://dev.toyyibpay.com';

  static bool get enabled => secretKey.isNotEmpty;

  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get _payments => _db.collection('payments');
  static CollectionReference<Map<String, dynamic>> get _notes => _db.collection('notifications');

  /// For tests: replace the HTTP client.
  static http.Client client = http.Client();

  // ---------------- ToyyibPay API ----------------

  static Future<dynamic> _post(String path, Map<String, String> fields) async {
    final res = await client.post(Uri.parse('$baseUrl/index.php/api/$path'), body: fields);
    try {
      return jsonDecode(res.body);
    } catch (_) {
      // ToyyibPay answers errors as plain text (e.g. "[KEY-DID-NOT-EXIST]").
      final text = res.body.length > 120 ? res.body.substring(0, 120) : res.body;
      throw ActionNotAllowed('ToyyibPay answered: $text');
    }
  }

  /// ToyyibPay only accepts letters, numbers, spaces and _ in bill names.
  static String clean(String text, int max) {
    final t = text.replaceAll(RegExp(r'[^A-Za-z0-9 _]'), '').trim();
    return t.length > max ? t.substring(0, max) : t;
  }

  // ---------------- 1. make the bill ----------------

  /// Same answer as the Cloud Functions createToyyibBill / createServiceBill:
  /// {'paymentId': ..., 'paymentUrl': ...}.
  static Future<Map<String, String>> createBill(String function, Map<String, dynamic> data) async {
    final payer = await _payer();
    final channelKey = (data['channel'] ?? 'fpx').toString();
    final channel = channelKey == 'card' ? '1' : '0';
    final paymentRef = _payments.doc();

    late String billName;
    late String billDescription;
    late int amountSen;
    if (function == 'createToyyibBill') {
      final plan = await _planPayment(paymentRef, payer, data, channelKey);
      billName = 'AC Smart ${plan.name}';
      billDescription = '${plan.name} for ${plan.units} AC unit${plan.units == 1 ? '' : 's'} ${payer.name}';
      amountSen = plan.amountSen;
    } else if (function == 'createServiceBill') {
      final job = await _servicePayment(paymentRef, payer, (data['requestId'] ?? '').toString(), channelKey);
      billName = 'AC Smart ${job.code}';
      billDescription = 'Service ${job.code} for ${payer.name}';
      amountSen = job.amountSen;
    } else {
      throw ActionNotAllowed('Unknown payment.');
    }

    dynamic result;
    try {
      result = await _post('createBill', {
        'userSecretKey': secretKey,
        'categoryCode': categoryCode,
        'billName': clean(billName, 30),
        'billDescription': clean(billDescription, 100),
        'billPriceSetting': '1',
        'billPayorInfo': '1',
        'billAmount': '$amountSen', // in sen
        // No server to come back to: ToyyibPay shows its own receipt and
        // the customer switches back to the app, which then checks.
        'billReturnUrl': baseUrl,
        'billCallbackUrl': '',
        'billExternalReferenceNo': paymentRef.id,
        'billTo': payer.name,
        'billEmail': payer.email,
        'billPhone': payer.phone,
        'billSplitPayment': '0',
        'billSplitPaymentArgs': '',
        'billPaymentChannel': channel,
        'billContentEmail': 'Thank you for using AC Smart (demo).',
        'billChargeToCustomer': '',
        'billExpiryDays': '1',
      });
    } catch (e) {
      await _markFailed(paymentRef.id, 'Could not create the bill.', notStarted: true);
      rethrow;
    }
    final billCode = result is List && result.isNotEmpty && result.first is Map ? (result.first['BillCode'] ?? '').toString() : '';
    if (billCode.isEmpty) {
      await _markFailed(paymentRef.id, 'ToyyibPay did not return a bill.', notStarted: true);
      throw ActionNotAllowed('ToyyibPay did not return a bill. Check the Category Code and the sandbox Secret Key.');
    }
    final paymentUrl = '$baseUrl/$billCode';
    await paymentRef.update({'billCode': billCode, 'paymentUrl': paymentUrl});
    return {'paymentId': paymentRef.id, 'paymentUrl': paymentUrl};
  }

  static Future<_Payer> _payer() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw ActionNotAllowed('Please log in first.');
    final d = (await _db.collection('users').doc(user.uid).get()).data() ?? const {};
    if ((d['role'] ?? 'customer') != 'customer') throw ActionNotAllowed('Only customers can pay here.');
    final fullName = (d['name'] ?? '').toString();
    final email = (d['email'] ?? user.email ?? '').toString().trim();
    final phone = (d['phone'] ?? '').toString().replaceAll(RegExp(r'[^0-9+]'), '');
    if (email.isEmpty) throw ActionNotAllowed('Your account has no email address.');
    if (phone.isEmpty) throw ActionNotAllowed('Please add your phone number in Settings first.');
    final name = clean(fullName, 60);
    return _Payer(user.uid, name.isEmpty ? 'Customer' : name, fullName.isEmpty ? 'Customer' : fullName, email, phone);
  }

  /// A plan month: the price comes from settings/plans, never from the screen.
  static Future<({String name, int units, int amountSen})> _planPayment(
    DocumentReference<Map<String, dynamic>> paymentRef,
    _Payer payer,
    Map<String, dynamic> data,
    String channelKey,
  ) async {
    final settings = await CareService.loadSettings();
    final planId = (data['planId'] ?? '').toString();
    final plan = settings.plan(planId);
    if (plan == null || plan.priceSen <= 0) throw ActionNotAllowed('Unknown plan.');
    final unitIds = <String>{for (final id in (data['unitIds'] as List? ?? const [])) id.toString()}.toList();
    if (unitIds.isEmpty) throw ActionNotAllowed('Choose at least one AC unit for the plan.');
    if (unitIds.length > settings.maxUnits) throw ActionNotAllowed('A plan can cover at most ${settings.maxUnits} AC units.');
    final units = <Map<String, String>>[];
    for (final id in unitIds) {
      final ac = await _db.collection('airConditioners').doc(id).get();
      if (!ac.exists || ac.data()?['ownerId'] != payer.uid) throw ActionNotAllowed('You can only cover your own AC units.');
      final name = (ac.data()?['name'] ?? 'AC unit').toString();
      units.add({'id': id, 'name': name.length > 60 ? name.substring(0, 60) : name});
    }
    final subSnap = await CareService.subscriptions.doc(payer.uid).get();
    final existing = subSnap.exists ? Subscription.fromDoc(subSnap) : null;
    if (CareService.isSameActive(existing, planId, DateTime.now()) &&
        !CareService.sameUnitIds(existing!.coveredUnits.map((u) => u.id), unitIds)) {
      throw ActionNotAllowed('To change the covered AC units, wait until your current month ends on '
          '${formatDateEn(existing.expiresAt!)}, or ask the admin.');
    }
    final amountSen = plan.priceSen * units.length;
    await paymentRef.set({
      'kind': PaymentKind.subscription,
      'customerId': payer.uid,
      'customerName': payer.fullName,
      'email': payer.email,
      'plan': plan.name,
      'planId': plan.id,
      'unitCount': units.length,
      'unitIds': unitIds,
      'units': units,
      'amountSen': amountSen,
      'amount': amountSen / 100,
      'amountText': formatRM(amountSen),
      'channel': channelKey,
      'gateway': 'ToyyibPay',
      'sandbox': true,
      'demo': true,
      'status': PaymentState.pending,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return (name: plan.name, units: units.length, amountSen: amountSen);
  }

  /// A completed job: the amount is the saved final quotation.
  static Future<({String code, int amountSen})> _servicePayment(
    DocumentReference<Map<String, dynamic>> paymentRef,
    _Payer payer,
    String requestId,
    String channelKey,
  ) async {
    if (requestId.isEmpty) throw ActionNotAllowed('Unknown request.');
    final reqRef = _db.collection('serviceRequests').doc(requestId);
    final quoteRef = _db.collection('quotations').doc(requestId);
    return _db.runTransaction((tx) async {
      final rSnap = await tx.get(reqRef);
      final qSnap = await tx.get(quoteRef);
      if (!rSnap.exists || !qSnap.exists) throw ActionNotAllowed('This job has no final quotation yet.');
      final r = rSnap.data()!;
      final q = qSnap.data()!;
      if (r['customerId'] != payer.uid || q['customerId'] != payer.uid) throw ActionNotAllowed('This is not your job.');
      if (r['status'] != RequestStatus.completed) throw ActionNotAllowed('You can pay only after the job is completed.');
      if (q['status'] == QuoteStatus.paid || r['paymentStatus'] == RequestPayment.paid) {
        throw ActionNotAllowed('This job is already paid.');
      }
      if (q['status'] == QuoteStatus.refunded) throw ActionNotAllowed('The payment for this job was refunded. Please contact us.');
      final total = q['totalSen'];
      if (total is! int || total <= 0) throw ActionNotAllowed('There is nothing to pay for this job.');
      final code = (q['requestCode'] ?? r['requestCode'] ?? '').toString();
      tx.set(paymentRef, {
        'kind': PaymentKind.service,
        'customerId': payer.uid,
        'customerName': payer.fullName,
        'email': payer.email,
        'requestId': requestId,
        'requestCode': code,
        'amountSen': total,
        'amount': total / 100,
        'amountText': formatRM(total),
        'channel': channelKey,
        'gateway': 'ToyyibPay',
        'sandbox': true,
        'demo': true,
        'status': PaymentState.pending,
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.update(quoteRef, {
        'pendingPaymentId': paymentRef.id,
        'status': QuoteStatus.processing,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      tx.update(reqRef, {'paymentStatus': RequestPayment.processing, 'updatedAt': FieldValue.serverTimestamp()});
      return (code: code, amountSen: total);
    });
  }

  // ---------------- 2. check with ToyyibPay ----------------

  /// Asks ToyyibPay what happened to the bill and saves the result.
  /// Returns the payment's status afterwards ('paid', 'pending', 'failed').
  static Future<String> check(String paymentId) async {
    final ref = _payments.doc(paymentId);
    final snap = await ref.get();
    if (!snap.exists) return 'missing';
    final p = snap.data()!;
    final status = (p['status'] ?? '').toString();
    if (status != PaymentState.pending) return status;
    final billCode = (p['billCode'] ?? '').toString();
    if (billCode.isEmpty) return status;
    final amountSen = p['amountSen'] as int? ?? 0;

    final list = await _post('getBillTransactions', {'billCode': billCode, 'userSecretKey': secretKey});
    final txs = [
      for (final t in (list is List ? list : const []))
        if (t is Map) t,
    ].where((t) {
      final refNo = (t['billExternalReferenceNo'] ?? '').toString();
      return refNo.isEmpty || refNo == paymentId;
    }).toList();
    final paid = txs.where((t) =>
        t['billpaymentStatus'].toString() == '1' &&
        ((double.tryParse(t['billpaymentAmount'].toString()) ?? -1) * 100).round() == amountSen);

    if (paid.isEmpty) {
      if (txs.isNotEmpty && txs.every((t) => t['billpaymentStatus'].toString() == '3')) {
        await _markFailed(paymentId, 'The payment did not go through.');
        return PaymentState.failed;
      }
      return status;
    }
    final details = paidDetails(paid.first);
    if ((p['kind'] ?? PaymentKind.subscription) == PaymentKind.service) {
      await _servicePaid(ref, details);
    } else {
      await _planPaid(ref, details);
    }
    return PaymentState.paid;
  }

  /// What ToyyibPay told us about the successful transaction.
  static Map<String, dynamic> paidDetails(Map t) {
    String cut(Object? v, int max) {
      final s = (v ?? '').toString();
      return s.length > max ? s.substring(0, max) : s;
    }

    final invoiceNo = (t['billpaymentInvoiceNo'] ?? '').toString();
    return {
      'invoiceNo': invoiceNo,
      'transactionId': invoiceNo,
      'paymentMethod': cut(t['billpaymentChannel'], 40),
      'gatewayPaidAt': cut(t['billPaymentDate'], 40),
    };
  }

  static void _note(Transaction tx, String id, String recipientId, String createdBy, String title, String body, String type,
      {String category = NotificationCategory.account, String requestId = '', String requestCode = ''}) {
    tx.set(_notes.doc(id), {
      'recipientId': recipientId,
      'title': title,
      'body': body,
      'type': type,
      'category': category,
      'requestId': requestId,
      'requestCode': requestCode,
      'read': false,
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': createdBy,
    });
  }

  /// Plan month paid: switch the subscription on (same rules as the server).
  static Future<void> _planPaid(DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> details) async {
    final settings = await CareService.loadSettings();
    await _db.runTransaction((tx) async {
      final fresh = await tx.get(ref);
      final p = fresh.data() ?? const {};
      if (p['status'] != PaymentState.pending) return;
      final uid = (p['customerId'] ?? '').toString();
      final subRef = CareService.subscriptions.doc(uid);
      final subSnap = await tx.get(subRef);
      final existing = subSnap.exists ? Subscription.fromDoc(subSnap) : null;
      final planId = (p['planId'] ?? '').toString();
      final plan = settings.plan(planId);
      if (plan == null) throw ActionNotAllowed('Unknown plan.');
      final units = [
        for (final u in (p['units'] as List? ?? const []))
          if (u is Map) CoveredUnit(id: u['id'].toString(), name: (u['name'] ?? 'AC unit').toString()),
      ];
      final period = CareService.nextPeriod(existing: existing, plan: plan, units: units, now: DateTime.now(), settings: settings);
      tx.update(ref, {'status': PaymentState.paid, 'paidAt': FieldValue.serverTimestamp(), ...details});
      tx.set(
        subRef,
        {
          ...period,
          'customerId': uid,
          'customerName': p['customerName'] ?? '',
          'paymentId': ref.id,
          'paidVia': 'ToyyibPay',
          'sandbox': true,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      final until = formatDateEn((period['expiresAt'] as Timestamp).toDate());
      final amount = p['amountText'] ?? '';
      _note(tx, 'pay_${ref.id}_$uid', uid, uid, 'Subscription activated',
          'We received $amount (test payment). Your ${plan.name} plan is active until $until.', 'subscription_activated');
      _note(tx, 'pay_${ref.id}_admins', 'admins', uid, 'New subscription payment',
          '${p['customerName']} paid $amount (test payment) for ${plan.name} (${units.length} AC unit${units.length == 1 ? '' : 's'}).',
          'subscription_activated');
    });
  }

  /// Service job paid: mark the quotation and the request Paid, once.
  static Future<void> _servicePaid(DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> details) async {
    await _db.runTransaction((tx) async {
      final fresh = await tx.get(ref);
      final p = fresh.data() ?? const {};
      if (p['status'] != PaymentState.pending) return;
      final uid = (p['customerId'] ?? '').toString();
      final requestId = (p['requestId'] ?? '').toString();
      final code = (p['requestCode'] ?? '').toString();
      final quoteRef = _db.collection('quotations').doc(requestId);
      final reqRef = _db.collection('serviceRequests').doc(requestId);
      final qSnap = await tx.get(quoteRef);
      final rSnap = await tx.get(reqRef);
      final q = qSnap.data() ?? const {};
      final r = rSnap.data() ?? const {};
      final amount = p['amountText'] ?? '';
      final paidFields = {'status': PaymentState.paid, 'paidAt': FieldValue.serverTimestamp(), ...details};

      // Already paid another way: keep the record, flagged for a refund.
      if (q['status'] == QuoteStatus.paid && (q['paymentId'] ?? '') != '' && q['paymentId'] != ref.id) {
        tx.update(ref, {...paidFields, 'duplicateOf': q['paymentId']});
        _note(tx, 'pay_${ref.id}_admins', 'admins', uid, 'Duplicate payment for $code',
            '${p['customerName']} paid $amount (test payment) but $code was already paid. Please refund this payment.',
            'payment_duplicate', requestId: requestId, requestCode: code);
        return;
      }
      tx.update(ref, paidFields);
      if (qSnap.exists) {
        tx.update(quoteRef, {
          'status': QuoteStatus.paid,
          'paymentId': ref.id,
          'pendingPaymentId': FieldValue.delete(),
          'paidAt': FieldValue.serverTimestamp(),
          'paidVia': 'ToyyibPay',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      if (rSnap.exists) {
        tx.update(reqRef, {
          'paymentStatus': RequestPayment.paid,
          'paymentId': ref.id,
          'paidAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'timeline': FieldValue.arrayUnion([
            {
              'action': 'Payment received',
              'byUid': uid,
              'byName': 'ToyyibPay',
              'byRole': 'system',
              'at': Timestamp.now(),
              'note': '$amount (test payment)',
            }
          ]),
        });
      }
      final extra = (requestId: requestId, requestCode: code);
      _note(tx, 'pay_${ref.id}_$uid', uid, uid, 'Payment received for $code',
          'We received $amount (test payment). Your receipt is in Payment History.', 'payment_paid',
          requestId: extra.requestId, requestCode: extra.requestCode);
      final techId = (r['technicianId'] ?? '').toString();
      if (techId.isNotEmpty) {
        _note(tx, 'pay_${ref.id}_$techId', techId, uid, 'Payment received for $code',
            'The customer paid $amount (test payment).', 'payment_paid',
            category: NotificationCategory.requests, requestId: extra.requestId, requestCode: extra.requestCode);
      }
      _note(tx, 'pay_${ref.id}_admins', 'admins', uid, 'Service payment $code', '${p['customerName']} paid $amount (test payment).',
          'payment_paid', requestId: extra.requestId, requestCode: extra.requestCode);
    });
  }

  /// A bill that ended without money. The job goes back to Failed
  /// (declined) or Pending Payment (bill not made), so the customer can
  /// pay again.
  static Future<void> _markFailed(String paymentId, String error, {bool notStarted = false}) async {
    final ref = _payments.doc(paymentId);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final p = snap.data()!;
      if (p['status'] != PaymentState.pending) return;
      DocumentReference<Map<String, dynamic>>? quoteRef;
      var stillOpen = false;
      if (p['kind'] == PaymentKind.service) {
        quoteRef = _db.collection('quotations').doc((p['requestId'] ?? '').toString());
        final q = await tx.get(quoteRef);
        stillOpen = q.exists && q.data()?['status'] != QuoteStatus.paid && q.data()?['pendingPaymentId'] == paymentId;
      }
      tx.update(ref, {
        'status': PaymentState.failed,
        'failReason': notStarted ? 'not_started' : 'declined',
        'error': error,
        'checkedAt': FieldValue.serverTimestamp(),
      });
      if (stillOpen && quoteRef != null) {
        final shown = notStarted ? QuoteStatus.pendingPayment : QuoteStatus.failed;
        tx.update(quoteRef, {'status': shown, 'pendingPaymentId': FieldValue.delete(), 'updatedAt': FieldValue.serverTimestamp()});
        tx.update(_db.collection('serviceRequests').doc((p['requestId'] ?? '').toString()), {
          'paymentStatus': shown,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
  }
}

class _Payer {
  const _Payer(this.uid, this.name, this.fullName, this.email, this.phone);
  final String uid;
  final String name;
  final String fullName;
  final String email;
  final String phone;
}
