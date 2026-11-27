import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/formatters.dart';
import 'care_plan.dart';

// =====================================================
// SUBSCRIPTION  (document: subscriptions/{customer uid})
//
// One document per customer. Written ONLY by the payment server
// (Cloud Function) after ToyyibPay confirms a payment, or by the admin
// when they record a cash / bank-transfer payment. Customers can only
// switch reminders for renewal on or off (autoRenew).
//
//   planId, plan (name), price ("RM25"), monthlySen
//   coveredUnits   [{id, name}]  the AC units the plan covers
//   status         'Active' | 'Expired' | 'Cancelled'
//   startedAt      first activation
//   periodStart, expiresAt   the month that is paid for
//   yearStart, yearKey       the current subscription year (free
//                            services are counted per year)
//   yearEnd, nextYearKey     when the next year starts and its key: the
//                            anniversary can fall inside a paid month,
//                            so from yearEnd on nextYearKey is counted
//                            (see effectiveYearKey)
//   allowance      {acId: {yearKey, used}}  free services used
//   unitService    {acId: {lastServiceAt, requestId}}  last qualifying
//                  service per unit (for the next maintenance date)
//   autoRenew      remind me to renew (there is no automatic charge)
//   paymentId, paidVia, sandbox
//
// Old subscriptions (before this update) only have plan, price,
// startDate, nextServiceDate and nextPaymentDate (text). They are read
// safely; the admin runs Settings -> "Update old subscriptions" once so
// the security rules can see their expiry date.
// =====================================================

class CoveredUnit {
  const CoveredUnit({required this.id, required this.name});
  final String id;
  final String name;

  Map<String, dynamic> toMap() => {'id': id, 'name': name};
}

class AllowanceUse {
  const AllowanceUse({required this.yearKey, required this.used});
  final String yearKey;
  final int used;
}

class SubscriptionStatus {
  SubscriptionStatus._();
  static const String active = 'Active';
  static const String expired = 'Expired';
  static const String cancelled = 'Cancelled';
}

