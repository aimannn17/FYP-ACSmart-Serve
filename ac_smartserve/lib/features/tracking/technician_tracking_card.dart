import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import 'package:ac_smartserve/features/tracking/technician_tracker.dart';
import 'package:ac_smartserve/features/tracking/job_tracking_types.dart';
import 'package:ac_smartserve/features/tracking/tracking_store.dart';

// =====================================================
// TECHNICIAN: "I'M ON THE WAY" CARD
// Put it on the technician's Job Details screen:
//   TechnicianTrackingCard(requestId: requestId, technicianName: name)
// It shows itself only for an accepted job (Assigned) or while a trip
// is running, and hides itself for every other status.
// =====================================================

class TechnicianTrackingCard extends StatelessWidget {
  const TechnicianTrackingCard({super.key, required this.requestId, this.technicianName = ''});

  final String requestId;
  final String technicianName;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<TrackedJob?>(
      stream: TrackingStore.watchJob(requestId),
      builder: (context, snap) {
        final job = snap.data;
        if (job == null) return const SizedBox.shrink();
        return ListenableBuilder(
          listenable: TechnicianTracker.instance,
          builder: (context, _) {
            final t = TechnicianTracker.instance;
            final mine = t.isTracking(requestId);
            if (!mine && !JobStatus.isAssigned(job.status)) return const SizedBox.shrink();
            return _Frame(child: mine ? _Running(job: job) : _NotStarted(job: job, technicianName: technicianName));
          },
        );
      },
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame({required this.child});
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

// -----------------------------------------------------
// BEFORE THE TRIP
// -----------------------------------------------------

class _NotStarted extends StatefulWidget {
  const _NotStarted({required this.job, required this.technicianName});
  final TrackedJob job;
  final String technicianName;

  @override
  State<_NotStarted> createState() => _NotStartedState();
}

class _NotStartedState extends State<_NotStarted> {
  bool _working = false;

  Future<void> _start() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final t = TechnicianTracker.instance;

    // Another job is still being tracked (D. queued jobs).
    if (t.activeRequestId != null && t.activeRequestId != widget.job.requestId) {
      final ok = await _confirm(
        context,
        tr('Another job is being tracked'),
        tr('Starting this trip stops location sharing for your other job. Continue?'),
        tr('Continue'),
      );
      if (ok != true) return;
    }

    // A1. Location agreement, once.
    if (!await TrackingStore.hasConsent(uid)) {
      if (!mounted) return;
      final ok = await showDialog<bool>(context: context, builder: (_) => const _ConsentDialog());
      if (ok != true) return;
      await TrackingStore.saveConsent(uid);
    }

    setState(() => _working = true);
    try {
      final access = await t.startLive(requestId: widget.job.requestId, technicianName: widget.technicianName);
      if (!TechnicianTracker.canTrack(access) && mounted) {
        await _offerManual(access);
      }
    } catch (e) {
      if (mounted) _snack(context, '${tr('Could not start')}: $e');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  /// A4. No permission / GPS off -> explain and offer "I'm on my way".
  Future<void> _offerManual(LocationAccess access) async {
    final String why;
    switch (access) {
      case LocationAccess.serviceOff:
        why = tr('Location (GPS) is turned off on this phone.');
        break;
      case LocationAccess.deniedForever:
        why = tr('Location permission is blocked for AC Smart.');
        break;
      case LocationAccess.unsupported:
        why = tr('Live location works on the phone app only.');
        break;
      default:
        why = tr('Location permission was not allowed.');
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Live location is not available')),
        content: Text('$why\n\n${tr('You can still tell the customer you are on your way. They will not see the map.')}'),
        actions: [
          if (access == LocationAccess.serviceOff || access == LocationAccess.deniedForever)
            TextButton(onPressed: () => Navigator.pop(ctx, 'settings'), child: Text(tr('Open settings'))),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'manual'), child: Text(tr("Send \"I'm on my way\""))),
        ],
      ),
    );
    if (choice == 'settings') {
      access == LocationAccess.serviceOff ? await Geolocator.openLocationSettings() : await Geolocator.openAppSettings();
    } else if (choice == 'manual') {
      await TechnicianTracker.instance.startManual(requestId: widget.job.requestId, technicianName: widget.technicianName);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Icon(LucideIcons.car),
          const SizedBox(width: 8),
          Expanded(child: Text(tr('Heading to the customer?'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
        ]),
        const SizedBox(height: 6),
        Text(
          tr('Tap when you leave. The customer sees you on a map with the arrival time until you arrive. Your location is deleted when the job ends.'),
          style: const TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _working ? null : _start,
            icon: _working
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(LucideIcons.navigation),
            label: Text(tr("I'm on the way")),
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------
// DURING THE TRIP
// -----------------------------------------------------

class _Running extends StatelessWidget {
  const _Running({required this.job});
  final TrackedJob job;

  @override
  Widget build(BuildContext context) {
    final t = TechnicianTracker.instance;
    final String title;
    final IconData icon;
    switch (t.state) {
      case TrackerState.starting:
        title = tr('Starting live location...');
        icon = LucideIcons.locate;
        break;
      case TrackerState.live:
        title = tr('Sharing live location with the customer');
        icon = LucideIcons.locateFixed;
        break;
      case TrackerState.manual:
        title = tr('Customer sees "On the way" (no map)');
        icon = LucideIcons.car;
        break;
      case TrackerState.arrived:
        title = tr('Arrived. Location sharing stopped.');
        icon = LucideIcons.mapPinCheck;
        break;
      case TrackerState.idle:
        title = '';
        icon = LucideIcons.locateOff;
    }

    final lines = <String>[
      if (t.state == TrackerState.live && t.etaSeconds != null) '${tr('Arrival')}: ${formatEta(t.etaSeconds!)}',
      if (t.state == TrackerState.live && t.distanceMeters != null)
        '${tr('Distance')}: ${(t.distanceMeters! / 1000).toStringAsFixed(1)} km',
      if (t.state == TrackerState.live && t.lastSentAt != null)
        '${tr('Last sent')}: ${TimeOfDay.fromDateTime(t.lastSentAt!).format(context)}',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
        ]),
        for (final l in lines) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l, style: const TextStyle(fontSize: 13))),
        if (t.notice != null) ...[
          const SizedBox(height: 8),
          Text(t.notice!, style: const TextStyle(fontSize: 12.5, color: Color(0xFFF57C00))),
        ],
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (t.state == TrackerState.manual)
              FilledButton.icon(
                icon: const Icon(LucideIcons.locateFixed),
                label: Text(tr('Use live location')),
                onPressed: () async {
                  final access = await t.startLive(requestId: job.requestId, technicianName: t.technicianName);
                  if (!TechnicianTracker.canTrack(access) && context.mounted) {
                    _snack(context, tr('Location is still not allowed. Check the phone settings.'));
                  }
                },
              ),
            if (t.state == TrackerState.live || t.state == TrackerState.manual)
              FilledButton.tonalIcon(
                icon: const Icon(LucideIcons.mapPinCheck),
                label: Text(tr("I've arrived")),
                onPressed: t.arrived,
              ),
            if (t.state == TrackerState.live)
              OutlinedButton.icon(
                icon: const Icon(LucideIcons.mapPinOff),
                label: Text(tr('Stop sharing location')),
                onPressed: t.switchToManual,
              ),
          ],
        ),
      ],
    );
  }
}

