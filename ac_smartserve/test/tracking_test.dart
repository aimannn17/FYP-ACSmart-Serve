import 'package:ac_smartserve/features/tracking/route_service.dart';
import 'package:ac_smartserve/features/tracking/technician_tracker.dart' show formatEta;
import 'package:ac_smartserve/features/tracking/job_tracking_types.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('Google polyline decodes', () {
    final pts = RouteService.decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@');
    expect(pts.length, 3);
    expect(pts[0].latitude, closeTo(38.5, 1e-5));
    expect(pts[0].longitude, closeTo(-120.2, 1e-5));
    expect(pts[2].latitude, closeTo(43.252, 1e-5));
  });

  test('progress: on route and remaining distance', () {
    // A straight road in KL going east, about 2.2 km.
    final route = [const LatLng(3.1390, 101.6869), const LatLng(3.1390, 101.6969), const LatLng(3.1390, 101.7069)];
    final onRoad = RouteService.progress(const LatLng(3.1390, 101.6969), route)!;
    expect(onRoad.offRouteMeters, lessThan(1));
    expect(onRoad.remainingMeters, closeTo(1111, 15));

    final detour = RouteService.progress(const LatLng(3.1500, 101.6969), route)!;
    expect(detour.offRouteMeters, greaterThan(1000));
  });

  test('simplify keeps at most 150 points and both ends', () {
    final pts = [for (var i = 0; i < 1000; i++) LatLng(3 + i / 10000, 101)];
    final s = RouteService.simplify(pts);
    expect(s.length, 150);
    expect(s.first, pts.first);
    expect(s.last, pts.last);
  });

  test('formatEta', () {
    final now = DateTime(2026, 10, 20, 18, 15);
    expect(formatEta(25 * 60, now: now), '25 min (around 6:40 PM)');
    expect(formatEta(90 * 60, now: now), '1 h 30 min (around 7:45 PM)');
    expect(formatEta(10, now: now), '1 min (around 6:15 PM)');
  });

  test('job status words', () {
    expect(JobStatus.isFinished('Completed'), isTrue);
    expect(JobStatus.isFinished('Cancelled'), isTrue);
    expect(JobStatus.isFinished('Incomplete'), isTrue);
    expect(JobStatus.isInProgress('In Progress'), isTrue);
    expect(JobStatus.isInProgress('in_progress'), isTrue);
    expect(JobStatus.isAssigned('Assigned'), isTrue);
    expect(JobStatus.isFinished('Assigned'), isFalse);
  });
}
