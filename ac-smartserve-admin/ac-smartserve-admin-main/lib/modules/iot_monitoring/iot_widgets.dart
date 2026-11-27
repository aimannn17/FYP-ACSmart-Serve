import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

// =====================================================
// IOT WIDGETS used by more than one admin page
// (IoT Monitoring, the Dashboard and System Ops).
//
// IoT data lives in the "airConditioners" collection, one document per
// AC unit. See ac_shared/lib/src/models/ac_unit.dart for the fields
// (confirmed state vs desired state + commandStatus).
// =====================================================

Stream<List<AcUnit>> acUnitsStream() => AcControlService.all();

/// Online / Offline / Simulated label for one unit.
({String label, Color color}) acConnectionOf(AcUnit u) {
  if (u.simulated) return (label: 'Simulated', color: AppColors.statusRefunded);
  if (!u.online) return (label: 'Offline', color: AppColors.danger);
  if (u.deviceLooksConnected) return (label: 'Online', color: AppColors.success);
  return (label: 'Not connected', color: AppColors.warning);
}

/// One AC unit in a list. [editable]: the admin can change the
/// maintenance status from the menu on the right.
class AcUnitRow extends StatelessWidget {
  const AcUnitRow({super.key, required this.unit, this.editable = true});
  final AcUnit unit;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = acStatusColor(unit.status);
    final conn = acConnectionOf(unit);
    final tempText = unit.temperature != null && unit.online ? '${unit.temperature!.toStringAsFixed(1)}°C' : null;

    final details = [
      if (unit.location.isNotEmpty) unit.location,
      if (editable && unit.customerName.isNotEmpty) unit.customerName,
      if (editable && unit.online) unit.power ? 'Power ON' : 'Power OFF',
      if (editable && unit.lastSeen != null) 'Updated ${timeAgo(unit.lastSeen)}',
    ].join('  •  ');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: IconBox(LucideIcons.airVent, color: color, size: 38),
      title: Text.rich(
        TextSpan(children: [
          TextSpan(text: unit.name, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (tempText != null) TextSpan(text: '   $tempText', style: TextStyle(color: p.accent, fontWeight: FontWeight.w600)),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Row(
        children: [
          StatusDot(label: conn.label, color: conn.color),
          if (details.isNotEmpty)
            Expanded(
              child: Text('   $details', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12.5)),
            ),
        ],
      ),
      trailing: !editable
          ? StatusBadge(unit.status, color: color, dense: true)
          : PopupMenuButton<String>(
              tooltip: 'Change status',
              // Maintenance status is an admin label, not an AC command, so
              // the admin may write it directly.
              onSelected: (s) => runWithFeedback(context, () => unit.ref.update({'status': s})),
              itemBuilder: (context) => [
                for (final s in acStatuses)
                  PopupMenuItem(value: s, child: StatusDot(label: s, color: acStatusColor(s))),
              ],
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  StatusBadge(unit.status, color: color),
                  Icon(LucideIcons.chevronDown, color: color, size: 16),
                ],
              ),
            ),
    );
  }
}

/// The Dashboard's "IoT Status" card: units that need attention first.
class IotStatusPreview extends StatelessWidget {
  const IotStatusPreview({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AcUnit>>(
      stream: acUnitsStream(),
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final units = snap.data!;
        if (units.isEmpty) {
          return const EmptyState(icon: LucideIcons.airVent, title: 'No AC units yet', message: 'Customers add their units in the app.');
        }
        // Problems first, then the rest; show at most 4.
        final sorted = [...units.where((u) => u.needsAttention), ...units.where((u) => !u.needsAttention)];
        return Column(children: [for (final u in sorted.take(4)) AcUnitRow(unit: u, editable: false)]);
      },
    );
  }
}
