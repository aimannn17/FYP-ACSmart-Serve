import 'package:cloud_firestore/cloud_firestore.dart';

import '../i18n/translator.dart';
import '../models/app_notification.dart';
import '../models/care_plan.dart';
import '../models/payment_record.dart';
import '../models/subscription.dart';
import '../utils/formatters.dart';
import 'actor.dart';
import 'notification_service.dart';
import 'request_service.dart' show ActionNotAllowed;

// =====================================================
// AC CARE PLANS: settings + subscriptions
//
//   settings/plans          prices and benefits (admin edits them)
//   subscriptions/{uid}     one per customer
//
// A plan month is switched on ONLY after a payment is confirmed:
//   * online: the Cloud Function, after ToyyibPay says "paid"
//     (functions/index.js, the same period rules as nextPeriod below)
//   * cash / bank transfer: the admin records it here (activateManually)
// The customer app can never make itself a subscriber (security rules).
// =====================================================

class CareService {
  CareService._();

  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static DocumentReference<Map<String, dynamic>> get settingsRef => _db.collection('settings').doc('plans');
  static CollectionReference<Map<String, dynamic>> get subscriptions => _db.collection('subscriptions');

  /// Remind this many days before the paid month ends.
  static const int renewRemindDays = 3;

  // ---------------- settings ----------------

  static Stream<CareSettings> watchSettings() =>
      settingsRef.snapshots().map((d) => d.exists ? CareSettings.fromMap(d.data()) : CareSettings.defaults);

  static Future<CareSettings> loadSettings() async {
    final d = await settingsRef.get();
    return d.exists ? CareSettings.fromMap(d.data()) : CareSettings.defaults;
  }

  /// Admin app start-up: saves the default plans (Basic RM15, Standard
  /// RM25, Premium RM40) the first time, so the phone app and the
  /// security rules have prices to work with. Never overwrites prices
  /// the admin already changed. Returns true when it created them.
  static Future<bool> ensureSettings(Actor admin) async {
    if (!admin.isAdmin) return false;
    return _db.runTransaction<bool>((tx) async {
      final snap = await tx.get(settingsRef);
      if (snap.exists) return false;
      tx.set(settingsRef, {
        ...CareSettings.defaults.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': admin.uid,
      });
      return true;
    });
  }

  static Future<void> saveSettings(Actor admin, CareSettings s) async {
    if (!admin.isAdmin) throw ActionNotAllowed('Only the admin can change the plans.');
    final problems = s.problems();
    if (problems.isNotEmpty) throw ActionNotAllowed(problems.join('\n'));
    await settingsRef.set({...s.toMap(), 'updatedAt': FieldValue.serverTimestamp(), 'updatedBy': admin.uid});
  }

  // ---------------- subscriptions ----------------

  static Stream<Subscription?> watch(String uid) =>
      subscriptions.doc(uid).snapshots().map((d) => d.exists ? Subscription.fromDoc(d) : null);

  /// Admin only.
  static Stream<List<Subscription>> all() =>
      subscriptions.snapshots().map((s) => s.docs.map(Subscription.fromDoc).toList());

  /// "Cancel automatic renewal": no renewal reminders, and the plan
  /// simply ends with the paid month. (ToyyibPay bills are one-off, so
  /// nothing is ever charged automatically.)
  static Future<void> setAutoRenew(String uid, bool on) =>
      subscriptions.doc(uid).update({'autoRenew': on, 'updatedAt': FieldValue.serverTimestamp()});

  /// true = paying for [planId] renews the SAME plan while it is still
  /// active, so the new month is added after the current one (and the
  /// covered AC units must stay the same). functions/period.js
  /// isSameActive is the same rule.
  static bool isSameActive(Subscription? existing, String planId, DateTime now) =>
      existing != null && existing.hasServerDates && existing.isActiveAt(now) && existing.planId == planId;

  /// true = both lists hold the same AC unit ids (order does not matter).
  static bool sameUnitIds(Iterable<String> a, Iterable<String> b) {
    final x = a.toSet();
    final y = b.toSet();
    return x.length == y.length && x.containsAll(y);
  }

