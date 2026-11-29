import 'dart:async';
import 'dart:convert';

import 'package:ac_shared/ac_shared.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

// =====================================================
// LOCATION LOOKUP
//   * currentPosition()  the phone's GPS position (asks for permission)
//   * addressAt()        turns a map position into an address, using
//                        OpenStreetMap's free "Nominatim" service
//                        (no API key; at most one lookup per tap)
//
// The customer always checks and can edit the address afterwards: GPS
// is often a few metres off and house numbers are often missing.
// =====================================================

/// What went wrong when getting the location, and what the screen can
/// offer to fix it.
enum LocationFix { none, openLocationSettings, openAppSettings }

class LocationProblem implements Exception {
  LocationProblem(this.message, [this.fix = LocationFix.none]);

  /// Already translated, ready to show.
  final String message;
  final LocationFix fix;

  @override
  String toString() => message;
}

class LatLngPoint {
  const LatLngPoint(this.latitude, this.longitude);
  final double latitude;
  final double longitude;
}

class LocationLookup {
  LocationLookup._();

  /// Identifies this app to OpenStreetMap, as their usage policy asks.
  static const userAgent = 'ACSmartServe/1.0 (com.example.ac_smartserve)';

  /// The phone's current position. Asks for the location permission
  /// the first time. Throws [LocationProblem] with a clear message.
  static Future<LatLngPoint> currentPosition() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw LocationProblem(tr('Location (GPS) is turned off. Turn it on in your phone settings, or type your address.'),
            LocationFix.openLocationSettings);
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        throw LocationProblem(tr('Location permission was not given. You can still type your address or choose it on the map.'));
      }
      if (permission == LocationPermission.deniedForever) {
        throw LocationProblem(tr('Location permission is blocked for AC Smart. Allow it in the app settings, or type your address.'),
            LocationFix.openAppSettings);
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      return LatLngPoint(p.latitude, p.longitude);
    } on LocationProblem {
      rethrow;
    } on TimeoutException {
      throw LocationProblem(tr('Could not find your location in time. Go near a window or outside and try again, or choose it on the map.'));
    } on LocationServiceDisabledException {
      throw LocationProblem(tr('Location (GPS) is turned off. Turn it on in your phone settings, or type your address.'),
          LocationFix.openLocationSettings);
    } on PermissionDeniedException {
      throw LocationProblem(tr('Location permission was not given. You can still type your address or choose it on the map.'));
    } catch (_) {
      throw LocationProblem(tr('Could not get your location on this device. Please type your address or choose it on the map.'));
    }
  }

  static Future<void> openFix(LocationFix fix) async {
    try {
      if (fix == LocationFix.openLocationSettings) await Geolocator.openLocationSettings();
      if (fix == LocationFix.openAppSettings) await Geolocator.openAppSettings();
    } catch (_) {}
  }

  /// The address at a map position (the parts OpenStreetMap knows).
  /// The pin is always set. Throws [LocationProblem] when offline.
  static Future<ServiceAddress> addressAt(double latitude, double longitude, {http.Client? client}) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': latitude.toStringAsFixed(6),
      'lon': longitude.toStringAsFixed(6),
      'zoom': '18',
      'addressdetails': '1',
      'accept-language': 'en',
    });
    final http.Response res;
    try {
      final headers = {'User-Agent': userAgent};
      res = await (client != null ? client.get(uri, headers: headers) : http.get(uri, headers: headers))
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw LocationProblem(tr('Could not look up the address (no internet?). The map pin is saved; please type the address.'));
    }
    if (res.statusCode != 200) {
      throw LocationProblem(tr('The address lookup is busy right now. The map pin is saved; please type the address.'));
    }
    try {
      return addressFromNominatim(jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>, latitude, longitude);
    } catch (_) {
      throw LocationProblem(tr('Could not read the address for this spot. The map pin is saved; please type the address.'));
    }
  }
}

/// Turns OpenStreetMap's answer into our address parts. Only Malaysian
/// states are filled in; anything unknown stays empty for the customer.
ServiceAddress addressFromNominatim(Map<String, dynamic> json, double latitude, double longitude) {
  final a = (json['address'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) ?? const <String, String>{};
  String first(List<String> keys) {
    for (final k in keys) {
      final v = (a[k] ?? '').trim();
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  final postcode = first(['postcode']).replaceAll(' ', '');
  return ServiceAddress(
    unit: first(['house_number']),
    street: first(['road', 'pedestrian', 'footway', 'street']),
    area: first(['residential', 'neighbourhood', 'suburb', 'quarter', 'hamlet', 'village']),
    postcode: RegExp(r'^\d{5}$').hasMatch(postcode) ? postcode : '',
    city: first(['city', 'town', 'municipality', 'city_district', 'village', 'county', 'state_district']),
    state: (a['country_code'] ?? 'my').toLowerCase() == 'my' ? matchMalaysianState(first(['state'])) : '',
    latitude: latitude,
    longitude: longitude,
  );
}

/// Puts a looked-up address into the customer's form: parts the lookup
/// found replace the typed ones, parts it did not find are kept.
ServiceAddress mergeLookedUp(ServiceAddress typed, ServiceAddress found) => ServiceAddress(
      unit: found.unit.isNotEmpty ? found.unit : typed.unit,
      street: found.street.isNotEmpty ? found.street : typed.street,
      area: found.area.isNotEmpty ? found.area : typed.area,
      postcode: found.postcode.isNotEmpty ? found.postcode : typed.postcode,
      city: found.city.isNotEmpty ? found.city : typed.city,
      state: found.state.isNotEmpty ? found.state : typed.state,
      latitude: found.latitude ?? typed.latitude,
      longitude: found.longitude ?? typed.longitude,
    );
