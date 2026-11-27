import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../design/app_colors.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../utils/formatters.dart';
import 'care_plan.dart';

// =====================================================
// PAYMENTS  (collection: payments)
//
// kind 'subscription' = an AC Care plan month
// kind 'service'      = the final quotation of a completed job
// (Payments from before this update have no kind: they are plan
// payments.)
//
// Written ONLY by the payment server (Cloud Function, after ToyyibPay
// confirms) or by the admin when they record a cash / bank-transfer
// payment (gateway 'Manual'). The apps never mark anything paid.
// =====================================================

class PaymentKind {
  PaymentKind._();
  static const String subscription = 'subscription';
  static const String service = 'service';
}

class PaymentState {
  PaymentState._();
  static const String pending = 'pending';

  /// Verified by the payment server (the spec's "successful").
  static const String paid = 'paid';

  /// The bank declined it, or ToyyibPay could not make the bill.
  static const String failed = 'failed';

  /// Nobody paid before the bill closed (customer cancelled or left).
  static const String cancelled = 'cancelled';

  /// Paid, then the admin returned the money (recordRefund on the server).
  static const String refunded = 'refunded';

  static const List<String> all = [pending, paid, failed, cancelled, refunded];

  /// What people see.
  static String label(String s) {
    switch (s) {
      case paid:
        return 'Paid';
      case failed:
        return 'Failed';
      case cancelled:
        return 'Cancelled';
      case refunded:
        return 'Refunded';
      default:
        return 'Processing';
    }
  }

  /// Ended without money: the customer can pay again with a new bill.
  static bool unpaidEnd(String s) => s == failed || s == cancelled;

  static Color color(String s) {
    switch (s) {
      case paid:
        return AppColors.success;
      case failed:
        return AppColors.danger;
      case cancelled:
        return Colors.grey;
      case refunded:
        return AppColors.statusRefunded;
      default:
        return AppColors.primary;
    }
  }

  static IconData icon(String s) {
    switch (s) {
      case paid:
        return LucideIcons.badgeCheck;
      case failed:
        return LucideIcons.circleAlert;
      case cancelled:
        return LucideIcons.ban;
      case refunded:
        return LucideIcons.undo2;
      default:
        return LucideIcons.hourglass;
    }
  }
}

/// Ways the admin can record a payment received outside ToyyibPay.
const List<String> manualPaymentMethods = ['Cash', 'Bank transfer', 'DuitNow QR', 'Card terminal'];

class PaymentRecord {
  PaymentRecord._(this.id, Map<String, dynamic> d)
      : kind = asText(d['kind'], PaymentKind.subscription),
        customerId = asText(d['customerId']),
        customerName = asText(d['customerName'], 'Customer'),
        status = asText(d['status'], PaymentState.pending),
        amountSen = d['amountSen'] is num ? asSen(d['amountSen']) : ((asDouble(d['amount']) ?? 0) * 100).round(),
        plan = asText(d['plan']),
        planId = asText(d['planId']),
        unitCount = asInt(d['unitCount'], 1),
        requestId = asText(d['requestId']),
        requestCode = asText(d['requestCode']),
        gateway = asText(d['gateway'], 'ToyyibPay'),
        method = asText(d['method'] ?? d['channel']),
        reference = asText(d['reference']),
        invoiceNo = asText(d['invoiceNo']),
        billCode = asText(d['billCode']),
        paymentUrl = asText(d['paymentUrl']),
        error = asText(d['error']),
        sandbox = d['sandbox'] == true,
        recordedByName = asText(d['recordedByName']),
        paymentMethod = asText(d['paymentMethod']),
        transactionId = asText(d['transactionId'] ?? d['invoiceNo']),
        failReason = asText(d['failReason']),
        duplicateOf = asText(d['duplicateOf']),
        refundReference = asText(d['refundReference']),
        refundNote = asText(d['refundNote']),
        refundedByName = asText(d['refundedByName']),
        refundedAt = asDateTime(d['refundedAt']),
        createdAt = asDateTime(d['createdAt']),
        paidAt = asDateTime(d['paidAt']);

  factory PaymentRecord.fromDoc(DocumentSnapshot doc) =>
      PaymentRecord._(doc.id, (doc.data() as Map<String, dynamic>?) ?? const {});

  /// For tests and lists built from plain data.
  factory PaymentRecord.fromMap(String id, Map<String, dynamic> data) => PaymentRecord._(id, data);

  final String id;
  final String kind;
  final String customerId;
  final String customerName;
  final String status;
  final int amountSen;
  final String plan;
  final String planId;
  final int unitCount;
  final String requestId;
  final String requestCode;
  final String gateway;
  final String method;
  final String reference;
  final String invoiceNo;
  final String billCode;
  final String paymentUrl;
  final String error;
  final bool sandbox;
  final String recordedByName;

  /// What ToyyibPay says was used, e.g. 'FPX' (set when it is paid).
  final String paymentMethod;

  /// ToyyibPay's transaction (invoice) number. '' until paid.
  final String transactionId;

  /// Why it ended unpaid: 'declined', 'expired' or 'not_started'.
  final String failReason;

  /// Set when this was a second payment for an already-paid job.
  final String duplicateOf;
  final String refundReference;
  final String refundNote;
  final String refundedByName;
  final DateTime? refundedAt;
  final DateTime? createdAt;
  final DateTime? paidAt;

  bool get isService => kind == PaymentKind.service;
  bool get isPaid => status == PaymentState.paid;
  bool get isRefunded => status == PaymentState.refunded;

  /// Failed or cancelled: no money was taken.
  bool get endedUnpaid => PaymentState.unpaidEnd(status);

  /// Real money kept: paid, not a test payment and not a duplicate.
  bool get countsAsRevenue => isPaid && !sandbox && duplicateOf.isEmpty;
  bool get isManual => gateway == 'Manual';

  /// The receipt number people can quote: ToyyibPay's invoice number,
  /// or our own id for cash / bank transfer.
  String get receiptNo => invoiceNo.isNotEmpty ? invoiceNo : 'AC-${id.length > 8 ? id.substring(0, 8).toUpperCase() : id}';

  /// How it was paid, for receipts.
  String get methodLabel {
    if (isManual) return method.isEmpty ? 'Recorded by admin' : method;
    if (paymentMethod.isNotEmpty) return paymentMethod == 'FPX' ? 'Online Banking (FPX)' : paymentMethod;
    if (method == 'card') return 'Debit / Credit Card';
    if (method == 'fpx') return 'Online Banking (FPX)';
    return gateway;
  }

  String get title => isService ? 'Service $requestCode' : (plan.isEmpty ? 'AC Care plan' : plan);

  DateTime? get when => paidAt ?? createdAt;
}
