import 'package:cloud_firestore/cloud_firestore.dart';

import '../i18n/translator.dart';

import '../models/app_notification.dart';
import '../models/feedback_entry.dart';
import '../models/service_request.dart';
import 'actor.dart';
import 'notification_service.dart';
import 'request_service.dart' show ActionNotAllowed;

// =====================================================
// FEEDBACK SERVICE
// Policy (also enforced by the security rules):
//   * only the customer who owns the request,
//   * only after the request is Completed,
//   * one rating per request (document id = request id),
//   * the customer may edit their rating later; it is then marked
//     "Edited". Nobody else can change it. Only the admin can delete.
// =====================================================

class FeedbackService {
  FeedbackService._();

  static final _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get col => _db.collection('feedback');

  static Stream<FeedbackEntry?> forRequest(String requestId) =>
      col.doc(requestId).snapshots().map((d) => d.exists ? FeedbackEntry.fromDoc(d) : null);

  static Stream<List<FeedbackEntry>> byCustomer(String uid) =>
      col.where('customerId', isEqualTo: uid).snapshots().map(_sorted);

  static Stream<List<FeedbackEntry>> forTechnician(String uid) =>
      col.where('technicianId', isEqualTo: uid).snapshots().map(_sorted);

  /// Admin only.
  static Stream<List<FeedbackEntry>> all() => col.snapshots().map(_sorted);

  static List<FeedbackEntry> _sorted(QuerySnapshot<Map<String, dynamic>> s) {
    final list = s.docs.map(FeedbackEntry.fromDoc).toList();
    list.sort((a, b) => (b.createdAt ?? DateTime.now()).compareTo(a.createdAt ?? DateTime.now()));
    return list;
  }

  /// Creates the rating, or edits the existing one.
  static Future<void> submit(Actor customer, ServiceRequest r, {required int rating, String comment = ''}) async {
    if (rating < 1 || rating > 5) throw ActionNotAllowed(tr('Please choose 1 to 5 stars.'));
    if (comment.length > 500) throw ActionNotAllowed(tr('Please keep the comment under 500 characters.'));
    if (r.customerId != customer.uid) throw ActionNotAllowed(tr('You can only rate your own service.'));
    if (r.status != RequestStatus.completed) throw ActionNotAllowed(tr('You can rate a service after it is completed.'));
    if (r.technicianId == null) throw ActionNotAllowed(tr('This job has no technician to rate.'));

    final ref = col.doc(r.id);
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final existing = await tx.get(ref);
      if (existing.exists) {
        tx.update(ref, {
          'rating': rating,
          'comment': comment.trim(),
          'editedAt': FieldValue.serverTimestamp(),
        });
      } else {
        tx.set(ref, {
          'requestId': r.id,
          'requestCode': r.code,
          'customerId': customer.uid,
          'customerName': customer.name,
          'technicianId': r.technicianId,
          'technicianName': r.technicianName ?? 'Technician',
          'service': r.issue,
          'rating': rating,
          'comment': comment.trim(),
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      final verb = existing.exists ? 'updated their rating' : 'rated';
      NotificationService.addToTransaction(tx, eventId, customer.uid, [
        NotificationDraft(
          recipientId: r.technicianId!,
          title: '$rating★ for ${r.code}',
          body: '${customer.name} $verb your "${r.issue}" job${comment.trim().isEmpty ? '' : ': "${comment.trim()}"'}',
          type: 'feedback_received',
          category: NotificationCategory.feedback,
          requestId: r.id,
          requestCode: r.code,
        ),
        NotificationDraft(
          recipientId: adminsRecipient,
          title: 'New feedback for ${r.technicianName ?? 'technician'}',
          body: '$rating★ on ${r.code} from ${customer.name}.',
          type: 'feedback_received',
          category: NotificationCategory.feedback,
          requestId: r.id,
          requestCode: r.code,
        ),
      ]);
    });
  }

  static Future<void> delete(String id) => col.doc(id).delete();
}
