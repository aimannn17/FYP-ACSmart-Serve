import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'package:ac_smartserve/features/tracking/tracking_config.dart';

// =====================================================
// ROUTE SERVICE (section C: ETA calculation)
//   route()        real road route + travel time
//                  (Google Directions if you set a key, else free OSRM)
//   placeName()    GPS point -> "Taman Melawati, Kuala Lumpur"
//   geocode()      address text -> GPS point (old bookings without a pin)
//   progress()     how far along the planned road the technician is,
//                  and how far off it (used to detect a detour)
// =====================================================

class RouteResult {
  RouteResult({
    required this.durationSeconds,
    required this.distanceMeters,
    required this.points,
    this.startAddress = '',
    required this.source,
  });

  final int durationSeconds;
  final double distanceMeters;
  final List<LatLng> points;
  final String startAddress;

  /// 'google' or 'osrm'.
  final String source;
}

class RouteProgress {
  RouteProgress(this.offRouteMeters, this.remainingMeters);

  /// Distance from the technician to the nearest point of the planned road.
  final double offRouteMeters;

  /// Road distance still to drive, from that nearest point.
  final double remainingMeters;
}

class RouteService {
  RouteService._();

  static const _timeout = Duration(seconds: 12);
  static const Distance _distance = Distance();

  static double meters(LatLng a, LatLng b) => _distance.as(LengthUnit.Meter, a, b);

  // -----------------------------------------------------
  // ROUTE + ETA
  // -----------------------------------------------------

  /// Null when there is no internet or no road route was found.
  static Future<RouteResult?> route(LatLng from, LatLng to) async {
    try {
      if (TrackingConfig.useGoogle) {
        final g = await _google(from, to);
        if (g != null) return g;
      }
      return await _osrm(from, to);
    } catch (_) {
      return null;
    }
  }

