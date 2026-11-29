import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

// =====================================================
// LIVE TRACKING DATA
// One Firestore document per job while the technician is on the way:
//   serviceRequests/{requestId}/tracking/live
// It is deleted when the job is Completed, On Hold or Cancelled,
// so no location history is kept (section C, data retention).
// =====================================================

/// How the customer is told the technician is coming.
class TrackingMode {
  TrackingMode._();

  /// GPS position is shared and shown on the map.
  static const String live = 'live';

  /// No GPS (permission refused or turned off). The technician tapped
  /// "I'm on my way" and the customer sees that text only.
  static const String manual = 'manual';
}

/// Where the trip is.
class TripStage {
  TripStage._();
  static const String onTheWay = 'on_the_way';
  static const String arrived = 'arrived';
}

/// Status words of serviceRequests, read loosely ("In Progress", "in_progress"...).
class JobStatus {
  JobStatus._();

  static String _clean(String? s) => (s ?? '').trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');

  static bool isAssigned(String? s) => const {'assigned', 'approved', 'accepted'}.contains(_clean(s));
  static bool isInProgress(String? s) => _clean(s) == 'inprogress';

  /// Tracking must stop and its data be deleted.
  static bool isFinished(String? s) =>
      const {'completed', 'done', 'cancelled', 'canceled', 'rejected', 'incomplete', 'onhold'}.contains(_clean(s));
}

/// Reads the fields of a service request that tracking needs.
/// Field names follow your serviceRequests documents. If yours differ,
/// change them only here.
class TrackedJob {
  TrackedJob({
    required this.requestId,
    required this.status,
    required this.customerId,
    required this.technicianId,
    required this.technicianName,
    required this.addressText,
    required this.destination,
    required this.requestCode,
  });

  final String requestId;

  /// What people see, e.g. "SR-1042" (same as ServiceRequest.code).
  final String requestCode;
  final String status;
  final String customerId;
  final String technicianId;
  final String technicianName;
  final String addressText;

  /// The customer's map pin. Null for old bookings without a pin.
  final LatLng? destination;

  static String _s(dynamic v) => v == null ? '' : v.toString().trim();

  factory TrackedJob.fromDoc(String id, Map<String, dynamic> d) {
    final details = d['locationDetails'];
    LatLng? pin;
    String address = _s(d['location']);
    if (details is Map) {
      final p = details['pin'];
      if (p is GeoPoint) pin = LatLng(p.latitude, p.longitude);
      if (address.isEmpty) {
        address = [details['unit'], details['street'], details['area'], details['postcode'], details['city'], details['state']]
            .map(_s)
            .where((e) => e.isNotEmpty)
            .join(', ');
      }
    }
    return TrackedJob(
      requestId: id,
      status: _s(d['status']),
      customerId: _s(d['customerId']).isNotEmpty ? _s(d['customerId']) : _s(d['userId']),
      technicianId: _s(d['technicianId']).isNotEmpty ? _s(d['technicianId']) : _s(d['assignedTechnicianId']),
      technicianName: _s(d['technicianName']),
      addressText: address,
      destination: pin,
      requestCode: _s(d['requestCode']).isNotEmpty
          ? _s(d['requestCode'])
          : d['requestNo'] != null
              ? 'SR-${d['requestNo']}'
              : '#${id.length > 6 ? id.substring(0, 6) : id}'.toUpperCase(),
    );
  }
}

/// The live document, as the customer screen reads it.
class LiveTracking {
  LiveTracking({
    required this.mode,
    required this.stage,
    required this.position,
    required this.accuracy,
    required this.updatedAt,
    required this.destination,
    required this.destinationText,
    required this.originText,
    required this.etaSeconds,
    required this.distanceMeters,
    required this.route,
    required this.gpsWeak,
    required this.technicianName,
    required this.startedAt,
  });

  final String mode;
  final String stage;
  final LatLng? position;
  final double? accuracy;
  final DateTime? updatedAt;
  final LatLng? destination;
  final String destinationText;
  final String originText;
  final int? etaSeconds;
  final double? distanceMeters;
  final List<LatLng> route;
  final bool gpsWeak;
  final String technicianName;
  final DateTime? startedAt;

  bool get isLive => mode == TrackingMode.live;
  bool get hasArrived => stage == TripStage.arrived;

  static LatLng? _ll(dynamic v) => v is GeoPoint ? LatLng(v.latitude, v.longitude) : null;
  static DateTime? _t(dynamic v) => v is Timestamp ? v.toDate() : null;

  static LiveTracking? fromMap(Map<String, dynamic>? d) {
    if (d == null) return null;
    final rawRoute = d['route'];
    return LiveTracking(
      mode: (d['mode'] ?? TrackingMode.live).toString(),
      stage: (d['stage'] ?? TripStage.onTheWay).toString(),
      position: _ll(d['position']),
      accuracy: (d['accuracy'] as num?)?.toDouble(),
      updatedAt: _t(d['updatedAt']) ?? _t(d['clientTime']),
      destination: _ll(d['destination']),
      destinationText: (d['destinationText'] ?? '').toString(),
      originText: (d['originText'] ?? '').toString(),
      etaSeconds: (d['etaSeconds'] as num?)?.toInt(),
      distanceMeters: (d['distanceMeters'] as num?)?.toDouble(),
      route: rawRoute is List ? rawRoute.map(_ll).whereType<LatLng>().toList() : const [],
      gpsWeak: d['gpsWeak'] == true,
      technicianName: (d['technicianName'] ?? '').toString(),
      startedAt: _t(d['startedAt']),
    );
  }
}
