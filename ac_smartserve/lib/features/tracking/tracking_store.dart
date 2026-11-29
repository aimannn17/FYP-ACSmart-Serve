import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import 'package:ac_smartserve/features/tracking/tracking_config.dart';
import 'package:ac_smartserve/features/tracking/job_tracking_types.dart';

// =====================================================
// TRACKING STORE (section C: data flow)
//
//   Technician phone --writes--> serviceRequests/{id}/tracking/live
//   Customer phone   --reads---> the same document (live map + ETA)
//   Technician phone --writes--> notifications (On the way, ETA, Nearby)
//
// Only the job's customer and its technician can read the document
// (see the Firestore rules in the guide). It is deleted when the job ends.
// =====================================================

class TrackingStore {
  TrackingStore._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> requestRef(String requestId) =>
      _db.collection('serviceRequests').doc(requestId);

  static DocumentReference<Map<String, dynamic>> liveRef(String requestId) =>
      requestRef(requestId).collection('tracking').doc('live');

  static GeoPoint _geo(LatLng p) => GeoPoint(p.latitude, p.longitude);

  // -----------------------------------------------------
  // READ
  // -----------------------------------------------------

  static Stream<LiveTracking?> watch(String requestId) =>
      liveRef(requestId).snapshots().map((s) => s.exists ? LiveTracking.fromMap(s.data()) : null);

  static Stream<TrackedJob?> watchJob(String requestId) => requestRef(requestId)
      .snapshots()
      .map((s) => s.exists ? TrackedJob.fromDoc(s.id, s.data()!) : null);

  static Future<TrackedJob?> loadJob(String requestId) async {
    final s = await requestRef(requestId).get();
    return s.exists ? TrackedJob.fromDoc(s.id, s.data()!) : null;
  }

  // -----------------------------------------------------
  // WRITE (technician)
  // -----------------------------------------------------

  /// Creates (or switches) the live document when the trip starts.
  /// Merge keeps the "already notified" marks of this job, so switching
  /// between live and manual never sends "On the way" twice.
  static Future<void> startTrip({
    required TrackedJob job,
    required String mode,
    required String technicianName,
    LatLng? position,
    double? accuracy,
    LatLng? destination,
    String originText = '',
  }) {
    return liveRef(job.requestId).set({
      'requestId': job.requestId,
      'customerId': job.customerId,
      'technicianId': job.technicianId,
      'technicianName': technicianName,
      'mode': mode,
      'stage': TripStage.onTheWay,
      'position': position != null ? _geo(position) : FieldValue.delete(),
      'accuracy': accuracy ?? FieldValue.delete(),
      'destination': destination != null ? _geo(destination) : FieldValue.delete(),
      'destinationText': job.addressText,
      'originText': originText,
      'route': FieldValue.delete(),
      'etaSeconds': FieldValue.delete(),
      'distanceMeters': FieldValue.delete(),
      'gpsWeak': false,
      'startedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'clientTime': Timestamp.now(),
    }, SetOptions(merge: true));
  }

  /// One write per update: the new position and, when known, the new ETA.
  /// [route] is only sent when the road route was planned again.
  static Future<void> sendUpdate(
    String requestId, {
    LatLng? position,
    double? accuracy,
    double? speed,
    int? etaSeconds,
    double? distanceMeters,
    List<LatLng>? route,
    String? routeSource,
  }) {
    return liveRef(requestId).update({
      if (position != null) 'position': _geo(position),
      if (accuracy != null) 'accuracy': accuracy,
      if (speed != null) 'speed': speed,
      if (position != null) 'gpsWeak': false,
      if (etaSeconds != null) 'etaSeconds': etaSeconds,
      if (distanceMeters != null) 'distanceMeters': distanceMeters,
      if (etaSeconds != null) 'etaUpdatedAt': FieldValue.serverTimestamp(),
      if (route != null) 'route': route.map(_geo).toList(),
      if (routeSource != null) 'routeSource': routeSource,
      'updatedAt': FieldValue.serverTimestamp(),
      'clientTime': Timestamp.now(),
    });
  }

