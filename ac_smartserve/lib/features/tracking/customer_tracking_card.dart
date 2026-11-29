import 'dart:async';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:ac_smartserve/features/tracking/route_service.dart';
import 'package:ac_smartserve/features/tracking/technician_tracker.dart' show formatEta;
import 'package:ac_smartserve/features/tracking/tracking_config.dart';
import 'package:ac_smartserve/features/tracking/job_tracking_types.dart';
import 'package:ac_smartserve/features/tracking/tracking_store.dart';

// =====================================================
// CUSTOMER: LIVE TECHNICIAN MAP (section B)
// Put it on the customer's Request Details screen:
//   CustomerTrackingCard(requestId: requestId)
//
// Shows:
//   - a map with the technician, the customer's home and the road route
//   - arrival time (from the real road route) and distance
//   - "Nearby" / "Close" / "On the way" label
//   - "On the way" without the map when the technician has no GPS
//   - a note when the position is old (stopped or no signal)
// Only this job's customer can read the data (Firestore rules).
// =====================================================

class CustomerTrackingCard extends StatelessWidget {
  const CustomerTrackingCard({super.key, required this.requestId});

  final String requestId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<TrackedJob?>(
      stream: TrackingStore.watchJob(requestId),
      builder: (context, jobSnap) {
        final job = jobSnap.data;
        if (job == null) return const SizedBox.shrink();

        // C. Retention: the job ended but the technician's phone did not
        // delete the location (app closed). Delete it from here.
        if (JobStatus.isFinished(job.status)) {
          TrackingStore.delete(requestId);
          return const SizedBox.shrink();
        }

        return StreamBuilder<LiveTracking?>(
          stream: TrackingStore.watch(requestId),
          builder: (context, snap) {
            final live = snap.data;
            if (live == null) {
              if (!JobStatus.isAssigned(job.status)) return const SizedBox.shrink();
              return _Card(
                child: Row(children: [
                  const Icon(LucideIcons.clock),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      tr('You can follow your technician on a map here once they are on the way.'),
                      style: const TextStyle(fontSize: 13.5),
                    ),
                  ),
                ]),
              );
            }
            return _Card(child: _LiveView(live: live, job: job));
          },
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.primary;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: child,
    );
  }
}

class _LiveView extends StatefulWidget {
  const _LiveView({required this.live, required this.job});
  final LiveTracking live;
  final TrackedJob job;

  @override
  State<_LiveView> createState() => _LiveViewState();
}

