import 'package:cloud_firestore/cloud_firestore.dart';

import '../i18n/translator.dart';

import '../models/app_notification.dart';
import '../models/technician_profile.dart';
import 'actor.dart';
import 'notification_service.dart';
import 'request_service.dart' show ActionNotAllowed;

// =====================================================
// TECHNICIAN SERVICE
// New technicians register with approvalStatus 'pending'. They can
// sign in and edit their profile, but the security rules stop them
// from reading or changing any job until an admin approves them.
// =====================================================

class TechnicianService {
  TechnicianService._();

  static final _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get col => _db.collection('technicians');

  static Stream<TechnicianProfile?> watch(String uid) =>
      col.doc(uid).snapshots().map((d) => d.exists ? TechnicianProfile.fromDoc(d) : null);

  static Stream<List<TechnicianProfile>> all() => col.snapshots().map((s) {
        final list = s.docs.map(TechnicianProfile.fromDoc).toList();
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return list;
      });

  /// Data written when a technician registers (see register screen).
  static Map<String, dynamic> newApplication({
    required String uid,
    required String name,
    required String email,
    required String phone,
  }) =>
      {
        'name': name,
        'role': 'AC Technician',
        'status': 'Available',
        'userId': uid,
        'email': email,
        'phone': phone,
        'approvalStatus': TechnicianApproval.pending,
        'appliedAt': FieldValue.serverTimestamp(),
        'skills': <String>[],
        'serviceAreas': <String>[],
      };

  /// Tells the admins that someone applied. Called right after register.
  static Future<void> notifyAdminsOfApplication(String uid, String name) => NotificationService.send(uid, [
        NotificationDraft(
          recipientId: adminsRecipient,
          title: 'New technician application',
          body: '$name registered as a technician and is waiting for approval.',
          type: 'tech_application',
          category: NotificationCategory.account,
        ),
      ]);

  // ---------------- admin ----------------

  static Future<void> approve(Actor admin, TechnicianProfile t) async {
    final batch = _db.batch();
    batch.update(col.doc(t.id), {
      'approvalStatus': TechnicianApproval.approved,
      'approvalReason': '',
      'reviewedAt': FieldValue.serverTimestamp(),
      'reviewedBy': admin.uid,
    });
    NotificationService.addToBatch(batch, NotificationService.newEventId(), admin.uid, [
      NotificationDraft(
        recipientId: t.id,
        title: 'Your technician account is approved',
        body: 'Welcome! You can now receive and accept jobs.',
        type: 'tech_approved',
        category: NotificationCategory.account,
      ),
    ]);
    await batch.commit();
  }

  static Future<void> reject(Actor admin, TechnicianProfile t, String reason) async {
    if (reason.trim().isEmpty) throw ActionNotAllowed(tr('Please give a reason so the applicant knows what to fix.'));
    final batch = _db.batch();
    batch.update(col.doc(t.id), {
      'approvalStatus': TechnicianApproval.rejected,
      'approvalReason': reason.trim(),
      'reviewedAt': FieldValue.serverTimestamp(),
      'reviewedBy': admin.uid,
    });
    NotificationService.addToBatch(batch, NotificationService.newEventId(), admin.uid, [
      NotificationDraft(
        recipientId: t.id,
        title: 'Technician application not approved',
        body: 'Reason: ${reason.trim()}',
        type: 'tech_rejected',
        category: NotificationCategory.account,
      ),
    ]);
    await batch.commit();
  }

  // ---------------- technician ----------------

  /// A rejected technician can fix their profile and apply again.
  static Future<void> reapply(Actor tech) async {
    final batch = _db.batch();
    batch.update(col.doc(tech.uid), {
      'approvalStatus': TechnicianApproval.pending,
      'appliedAt': FieldValue.serverTimestamp(),
    });
    NotificationService.addToBatch(batch, NotificationService.newEventId(), tech.uid, [
      NotificationDraft(
        recipientId: adminsRecipient,
        title: 'Technician applied again',
        body: '${tech.name} updated their profile and is waiting for approval.',
        type: 'tech_application',
        category: NotificationCategory.account,
      ),
    ]);
    await batch.commit();
  }

  /// Availability, skills and service areas (technician Settings).
  static Future<void> updateWorkProfile(
    String uid, {
    String? availability,
    List<String>? skills,
    List<String>? serviceAreas,
  }) {
    if (availability != null && !technicianAvailability.contains(availability)) {
      throw ActionNotAllowed(tr('Unknown availability.'));
    }
    return col.doc(uid).update({
      // "?value" means: only include this field if the value is not null.
      'status': ?availability,
      'skills': ?skills,
      'serviceAreas': ?serviceAreas,
    });
  }
}
