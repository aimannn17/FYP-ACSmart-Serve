import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';


// AC Care plan helpers: plan / priority labels, money text, quotation and payment chips, payment lists.

// ---------------- plans ----------------

/// The plan of a request ('' = no plan). Old requests may only have
/// the plan name.
String requestPlanId(ServiceRequest r) =>
    r.subscriberPlanId.isNotEmpty ? r.subscriberPlanId : PlanIds.fromName(r.subscriberPlanName);

/// Booking priority of a request: 2 = Premium (highest), 1 = Standard,
/// 0 = Basic or no plan. Read from the plan settings.
int requestPriority(ServiceRequest r, CareSettings? settings) {
  final id = requestPlanId(r);
  if (id.isEmpty) return 0;
  return (settings ?? CareSettings.defaults).plan(id)?.priority ?? 0;
}

// planColor(planId) and PlanBadge(planId:, planName:) come from ac_shared.

IconData planIcon(String planId) {
  switch (planId) {
    case PlanIds.premium:
      return LucideIcons.crown;
    case PlanIds.standard:
      return Icons.star_rounded;
    default:
      return LucideIcons.badgeCheck;
  }
}

/// Short tier name for filters: Premium / Standard / Basic.
String tierLabel(String planId) {
  switch (planId) {
    case PlanIds.premium:
      return 'Premium';
    case PlanIds.standard:
      return 'Standard';
    case PlanIds.basic:
      return 'Basic';
    default:
      return 'No plan';
  }
}

String priorityLabel(int p) {
  if (p >= 2) return 'Highest priority';
  if (p == 1) return 'Priority';
  return 'Normal queue';
}

Color subscriptionColor(String status) {
  switch (status) {
    case SubscriptionStatus.active:
      return AppColors.success;
    case SubscriptionStatus.expired:
      return AppColors.warning;
    case SubscriptionStatus.cancelled:
      return AppColors.danger;
    default:
      return Colors.grey;
  }
}

// ---------------- money ----------------

/// "15", "15.5", "15.50", "RM15" -> sen. null when it is not an amount.
int? parseRmToSen(String text) {
  final t = text.trim().replaceFirst(RegExp(r'^RM\s*', caseSensitive: false), '').replaceAll(',', '');
  final m = RegExp(r'^(\d{1,7})(?:\.(\d{1,2}))?$').firstMatch(t);
  if (m == null) return null;
  final ringgit = int.parse(m.group(1)!);
  final cents = m.group(2) == null ? 0 : int.parse(m.group(2)!.padRight(2, '0'));
  return ringgit * 100 + cents;
}

/// 1500 -> "15", 1550 -> "15.50" (for text boxes).
String senToRmText(int sen) => sen % 100 == 0 ? '${sen ~/ 100}' : (sen / 100).toStringAsFixed(2);

Color paymentStateColor(String state) => PaymentState.color(state);

IconData paymentStateIcon(String state) => PaymentState.icon(state);

/// Quotation statuses use the same words as the request payment status.
Widget quoteStatusChip(Quotation q) {
  if (!q.isFinal) return const StatusBadge('Old format', color: Colors.grey, icon: LucideIcons.history);
  return PaymentStatusChip(q.status);
}

const StatusBadge testPaymentChip = StatusBadge('Test payment', color: AppColors.statusRefunded, icon: LucideIcons.flaskConical);

const StatusBadge duplicatePaymentChip = StatusBadge('Duplicate – refund needed', color: AppColors.danger, icon: LucideIcons.copy);

// ---------------- payments with the "duplicate" mark ----------------

/// A payment plus duplicateOf: the payment server sets it when a
/// customer paid a job that was already paid ('' = not a duplicate).
typedef PaymentEntry = ({PaymentRecord payment, String duplicateOf});

PaymentEntry paymentEntryOf(DocumentSnapshot<Map<String, dynamic>> d) =>
    (payment: PaymentRecord.fromDoc(d), duplicateOf: asText(d.data()?['duplicateOf']));

List<PaymentEntry> _newestEntries(QuerySnapshot<Map<String, dynamic>> s) => s.docs.map(paymentEntryOf).toList()
  ..sort((a, b) => (b.payment.when ?? DateTime(2000)).compareTo(a.payment.when ?? DateTime(2000)));

/// Every payment, newest first (admin only).
Stream<List<PaymentEntry>> allPaymentEntries() => BillingService.payments.snapshots().map(_newestEntries);

/// The payments saved for one request (online attempts and money the
/// admin recorded), newest first.
Stream<List<PaymentEntry>> paymentEntriesForRequest(String requestId) =>
    BillingService.payments.where('requestId', isEqualTo: requestId).snapshots().map(_newestEntries);
