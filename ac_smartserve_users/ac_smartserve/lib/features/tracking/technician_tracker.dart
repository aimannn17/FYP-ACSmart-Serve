import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'package:ac_smartserve/features/tracking/route_service.dart';
import 'package:ac_smartserve/features/tracking/tracking_config.dart';
import 'package:ac_smartserve/features/tracking/job_tracking_types.dart';
import 'package:ac_smartserve/features/tracking/tracking_store.dart';

// =====================================================
// TECHNICIAN TRACKER (section A)
// Runs on the technician's phone for ONE job at a time.
//
//   A1 Only for an active job, started by the technician (or on accept
//      during work hours). Never 24/7.
//   A2 Periodic updates: every 20 s while moving, every 3 min while
//      moving slowly, nothing while standing still. Positions worse
//      than 50 m are skipped and the last good one is kept.
//   A3 Starts with "I'm on the way". Stops by itself when the job becomes
//      In Progress (arrived), Completed, On Hold or Cancelled.
//   A4 No permission / GPS off / permission taken away mid-job ->
//      "I'm on my way" without the map.
// =====================================================

/// What the location permission allows.
enum LocationAccess { always, whileInUse, denied, deniedForever, serviceOff, unsupported }

enum TrackerState { idle, starting, live, manual, arrived }

class TechnicianTracker extends ChangeNotifier {
  TechnicianTracker._();
  static final TechnicianTracker instance = TechnicianTracker._();

  TrackerState state = TrackerState.idle;
  TrackedJob? job;
  String technicianName = '';

  /// Short text for the technician (why tracking switched to manual etc.).
  String? notice;

  /// Last good position (accuracy within 50 m).
  Position? lastGood;
  DateTime? lastSentAt;
  int? etaSeconds;
  double? distanceMeters;

  StreamSubscription<Position>? _positionSub;
  StreamSubscription<ServiceStatus>? _serviceSub;
  StreamSubscription<TrackedJob?>? _jobSub;

  LatLng? _destination;
  List<LatLng> _route = const [];
  int _routeSeconds = 0;
  double _routeMeters = 0;
  DateTime? _routeAt;
  DateTime? _lastRerouteAt;
  int _offRouteHits = 0;
  DateTime? _badSince;
  bool _weakSent = false;
  int? _notifiedEta;
  bool _nearbySent = false;
  bool _busy = false;

  String? get activeRequestId => job?.requestId;
  bool isTracking(String requestId) => activeRequestId == requestId && state != TrackerState.idle;

  void _set(TrackerState s, {String? message}) {
    state = s;
    notice = message;
    notifyListeners();
  }

  // -----------------------------------------------------
  // A4. PERMISSION
  // -----------------------------------------------------

