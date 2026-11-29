import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

// AC Care plans: quotation benefits, free-service allowance, paid
// periods and maintenance dates. The security rules repeat the same
// calculation (rules tests: firestore_rules_test).

final now = DateTime(2026, 10, 16, 10);
const s = CareSettings.defaults;

Subscription sub({
  String planId = PlanIds.basic,
  String status = 'Active',
  DateTime? expires,
  List<String> units = const ['ac1'],
  Map<String, dynamic> allowance = const {},
  Map<String, dynamic> unitService = const {},
  String yearKey = '2026-01-10',
  DateTime? startedAt,
  DateTime? yearEnd,
  String nextYearKey = '',
}) =>
    Subscription.fromMap('cust1', {
      'planId': planId,
      'plan': s.plan(planId)?.name ?? planId,
      'status': status,
      'expiresAt': Timestamp.fromDate(expires ?? now.add(const Duration(days: 20))),
      'startedAt': Timestamp.fromDate(startedAt ?? DateTime(2026, 1, 10)),
      'yearStart': Timestamp.fromDate(DateTime(2026, 1, 10)),
      'yearKey': yearKey,
      if (yearEnd != null) 'yearEnd': Timestamp.fromDate(yearEnd),
      if (nextYearKey.isNotEmpty) 'nextYearKey': nextYearKey,
      'coveredUnits': [for (final u in units) {'id': u, 'name': 'Unit $u'}],
      'coveredUnitIds': units,
      'allowance': allowance,
      'unitService': unitService,
    });

Quote quote({
  int general = 0,
  int generalQty = 1,
  int labour = 0,
  List<QuotePart> parts = const [],
  int gas = 0,
  int other = 0,
  Subscription? subscription,
  bool transport = false,
  String acId = 'ac1',
  String state = 'Selangor',
  bool reService = false,
}) =>
    QuoteCalculator.compute(
      input: QuoteInput(
        generalQty: general > 0 ? generalQty : 0,
        generalUnitSen: general,
        labourSen: labour,
        parts: parts,
        gasSen: gas,
        otherSen: other,
        otherNote: other > 0 ? 'Bracket' : '',
        transportApplies: transport,
      ),
      context: QuoteContext(
          settings: s, subscription: subscription, now: now, acId: acId, serviceState: state, reService: reService),
    );

QuotePart part(int sen, [int qty = 1]) => QuotePart(description: 'Part', qty: qty, unitSen: sen);

