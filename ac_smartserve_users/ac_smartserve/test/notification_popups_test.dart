import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/services/notification_popups.dart';
import 'package:flutter_test/flutter_test.dart';

// Which new notifications become a phone pop-up.

final _start = DateTime(2026, 10, 15, 10, 0);

AppNotification _n(String id, {DateTime? at, bool read = false, String category = NotificationCategory.requests}) =>
    AppNotification(id, {'title': 'SR-1042 cancelled', 'body': 'b', 'category': category, 'read': read, 'createdAt': at});

void main() {
  const allOn = NotificationPrefs({});

  test('old notifications do not pop up when the app opens', () {
    final picker = PopupPicker(since: _start);
    final old = _n('a', at: _start.subtract(const Duration(days: 1)));
    expect(picker.pick([old], allOn), isEmpty);
  });

  test('a new notification pops up once only', () {
    final picker = PopupPicker(since: _start);
    final fresh = _n('b', at: _start.add(const Duration(minutes: 5)));
    expect(picker.pick([fresh], allOn).map((n) => n.id), ['b']);
    // The list arrives again (e.g. another notification was marked read).
    expect(picker.pick([fresh], allOn), isEmpty);
  });

  test('one this phone just wrote (no time yet) pops up', () {
    final picker = PopupPicker(since: _start);
    expect(picker.pick([_n('c')], allOn).length, 1);
  });

  test('already read: no pop-up', () {
    final picker = PopupPicker(since: _start);
    expect(picker.pick([_n('d', at: _start.add(const Duration(minutes: 1)), read: true)], allOn), isEmpty);
  });

  test('a category switched off in Settings does not pop up', () {
    final picker = PopupPicker(since: _start);
    const noSchedule = NotificationPrefs({NotificationCategory.schedule: false});
    final at = _start.add(const Duration(minutes: 1));
    final picked = picker.pick([
      _n('e', at: at, category: NotificationCategory.schedule),
      _n('f', at: at, category: NotificationCategory.requests),
      _n('g', at: at, category: NotificationCategory.account),
    ], noSchedule);
    expect(picked.map((n) => n.id), ['f', 'g']);
  });

  test('the phone clock may be a little behind', () {
    final picker = PopupPicker(since: _start);
    expect(picker.pick([_n('h', at: _start.subtract(const Duration(minutes: 1)))], allOn).length, 1);
  });
}