  static bool get _supported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  /// Checks (and if needed asks for) the location permission.
  static Future<LocationAccess> checkAccess({bool ask = true}) async {
    if (!_supported) return LocationAccess.unsupported;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.serviceOff;
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied && ask) p = await Geolocator.requestPermission();
      switch (p) {
        case LocationPermission.always:
          return LocationAccess.always;
        case LocationPermission.whileInUse:
          return LocationAccess.whileInUse;
        case LocationPermission.deniedForever:
          return LocationAccess.deniedForever;
        default:
          return LocationAccess.denied;
      }
    } catch (_) {
      return LocationAccess.denied;
    }
  }

  static bool canTrack(LocationAccess a) => a == LocationAccess.always || a == LocationAccess.whileInUse;

  // -----------------------------------------------------
  // A3. START
  // -----------------------------------------------------

  /// "I'm on the way" with live GPS.
  /// Returns the permission result. When it is not usable, nothing was
  /// started and the screen offers the manual "I'm on my way" instead.
  Future<LocationAccess> startLive({required String requestId, required String technicianName}) async {
    if (_busy) return LocationAccess.denied;
    _busy = true;
    try {
      final access = await checkAccess();
      if (!canTrack(access)) return access;

      final j = await _prepare(requestId, technicianName);
      _set(TrackerState.starting);

      // First position: a fresh one, else the last known one.
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
      final here = pos == null ? null : LatLng(pos.latitude, pos.longitude);
      if (pos != null && pos.accuracy <= TrackingConfig.maxAccuracyMeters) lastGood = pos;

      _destination = j.destination ?? await RouteService.geocode(j.addressText);

      RouteResult? r;
      if (here != null && _destination != null) r = await RouteService.route(here, _destination!);
      var origin = r?.startAddress ?? '';
      if (origin.isEmpty && here != null) origin = await RouteService.placeName(here);

      await TrackingStore.startTrip(
        job: j,
        mode: TrackingMode.live,
        technicianName: technicianName,
        position: here,
        accuracy: pos?.accuracy,
        destination: _destination,
        originText: origin,
      );

      if (r != null) {
        _useRoute(r);
        etaSeconds = r.durationSeconds;
        distanceMeters = r.distanceMeters;
        await TrackingStore.sendUpdate(
          j.requestId,
          etaSeconds: r.durationSeconds,
          distanceMeters: r.distanceMeters,
          route: r.points,
          routeSource: r.source,
        );
      }
      lastSentAt = DateTime.now();

      // B2. "On the way" + first ETA, once per job.
      await _notifyOnTheWay(j, origin);
      if (etaSeconds != null) {
        _notifiedEta = etaSeconds;
        await _safeNotify(j, 'eta', 'Estimated arrival', 'Your technician should arrive in ${formatEta(etaSeconds!)}.',
            eta: etaSeconds);
      }
      await _checkNearby(j);

      _listenPositions();
      _set(TrackerState.live,
          message: access == LocationAccess.whileInUse && defaultTargetPlatform == TargetPlatform.iOS
              ? 'Keep AC Smart open on the way. Location is set to "While using the app".'
              : null);
      return access;
    } catch (e) {
      await _cancelStreams();
      _set(TrackerState.idle, message: 'Could not start tracking: $e');
      rethrow;
    } finally {
      _busy = false;
    }
  }

  /// A4 fallback: "I'm on my way" without GPS. The customer gets the
  /// "On the way" notification and a card without the map.
  Future<void> startManual({required String requestId, required String technicianName}) async {
    if (_busy) return;
    _busy = true;
    try {
      final j = await _prepare(requestId, technicianName);
      _nearbySent = true; // no distance without GPS
      await TrackingStore.startTrip(job: j, mode: TrackingMode.manual, technicianName: technicianName);
      await _notifyOnTheWay(j, '');
      _set(TrackerState.manual);
    } finally {
      _busy = false;
    }
  }

  /// A3. Optional automatic start when a job is accepted.
  /// Only during work hours (A1). Silently does nothing otherwise, or when
  /// there is no location permission (no pop-up during accept).
  Future<void> startOnAccept({required String requestId, required String technicianName}) async {
    if (!TrackingConfig.isWorkHours(DateTime.now())) return;
    if (!canTrack(await checkAccess(ask: false))) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || !await TrackingStore.hasConsent(uid)) return;
    if (activeRequestId != null && activeRequestId != requestId) return; // already on another job
    try {
      await startLive(requestId: requestId, technicianName: technicianName);
    } catch (_) {}
  }

  Future<TrackedJob> _prepare(String requestId, String name) async {
    // One job at a time (D. multiple queued jobs): starting a new trip ends the old one.
    if (activeRequestId != null && activeRequestId != requestId) await stop(deleteData: true);
    await _cancelStreams();
    _resetTrip();

    final j = await TrackingStore.loadJob(requestId);
    if (j == null) throw StateError('This job no longer exists.');
    if (JobStatus.isFinished(j.status)) throw StateError('This job is already closed.');
    job = j;
    technicianName = name.trim().isEmpty ? (j.technicianName.isEmpty ? 'Your technician' : j.technicianName) : name.trim();
    _watchJob(requestId);
    return j;
  }

  void _resetTrip() {
    lastGood = null;
    lastSentAt = null;
    etaSeconds = null;
    distanceMeters = null;
    _destination = null;
    _route = const [];
    _routeSeconds = 0;
    _routeMeters = 0;
    _routeAt = null;
    _lastRerouteAt = null;
    _offRouteHits = 0;
    _badSince = null;
    _weakSent = false;
    _notifiedEta = null;
    _nearbySent = false;
  }

  // -----------------------------------------------------
  // A2. POSITION UPDATES
  // -----------------------------------------------------

  LocationSettings _settings() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: TrackingConfig.distanceFilterMeters,
        intervalDuration: const Duration(seconds: 10),
        // Keeps tracking when the screen is off or another app (e.g. Waze)
        // is open, with a notification the technician can see. Works with
        // the "While using the app" permission.
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'AC Smart: sharing your location',
          notificationText: 'Your customer can see you on the map until you arrive.',
          setOngoing: true,
          enableWakeLock: false,
        ),
      );
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: TrackingConfig.distanceFilterMeters,
        pauseLocationUpdatesAutomatically: true,
        showBackgroundLocationIndicator: true,
        // Set to true only after adding UIBackgroundModes "location" to
        // ios/Runner/Info.plist (see the guide), or the app crashes.
        allowBackgroundLocationUpdates: false,
      );
    }
    return const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: TrackingConfig.distanceFilterMeters);
  }

  void _listenPositions() {
    _positionSub?.cancel();
    _positionSub = Geolocator.getPositionStream(locationSettings: _settings()).listen(
      _onPosition,
      // A4. Permission taken away or GPS turned off mid-job.
      onError: (Object e) => _fallBackToManual(
        e is LocationServiceDisabledException
            ? 'Location was turned off.'
            : 'Location permission was removed.',
      ),
    );
    if (!kIsWeb) {
      _serviceSub?.cancel();
      _serviceSub = Geolocator.getServiceStatusStream().listen((s) {
        if (s == ServiceStatus.disabled) _fallBackToManual('Location was turned off.');
      }, onError: (_) {});
    }
  }

  Future<void> _onPosition(Position p) async {
    final j = job;
    if (j == null || state != TrackerState.live) return;
    final now = DateTime.now();

    // Poor accuracy: keep the last good position and wait for the next one.
    if (p.accuracy > TrackingConfig.maxAccuracyMeters) {
      _badSince ??= now;
      if (!_weakSent && now.difference(_badSince!) >= TrackingConfig.weakGpsAfter) {
        _weakSent = true;
        _ignore(TrackingStore.patch(j.requestId, {'gpsWeak': true}));
      }
      return;
    }
    _badSince = null;
    _weakSent = false;

    // Speed from the phone, or worked out from the last good position.
    var speed = p.speed;
    final prev = lastGood;
    if (speed < 0 && prev != null) {
      final secs = p.timestamp.difference(prev.timestamp).inMilliseconds / 1000;
      if (secs > 0) speed = Geolocator.distanceBetween(prev.latitude, prev.longitude, p.latitude, p.longitude) / secs;
    }
    lastGood = p;

    final interval = speed >= TrackingConfig.movingSpeedMps ? TrackingConfig.movingInterval : TrackingConfig.slowInterval;
    if (lastSentAt != null && now.difference(lastSentAt!) < interval) return;
    lastSentAt = now;

    final here = LatLng(p.latitude, p.longitude);

    // Arrived? (within 100 m of the customer's pin)
    if (_destination != null && RouteService.meters(here, _destination!) <= 100) {
      await arrived();
      return;
    }

    final eta = await _eta(here);
    try {
      await TrackingStore.sendUpdate(
        j.requestId,
        position: here,
        accuracy: p.accuracy,
        speed: speed < 0 ? null : speed,
        etaSeconds: eta?.seconds,
        distanceMeters: eta?.meters,
        route: eta?.newRoute,
        routeSource: eta?.source,
      );
    } catch (_) {
      // No internet: Firestore keeps the write and sends it when online.
    }
    if (eta != null) {
      etaSeconds = eta.seconds;
      distanceMeters = eta.meters;
      await _afterEta(j);
    }
    notifyListeners();
  }

  // -----------------------------------------------------
  // B3 / C. ETA
  // -----------------------------------------------------

  void _useRoute(RouteResult r) {
    _route = r.points;
    _routeSeconds = r.durationSeconds;
    _routeMeters = r.distanceMeters;
    _routeAt = DateTime.now();
    _lastRerouteAt = _routeAt;
    _offRouteHits = 0;
  }

  /// New ETA for [here]. Asks the router again only on a detour, when the
  /// route is old, or when there is no route yet. Otherwise it scales the
  /// planned travel time by the road distance that is left.
  Future<_Eta?> _eta(LatLng here) async {
    final dest = _destination;
    if (dest == null) return null;
    final now = DateTime.now();

    final progress = RouteService.progress(here, _route);
    if (progress != null && progress.offRouteMeters > TrackingConfig.offRouteMeters) {
      _offRouteHits++;
    } else {
      _offRouteHits = 0;
    }

    final gapOk = _lastRerouteAt == null || now.difference(_lastRerouteAt!) >= TrackingConfig.minRerouteGap;
    final needNew = progress == null ||
        _offRouteHits >= TrackingConfig.offRouteHitsBeforeReroute ||
        (_routeAt != null && now.difference(_routeAt!) >= TrackingConfig.refreshRouteEvery);

    if (needNew && gapOk) {
      _lastRerouteAt = now;
      final r = await RouteService.route(here, dest);
      if (r != null) {
        _useRoute(r);
        return _Eta(r.durationSeconds, r.distanceMeters, r.points, r.source);
      }
    }
    if (progress == null || _routeMeters <= 0) return null;
    final secs = (_routeSeconds * (progress.remainingMeters / _routeMeters)).round();
    return _Eta(secs, progress.remainingMeters, null, null);
  }

  Future<void> _afterEta(TrackedJob j) async {
    await _checkNearby(j);
    // ETA notification again only when it changed a lot.
    final eta = etaSeconds;
    if (eta == null || _nearbySent) return;
    final last = _notifiedEta;
    if (last == null) {
      _notifiedEta = eta;
      await _safeNotify(j, 'eta', 'Estimated arrival', 'Your technician should arrive in ${formatEta(eta)}.', eta: eta);
      return;
    }
    if ((eta - last).abs() >= TrackingConfig.significantEtaChange.inSeconds) {
      _notifiedEta = eta;
      final later = eta > last;
      await _safeNotify(
        j,
        'eta_update',
        later ? 'Technician delayed' : 'Technician arriving sooner',
        'New arrival time: about ${formatEta(eta)}.',
        eta: eta,
      );
    }
  }

  Future<void> _checkNearby(TrackedJob j) async {
    if (_nearbySent) return;
    final d = distanceMeters;
    final e = etaSeconds;
    final near = (d != null && d <= TrackingConfig.nearbyMeters) ||
        (e != null && e <= TrackingConfig.nearbyEta.inSeconds);
    if (!near) return;
    _nearbySent = true;
    await _safeNotify(j, 'nearby', 'Technician is nearby', '$technicianName is nearby and will arrive soon.');
  }

  Future<void> _notifyOnTheWay(TrackedJob j, String origin) {
    final to = j.addressText.isEmpty ? 'your location' : j.addressText;
    final msg = origin.isEmpty
        ? '$technicianName is on the way to $to.'
        : '$technicianName is on the way from $origin to $to.';
    return _safeNotify(j, 'on_the_way', 'Technician is on the way', msg);
  }

  Future<void> _safeNotify(TrackedJob j, String key, String title, String message, {int? eta}) async {
    try {
      await TrackingStore.notifyOnce(job: j, key: key, title: title, message: message, etaSeconds: eta);
    } catch (_) {
      // Offline: the customer still sees everything on the live card.
    }
  }

  // -----------------------------------------------------
  // A3. STOP
  // -----------------------------------------------------

  void _watchJob(String requestId) {
    _jobSub?.cancel();
    _jobSub = TrackingStore.watchJob(requestId).listen((j) async {
      if (j == null || JobStatus.isFinished(j.status)) {
        await stop(deleteData: true); // completed / cancelled -> delete location
      } else if (JobStatus.isInProgress(j.status) && state != TrackerState.arrived && state != TrackerState.idle) {
        await arrived(); // work started -> stop sending location
      }
    }, onError: (_) {});
  }

  Future<void> _fallBackToManual(String why) async {
    final j = job;
    if (j == null || state != TrackerState.live) return;
    await _positionSub?.cancel();
    _positionSub = null;
    await _serviceSub?.cancel();
    _serviceSub = null;
    _ignore(TrackingStore.switchToManual(j.requestId));
    _set(TrackerState.manual,
        message: '$why The customer now sees "On the way" without the map. Turn location back on and tap "Use live location".');
  }

  /// "Stop sharing location" while still on the way: the customer keeps
  /// seeing "On the way", without the map.
  Future<void> switchToManual() async {
    if (state != TrackerState.live) return;
    await _fallBackToManual('You stopped sharing your location.');
  }

  /// The technician arrived (button, 100 m from the pin, or work started).
  /// Location stops. The card stays until the job ends, then it is deleted.
  Future<void> arrived() async {
    final j = job;
    if (j == null) return;
    await _positionSub?.cancel();
    _positionSub = null;
    await _serviceSub?.cancel();
    _serviceSub = null;
    _ignore(TrackingStore.markArrived(j.requestId));
    _set(TrackerState.arrived);
  }

  /// Ends tracking. [deleteData] removes the location document (retention).
  Future<void> stop({bool deleteData = true}) async {
    final id = activeRequestId;
    await _cancelStreams();
    if (id != null && deleteData) await TrackingStore.delete(id);
    job = null;
    _resetTrip();
    _set(TrackerState.idle);
  }

  Future<void> _cancelStreams() async {
    await _positionSub?.cancel();
    await _serviceSub?.cancel();
    await _jobSub?.cancel();
    _positionSub = null;
    _serviceSub = null;
    _jobSub = null;
  }

  static void _ignore(Future<void> f) => f.catchError((_) {});
}

class _Eta {
  _Eta(this.seconds, this.meters, this.newRoute, this.source);
  final int seconds;
  final double meters;
  final List<LatLng>? newRoute;
  final String? source;
}

/// 25 min (around 6:40 PM)
String formatEta(int seconds, {DateTime? now}) {
  final mins = (seconds / 60).ceil().clamp(1, 24 * 60);
  final at = (now ?? DateTime.now()).add(Duration(seconds: seconds));
  final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final clock = '$h:${at.minute.toString().padLeft(2, '0')} ${at.hour < 12 ? 'AM' : 'PM'}';
  final span = mins < 60 ? '$mins min' : '${mins ~/ 60} h ${mins % 60} min';
  return '$span (around $clock)';
}
