import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_notification.dart';
import '../models/care_plan.dart';
import '../models/service_request.dart';
import '../models/subscription.dart';
import '../utils/formatters.dart';
import 'care_service.dart';

// =====================================================
// MAINTENANCE REMINDERS
//
// When is the customer's next AC service due?
//   1. Active AC Care plan -> for each covered AC unit: its last
//      qualifying service + the plan interval (Basic 12, Standard 6,
//      Premium 3 months, set in settings/plans). A unit with no
//      service yet is due now (book the first free service).
//      The dashboard shows ONE unit: a real due date that is 7 days
//      away or overdue first, else a unit's first free service, else
//      the earliest real due date. So a never-serviced unit does not
//      hide another unit's real due date.
//   2. Old plan documents (before plan dates existed) -> their
//      nextServiceDate text.
//   3. Otherwise -> last COMPLETED service + 90 days.
//   4. No completed service yet -> no reminder.
//
// When a due date is 7 days away or has passed, the customer app
// shows a card on the dashboard and adds ONE in-app notification per
// AC unit and due date, remembered in
//   users/{uid}.maintenanceReminders = {acId: 'yyyy-mm-dd'}
// (the daily Cloud Function uses the same keys, functions/period.js
// unitsToRemind). Without a plan the due date is not tied to a unit, so
// it is remembered in users/{uid}.lastMaintenanceReminder as before.
// (Phone push while the app is closed needs FCM and a Cloud Function –
// see NOTIFICATIONS_AND_FCM.md.)
// =====================================================

/// The next maintenance of ONE covered AC unit.
class UnitMaintenanceDue {
  const UnitMaintenanceDue({
    required this.unitId,
    required this.unitName,
    required this.dueDate,
    this.lastService,
  });

  final String unitId;
  final String unitName;
  final DateTime dueDate;

  /// The unit's last qualifying service (null = never serviced).
  final DateTime? lastService;

  /// The plan's first free service of this unit has not been booked yet.
  bool get firstService => lastService == null;

  /// The reminder key of this due date: '2026-10-16'.
  String get key => yearKeyOf(dueDate);

  int daysLeft([DateTime? now]) => MaintenanceDue._days(dueDate, now);

  bool needsReminder([DateTime? now]) => daysLeft(now) <= MaintenanceService.remindDaysBefore;
}

class MaintenanceDue {
  const MaintenanceDue({
    required this.dueDate,
    required this.fromPlan,
    this.lastService,
    this.intervalMonths = 0,
    this.unitName = '',
    this.firstService = false,
    this.unitId = '',
    this.units = const [],
  });

  final DateTime dueDate;

  /// true = date comes from the AC Care plan, false = from the last service.
  final bool fromPlan;
  final DateTime? lastService;

  /// The plan's maintenance interval (0 = not from a plan interval).
  final int intervalMonths;

  /// The covered AC unit shown (see the top of this file; '' = not known).
  final String unitName;

  /// The plan's first free service has not been booked yet.
  final bool firstService;

  /// The covered AC unit shown ('' = not known / no plan).
  final String unitId;

  /// Every covered AC unit's own due date (empty without an active plan).
  final List<UnitMaintenanceDue> units;

  /// Whole days from [now] until the due date (negative = overdue).
  int daysLeft([DateTime? now]) => _days(dueDate, now);

  bool isOverdue([DateTime? now]) => daysLeft(now) < 0;

  /// Show a reminder from 7 days before the due date.
  bool needsReminder([DateTime? now]) => daysLeft(now) <= MaintenanceService.remindDaysBefore;

  /// true = this due date, or any covered unit's, needs a reminder now.
  bool anyNeedsReminder([DateTime? now]) => needsReminder(now) || units.any((u) => u.needsReminder(now));

  static int _days(DateTime due, DateTime? now) => _dayOnly(due).difference(_dayOnly(now ?? DateTime.now())).inDays;

  static DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}

class MaintenanceService {
  MaintenanceService._();

  static const int serviceEveryDays = 90;
  static const int remindDaysBefore = 7;

