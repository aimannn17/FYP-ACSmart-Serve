import 'package:cloud_firestore/cloud_firestore.dart';

import '../i18n/translator.dart';
import '../models/app_notification.dart';
import '../models/service_request.dart';
import 'actor.dart';
import 'notification_service.dart';
import 'request_service.dart' show ActionNotAllowed;

// =====================================================
// JOB CHAT  (serviceRequests/{id}/messages/{messageId})
//
// One small chat per service request between the customer and the
// technician assigned to it. The admin can read it (and write if
// needed). Security rules check that:
//   - only those people can read or write,
//   - you can only send as yourself,
//   - the chat is only OPEN while the job is Assigned / In Progress.
// After the job is completed or cancelled the chat stays readable.
// =====================================================

class ChatMessage {
  ChatMessage(this.id, Map<String, dynamic> d)
      : senderId = (d['senderId'] ?? '').toString(),
        senderName = (d['senderName'] ?? '').toString(),
        senderRole = (d['senderRole'] ?? '').toString(),
        text = (d['text'] ?? '').toString(),
        createdAt = d['createdAt'] is Timestamp ? (d['createdAt'] as Timestamp).toDate() : null;

  final String id;
  final String senderId;
  final String senderName;
  final String senderRole;
  final String text;
  final DateTime? createdAt;
}

class ChatService {
  ChatService._();

  static const int maxLength = 1000;

  static CollectionReference<Map<String, dynamic>> messages(String requestId) =>
      FirebaseFirestore.instance.collection('serviceRequests').doc(requestId).collection('messages');

  /// A technician must be assigned before there is anyone to chat with.
  static bool hasChat(ServiceRequest r) => (r.technicianId ?? '').isNotEmpty;

  /// New messages are only allowed while the job is still going on.
  static bool isOpen(ServiceRequest r) =>
      hasChat(r) && (r.status == RequestStatus.assigned || r.status == RequestStatus.inProgress);

  /// Oldest first. Sorted here, so Firestore needs no extra index.
  static Stream<List<ChatMessage>> watch(String requestId) {
    return messages(requestId).snapshots().map((snap) {
      final list = snap.docs
          .map((d) => ChatMessage(d.id, d.data()))
          .toList();
      // A message we just sent has no server time yet (null): keep it last.
      final now = DateTime.now();
      list.sort((a, b) => (a.createdAt ?? now).compareTo(b.createdAt ?? now));
      return list;
    });
  }

  static Future<void> send(ServiceRequest r, String text) async {
    final message = text.trim();
    if (message.isEmpty) return;
    if (message.length > maxLength) {
      throw ActionNotAllowed(tr('A message can have at most {max} characters.', {'max': maxLength}));
    }
    if (!isOpen(r)) throw ActionNotAllowed(tr('This chat is closed.'));

    final me = await Actor.current();
    final db = FirebaseFirestore.instance;
    final batch = db.batch();
    final ref = messages(r.id).doc();

    batch.set(ref, {
      'senderId': me.uid,
      'senderName': me.name,
      'senderRole': me.role,
      'text': message,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Tell the other person. (Saved texts stay in English: the reader's
    // app translates the title when showing it.)
    final preview = message.length > 120 ? '${message.substring(0, 117)}...' : message;
    NotificationService.addToBatch(batch, ref.id, me.uid, [
      for (final to in [r.customerId, r.technicianId ?? ''])
        NotificationDraft(
          recipientId: to,
          title: 'New chat message',
          body: '${me.name}: $preview',
          type: 'chat_message',
          category: NotificationCategory.requests,
          requestId: r.id,
          requestCode: r.code,
        ),
    ]);
    await batch.commit();
  }
}