/// The key of a subscription year: the year's first day, '2026-10-16'.
String yearKeyOf(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Adds whole months, keeping the day when possible (31 Jan + 1 month =
/// 28/29 Feb).
DateTime addMonths(DateTime d, int months) {
  final y = d.year + ((d.month - 1 + months) ~/ 12);
  final m = ((d.month - 1 + months) % 12) + 1;
  final lastDay = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, d.day > lastDay ? lastDay : d.day, d.hour, d.minute, d.second);
}

class Subscription {
  Subscription._(this.uid, Map<String, dynamic> d)
      : planName = asText(d['plan'], 'AC Care'),
        planId = asText(d['planId']).isNotEmpty ? asText(d['planId']) : PlanIds.fromName(asText(d['plan'])),
        priceText = asText(d['price']),
        monthlySen = asSen(d['monthlySen']),
        customerName = asText(d['customerName'] ?? d['customer'], 'Customer'),
        status = asText(d['status'], SubscriptionStatus.active),
        startedAt = asDateTime(d['startedAt']) ?? parseDateLabel(asText(d['startDate'])),
        periodStart = asDateTime(d['periodStart']),
        _expiresAt = asDateTime(d['expiresAt']),
        legacyNextPayment = parseDateLabel(asText(d['nextPaymentDate'] ?? d['renewal'])),
        legacyNextService = parseDateLabel(asText(d['nextServiceDate'])),
        yearStart = asDateTime(d['yearStart']),
        yearKey = asText(d['yearKey']),
        _savedYearEnd = asDateTime(d['yearEnd']),
        nextYearKey = asText(d['nextYearKey']),
        autoRenew = d['autoRenew'] != false,
        paymentId = asText(d['paymentId']),
        paidVia = asText(d['paidVia']),
        sandbox = d['sandbox'] == true,
        coveredUnits = ((d['coveredUnits'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => CoveredUnit(id: asText(m['id']), name: asText(m['name'], 'AC unit')))
            .where((u) => u.id.isNotEmpty)
            .toList(),
        allowance = {
          for (final e in ((d['allowance'] as Map?) ?? const {}).entries)
            if (e.value is Map)
              e.key.toString(): AllowanceUse(
                yearKey: asText((e.value as Map)['yearKey']),
                used: asInt((e.value as Map)['used']),
              ),
        },
        lastServiceAt = {
          for (final e in ((d['unitService'] as Map?) ?? const {}).entries)
            if (e.value is Map && asDateTime((e.value as Map)['lastServiceAt']) != null)
              e.key.toString(): asDateTime((e.value as Map)['lastServiceAt'])!,
        },
        raw = d;

  factory Subscription.fromDoc(DocumentSnapshot doc) =>
      Subscription._(doc.id, (doc.data() as Map<String, dynamic>?) ?? const {});

  factory Subscription.fromMap(String uid, Map<String, dynamic> d) => Subscription._(uid, d);

  final String uid;
  final String planId;
  final String planName;
  final String priceText;
  final int monthlySen;
  final String customerName;
  final String status;
  final DateTime? startedAt;
  final DateTime? periodStart;
  final DateTime? _expiresAt;
  final DateTime? legacyNextPayment;
  final DateTime? legacyNextService;
  final DateTime? yearStart;
  final String yearKey;
  final DateTime? _savedYearEnd;

  /// The key of the year that starts at [yearEnd] ('' = old document).
  final String nextYearKey;
  final bool autoRenew;
  final String paymentId;
  final String paidVia;
  final bool sandbox;
  final List<CoveredUnit> coveredUnits;
  final Map<String, AllowanceUse> allowance;
  final Map<String, DateTime> lastServiceAt;
  final Map<String, dynamic> raw;

  /// The end of the paid month. Old documents only had the text
  /// "next payment" date, which is shown but not trusted by the rules.
  DateTime? get expiresAt => _expiresAt ?? legacyNextPayment;

  /// false = an old document without a real expiry timestamp. Plan
  /// benefits (discounts, free services) need the timestamp, because the
  /// security rules check it.
  bool get hasServerDates => _expiresAt != null && yearKey.isNotEmpty;

  /// Active = status Active AND the paid month has not ended.
  bool isActiveAt(DateTime now) {
    if (status != SubscriptionStatus.active) return false;
    final end = expiresAt;
    return end != null && end.isAfter(now);
  }

  bool get isActive => isActiveAt(DateTime.now());

  /// Benefits are applied only when the server dates exist (see above).
  bool benefitsActiveAt(DateTime now) => isActiveAt(now) && hasServerDates;

  /// What the customer sees: Active, Expired or Cancelled.
  String shownStatus([DateTime? now]) {
    if (status == SubscriptionStatus.cancelled) return SubscriptionStatus.cancelled;
    return isActiveAt(now ?? DateTime.now()) ? SubscriptionStatus.active : SubscriptionStatus.expired;
  }

  bool covers(String acId) => acId.isNotEmpty && coveredUnits.any((u) => u.id == acId);

  /// true = the anniversary ([yearEnd]) has passed during the paid month,
  /// so the next subscription year is already counted. Old documents
  /// without yearEnd / nextYearKey never roll here (only at a payment).
  bool yearRolledAt(DateTime now) => _savedYearEnd != null && nextYearKey.isNotEmpty && !now.isBefore(_savedYearEnd);

  /// The year key free services are counted in at [now] (the same rule
  /// as the security rules and functions/period.js effectiveYearKey).
  String effectiveYearKey([DateTime? now]) => yearRolledAt(now ?? DateTime.now()) ? nextYearKey : yearKey;

  /// Free services already used for [acId] in the CURRENT year.
  int usedFor(String acId, {DateTime? now}) {
    final a = allowance[acId];
    if (a == null || a.yearKey != effectiveYearKey(now)) return 0;
    return a.used;
  }

  int remainingFor(String acId, CarePlan plan, {DateTime? now}) {
    if (!covers(acId)) return 0;
    final left = plan.freeServicesPerYear - usedFor(acId, now: now);
    return left < 0 ? 0 : left;
  }

  /// The year the free services are counted in: yearStart .. +12 months.
  DateTime? get yearEnd => _savedYearEnd ?? (yearStart == null ? null : addMonths(yearStart!, 12));

  /// The subscription year that applies at [now] (after the anniversary
  /// inside a paid month: the new year). null for old documents.
  DateTime? currentYearStart([DateTime? now]) => yearRolledAt(now ?? DateTime.now()) ? _savedYearEnd : yearStart;

  DateTime? currentYearEnd([DateTime? now]) {
    final start = currentYearStart(now);
    return start == null ? null : addMonths(start, 12);
  }

  /// Next maintenance for one unit: last qualifying service + the plan
  /// interval. No service yet -> due from the plan start (book the first
  /// free service).
  DateTime? nextServiceFor(String acId, CarePlan plan) {
    final last = lastServiceAt[acId];
    if (last != null) return addMonths(last, plan.intervalMonths);
    return startedAt ?? periodStart;
  }

  /// The earliest next maintenance of all covered units.
  DateTime? nextService(CarePlan? plan) {
    if (plan == null) return legacyNextService;
    DateTime? best;
    for (final u in coveredUnits) {
      final d = nextServiceFor(u.id, plan);
      if (d != null && (best == null || d.isBefore(best))) best = d;
    }
    return best ?? legacyNextService;
  }
}