  /// Pure calculation (no Firestore) so it can be unit-tested.
  static MaintenanceDue? compute({
    Map<String, dynamic>? subscription,
    required List<ServiceRequest> requests,
    CareSettings? settings,
    DateTime? now,
  }) {
    if (subscription != null) {
      final sub = Subscription.fromMap('', subscription);
      final plan = settings?.plan(sub.planId);
      final t = now ?? DateTime.now();
      if (plan != null && sub.benefitsActiveAt(t) && sub.coveredUnits.isNotEmpty) {
        final dues = unitDues(sub, plan);
        final shown = _pick(dues, t);
        if (shown != null) {
          return MaintenanceDue(
            dueDate: shown.dueDate,
            fromPlan: true,
            lastService: shown.lastService,
            intervalMonths: plan.intervalMonths,
            unitName: shown.unitName,
            firstService: shown.firstService,
            unitId: shown.unitId,
            units: dues,
          );
        }
      }
      if (subscription['status'] == 'Active') {
        final planDate = parseDateLabel(asText(subscription['nextServiceDate'], ''));
        if (planDate != null) return MaintenanceDue(dueDate: planDate, fromPlan: true);
      }
    }
    DateTime? last;
    for (final r in requests) {
      if (r.status != RequestStatus.completed) continue;
      final done = r.completedAt ?? r.updatedAt ?? r.appointmentOrPreferred;
      if (done != null && (last == null || done.isAfter(last))) last = done;
    }
    if (last == null) return null;
    return MaintenanceDue(dueDate: last.add(const Duration(days: serviceEveryDays)), fromPlan: false, lastService: last);
  }

  /// The next maintenance of each covered unit (each unit once).
  static List<UnitMaintenanceDue> unitDues(Subscription sub, CarePlan plan) {
    final seen = <String>{};
    final out = <UnitMaintenanceDue>[];
    for (final u in sub.coveredUnits) {
      if (!seen.add(u.id)) continue;
      final due = sub.nextServiceFor(u.id, plan);
      if (due == null) continue;
      out.add(UnitMaintenanceDue(unitId: u.id, unitName: u.name, dueDate: due, lastService: sub.lastServiceAt[u.id]));
    }
    return out;
  }

  /// The unit the dashboard shows (see the top of this file).
  static UnitMaintenanceDue? _pick(List<UnitMaintenanceDue> dues, DateTime now) {
    UnitMaintenanceDue? real;
    UnitMaintenanceDue? first;
    for (final d in dues) {
      if (d.firstService) {
        first ??= d;
      } else if (real == null || d.dueDate.isBefore(real.dueDate)) {
        real = d;
      }
    }
    if (real != null && real.needsReminder(now)) return real;
    return first ?? real;
  }

  /// The old single reminder key (users.lastMaintenanceReminder): '2026-1-5'.
  static String oldReminderKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  /// The units to remind now: due within 7 days or overdue, and not
  /// reminded yet for that due date ([reminded] = users.maintenanceReminders).
  /// Before reminders were kept per unit, only the unit due first was
  /// reminded, under [oldKey] (users.lastMaintenanceReminder). If that was
  /// already done, the unit is only written into the map
  /// (alreadySent: true), not reminded again. Same as functions/period.js
  /// unitsToRemind.
  static List<({UnitMaintenanceDue unit, bool alreadySent})> unitsToRemind(
    List<UnitMaintenanceDue> dues,
    Map<String, dynamic> reminded,
    String oldKey,
    DateTime now,
  ) {
    UnitMaintenanceDue? earliest;
    for (final d in dues) {
      if (earliest == null || d.dueDate.isBefore(earliest.dueDate)) earliest = d;
    }
    return [
      for (final d in dues)
        if (d.needsReminder(now) && reminded[d.unitId] != d.key)
          (
            unit: d,
            alreadySent: !reminded.containsKey(d.unitId) &&
                identical(d, earliest) &&
                oldKey.isNotEmpty &&
                oldKey == oldReminderKey(d.dueDate),
          ),
    ];
  }