  /// The fields of the NEXT paid month after a confirmed payment. The
  /// Cloud Function uses exactly the same rules (functions/period.js):
  ///   * same plan, still active -> the new month starts when the
  ///     current one ends (renewal, no days lost)
  ///   * otherwise (new, expired, or a different plan) -> starts now
  ///   * the subscription year (free services) starts at the first
  ///     activation and moves forward one year at each anniversary.
  ///     yearEnd / nextYearKey say when the next year starts, because
  ///     the anniversary can fall inside the paid month (see
  ///     Subscription.effectiveYearKey).
  static Map<String, dynamic> nextPeriod({
    required Subscription? existing,
    required CarePlan plan,
    required List<CoveredUnit> units,
    required DateTime now,
    required CareSettings settings,
  }) {
    final sameActive = isSameActive(existing, plan.id, now);
    final periodStart = sameActive ? existing!.expiresAt! : now;
    final expiresAt = periodStart.add(Duration(days: settings.renewDays));
    // The free-service year in force at the moment of payment. If the
    // paid month crosses the next anniversary, the effective year key
    // (yearEnd / nextYearKey) moves on by itself on that day.
    var yearStart = existing?.yearStart ?? existing?.startedAt ?? now;
    if (yearStart.isAfter(now)) yearStart = now;
    while (!addMonths(yearStart, 12).isAfter(now)) {
      yearStart = addMonths(yearStart, 12);
    }
    final yearEnd = addMonths(yearStart, 12);
    final count = units.isEmpty ? 1 : units.length;
    return {
      'planId': plan.id,
      'plan': plan.name,
      'price': plan.priceText,
      'monthlySen': plan.priceSen * count,
      'coveredUnits': [for (final u in units) u.toMap()],
      'coveredUnitIds': [for (final u in units) u.id],
      'status': SubscriptionStatus.active,
      'startedAt': Timestamp.fromDate(existing?.startedAt ?? now),
      'startDate': formatDateEn(existing?.startedAt ?? now),
      'periodStart': Timestamp.fromDate(periodStart),
      'expiresAt': Timestamp.fromDate(expiresAt),
      'nextPaymentDate': formatDateEn(expiresAt),
      'yearStart': Timestamp.fromDate(yearStart),
      'yearKey': yearKeyOf(yearStart),
      'yearEnd': Timestamp.fromDate(yearEnd),
      'nextYearKey': yearKeyOf(yearEnd),
      'autoRenew': existing?.autoRenew ?? true,
    };
  }

