import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/formatters.dart';

// =====================================================
// BEFORE / AFTER SERVICE PHOTO
// One document per photo, under the job it belongs to:
//
//   serviceRequests/{requestId}/reportPhotos/before
//   serviceRequests/{requestId}/reportPhotos/after
//
// Saved like the customer's request photo already is: a small JPEG
// as base64 text inside Firestore (works on the free Spark plan).
// The service report keeps a reference to both (beforePhoto /
// afterPhoto), and the security rules only accept the report when
// both photos exist and were taken by that technician.
// =====================================================

class PhotoKind {
  PhotoKind._();
  static const String before = 'before';
  static const String after = 'after';
  static const List<String> all = [before, after];

  /// English label (show it with tr()).
  static String label(String kind) => kind == before ? 'Before Service' : 'After Service';
}

class ServicePhoto {
  ServicePhoto._({
    required this.kind,
    required this.path,
    required this.requestId,
    required this.technicianId,
    required this.technicianName,
    required this.customerId,
    required this.bytes,
    required this.sizeBytes,
    required this.width,
    required this.height,
    required this.uploadedAt,
    required this.waitingForServer,
  });

  final String kind;

  /// Firestore path, e.g. serviceRequests/abc/reportPhotos/before.
  final String path;
  final String requestId;
  final String technicianId;
  final String technicianName;
  final String customerId;

  /// The JPEG itself (null if the saved text could not be read).
  final Uint8List? bytes;
  final int sizeBytes;
  final int width;
  final int height;
  final DateTime? uploadedAt;

  /// True while the photo is saved on this phone but not yet confirmed
  /// by the server (still uploading, or waiting for internet).
  final bool waitingForServer;

  bool get isSaved => !waitingForServer && bytes != null;

  /// null when the document does not exist.
  static ServicePhoto? fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    if (!doc.exists) return null;
    return fromData(doc.data() ?? const {},
        path: doc.reference.path, kind: doc.id, waitingForServer: doc.metadata.hasPendingWrites);
  }

  static ServicePhoto fromData(Map<String, dynamic> d, {required String path, required String kind, bool waitingForServer = false}) {
    return ServicePhoto._(
      kind: asText(d['kind'], kind),
      path: path,
      requestId: asText(d['requestId']),
      technicianId: asText(d['technicianId']),
      technicianName: asText(d['technicianName']),
      customerId: asText(d['customerId']),
      bytes: decodeBase64Image(d['imageBase64']),
      sizeBytes: d['sizeBytes'] is num ? (d['sizeBytes'] as num).toInt() : 0,
      width: d['width'] is num ? (d['width'] as num).toInt() : 0,
      height: d['height'] is num ? (d['height'] as num).toInt() : 0,
      uploadedAt: asDateTime(d['uploadedAt']),
      waitingForServer: waitingForServer,
    );
  }
}

/// Reads base64 image text (also the older "data:image/jpeg;base64,..."
/// form). Returns null instead of crashing when the text is broken.
Uint8List? decodeBase64Image(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  try {
    return base64Decode(raw.contains(',') ? raw.split(',').last : raw);
  } catch (_) {
    return null;
  }
}

/// "245 KB" / "1.2 MB"
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
