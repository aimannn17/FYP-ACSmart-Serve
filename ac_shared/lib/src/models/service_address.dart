import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/formatters.dart';

// =====================================================
// SERVICE ADDRESS
// Where the AC is. Saved in two places, always together:
//
//   users/{uid}            address        (text, one line - as before)
//                          addressDetails (map, NEW)
//   serviceRequests/{id}   location       (text, one line - as before)
//                          locationDetails (map, NEW)
//
// The one-line text is still written so every older screen keeps
// working. The map keeps the separate parts, plus the map pin if the
// customer used GPS or the map:
//   { unit, street, area, postcode, city, state, pin: GeoPoint }
// =====================================================

/// The 13 states and 3 federal territories, as saved in Firestore.
/// (Names of places are not translated.)
const List<String> malaysianStates = [
  'Johor',
  'Kedah',
  'Kelantan',
  'Melaka',
  'Negeri Sembilan',
  'Pahang',
  'Perak',
  'Perlis',
  'Pulau Pinang',
  'Sabah',
  'Sarawak',
  'Selangor',
  'Terengganu',
  'W.P. Kuala Lumpur',
  'W.P. Labuan',
  'W.P. Putrajaya',
];

/// Turns a state name from GPS / the map ("Penang", "Wilayah
/// Persekutuan Kuala Lumpur", "malacca"...) into one of
/// [malaysianStates]. Returns '' when it is not a Malaysian state.
String matchMalaysianState(String raw) {
  final s = raw.toLowerCase().replaceAll(RegExp(r'[^a-z ]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (s.isEmpty) return '';
  const aliases = {
    'penang': 'Pulau Pinang',
    'pinang': 'Pulau Pinang',
    'malacca': 'Melaka',
    'negri sembilan': 'Negeri Sembilan',
    'kuala lumpur': 'W.P. Kuala Lumpur',
    'labuan': 'W.P. Labuan',
    'putrajaya': 'W.P. Putrajaya',
  };
  for (final state in malaysianStates) {
    final plain = state.toLowerCase().replaceAll('w.p. ', '');
    if (s == plain || s.endsWith(' $plain') || s.startsWith('$plain ')) return state;
  }
  for (final e in aliases.entries) {
    if (s.contains(e.key)) return e.value;
  }
  return '';
}

class ServiceAddress {
  const ServiceAddress({
    this.unit = '',
    this.street = '',
    this.area = '',
    this.postcode = '',
    this.city = '',
    this.state = '',
    this.latitude,
    this.longitude,
  });

  /// House / unit / building number, e.g. "No. 12" or "B-3-5, Residensi Harmoni".
  final String unit;
  final String street;

  /// Taman / area / neighbourhood (optional).
  final String area;
  final String postcode;
  final String city;
  final String state;

  /// Map pin (only when the customer used GPS or the map).
  final double? latitude;
  final double? longitude;

  static const empty = ServiceAddress();

  // Field keys (also used for error messages).
  static const kUnit = 'unit', kStreet = 'street', kArea = 'area', kPostcode = 'postcode', kCity = 'city', kState = 'state';

  static const int maxFieldLength = 100;

  /// Reads the map saved in Firestore. Anything missing becomes ''.
  factory ServiceAddress.fromMap(Object? raw) {
    if (raw is! Map) return empty;
    final pin = raw['pin'];
    double? lat, lng;
    if (pin is GeoPoint) {
      lat = pin.latitude;
      lng = pin.longitude;
    }
    return ServiceAddress(
      unit: asText(raw[kUnit]),
      street: asText(raw[kStreet]),
      area: asText(raw[kArea]),
      postcode: asText(raw[kPostcode]),
      city: asText(raw[kCity]),
      state: asText(raw[kState]),
      latitude: lat,
      longitude: lng,
    );
  }

  /// The customer's saved address from users/{uid}.
  /// Older profiles only have the one-line [address] text: that text is
  /// put in [street] so it is not lost, and the customer can tidy it up.
  factory ServiceAddress.fromUser(Map<String, dynamic> user) {
    final details = ServiceAddress.fromMap(user['addressDetails']);
    if (!details.isEmpty) return details;
    return ServiceAddress(street: asText(user['address']));
  }

  /// The address saved on a service request (locationDetails), or the
  /// old one-line text for requests made before this update.
  factory ServiceAddress.fromRequest(Map<String, dynamic> request) {
    final details = ServiceAddress.fromMap(request['locationDetails']);
    if (!details.isEmpty) return details;
    return ServiceAddress(street: asText(request['location']));
  }

  Map<String, dynamic> toMap() => {
        kUnit: unit.trim(),
        kStreet: street.trim(),
        kArea: area.trim(),
        kPostcode: postcode.trim(),
        kCity: city.trim(),
        kState: state.trim(),
        if (hasPin) 'pin': GeoPoint(latitude!, longitude!),
      };

  bool get hasPin => latitude != null && longitude != null;

  bool get isEmpty => [unit, street, area, postcode, city, state].every((s) => s.trim().isEmpty) && !hasPin;

  /// True when only the street holds text (an old one-line address).
  bool get isOldOneLine =>
      street.trim().isNotEmpty && [unit, area, postcode, city, state].every((s) => s.trim().isEmpty);

  /// "No. 12, Jalan Mawar 3, Taman Bunga Raya, 43000 Kajang, Selangor"
  String get formatted {
    final town = [postcode.trim(), city.trim()].where((s) => s.isNotEmpty).join(' ');
    return [unit, street, area, town, state].map((s) => s.trim()).where((s) => s.isNotEmpty).join(', ');
  }

  /// Problems with the address, as {field key: English message}.
  /// Empty map = the address is complete. Show messages with tr().
  Map<String, String> problems() {
    final out = <String, String>{};
    if (unit.trim().isEmpty) out[kUnit] = 'Enter the house, unit or building number.';
    if (street.trim().isEmpty) out[kStreet] = 'Enter the street name.';
    final pc = postcode.trim();
    if (pc.isEmpty) {
      out[kPostcode] = 'Enter the postcode.';
    } else if (!RegExp(r'^\d{5}$').hasMatch(pc)) {
      out[kPostcode] = 'A Malaysian postcode has 5 numbers.';
    }
    if (city.trim().isEmpty) out[kCity] = 'Enter the city or town.';
    if (state.trim().isEmpty) {
      out[kState] = 'Choose the state.';
    } else if (!malaysianStates.contains(state.trim())) {
      out[kState] = 'Choose a state from the list.';
    }
    for (final e in {kUnit: unit, kStreet: street, kArea: area, kCity: city}.entries) {
      if (e.value.trim().length > maxFieldLength) out[e.key] = 'This is too long (max 100 characters).';
    }
    return out;
  }

  bool get isComplete => problems().isEmpty;

  /// Opens Google Maps (app or website) at the pin, or searches the
  /// address text when there is no pin.
  Uri get mapsUri {
    final query = hasPin ? '${latitude!.toStringAsFixed(6)},${longitude!.toStringAsFixed(6)}' : formatted;
    return Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': query});
  }

  ServiceAddress copyWith({
    String? unit,
    String? street,
    String? area,
    String? postcode,
    String? city,
    String? state,
    double? latitude,
    double? longitude,
    bool clearPin = false,
  }) =>
      ServiceAddress(
        unit: unit ?? this.unit,
        street: street ?? this.street,
        area: area ?? this.area,
        postcode: postcode ?? this.postcode,
        city: city ?? this.city,
        state: state ?? this.state,
        latitude: clearPin ? null : (latitude ?? this.latitude),
        longitude: clearPin ? null : (longitude ?? this.longitude),
      );

  @override
  bool operator ==(Object other) =>
      other is ServiceAddress &&
      other.unit == unit &&
      other.street == street &&
      other.area == area &&
      other.postcode == postcode &&
      other.city == city &&
      other.state == state &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(unit, street, area, postcode, city, state, latitude, longitude);

  @override
  String toString() => formatted;
}
