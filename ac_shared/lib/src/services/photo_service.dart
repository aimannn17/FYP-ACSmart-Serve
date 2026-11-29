import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../i18n/translator.dart';
import '../models/service_photo.dart';
import '../models/service_request.dart';
import 'actor.dart';
import 'request_service.dart' show ActionNotAllowed;

// =====================================================
// PHOTO SERVICE - Before / After Service photos of a job
// See models/service_photo.dart for where they are saved.
// The phone app shrinks every photo first (photo_compressor.dart),
// so a photo is usually 100-300 KB.
// =====================================================

class PhotoService {
  PhotoService._();

  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Largest JPEG we save. As base64 text this is about 800 KB, which
  /// fits in one Firestore document (limit 1 MB). The rules check it too.
  static const int maxBytes = 600 * 1024;

  /// How long we wait for the server before telling the technician to
  /// check the internet. (The photo keeps uploading in the background.)
  static const Duration uploadWait = Duration(seconds: 60);

  static String pathFor(String requestId, String kind) => 'serviceRequests/$requestId/reportPhotos/$kind';

  static DocumentReference<Map<String, dynamic>> ref(String requestId, String kind) => _db.doc(pathFor(requestId, kind));

  /// Live photo (null = none yet). Also tells when the photo is only
  /// on this phone and still uploading (ServicePhoto.waitingForServer).
  static Stream<ServicePhoto?> watch(String requestId, String kind) =>
      ref(requestId, kind).snapshots(includeMetadataChanges: true).map(ServicePhoto.fromDoc);

  /// Throws ActionNotAllowed with a message for the technician if this
  /// photo cannot be saved right now. (The rules check the same.)
  static void checkCanUpload(Actor tech, ServiceRequest r, String kind, Uint8List jpeg) {
    if (!PhotoKind.all.contains(kind)) throw ActionNotAllowed(tr('Unknown photo type.'));
    if (r.technicianId != tech.uid) throw ActionNotAllowed(tr('This job is no longer assigned to you.'));
    if (r.status != RequestStatus.inProgress) {
      throw ActionNotAllowed(r.status == RequestStatus.completed
          ? tr('This job is already completed, so its photos can no longer be changed.')
          : tr('Start the service first (Job Details → Start service), then add the photos.'));
    }
    if (jpeg.isEmpty) throw ActionNotAllowed(tr('The photo is empty. Please take it again.'));
    if (jpeg.length > maxBytes) {
      throw ActionNotAllowed(tr('This photo is still too large to save. Please take it again or choose another photo.'));
    }
  }

  /// The data saved for one photo (also used by the tests).
  static Map<String, dynamic> photoData({
    required Actor tech,
    required ServiceRequest r,
    required String kind,
    required Uint8List jpeg,
    int width = 0,
    int height = 0,
  }) =>
      {
        'kind': kind,
        'requestId': r.id,
        'requestCode': r.code,
        'customerId': r.customerId,
        'technicianId': tech.uid,
        'technicianName': tech.name,
        'imageBase64': base64Encode(jpeg),
        'contentType': 'image/jpeg',
        'sizeBytes': jpeg.length,
        'width': width,
        'height': height,
        'uploadedAt': FieldValue.serverTimestamp(),
      };

  /// Saves (or replaces) the Before / After photo of a job. Finishes
  /// when the SERVER has it. If the internet is slow it throws
  /// [PhotoStillUploading] after [uploadWait]; Firestore keeps sending
  /// it in the background and the screen updates by itself once saved.
  static Future<void> upload({
    required Actor tech,
    required ServiceRequest request,
    required String kind,
    required Uint8List jpeg,
    int width = 0,
    int height = 0,
  }) async {
    checkCanUpload(tech, request, kind, jpeg);
    final data = photoData(tech: tech, r: request, kind: kind, jpeg: jpeg, width: width, height: height);
    try {
      await ref(request.id, kind).set(data).timeout(uploadWait);
    } on TimeoutException {
      throw PhotoStillUploading();
    }
  }

  // ---------------- photos of an unfinished visit ----------------
  // serviceRequests/{id}/visitPhotos/{visitId}_1 and _2. They are saved
  // in the same write as the "Service incomplete" visit
  // (RequestService.markIncomplete), never on their own.

  static CollectionReference<Map<String, dynamic>> visitPhotos(String requestId) =>
      _db.collection('serviceRequests').doc(requestId).collection('visitPhotos');

  static String visitPhotoId(String visitId, int n) => '${visitId}_$n';

  /// The photos of one visit, in order.
  static Stream<List<ServicePhoto>> watchVisitPhotos(String requestId, String visitId) => visitPhotos(requestId)
      .where('visitId', isEqualTo: visitId)
      .snapshots()
      .map((s) => (s.docs.map(ServicePhoto.fromDoc).whereType<ServicePhoto>().toList()
        ..sort((a, b) => a.path.compareTo(b.path))));

  static Map<String, dynamic> visitPhotoData({
    required Actor tech,
    required ServiceRequest r,
    required String visitId,
    required Uint8List jpeg,
    int width = 0,
    int height = 0,
  }) =>
      {
        ...photoData(tech: tech, r: r, kind: 'visit', jpeg: jpeg, width: width, height: height),
        'visitId': visitId,
      };

  /// Reference saved inside the service report (no image data).
  static Map<String, dynamic> reportReference(String requestId, String kind, Map<String, dynamic> photo) => {
        'path': pathFor(requestId, kind),
        'technicianId': photo['technicianId'],
        'uploadedAt': photo['uploadedAt'],
        'sizeBytes': photo['sizeBytes'],
      };
}

/// The photo is saved on the phone but the server has not confirmed it
/// yet (slow or no internet). Not an error: it keeps uploading.
class PhotoStillUploading implements Exception {
  @override
  String toString() =>
      tr('Still uploading. Check your internet connection. The photo will finish uploading by itself when you are back online.');
}