  /// Live due date for one customer.
  static Stream<MaintenanceDue?> watch(String uid, Stream<List<ServiceRequest>> requests) {
    final sub = FirebaseFirestore.instance.collection('subscriptions').doc(uid).snapshots();
    Map<String, dynamic>? latestSub;
    List<ServiceRequest>? latestReqs;
    CareSettings settings = CareSettings.defaults;
    return Stream<MaintenanceDue?>.multi((controller) {
      void emit() {
        if (latestReqs == null) return;
        controller.add(compute(subscription: latestSub, requests: latestReqs!, settings: settings));
      }

      final a = sub.listen((d) {
        latestSub = d.data();
        emit();
      }, onError: (_) {
        // No subscription access is fine: fall back to service history.
        latestSub = null;
        emit();
      });
      final b = requests.listen((list) {
        latestReqs = list;
        emit();
      }, onError: controller.addError);
      final c = CareService.watchSettings().listen((s) {
        settings = s;
        emit();
      }, onError: (_) {});
      controller.onCancel = () {
        a.cancel();
        b.cancel();
        c.cancel();
      };
    });
  }

  /// Adds ONE in-app notification per AC unit and due date (with a
  /// plan), or per due date (without a plan). Remembers what was already
  /// announced in users/{uid} (see the top of this file), so dismissing
  /// it does not bring it back.
  static Future<void> notifyIfDue(String uid, MaintenanceDue due, {DateTime? now}) async {
    final t = now ?? DateTime.now();
    if (due.units.isEmpty) return _notifyWithoutUnit(uid, due, t);
    final db = FirebaseFirestore.instance;
    final userRef = db.collection('users').doc(uid);
    final user = (await userRef.get()).data() ?? const <String, dynamic>{};
    final saved = user['maintenanceReminders'];
    final reminded = saved is Map ? {for (final e in saved.entries) e.key.toString(): e.value} : <String, dynamic>{};
    final list = unitsToRemind(due.units, reminded, asText(user['lastMaintenanceReminder']), t);
    if (list.isEmpty) return;

    final batch = db.batch();
    final map = <String, dynamic>{};
    for (final r in list) {
      final u = r.unit;
      map[u.unitId] = u.key;
      if (r.alreadySent) continue;
      batch.set(
        db.collection('notifications').doc('maintenance_${uid}_${u.unitId}_${u.key}'),
        _reminder(uid, u.dueDate, u.unitName, u.firstService, t),
      );
    }
    // Units the plan no longer covers are dropped, so the map stays small.
    final covered = {for (final u in due.units) u.unitId};
    for (final id in reminded.keys) {
      if (!covered.contains(id) && !map.containsKey(id)) map[id] = FieldValue.delete();
    }
    batch.set(userRef, {'maintenanceReminders': map}, SetOptions(merge: true));
    await batch.commit();
  }

  /// No plan (or an old plan document): the due date is not tied to an
  /// AC unit, so one key in users/{uid}.lastMaintenanceReminder.
  static Future<void> _notifyWithoutUnit(String uid, MaintenanceDue due, DateTime now) async {
    if (!due.needsReminder(now)) return;
    final key = oldReminderKey(due.dueDate);
    final db = FirebaseFirestore.instance;
    final userRef = db.collection('users').doc(uid);
    final user = await userRef.get();
    if (user.data()?['lastMaintenanceReminder'] == key) return;

    final batch = db.batch();
    batch.set(
      db.collection('notifications').doc('maintenance_${uid}_$key'),
      _reminder(uid, due.dueDate, due.unitName, due.firstService, now),
    );
    batch.set(userRef, {'lastMaintenanceReminder': key}, SetOptions(merge: true));
    await batch.commit();
  }

  static Map<String, dynamic> _reminder(String uid, DateTime dueDate, String unitName, bool firstService, DateTime now) {
    final days = MaintenanceDue._days(dueDate, now);
    final when = days < 0
        ? 'was due on ${formatDateEn(dueDate)}'
        : days == 0
            ? 'is due today'
            : 'is due on ${formatDateEn(dueDate)}';
    final forUnit = unitName.isEmpty ? '' : ' for $unitName';
    return {
      'recipientId': uid,
      'title': 'AC service reminder',
      'body': firstService
          ? 'Your AC Care plan includes a free general service$forUnit. Book it now.'
          : 'Your next AC service$forUnit $when. Book a service so your AC keeps running well.',
      'type': 'maintenance_reminder',
      'category': NotificationCategory.schedule,
      'requestId': '',
      'requestCode': '',
      'read': false,
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': uid,
    };
  }
}
