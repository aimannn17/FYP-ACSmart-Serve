import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  final done = request({'status': 'Completed', 'completedAt': Timestamp.fromDate(DateTime(2026, 7, 1))}, id: 'done111');
  final older = request({'status': 'Completed', 'completedAt': Timestamp.fromDate(DateTime(2026, 2, 1))}, id: 'old2222');
  final cancelled = request({'status': 'Cancelled', 'completedAt': Timestamp.fromDate(DateTime(2026, 9, 1))}, id: 'can3333');

  test('no completed service = no reminder', () {
    expect(MaintenanceService.compute(requests: [cancelled]), isNull);
    expect(MaintenanceService.compute(requests: const []), isNull);
  });

  test('90 days after the LAST completed service', () {
    final due = MaintenanceService.compute(requests: [older, done, cancelled])!;
    expect(due.fromPlan, isFalse);
    expect(due.lastService, DateTime(2026, 7, 1));
    expect(due.dueDate, DateTime(2026, 7, 1).add(const Duration(days: 90)));
  });

  test('an active AC Care plan date wins', () {
    final due = MaintenanceService.compute(
      subscription: {'status': 'Active', 'nextServiceDate': '15 Jan 2027'},
      requests: [done],
    )!;
    expect(due.fromPlan, isTrue);
    expect(due.dueDate, DateTime(2027, 1, 15));
  });

  test('an inactive plan is ignored', () {
    final due = MaintenanceService.compute(subscription: {'status': 'Cancelled', 'nextServiceDate': '15 Jan 2027'}, requests: [done])!;
    expect(due.fromPlan, isFalse);
  });

  group('when to remind', () {
    final due = MaintenanceDue(dueDate: DateTime(2026, 10, 20), fromPlan: false);
    test('8 days before: not yet', () {
      expect(due.daysLeft(DateTime(2026, 10, 12, 9)), 8);
      expect(due.needsReminder(DateTime(2026, 10, 12)), isFalse);
    });
    test('7 days before: remind', () => expect(due.needsReminder(DateTime(2026, 10, 13, 23, 59)), isTrue));
    test('on the day: 0 days, not overdue', () {
      expect(due.daysLeft(DateTime(2026, 10, 20, 18)), 0);
      expect(due.isOverdue(DateTime(2026, 10, 20, 18)), isFalse);
    });
    test('after the day: overdue', () {
      expect(due.daysLeft(DateTime(2026, 10, 23)), -3);
      expect(due.isOverdue(DateTime(2026, 10, 23)), isTrue);
      expect(due.needsReminder(DateTime(2026, 10, 23)), isTrue);
    });
  });
}
