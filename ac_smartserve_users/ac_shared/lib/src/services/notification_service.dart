import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_notification.dart';

/// recipientId used for notifications meant for the admin team.
const String adminsRecipient = 'admins';

/// One notification that should be written together with a change.
class NotificationDraft {
  const NotificationDraft({
    required this.recipientId,
    required this.title,
    required this.body,
    required this.type,
    this.category = NotificationCategory.requests,
    this.requestId = '',
    this.requestCode = '',
  });

  final String recipientId;
  final String title;
  final String body;
  final String type;
  final String category;
  final String requestId;
  final String requestCode;
}

class NotificationService {
  NotificationService._();

  static final _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get _col => _db.collection('notifications');

  /// A fresh id for ONE change. Every notification for that change is
  /// saved as  `eventId_recipient`, so writing it twice (e.g. a
  /// transaction retry) overwrites instead of duplicating.
  static String newEventId() => _col.doc().id;

  static Map<String, dynamic> _data(NotificationDraft n, String createdBy) => {
        'recipientId': n.recipientId,
        'title': n.title,
        'body': n.body,
        'type': n.type,
        'category': n.category,
        'requestId': n.requestId,
        'requestCode': n.requestCode,
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
        'createdBy': createdBy,
      };

  static Iterable<NotificationDraft> _unique(List<NotificationDraft> list, String createdBy) {
    // Never notify yourself, and never send the same person two copies.
    final seen = <String>{};
    return list.where((n) => n.recipientId.isNotEmpty && n.recipientId != createdBy && seen.add(n.recipientId));
  }

  static void addToTransaction(Transaction tx, String eventId, String createdBy, List<NotificationDraft> list) {
    for (final n in _unique(list, createdBy)) {
      tx.set(_col.doc('${eventId}_${n.recipientId}'), _data(n, createdBy));
    }
  }

  static void addToBatch(WriteBatch batch, String eventId, String createdBy, List<NotificationDraft> list) {
    for (final n in _unique(list, createdBy)) {
      batch.set(_col.doc('${eventId}_${n.recipientId}'), _data(n, createdBy));
    }
  }

  /// For a single notification that is not part of a bigger change.
  static Future<void> send(String createdBy, List<NotificationDraft> list) async {
    final batch = _db.batch();
    addToBatch(batch, newEventId(), createdBy, list);
    await batch.commit();
  }

  // ---------------- reading ----------------

  /// Notifications for one user (or 'admins'), newest first.
  /// Sorting is done here instead of with orderBy(), so Firestore does
  /// not need an extra composite index.
  static Stream<List<AppNotification>> stream(String recipientId) {
    return _col.where('recipientId', isEqualTo: recipientId).snapshots().map((snap) {
      final list = snap.docs.map((d) => AppNotification(d.id, d.data())).toList();
      list.sort((a, b) => (b.createdAt ?? DateTime.now()).compareTo(a.createdAt ?? DateTime.now()));
      return list;
    });
  }

  // ---------------- actions ----------------

  static Future<void> markRead(String id) => _col.doc(id).update({'read': true, 'readAt': FieldValue.serverTimestamp()});

  static Future<void> markAllRead(List<AppNotification> list) async {
    final unread = list.where((n) => !n.read).toList();
    // A batch can hold 500 writes; split just in case.
    for (var i = 0; i < unread.length; i += 450) {
      final batch = _db.batch();
      for (final n in unread.skip(i).take(450)) {
        batch.update(_col.doc(n.id), {'read': true, 'readAt': FieldValue.serverTimestamp()});
      }
      await batch.commit();
    }
  }

  /// "Dismiss" removes it for good.
  static Future<void> dismiss(String id) => _col.doc(id).delete();
}

// =====================================================
// NOTIFICATION PREFERENCES  (users/{uid}.notificationPrefs)
// { requests: true, schedule: true, feedback: true, iot: true }
// A turned-off category is hidden from the list and the unread
// badge. 'account' messages (approval results) are always shown.
// =====================================================

class NotificationPrefs {
  const NotificationPrefs(this.values);

  final Map<String, bool> values;

  factory NotificationPrefs.fromUserData(Map<String, dynamic>? userData) {
    final raw = userData?['notificationPrefs'];
    final map = <String, bool>{};
    if (raw is Map) {
      raw.forEach((k, v) => map[k.toString()] = v != false);
    }
    return NotificationPrefs(map);
  }

  bool allows(String category) => category == NotificationCategory.account || (values[category] ?? true);

  static Future<void> save(String uid, String category, bool on) {
    return FirebaseFirestore.instance.collection('users').doc(uid).set({
      'notificationPrefs': {category: on},
    }, SetOptions(merge: true));
  }
}