class _LiveViewState extends State<_LiveView> {
  final _map = MapController();
  bool _userMovedMap = false;
  bool _mapReady = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Refresh "updated 2 min ago" every 30 s.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _LiveView old) {
    super.didUpdateWidget(old);
    if (!_userMovedMap && _mapReady) WidgetsBinding.instance.addPostFrameCallback((_) => _fit());
  }

  LatLng? get _home => widget.live.destination ?? widget.job.destination;

  void _fit() {
    if (!mounted || !_mapReady) return;
    final pts = <LatLng>[if (widget.live.position != null) widget.live.position!, if (_home != null) _home!];
    if (pts.isEmpty) return;
    try {
      if (pts.length == 1) {
        _map.move(pts.first, 15);
      } else {
        _map.fitCamera(CameraFit.bounds(bounds: LatLngBounds.fromPoints(pts), padding: const EdgeInsets.all(48)));
      }
    } catch (_) {}
  }

  /// Distance by road if known, else straight line.
  double? get _distance {
    final l = widget.live;
    if (l.distanceMeters != null) return l.distanceMeters;
    if (l.position != null && _home != null) return RouteService.meters(l.position!, _home!);
    return null;
  }

  ({String label, Color color}) _closeness() {
    final d = _distance;
    final eta = widget.live.etaSeconds;
    if ((d != null && d <= TrackingConfig.nearbyMeters) || (eta != null && eta <= TrackingConfig.nearbyEta.inSeconds)) {
      return (label: tr('Nearby'), color: const Color(0xFF2E7D32));
    }
    if (d != null && d <= 5000) return (label: tr('Close'), color: const Color(0xFF1565C0));
    return (label: tr('On the way'), color: const Color(0xFF6A1B9A));
  }

  String _ago(DateTime t) {
    final m = DateTime.now().difference(t).inMinutes;
    if (m < 1) return tr('just now');
    return '$m ${tr('min ago')}';
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.live;
    final name = l.technicianName.isEmpty ? tr('Your technician') : l.technicianName;

    // Arrived
    if (l.hasArrived) {
      return _header(context, LucideIcons.mapPinCheck, '$name ${tr('has arrived')}', const Color(0xFF2E7D32));
    }

    // A4 fallback: "I'm on my way" without GPS
    if (!l.isLive || l.position == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _header(context, LucideIcons.car, '$name ${tr('is on the way')}', const Color(0xFF6A1B9A)),
        const SizedBox(height: 6),
        Text(
          l.isLive ? tr('Getting the technician\'s location...') : tr('Live location is not available for this trip.'),
          style: const TextStyle(fontSize: 13),
        ),
        if (l.startedAt != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${tr('Left at')} ${TimeOfDay.fromDateTime(l.startedAt!).format(context)}',
                style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
          ),
      ]);
    }

    final close = _closeness();
    final d = _distance;
    final stale = l.updatedAt != null && DateTime.now().difference(l.updatedAt!) > TrackingConfig.staleAfter;
    final primary = Theme.of(context).colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(child: _header(context, LucideIcons.car, '$name ${tr('is on the way')}', primary)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: close.color, borderRadius: BorderRadius.circular(20)),
            child: Text(close.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
          ),
        ]),
        const SizedBox(height: 8),
        if (l.etaSeconds != null)
          Text('${tr('Arrives in')} ${formatEta(l.etaSeconds!)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        if (d != null)
          Text(
            '${(d / 1000).toStringAsFixed(d < 10000 ? 1 : 0)} km ${l.distanceMeters != null ? tr('away by road') : tr('away')}',
            style: const TextStyle(fontSize: 13),
          ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 260,
            child: Stack(children: [
              FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: l.position!,
                  initialZoom: 14,
                  onMapReady: () {
                    _mapReady = true;
                    _fit();
                  },
                  onPositionChanged: (camera, hasGesture) {
                    if (hasGesture) _userMovedMap = true;
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.example.ac_smartserve',
                  ),
                  if (l.route.length >= 2)
                    PolylineLayer(polylines: [Polyline(points: l.route, strokeWidth: 5, color: primary.withValues(alpha: 0.75))]),
                  MarkerLayer(markers: [
                    if (_home != null)
                      Marker(
                        point: _home!,
                        width: 40,
                        height: 40,
                        alignment: Alignment.topCenter,
                        child: const Icon(LucideIcons.house, size: 36, color: Color(0xFFD32F2F)),
                      ),
                    Marker(
                      point: l.position!,
                      width: 44,
                      height: 44,
                      child: Container(
                        decoration: BoxDecoration(
                          color: primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black26)],
                        ),
                        child: const Icon(LucideIcons.hardHat, color: Colors.white, size: 22),
                      ),
                    ),
                  ]),
                ],
              ),
              Positioned(
                right: 8,
                bottom: 8,
                child: FloatingActionButton.small(
                  heroTag: null,
                  tooltip: tr('Show technician and home'),
                  onPressed: () {
                    _userMovedMap = false;
                    _fit();
                  },
                  child: const Icon(LucideIcons.focus),
                ),
              ),
              const Positioned(
                left: 6,
                bottom: 4,
                child: Text('© OpenStreetMap', style: TextStyle(fontSize: 10, color: Colors.black54)),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        if (l.updatedAt != null)
          Text('${tr('Updated')} ${_ago(l.updatedAt!)}', style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor)),
        if (stale || l.gpsWeak)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l.gpsWeak
                  ? tr('The technician\'s GPS signal is weak. Showing the last good position.')
                  : tr('No new position for a few minutes. The technician may have stopped or lost signal.'),
              style: const TextStyle(fontSize: 12.5, color: Color(0xFFF57C00)),
            ),
          ),
      ],
    );
  }

  Widget _header(BuildContext context, IconData icon, String text, Color color) => Row(children: [
        Icon(icon, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: color))),
      ]);
}