void main() {
  group('money', () {
    test('formatRM', () {
      expect(formatRM(0), 'RM0.00');
      expect(formatRM(9500), 'RM95.00');
      expect(formatRM(125050), 'RM1,250.50');
      expect(formatRM(-500), '-RM5.00');
      expect(formatRMShort(1500), 'RM15');
    });
  });

  group('quotation', () {
    test('the spec example: RM100 of repairs with Basic = RM5 off', () {
      final q = quote(labour: 6000, parts: [part(4000)], subscription: sub());
      expect(q.eligibleSen, 10000);
      expect(q.discountPercent, 5);
      expect(q.discountSen, 500);
      expect(q.totalSen, 9500);
    });

    test('no plan = no benefits, everything charged', () {
      final q = quote(general: 8000, labour: 5000, transport: true);
      expect(q.planId, '');
      expect(q.benefitsSen, 0);
      expect(q.totalSen, 8000 + 5000 + 3000);
    });

    test('Basic: free general service used, discount, transport still charged', () {
      final q = quote(general: 8000, labour: 5000, parts: [part(2500, 2)], subscription: sub(), transport: true);
      expect(q.freeService, isTrue);
      expect(q.yearKey, '2026-01-10');
      expect(q.coveredGeneralSen, 8000);
      expect(q.discountSen, 500); // 5% of 10000
      expect(q.transportSen, 3000);
      expect(q.transportWaivedSen, 0);
      expect(q.subtotalSen, 21000);
      expect(q.totalSen, 21000 - 8000 - 500);
    });

    test('Premium: free transport inside the area, 15% discount, rounded down', () {
      final q = quote(labour: 3333, subscription: sub(planId: PlanIds.premium), transport: true);
      expect(q.discountSen, 499); // 15% of 33.33 = 4.9995 -> RM4.99
      expect(q.transportWaivedSen, 3000);
      expect(q.totalSen, 3333 + 3000 - 499 - 3000);
    });

    test('free transport is not given outside the service area', () {
      final q = quote(labour: 1000, subscription: sub(planId: PlanIds.standard), transport: true, state: 'Johor');
      expect(q.transportWaivedSen, 0);
      expect(q.notes.join(), contains('outside the free transport area'));
    });

    test('allowance used up -> general service is charged', () {
      final q = quote(general: 8000, subscription: sub(allowance: {'ac1': {'yearKey': '2026-01-10', 'used': 1}}));
      expect(q.freeService, isFalse);
      expect(q.totalSen, 8000);
    });

    test('free services used in an OLD year do not count', () {
      final q = quote(general: 8000, subscription: sub(allowance: {'ac1': {'yearKey': '2025-01-10', 'used': 1}}));
      expect(q.freeService, isTrue);
      expect(q.totalSen, 0);
    });

    test('a unit the plan does not cover pays for the general service', () {
      final q = quote(general: 8000, subscription: sub(), acId: 'ac9');
      expect(q.freeService, isFalse);
      expect(q.totalSen, 8000);
    });

    test('a free service covers at most the normal general service fee', () {
      final q = quote(general: 12000, subscription: sub());
      expect(q.coveredGeneralSen, 8000);
      expect(q.totalSen, 4000);
    });

    test('gas, transport and other charges never get the discount', () {
      final q = quote(gas: 15000, other: 2000, subscription: sub(planId: PlanIds.premium));
      expect(q.eligibleSen, 0);
      expect(q.discountSen, 0);
      expect(q.totalSen, 17000);
    });

    test('expired plan = no benefits', () {
      final q = quote(labour: 10000, subscription: sub(expires: now.subtract(const Duration(days: 1))));
      expect(q.planId, '');
      expect(q.totalSen, 10000);
    });

    test('cancelled plan = no benefits', () {
      final q = quote(labour: 10000, subscription: sub(status: 'Cancelled'));
      expect(q.discountSen, 0);
    });

    test('workmanship re-service: labour and service covered, parts charged with discount', () {
      final q = quote(general: 8000, labour: 5000, parts: [part(2000)], subscription: sub(planId: PlanIds.standard), reService: true);
      expect(q.freeService, isFalse); // a re-service never uses the allowance
      expect(q.coveredWorkmanshipSen, 13000);
      expect(q.discountSen, 200); // 10% of the part only
      expect(q.totalSen, 1800);
    });

    test('re-service days come from the plan', () {
      expect(quote(subscription: sub(planId: PlanIds.basic)).reServiceDays, 14);
      expect(quote(subscription: sub(planId: PlanIds.premium)).reServiceDays, 30);
      expect(quote().reServiceDays, 0);
    });

    test('two units serviced: the free service covers ONE unit', () {
      final q = quote(general: 8000, generalQty: 2, subscription: sub());
      expect(q.generalSen, 16000);
      expect(q.coveredGeneralSen, 8000);
      expect(q.totalSen, 8000);
    });

    test('form checks', () {
      expect(part(100).problem(), isNull);
      expect(const QuotePart(description: '', qty: 1, unitSen: 1).problem(), isNotNull);
      expect(part(100, 0).problem(), isNotNull);
      expect(part(2000000).problem(), isNotNull);
      expect(const QuoteInput(otherSen: 100).problems(), isNotEmpty); // other charge needs a description
      expect(QuoteInput(parts: List.filled(9, part(1))).problems(), isNotEmpty);
      expect(const QuoteInput(generalQty: 1, generalUnitSen: 8000).problems(), isEmpty);
    });
  });

  group('subscription', () {
    test('remaining free services per unit', () {
      final x = sub(planId: PlanIds.premium, units: ['ac1', 'ac2'], allowance: {'ac1': {'yearKey': '2026-01-10', 'used': 3}});
      final p = s.plan(PlanIds.premium)!;
      expect(x.remainingFor('ac1', p), 1);
      expect(x.remainingFor('ac2', p), 4);
      expect(x.remainingFor('ac3', p), 0);
    });

    test('old documents without real dates give no benefits', () {
      final old = Subscription.fromMap('c', {'plan': 'Standard Care', 'status': 'Active', 'nextPaymentDate': '1 Dec 2026'});
      expect(old.planId, PlanIds.standard);
      expect(old.isActiveAt(now), isTrue);
      expect(old.benefitsActiveAt(now), isFalse);
    });

    test('next maintenance = last service + plan interval', () {
      final x = sub(planId: PlanIds.standard, unitService: {
        'ac1': {'lastServiceAt': Timestamp.fromDate(DateTime(2026, 5, 31)), 'requestId': 'r1'}
      });
      expect(x.nextServiceFor('ac1', s.plan(PlanIds.standard)!), DateTime(2026, 11, 30)); // 31 May + 6 months
    });

    test('addMonths keeps the day when it can', () {
      expect(addMonths(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
      expect(addMonths(DateTime(2026, 11, 15), 3), DateTime(2027, 2, 15));
    });
  });

  group('paid periods', () {
    final basic = s.plan(PlanIds.basic)!;
    final premium = s.plan(PlanIds.premium)!;
    const units = [CoveredUnit(id: 'ac1', name: 'Living'), CoveredUnit(id: 'ac2', name: 'Bedroom')];

    test('first payment starts now, 30 days, price x units', () {
      final p = CareService.nextPeriod(existing: null, plan: basic, units: units, now: now, settings: s);
      expect((p['periodStart'] as Timestamp).toDate(), now);
      expect((p['expiresAt'] as Timestamp).toDate(), now.add(const Duration(days: 30)));
      expect(p['monthlySen'], 3000);
      expect(p['yearKey'], yearKeyOf(now));
      expect(p['status'], 'Active');
    });

    test('renewing the same plan early adds the month after the current one', () {
      final current = sub(expires: now.add(const Duration(days: 5)));
      final p = CareService.nextPeriod(existing: current, plan: basic, units: units, now: now, settings: s);
      expect((p['periodStart'] as Timestamp).toDate(), now.add(const Duration(days: 5)));
      expect(p['yearKey'], '2026-01-10'); // same subscription year
    });

    test('changing plan starts a new month now', () {
      final current = sub(expires: now.add(const Duration(days: 5)));
      final p = CareService.nextPeriod(existing: current, plan: premium, units: units, now: now, settings: s);
      expect((p['periodStart'] as Timestamp).toDate(), now);
      expect(p['planId'], PlanIds.premium);
    });

    test('the subscription year moves forward on the anniversary', () {
      final current = sub(expires: now.subtract(const Duration(days: 3)), startedAt: DateTime(2025, 9, 1));
      final later = DateTime(2027, 1, 20);
      final p = CareService.nextPeriod(existing: current, plan: basic, units: units, now: later, settings: s);
      expect(p['yearKey'], '2027-01-10'); // 10 Jan 2026 + 1 year
      expect((p['yearEnd'] as Timestamp).toDate(), DateTime(2028, 1, 10));
      expect(p['nextYearKey'], '2028-01-10');
    });

    test('a month that starts before the anniversary saves when the next year starts', () {
      // Renewed early: the new month is 5 Jan – 4 Feb 2027, the anniversary
      // (10 Jan 2027) falls inside it.
      final current = sub(expires: DateTime(2027, 1, 5));
      final p = CareService.nextPeriod(existing: current, plan: basic, units: units.take(1).toList(), now: DateTime(2027, 1, 2), settings: s);
      expect((p['periodStart'] as Timestamp).toDate(), DateTime(2027, 1, 5));
      expect(p['yearKey'], '2026-01-10');
      expect((p['yearEnd'] as Timestamp).toDate(), DateTime(2027, 1, 10));
      expect(p['nextYearKey'], '2027-01-10');
    });

    test('renewed before the anniversary while the current month ends after it: the old year stays until the anniversary', () {
      // Paid until 15 Jan 2027, renewed on 2 Jan 2027; the anniversary is
      // 10 Jan 2027. The new year must not start on 2 Jan.
      final current = sub(expires: DateTime(2027, 1, 15));
      final p = CareService.nextPeriod(existing: current, plan: basic, units: units.take(1).toList(), now: DateTime(2027, 1, 2), settings: s);
      expect((p['periodStart'] as Timestamp).toDate(), DateTime(2027, 1, 15));
      expect(p['yearKey'], '2026-01-10');
      expect((p['yearEnd'] as Timestamp).toDate(), DateTime(2027, 1, 10));
      expect(p['nextYearKey'], '2027-01-10');
    });

    test('renewing the same active plan early is recognised; a new plan or an expired one is not', () {
      final current = sub(expires: now.add(const Duration(days: 5)));
      expect(CareService.isSameActive(current, PlanIds.basic, now), isTrue);
      expect(CareService.isSameActive(current, PlanIds.premium, now), isFalse);
      expect(CareService.isSameActive(sub(expires: now.subtract(const Duration(days: 1))), PlanIds.basic, now), isFalse);
      expect(CareService.isSameActive(null, PlanIds.basic, now), isFalse);
      expect(CareService.sameUnitIds(['ac1', 'ac2'], ['ac2', 'ac1']), isTrue);
      expect(CareService.sameUnitIds(['ac1'], ['ac1', 'ac2']), isFalse);
    });
  });

  group('free-service year rolls over at the anniversary', () {
    // Paid month 5 Jan – 4 Feb 2027; the year 10 Jan 2026 – 10 Jan 2027
    // already used its one free service.
    final rolled = sub(
      expires: DateTime(2027, 2, 4),
      yearEnd: DateTime(2027, 1, 10),
      nextYearKey: '2027-01-10',
      allowance: {'ac1': {'yearKey': '2026-01-10', 'used': 1}},
    );
    final basic = s.plan(PlanIds.basic)!;

    Quote at(DateTime t, Subscription x) => QuoteCalculator.compute(
          input: const QuoteInput(generalQty: 1, generalUnitSen: 8000),
          context: QuoteContext(settings: s, subscription: x, now: t, acId: 'ac1', serviceState: 'Selangor', reService: false),
        );

    test('before the anniversary the old year still counts', () {
      final t = DateTime(2027, 1, 9, 23);
      expect(rolled.effectiveYearKey(t), '2026-01-10');
      expect(rolled.usedFor('ac1', now: t), 1);
      expect(rolled.remainingFor('ac1', basic, now: t), 0);
      expect(at(t, rolled).freeService, isFalse);
    });

    test('from the anniversary the new year starts, even inside the paid month', () {
      final t = DateTime(2027, 1, 10);
      expect(rolled.effectiveYearKey(t), '2027-01-10');
      expect(rolled.usedFor('ac1', now: t), 0);
      expect(rolled.remainingFor('ac1', basic, now: t), 1);
      final q = at(DateTime(2027, 1, 20), rolled);
      expect(q.freeService, isTrue);
      expect(q.yearKey, '2027-01-10');
      expect(q.totalSen, 0);
      expect(rolled.currentYearStart(DateTime(2027, 1, 20)), DateTime(2027, 1, 10));
      expect(rolled.currentYearEnd(DateTime(2027, 1, 20)), DateTime(2028, 1, 10));
    });

    test('a free service used in the new year counts against the new year', () {
      final x = sub(
        expires: DateTime(2027, 2, 4),
        yearEnd: DateTime(2027, 1, 10),
        nextYearKey: '2027-01-10',
        allowance: {'ac1': {'yearKey': '2027-01-10', 'used': 1}},
      );
      expect(x.usedFor('ac1', now: DateTime(2027, 1, 20)), 1);
      expect(at(DateTime(2027, 1, 20), x).freeService, isFalse);
    });

    test('old documents without yearEnd keep using yearKey', () {
      final old = sub(expires: DateTime(2027, 2, 4), allowance: {'ac1': {'yearKey': '2026-01-10', 'used': 1}});
      final t = DateTime(2027, 1, 20);
      expect(old.effectiveYearKey(t), '2026-01-10');
      expect(old.usedFor('ac1', now: t), 1);
      expect(old.yearEnd, DateTime(2027, 1, 10)); // still shown from yearStart
    });
  });

  group('maintenance with a plan', () {
    test('a covered unit with no service yet is due now (first free service)', () {
      final x = sub(planId: PlanIds.premium);
      final due = MaintenanceService.compute(subscription: x.raw, requests: const [], settings: s, now: now)!;
      expect(due.fromPlan, isTrue);
      expect(due.firstService, isTrue);
      expect(due.intervalMonths, 3);
    });

    test('the earliest covered unit wins', () {
      final x = sub(planId: PlanIds.premium, units: ['ac1', 'ac2'], unitService: {
        'ac1': {'lastServiceAt': Timestamp.fromDate(DateTime(2026, 9, 1)), 'requestId': 'r1'},
        'ac2': {'lastServiceAt': Timestamp.fromDate(DateTime(2026, 8, 1)), 'requestId': 'r2'},
      });
      final due = MaintenanceService.compute(subscription: x.raw, requests: const [], settings: s, now: now)!;
      expect(due.dueDate, DateTime(2026, 11, 1));
      expect(due.unitName, 'Unit ac2');
    });

    test('a never-serviced unit does not hide another unit that is due soon', () {
      final x = sub(planId: PlanIds.premium, units: ['ac1', 'ac2'], unitService: {
        'ac2': {'lastServiceAt': Timestamp.fromDate(DateTime(2026, 7, 19)), 'requestId': 'r2'},
      });
      // ac2: 19 Jul + 3 months = 19 Oct, 3 days after `now`.
      final due = MaintenanceService.compute(subscription: x.raw, requests: const [], settings: s, now: now)!;
      expect(due.unitName, 'Unit ac2');
      expect(due.firstService, isFalse);
      expect(due.dueDate, DateTime(2026, 10, 19));
      expect(due.units.length, 2);
    });

    test('a first free service is shown when no other unit is due soon', () {
      final x = sub(planId: PlanIds.premium, units: ['ac1', 'ac2'], unitService: {
        'ac2': {'lastServiceAt': Timestamp.fromDate(DateTime(2026, 9, 1)), 'requestId': 'r2'},
      });
      final due = MaintenanceService.compute(subscription: x.raw, requests: const [], settings: s, now: now)!;
      expect(due.unitName, 'Unit ac1');
      expect(due.firstService, isTrue);
      expect(due.anyNeedsReminder(now), isTrue);
    });

    test('reminders per unit: each due date once, the old single key is not sent again', () {
      final dues = [
        UnitMaintenanceDue(unitId: 'ac1', unitName: 'Living', dueDate: DateTime(2026, 10, 1), lastService: DateTime(2026, 7, 1)),
        UnitMaintenanceDue(unitId: 'ac2', unitName: 'Bedroom', dueDate: DateTime(2026, 10, 20), lastService: DateTime(2026, 7, 20)),
        UnitMaintenanceDue(unitId: 'ac3', unitName: 'Office', dueDate: DateTime(2027, 1, 5), lastService: DateTime(2026, 10, 5)),
      ];
      final first = MaintenanceService.unitsToRemind(dues, const {}, '', now);
      expect(first.map((r) => r.unit.unitId), ['ac1', 'ac2']); // ac3 is months away
      expect(first.every((r) => !r.alreadySent), isTrue);
      expect(first.first.unit.key, '2026-10-01');

      final again = MaintenanceService.unitsToRemind(dues, const {'ac1': '2026-10-01'}, '', now);
      expect(again.map((r) => r.unit.unitId), ['ac2']);

      // An older app version already reminded the unit due first.
      final old = MaintenanceService.unitsToRemind(dues, const {}, '2026-10-1', now);
      expect(old.first.unit.unitId, 'ac1');
      expect(old.first.alreadySent, isTrue);
      expect(old[1].alreadySent, isFalse);
    });

    test('without a plan the last completed service + 90 days is used', () {
      final done = request({'status': 'Completed', 'completedAt': Timestamp.fromDate(DateTime(2026, 7, 1))});
      final due = MaintenanceService.compute(subscription: null, requests: [done], settings: s, now: now)!;
      expect(due.fromPlan, isFalse);
    });
  });

  group('requests', () {
    test('On Hold, Rescheduled and payment status', () {
      final hold = request({'status': 'On Hold', 'holdReason': 'Spare parts unavailable'});
      expect(hold.isOnHold, isTrue);
      expect(hold.waitingForParts, isTrue);
      expect(hold.displayStatus, 'On Hold');
      final again = request({'status': 'On Hold', 'returnVisitAt': Timestamp.fromDate(now)});
      expect(again.displayStatus, 'Rescheduled');
      final done = request({'status': 'Completed', 'paymentStatus': 'Pending Payment', 'quotationTotalSen': 9500});
      expect(done.needsPayment, isTrue);
      expect(request({'status': 'Completed', 'paymentStatus': 'Paid'}).needsPayment, isFalse);
      expect(RequestStatus.normalize('incomplete'), RequestStatus.onHold);
    });

    test('incomplete report checks', () {
      expect(const IncompleteReport(reason: 'Other', progress: 'x').problems(now), isNotEmpty);
      expect(const IncompleteReport(reason: 'Spare parts unavailable', progress: 'Checked').problems(now), isNotEmpty);
      expect(
        const IncompleteReport(
          reason: 'Spare parts unavailable',
          progress: 'Checked the compressor',
          missingParts: [MissingPart(name: 'Capacitor 35uF', qty: 1)],
        ).problems(now),
        isEmpty,
      );
      expect(IncompleteReport(reason: 'Customer unavailable', progress: 'x', expectedReturnAt: now.subtract(const Duration(hours: 1))).problems(now),
          isNotEmpty);
    });
  });
}
