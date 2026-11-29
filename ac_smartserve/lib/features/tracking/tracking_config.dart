// =====================================================
// LIVE TRACKING SETTINGS
// All numbers for technician live tracking are here, so you can tune
// them without reading the rest of the code.
// =====================================================

class TrackingConfig {
  TrackingConfig._();

  // -----------------------------------------------------
  // ROUTING (ETA)
  // -----------------------------------------------------

  /// Google Directions API key. Leave it empty to use the free OSRM
  /// router (OpenStreetMap roads, no key, no traffic).
  ///
  /// To use Google (real traffic):
  ///   1. Google Cloud console -> APIs & Services -> enable "Directions API".
  ///   2. Credentials -> Create API key. Restrict it to the Directions API.
  ///   3. Paste it between the quotes below.
  /// Google needs a billing account on Google Cloud (it has a monthly
  /// free credit). This is separate from the Firebase Spark/Blaze plan.
  static const String googleDirectionsApiKey = 'PASTE_YOUR_GOOGLE_DIRECTIONS_API_KEY_HERE';

  static bool get useGoogle =>
      googleDirectionsApiKey.isNotEmpty && !googleDirectionsApiKey.startsWith('PASTE_');

  /// Free router used when there is no Google key.
  static const String osrmBaseUrl = 'https://router.project-osrm.org';

  /// OpenStreetMap address lookup (turns a GPS point into "Taman X, Shah Alam").
  static const String nominatimBaseUrl = 'https://nominatim.openstreetmap.org';

  /// OpenStreetMap asks every app to name itself. Change it if you change
  /// the Android package name.
  static const String userAgent = 'ac_smartserve/1.0 (com.example.ac_smartserve)';

  // -----------------------------------------------------
  // A2. HOW OFTEN THE TECHNICIAN'S PHONE SENDS ITS POSITION
  // -----------------------------------------------------

  /// The phone only reports a new position after moving this far.
  /// Standing still = no new positions = updates pause by themselves.
  static const int distanceFilterMeters = 25;

  /// Faster than this (about 11 km/h) counts as "moving".
  static const double movingSpeedMps = 3.0;

  /// While moving: send at most once every 20 s (spec: 15-30 s).
  static const Duration movingInterval = Duration(seconds: 20);

  /// While moving slowly: send at most once every 3 min (spec: 2-5 min).
  static const Duration slowInterval = Duration(minutes: 3);

  /// A position less accurate than this is ignored. The last good one is kept.
  static const double maxAccuracyMeters = 50;

  /// After this long with only bad positions, the customer sees "weak GPS".
  static const Duration weakGpsAfter = Duration(minutes: 2);

  // -----------------------------------------------------
  // ETA AND ROUTE
  // -----------------------------------------------------

  /// Further than this from the planned road = off route.
  static const double offRouteMeters = 150;

  /// Ask the router again only after this many off-route positions in a row
  /// (one bad GPS point does not count).
  static const int offRouteHitsBeforeReroute = 2;

  /// Never ask the router more often than this.
  static const Duration minRerouteGap = Duration(seconds: 60);

  /// Ask the router again after this long anyway (traffic changes).
  static const Duration refreshRouteEvery = Duration(minutes: 5);

  // -----------------------------------------------------
  // B2. NOTIFICATIONS (each fires once per job)
  // -----------------------------------------------------

  /// "Technician is nearby" when closer than this by road...
  static const double nearbyMeters = 1000;

  /// ...or when the ETA is this short.
  static const Duration nearbyEta = Duration(minutes: 5);

  /// A new ETA notification only when the ETA moved by at least this much.
  static const Duration significantEtaChange = Duration(minutes: 10);

  /// At most this many "ETA changed" notifications per job.
  static const int maxEtaUpdates = 3;

  // -----------------------------------------------------
  // A1. WORK HOURS (automatic start only)
  // -----------------------------------------------------

  /// Tracking never starts by itself outside these hours. The technician
  /// can still tap "I'm on the way" for an active job at any time.
  static const int workStartHour = 8; // 8:00 AM
  static const int workEndHour = 20; // 8:00 PM

  static bool isWorkHours(DateTime t) => t.hour >= workStartHour && t.hour < workEndHour;

  // -----------------------------------------------------
  // CUSTOMER SCREEN
  // -----------------------------------------------------

  /// No new position for this long -> "stopped or no signal" note.
  static const Duration staleAfter = Duration(minutes: 4);

  /// Version of the technician location agreement. Raise it when you change
  /// the text in technician_tracking_card.dart, so technicians accept again.
  static const int consentVersion = 1;
}