// -----------------------------------------------------
// A1 / D. TECHNICIAN LOCATION AGREEMENT (PDPA notice)
// Change the text here and raise TrackingConfig.consentVersion so every
// technician accepts the new text once.
// -----------------------------------------------------

class _ConsentDialog extends StatelessWidget {
  const _ConsentDialog();

  @override
  Widget build(BuildContext context) {
    Widget point(String s) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('•  '),
            Expanded(child: Text(s, style: const TextStyle(fontSize: 13.5))),
          ]),
        );
    return AlertDialog(
      title: Text(tr('Location sharing agreement')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          point(tr('Your location is shared only for an active job: from when you tap "I\'m on the way" until you arrive, or the job is completed or cancelled.')),
          point(tr('It is never shared outside jobs or outside work hours. There is no 24-hour tracking.')),
          point(tr('Only the customer of that job can see it.')),
          point(tr('It is deleted when the job ends. No travel history is kept.')),
          point(tr('You can stop sharing at any time and send "I\'m on my way" without the map.')),
          point(tr('Purpose: to tell the customer when you will arrive (Personal Data Protection Act 2010).')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Not now'))),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('I agree'))),
      ],
    );
  }
}

Future<bool?> _confirm(BuildContext context, String title, String body, String ok) => showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
        ],
      ),
    );

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