  /// The admin received cash / a bank transfer for a plan month.
  static Future<void> activateManually(
    Actor admin, {
    required String customerId,
    required String customerName,
    required String planId,
    required List<CoveredUnit> units,
    required String method,
    String reference = '',
  }) async {
    if (!admin.isAdmin) throw ActionNotAllowed('Only the admin can record payments.');
    if (!manualPaymentMethods.contains(method)) throw ActionNotAllowed('Choose how the customer paid.');
    final settings = await loadSettings();
    final plan = settings.plan(planId);
    if (plan == null) throw ActionNotAllowed('Unknown plan.');
    if (units.isEmpty) throw ActionNotAllowed('Choose at least one AC unit for the plan.');
    if (units.length > settings.maxUnits) throw ActionNotAllowed('A plan can cover at most ${settings.maxUnits} AC units.');

    final payRef = _db.collection('payments').doc();
    final subRef = subscriptions.doc(customerId);
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final snap = await tx.get(subRef);
      final existing = snap.exists ? Subscription.fromDoc(snap) : null;
      final now = DateTime.now();
      // An early renewal of the same plan adds a month AFTER the current
      // one, so it must cover the same AC units (the payment server
      // refuses the same for online payments).
      if (isSameActive(existing, plan.id, now) &&
          !sameUnitIds(existing!.coveredUnits.map((u) => u.id), units.map((u) => u.id))) {
        throw ActionNotAllowed('This ${plan.name} plan is still active until ${formatDateEn(existing.expiresAt!)}, '
            'so an early renewal must cover the same AC units. Use "Change covered units" first, '
            'or record the payment after the current month ends.');
      }
      final period = nextPeriod(existing: existing, plan: plan, units: units, now: now, settings: settings);
      final amount = plan.priceSen * units.length;
      tx.set(payRef, {
        'kind': PaymentKind.subscription,
        'customerId': customerId,
        'customerName': customerName,
        'plan': plan.name,
        'planId': plan.id,
        'unitCount': units.length,
        'unitIds': [for (final u in units) u.id],
        'amountSen': amount,
        'amount': amount / 100,
        'amountText': formatRM(amount),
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
      tx.set(
        subRef,
        {
          ...period,
          'customerId': customerId,
          'customerName': customerName,
          'paymentId': payRef.id,
          'paidVia': 'Manual ($method)',
          'sandbox': false,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
      NotificationService.addToTransaction(tx, eventId, admin.uid, [
        NotificationDraft(
          recipientId: customerId,
          title: 'Subscription activated',
          body: 'Your ${plan.name} plan is active until ${formatDateEn((period['expiresAt'] as Timestamp).toDate())}. '
              'Payment of ${formatRM(amount)} ($method) was recorded by the admin.',
          type: 'subscription_activated',
          category: NotificationCategory.account,
        ),
      ]);
    });
  }

  /// Admin: change which AC units a plan covers (for example an old
  /// subscription that has no units yet). The price is not changed here;
  /// it changes at the next payment.
  static Future<void> setCoveredUnits(Actor admin, String uid, List<CoveredUnit> units) async {
    if (!admin.isAdmin) throw ActionNotAllowed('Only the admin can change the covered units.');
    await subscriptions.doc(uid).update({
      'coveredUnits': [for (final u in units) u.toMap()],
      'coveredUnitIds': [for (final u in units) u.id],
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Admin: end a plan now (status Cancelled). Benefits stop at once.
  static Future<void> cancelNow(Actor admin, Subscription sub, String reason) async {
    if (!admin.isAdmin) throw ActionNotAllowed('Only the admin can cancel a plan.');
    final batch = _db.batch();
    batch.update(subscriptions.doc(sub.uid), {
      'status': SubscriptionStatus.cancelled,
      'cancelledAt': FieldValue.serverTimestamp(),
      'cancelReason': reason,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    NotificationService.addToBatch(batch, NotificationService.newEventId(), admin.uid, [
      NotificationDraft(
        recipientId: sub.uid,
        title: 'Subscription cancelled',
        body: 'Your ${sub.planName} plan was cancelled by the admin.${reason.isEmpty ? '' : ' Reason: $reason'}',
        type: 'subscription_cancelled',
        category: NotificationCategory.account,
      ),
    ]);
    await batch.commit();
  }

  /// Old subscriptions (before plans had real dates) get planId, a real
  /// expiry timestamp and a subscription year, so the security rules
  /// can check them. Returns how many were updated.
  static Future<int> migrateOld(Actor admin) async {
    if (!admin.isAdmin) throw ActionNotAllowed('Only the admin can do this.');
    final settings = await loadSettings();
    final snap = await subscriptions.get();
    var done = 0;
    for (final doc in snap.docs) {
      final sub = Subscription.fromDoc(doc);
      if (sub.hasServerDates) continue;
      final plan = settings.plan(sub.planId);
      if (plan == null) continue;
      final start = sub.startedAt ?? DateTime.now();
      final expires = sub.legacyNextPayment ?? start.add(Duration(days: settings.renewDays));
      var yearStart = start;
      while (!addMonths(yearStart, 12).isAfter(DateTime.now())) {
        yearStart = addMonths(yearStart, 12);
      }
      final yearEnd = addMonths(yearStart, 12);
      await doc.reference.update({
        'planId': plan.id,
        'plan': plan.name,
        'price': plan.priceText,
        'monthlySen': plan.priceSen * (sub.coveredUnits.isEmpty ? 1 : sub.coveredUnits.length),
        'coveredUnits': [for (final u in sub.coveredUnits) u.toMap()],
        'coveredUnitIds': [for (final u in sub.coveredUnits) u.id],
        'startedAt': Timestamp.fromDate(start),
        'periodStart': Timestamp.fromDate(expires.subtract(Duration(days: settings.renewDays))),
        'expiresAt': Timestamp.fromDate(expires),
        'yearStart': Timestamp.fromDate(yearStart),
        'yearKey': yearKeyOf(yearStart),
        'yearEnd': Timestamp.fromDate(yearEnd),
        'nextYearKey': yearKeyOf(yearEnd),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      done++;
    }
    return done;
  }

  // ---------------- reminders (customer app) ----------------

  /// Adds ONE in-app notification when the paid month ends within 3
  /// days (if autoRenew is on), and ONE when it has ended. Remembered in
  /// users/{uid}.lastPlanReminder, so dismissing it does not bring it
  /// back. (With Blaze, the daily Cloud Function sends these too.)
  static Future<void> remindIfNeeded(String uid, Subscription sub, {DateTime? now}) async {
    final end = sub.expiresAt;
    if (end == null || sub.status == SubscriptionStatus.cancelled) return;
    final t = now ?? DateTime.now();
    final expired = !end.isAfter(t);
    final soon = !expired && end.difference(t).inHours <= renewRemindDays * 24;
    if (!expired && !(soon && sub.autoRenew)) return;

    final key = '${expired ? 'expired' : 'renew'}-${yearKeyOf(end)}';
    final userRef = _db.collection('users').doc(uid);
    final user = await userRef.get();
    if (user.data()?['lastPlanReminder'] == key) return;

    final batch = _db.batch();
    batch.set(_db.collection('notifications').doc('plan_${uid}_$key'), {
      'recipientId': uid,
      'title': expired ? 'Subscription expired' : 'Subscription renewal soon',
      'body': expired
          ? 'Your ${sub.planName} plan ended on ${formatDateEn(end)}. Plan benefits are paused until you renew.'
          : 'Your ${sub.planName} plan ends on ${formatDateEn(end)}. Renew in My Subscription to keep your benefits.',
      'type': expired ? 'subscription_expired' : 'subscription_renewal',
      'category': NotificationCategory.account,
      'requestId': '',
      'requestCode': '',
      'read': false,
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': uid,
    });
    batch.set(userRef, {'lastPlanReminder': key}, SetOptions(merge: true));
    await batch.commit();
  }

  /// Short text like "Ends in 3 days" for screens.
  static String endsText(Subscription sub, [DateTime? now]) {
    final end = sub.expiresAt;
    if (end == null) return tr('No end date');
    final t = now ?? DateTime.now();
    if (!end.isAfter(t)) return tr('Ended {date}', {'date': formatDate(end)});
    final days = end.difference(t).inDays;
    if (days == 0) return tr('Ends today');
    return days == 1 ? tr('Ends tomorrow') : tr('Ends in {n} days', {'n': days});
  }
}