  static Future<RouteResult?> _google(LatLng from, LatLng to) async {
    final uri = Uri.https('maps.googleapis.com', '/maps/api/directions/json', {
      'origin': '${from.latitude},${from.longitude}',
      'destination': '${to.latitude},${to.longitude}',
      'mode': 'driving',
      'departure_time': 'now', // gives duration_in_traffic
      'region': 'my',
      'key': TrackingConfig.googleDirectionsApiKey,
    });
    final res = await http.get(uri).timeout(_timeout);
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['status'] != 'OK') return null;
    final route = (body['routes'] as List).first as Map<String, dynamic>;
    final leg = (route['legs'] as List).first as Map<String, dynamic>;
    final traffic = leg['duration_in_traffic'] as Map<String, dynamic>?;
    final duration = (traffic ?? leg['duration'] as Map<String, dynamic>)['value'] as num;
    final distance = (leg['distance'] as Map<String, dynamic>)['value'] as num;
    final encoded = (route['overview_polyline'] as Map<String, dynamic>)['points'] as String;
    return RouteResult(
      durationSeconds: duration.round(),
      distanceMeters: distance.toDouble(),
      points: simplify(decodePolyline(encoded)),
      startAddress: (leg['start_address'] ?? '').toString(),
      source: 'google',
    );
  }

  static Future<RouteResult?> _osrm(LatLng from, LatLng to) async {
    final uri = Uri.parse(
      '${TrackingConfig.osrmBaseUrl}/route/v1/driving/'
      '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
      '?overview=simplified&geometries=geojson',
    );
    final res = await http.get(uri, headers: {'User-Agent': TrackingConfig.userAgent}).timeout(_timeout);
    if (res.statusCode != 200) return null;
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    if (body['code'] != 'Ok') return null;
    final route = (body['routes'] as List).first as Map<String, dynamic>;
    final coords = ((route['geometry'] as Map<String, dynamic>)['coordinates'] as List)
        .map((c) => LatLng(((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()))
        .toList();
    return RouteResult(
      durationSeconds: (route['duration'] as num).round(),
      distanceMeters: (route['distance'] as num).toDouble(),
      points: simplify(coords),
      source: 'osrm',
    );
  }

  // -----------------------------------------------------
  // ADDRESSES
  // -----------------------------------------------------

  /// A short place name for a GPS point, e.g. "Seksyen 7, Shah Alam".
  /// Empty when it cannot be found.
  static Future<String> placeName(LatLng p) async {
    try {
      final uri = Uri.parse(
        '${TrackingConfig.nominatimBaseUrl}/reverse?format=jsonv2&zoom=16&addressdetails=1'
        '&lat=${p.latitude}&lon=${p.longitude}',
      );
      final res = await http.get(uri, headers: {'User-Agent': TrackingConfig.userAgent}).timeout(_timeout);
      if (res.statusCode != 200) return '';
      final a = (jsonDecode(res.body) as Map<String, dynamic>)['address'] as Map<String, dynamic>? ?? {};
      String pick(List<String> keys) {
        for (final k in keys) {
          final v = (a[k] ?? '').toString().trim();
          if (v.isNotEmpty) return v;
        }
        return '';
      }

      final local = pick(['suburb', 'neighbourhood', 'quarter', 'residential', 'village', 'road']);
      final town = pick(['city', 'town', 'municipality', 'county', 'state_district', 'state']);
      return [local, town].where((e) => e.isNotEmpty).toSet().join(', ');
    } catch (_) {
      return '';
    }
  }

  /// GPS point of an address (for old bookings that have no map pin).
  static Future<LatLng?> geocode(String address) async {
    if (address.trim().isEmpty) return null;
    try {
      final uri = Uri.parse(
        '${TrackingConfig.nominatimBaseUrl}/search?format=jsonv2&limit=1&countrycodes=my'
        '&q=${Uri.encodeQueryComponent(address)}',
      );
      final res = await http.get(uri, headers: {'User-Agent': TrackingConfig.userAgent}).timeout(_timeout);
      if (res.statusCode != 200) return null;
      final list = jsonDecode(res.body) as List;
      if (list.isEmpty) return null;
      final first = list.first as Map<String, dynamic>;
      return LatLng(double.parse(first['lat'].toString()), double.parse(first['lon'].toString()));
    } catch (_) {
      return null;
    }
  }

  // -----------------------------------------------------
  // PROGRESS ALONG THE ROUTE
  // -----------------------------------------------------

  /// Where [p] is compared with the planned road [route].
  static RouteProgress? progress(LatLng p, List<LatLng> route) {
    if (route.length < 2) return null;
    var bestOff = double.infinity;
    var bestIndex = 0;
    LatLng bestPoint = route.first;
    for (var i = 0; i < route.length - 1; i++) {
      final q = _project(p, route[i], route[i + 1]);
      final d = meters(p, q);
      if (d < bestOff) {
        bestOff = d;
        bestIndex = i;
        bestPoint = q;
      }
    }
    var remaining = meters(bestPoint, route[bestIndex + 1]);
    for (var i = bestIndex + 1; i < route.length - 1; i++) {
      remaining += meters(route[i], route[i + 1]);
    }
    return RouteProgress(bestOff, remaining);
  }

  /// Nearest point to [p] on the segment a-b (flat-earth maths, fine for a city).
  static LatLng _project(LatLng p, LatLng a, LatLng b) {
    final k = math.cos(a.latitude * math.pi / 180);
    final ax = a.longitude * k, ay = a.latitude;
    final bx = b.longitude * k, by = b.latitude;
    final px = p.longitude * k, py = p.latitude;
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    if (len2 == 0) return a;
    final t = (((px - ax) * dx + (py - ay) * dy) / len2).clamp(0.0, 1.0);
    return LatLng(ay + t * dy, (ax + t * dx) / k);
  }

  /// Keeps at most [maxPoints] points so the Firestore document stays small.
  static List<LatLng> simplify(List<LatLng> pts, {int maxPoints = 150}) {
    if (pts.length <= maxPoints) return pts;
    final step = (pts.length - 1) / (maxPoints - 1);
    return [for (var i = 0; i < maxPoints; i++) pts[(i * step).round().clamp(0, pts.length - 1)]];
  }

  /// Google's encoded polyline format -> points.
  static List<LatLng> decodePolyline(String encoded) {
    final points = <LatLng>[];
    var index = 0, lat = 0, lng = 0;
    while (index < encoded.length) {
      for (var n = 0; n < 2; n++) {
        var shift = 0, result = 0, b = 0;
        do {
          b = encoded.codeUnitAt(index++) - 63;
          result |= (b & 0x1f) << shift;
          shift += 5;
        } while (b >= 0x20 && index < encoded.length);
        final delta = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
        if (n == 0) {
          lat += delta;
        } else {
          lng += delta;
        }
      }
      points.add(LatLng(lat / 1e5, lng / 1e5));
    }
    return points;
  }
}
