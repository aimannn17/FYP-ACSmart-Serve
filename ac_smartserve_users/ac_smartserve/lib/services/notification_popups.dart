import 'dart:async';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

// =====================================================
// PHONE POP-UPS FOR NEW NOTIFICATIONS
//
// The app already listens to the user's in-app notifications. When a NEW
// one arrives, this also shows it as a normal Android notification
// (pop-up + sound), like a chat app does.
//
// Honest limits (no server is used):
// - Works while the app is open or in the background.
// - Does NOT work after the app is swiped closed or killed by Android.
//   That needs Firebase Cloud Messaging + a Cloud Function (Blaze plan).
// - Android only (the iOS app is not set up for it).
// =====================================================

/// Decides which notifications deserve a pop-up. Kept separate (and
/// free of Firebase / plugins) so it can be tested.
class PopupPicker {
  PopupPicker({DateTime? since}) : since = since ?? DateTime.now();

  /// Only notifications created after this (minus a small allowance for
  /// the phone clock) pop up, so opening the app never floods old ones.
  final DateTime since;
  static const clockAllowance = Duration(minutes: 2);

  final Set<String> _seen = {};

  /// Returns the notifications to pop up from the latest list. Each
  /// notification can pop up at most once.
  List<AppNotification> pick(List<AppNotification> list, NotificationPrefs prefs) {
    final out = <AppNotification>[];
    for (final n in list) {
      if (!_seen.add(n.id)) continue;
      if (n.read || !prefs.allows(n.category)) continue;
      // createdAt is empty only for a notification this phone has just
      // written itself (e.g. the maintenance reminder): that is new.
      final created = n.createdAt;
      if (created != null && created.isBefore(since.subtract(clockAllowance))) continue;
      out.add(n);
    }
    return out;
  }
}

/// Talks to Android's notification system.
class PhonePopups {
  PhonePopups._();
  static final PhonePopups instance = PhonePopups._();

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool>? _ready;
  final Set<String> _shown = {};

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'ac_smart_updates',
      'AC Smart updates',
      channelDescription: 'Request updates, chat messages and reminders',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  /// Sets up the plugin once and asks for permission (Android 13+ shows
  /// "Allow AC Smart to send you notifications?"). False = no pop-ups.
  Future<bool> _setUp() async {
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      if (android == null) return false;
      // ic_notification = the white snowflake in android/app/src/main/res/drawable.
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('ic_notification')),
      );
      return await android.requestNotificationsPermission() ?? true;
    } catch (e) {
      debugPrint('Phone pop-ups are not available: $e');
      return false;
    }
  }

  Future<bool> ready() => _ready ??= _setUp();

  Future<void> show(AppNotification n) async {
    // Never twice, even if the screen is rebuilt (e.g. language change).
    if (!_shown.add(n.id)) return;
    if (!await ready()) return;
    try {
      await _plugin.show(
        // Same notification = same Android id, so it is never shown twice.
        id: n.id.hashCode & 0x7fffffff,
        title: n.shownTitle,
        body: n.body,
        notificationDetails: _details,
      );
    } catch (e) {
      debugPrint('Could not show a phone pop-up: $e');
    }
  }
}

/// Wrap the signed-in part of the app with this. While it is on screen
/// (or the app is in the background) new notifications pop up.
class NotificationPopups extends StatefulWidget {
  const NotificationPopups({super.key, required this.uid, required this.child});

  final String uid;
  final Widget child;

  @override
  State<NotificationPopups> createState() => _NotificationPopupsState();
}

class _NotificationPopupsState extends State<NotificationPopups> {
  final _picker = PopupPicker();
  NotificationPrefs _prefs = const NotificationPrefs({});
  StreamSubscription<Map<String, dynamic>>? _prefsSub;
  StreamSubscription<List<AppNotification>>? _listSub;

  @override
  void initState() {
    super.initState();
    PhonePopups.instance.ready();
    // The same on/off switches as Settings → Notifications.
    _prefsSub = AccountService.watchUser(widget.uid).listen(
      (data) => _prefs = NotificationPrefs.fromUserData(data),
      onError: (_) {},
    );
    _listSub = NotificationService.stream(widget.uid).listen(
      (list) {
        for (final n in _picker.pick(list, _prefs)) {
          PhonePopups.instance.show(n);
        }
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _prefsSub?.cancel();
    _listSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
