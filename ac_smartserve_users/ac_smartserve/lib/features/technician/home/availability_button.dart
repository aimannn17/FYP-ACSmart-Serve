import 'dart:async';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/technician_widgets.dart';

// =====================================================
// AVAILABILITY BUTTON (top bar, next to the notification bell)
//   * The technician chooses Available or Off Duty.
//   * After accepting a job the technician is Busy by itself, and the
//     admin cannot give them another job (RequestService.assign checks
//     it). When no accepted job is left (finished, rejected, cancelled
//     or moved), the status goes back to Available by itself.
// The status is saved in technicians/{uid}.status, the same field the
// admin app reads when choosing a technician.
// =====================================================

class AvailabilityButton extends StatefulWidget {
  const AvailabilityButton({super.key});

  @override
  State<AvailabilityButton> createState() => _AvailabilityButtonState();
}

class _AvailabilityButtonState extends State<AvailabilityButton> {
  final String _uid = currentUid;
  StreamSubscription<TechnicianProfile?>? _techSub;
  StreamSubscription<List<ServiceRequest>>? _jobsSub;
  TechnicianProfile? _tech;
  List<ServiceRequest>? _jobs;

  /// The value being written by the automatic Busy / Available sync.
  String? _syncing;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _techSub = TechnicianService.watch(_uid).listen((t) {
      if (!mounted) return;
      setState(() => _tech = t);
      _sync();
    }, onError: (_) {});
    _jobsSub = myJobs().listen((j) {
      if (!mounted) return;
      setState(() => _jobs = j);
      _sync();
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _techSub?.cancel();
    _jobsSub?.cancel();
    super.dispose();
  }

  /// The accepted job that keeps me busy, or null.
  ServiceRequest? get _openJob {
    final jobs = _jobs;
    if (jobs == null) return null;
    for (final r in jobs) {
      if (RequestService.keepsTechnicianBusy(r)) return r;
    }
    return null;
  }

  /// Busy while I have an accepted job; back to Available when I don't.
  void _sync() {
    final t = _tech;
    if (t == null || _jobs == null || _saving) return;
    final busy = _openJob != null;
    String? want;
    if (busy && t.availability != 'Busy') want = 'Busy';
    if (!busy && t.availability == 'Busy') want = 'Available';
    if (want == null || want == _syncing) return;
    _syncing = want;
    TechnicianService.updateWorkProfile(_uid, availability: want)
        .catchError((_) {})
        .whenComplete(() => _syncing = null);
  }

  String get _status {
    if (_openJob != null) return 'Busy';
    return _tech?.availability == 'Off Duty' ? 'Off Duty' : 'Available';
  }

  static IconData _icon(String status) => switch (status) {
        'Busy' => LucideIcons.briefcase,
        'Off Duty' => LucideIcons.userX,
        _ => LucideIcons.userCheck,
      };

  Future<void> _set(String value) async {
    if (value == _status || _saving) return;
    setState(() => _saving = true);
    await runWithFeedback(
      context,
      () => TechnicianService.updateWorkProfile(_uid, availability: value),
      success: tr('Status set to {value}', {'value': tr(value)}),
    );
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_tech == null) return const SizedBox.shrink();
    final status = _status;
    final color = availabilityColor(status);
    final open = _openJob;

    return PopupMenuButton<String>(
      tooltip: tr('Your status: {value}', {'value': tr(status)}),
      enabled: !_saving,
      onSelected: _set,
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          enabled: false,
          child: SizedBox(
            width: 240,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Your status: {value}', {'value': tr(status)}),
                    style: TextStyle(fontWeight: FontWeight.bold, color: color)),
                if (open != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    tr('Busy with {code}. It changes back to Available by itself when the job is finished.', {'code': open.code}),
                    style: TextStyle(fontSize: 12, color: context.palette.muted),
                  ),
                ],
              ],
            ),
          ),
        ),
        const PopupMenuDivider(),
        for (final value in const ['Available', 'Off Duty'])
          PopupMenuItem<String>(
            value: value,
            enabled: open == null,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(_icon(value), color: availabilityColor(value), size: AppIconSize.md),
              title: Text(tr(value)),
              subtitle: Text(value == 'Available' ? tr('You can get new jobs.') : tr('The admin cannot give you new jobs.')),
              trailing: status == value ? const Icon(LucideIcons.check, size: 18) : null,
            ),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(_icon(status), size: 16, color: color),
              const SizedBox(width: 6),
              Text(tr(status), style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}
