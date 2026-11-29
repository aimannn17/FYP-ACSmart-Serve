import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ac_smartserve/features/location/location_lookup.dart';

// =====================================================
// CHOOSE ON MAP
// A map (OpenStreetMap, free, no API key) with a pin fixed in the
// middle. The customer moves the map until the pin is on their house
// and presses "Use this spot". Returns a LatLngPoint, or null.
// =====================================================

class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({super.key, this.initial, this.fromGps = false});

  /// Where the map starts (GPS position or the saved pin).
  final LatLngPoint? initial;

  /// True when [initial] came from GPS (changes the hint text).
  final bool fromGps;

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  // Centre of Kuala Lumpur, when we know nothing yet.
  static const _malaysia = LatLng(3.1390, 101.6869);

  final _map = MapController();
  late LatLng _center =
      widget.initial == null ? _malaysia : LatLng(widget.initial!.latitude, widget.initial!.longitude);
  bool _locating = false;
  bool _tilesFailed = false;

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  Future<void> _goToMyLocation() async {
    setState(() => _locating = true);
    try {
      final p = await LocationLookup.currentPosition();
      if (!mounted) return;
      _center = LatLng(p.latitude, p.longitude);
      _map.move(_center, 18);
    } catch (e) {
      if (mounted) showSnack(context, e is LocationProblem ? e.message : friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AppPage(
      title: tr('Choose on map'),
      body: Stack(
        children: [
          Positioned.fill(
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _center,
                initialZoom: widget.initial == null ? 11 : 18,
                minZoom: 4,
                maxZoom: 19,
                interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                onPositionChanged: (camera, _) => _center = camera.center,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  // OpenStreetMap asks every app to say who it is.
                  userAgentPackageName: 'com.example.ac_smartserve',
                  errorTileCallback: (_, _, _) {
                    if (!_tilesFailed && mounted) setState(() => _tilesFailed = true);
                  },
                ),
                RichAttributionWidget(
                  alignment: AttributionAlignment.bottomLeft,
                  attributions: [
                    TextSourceAttribution(
                      'OpenStreetMap contributors',
                      onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright'),
                          mode: LaunchMode.externalApplication),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // The pin: its point is exactly in the middle of the map.
          IgnorePointer(
            child: Center(
              child: Transform.translate(
                offset: const Offset(0, -24),
                child: Icon(LucideIcons.mapPin, size: 48, color: Colors.red.shade600,
                    shadows: const [Shadow(blurRadius: 6, color: Colors.black38)]),
              ),
            ),
          ),

          // Hint (and a warning if the map pictures cannot load).
          Positioned(
            left: 12,
            right: 12,
            top: 8,
            child: Column(
              children: [
                AppCard(
                  hoverEffect: false,
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.pointer, color: g.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(widget.fromGps
                            ? tr('This is where your phone thinks you are. Move the map so the pin is exactly on your house.')
                            : tr('Move the map so the pin is exactly on your house. Pinch to zoom.')),
                      ),
                    ],
                  ),
                ),
                if (_tilesFailed) ...[
                  const SizedBox(height: 8),
                  NoticeBox(
                    color: AppColors.warning,
                    icon: LucideIcons.wifiOff,
                    text: tr('Some map pictures could not load (no internet?). You can go back and type your address instead.'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 76),
        child: FloatingActionButton.small(
          tooltip: tr('Go to my location'),
          onPressed: _locating ? null : _goToMyLocation,
          child: _locating
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(LucideIcons.locateFixed),
        ),
      ),
      bottom: FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: () => Navigator.pop(context, LatLngPoint(_center.latitude, _center.longitude)),
        icon: const Icon(LucideIcons.check),
        label: Text(tr('Use this spot')),
      ),
    );
  }
}