  static Future<void> patch(String requestId, Map<String, dynamic> data) => liveRef(requestId).update(data);

  /// Switches to "I'm on my way" without GPS (permission lost mid-job).
  static Future<void> switchToManual(String requestId) => liveRef(requestId).update({
        'mode': TrackingMode.manual,
        'position': FieldValue.delete(),
        'route': FieldValue.delete(),
        'etaSeconds': FieldValue.delete(),
        'distanceMeters': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  static Future<void> markArrived(String requestId) => liveRef(requestId).update({
        'stage': TripStage.arrived,
        'position': FieldValue.delete(),
        'route': FieldValue.delete(),
        'etaSeconds': 0,
        'arrivedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// Data retention: removes the location when the job ends.
  static Future<void> delete(String requestId) async {
    try {
      await liveRef(requestId).delete();
    } catch (_) {
      // Already gone, or no permission (not this job). Nothing to keep.
    }
  }

  // -----------------------------------------------------
  // NOTIFICATIONS, ONCE PER JOB
  // -----------------------------------------------------

  /// Sends a notification to the customer only if [key] was not sent before
  /// for this job. The "sent" mark and the notification are saved together,
  /// so two phones (or a restart) can never send it twice.
  ///
  /// [etaSeconds]: for the ETA notification, the ETA it announces.
  /// Returns true when it was sent now.
  static Future<bool> notifyOnce({
    required TrackedJob job,
    required String key,
    required String title,
    required String message,
    int? etaSeconds,
  }) async {
    final live = liveRef(job.requestId);
    // Same id style as NotificationService: <event id>_<recipient>.
    final notification = _db.collection('notifications').doc('${_db.collection('notifications').doc().id}_${job.customerId}');
    return _db.runTransaction<bool>((tx) async {
      final snap = await tx.get(live);
      if (!snap.exists) return false;
      final notified = Map<String, dynamic>.from((snap.data()?['notified'] as Map?) ?? {});

      if (key == 'eta_update') {
        final count = (notified['etaUpdates'] as num?)?.toInt() ?? 0;
        if (count >= TrackingConfig.maxEtaUpdates) return false;
        notified['etaUpdates'] = count + 1;
        notified['etaSeconds'] = etaSeconds;
      } else {
        if (notified[key] == true) return false;
        notified[key] = true;
        if (etaSeconds != null) notified['etaSeconds'] = etaSeconds;
      }

      tx.update(live, {'notified': notified});
      tx.set(notification, notificationData(
        recipientId: job.customerId,
        requestId: job.requestId,
        requestCode: job.requestCode,
        type: 'tracking_$key',
        title: title,
        message: message,
      ));
      return true;
    });
  }

  /// One document in the `notifications` collection, in the same shape as
  /// NotificationService in ac_shared (your rules check `createdBy`).
  static Map<String, dynamic> notificationData({
    required String recipientId,
    required String requestId,
    required String requestCode,
    required String type,
    required String title,
    required String message,
  }) {
    return {
      'recipientId': recipientId,
      'title': title,
      'body': message,
      'type': type,
      'category': 'requests',
      'requestId': requestId,
      'requestCode': requestCode,
      'read': false,
      'createdAt': FieldValue.serverTimestamp(),
      'createdBy': FirebaseAuth.instance.currentUser?.uid ?? '',
    };
  }

  // -----------------------------------------------------
  // TECHNICIAN AGREEMENT (A1, PDPA consent record)
  // -----------------------------------------------------

  static DocumentReference<Map<String, dynamic>> _consentRef(String uid) =>
      _db.collection('trackingConsents').doc(uid);

  static Future<bool> hasConsent(String uid) async {
    try {
      final s = await _consentRef(uid).get();
      return ((s.data()?['version'] as num?)?.toInt() ?? 0) >= TrackingConfig.consentVersion;
    } catch (_) {
      return false;
    }
  }

  static Future<void> saveConsent(String uid) => _consentRef(uid).set({
        'uid': uid,
        'version': TrackingConfig.consentVersion,
        'acceptedAt': FieldValue.serverTimestamp(),
      });
}
