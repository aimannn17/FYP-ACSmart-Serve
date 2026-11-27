import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/iot_monitoring/iot_widgets.dart';

/// System health at a glance: devices online, open AC alerts, pending
/// requests and available technicians (Settings → System Ops).
class SystemOpsView extends StatelessWidget {
  const SystemOpsView({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AcUnit>>(
      stream: acUnitsStream(),
      builder: (context, acSnap) => StreamBuilder<List<ServiceRequest>>(
        stream: RequestService.all(),
        builder: (context, reqSnap) => StreamBuilder<List<TechnicianProfile>>(
          stream: TechnicianService.all(),
          builder: (context, techSnap) {
            final units = acSnap.data ?? const <AcUnit>[];
            final alerts = units.where((u) => u.needsAttention).toList()
              ..sort((a, b) => acStatuses.indexOf(b.status).compareTo(acStatuses.indexOf(a.status)));
            // ServiceRequest also reads old "Approved" requests as Assigned.
            final pending = (reqSnap.data ?? const <ServiceRequest>[]).where((r) => r.status == RequestStatus.pending).length;
            // Only approved technicians can take jobs.
            final techs = (techSnap.data ?? const <TechnicianProfile>[]).where((t) => t.isApproved).toList();
            final available = techs.where((t) => t.availability == 'Available').length;

            final Widget alertList;
            if (acSnap.hasError) {
              alertList = ErrorState(acSnap.error);
            } else if (!acSnap.hasData) {
              alertList = const LoadingView();
            } else if (units.isEmpty) {
              alertList = const EmptyState(icon: LucideIcons.airVent, title: 'No AC units registered yet');
            } else if (alerts.isEmpty) {
              alertList = const EmptyState(icon: LucideIcons.circleCheck, title: 'All AC units are operational', message: 'No open alerts.');
            } else {
              alertList = Column(children: [for (final u in alerts) AcUnitRow(unit: u)]);
            }

            return ListView(
              padding: const EdgeInsets.only(top: AppSpacing.lg),
              children: [
                TileGrid(
                  minTileWidth: 220,
                  maxColumns: 4,
                  children: [
                    StatCard(title: 'Devices Online', value: '${units.where((u) => u.online).length} / ${units.length}', icon: LucideIcons.radioTower),
                    StatCard(
                      title: 'Open Alerts',
                      value: '${alerts.length}',
                      icon: LucideIcons.triangleAlert,
                      color: alerts.isNotEmpty ? AppColors.warning : null,
                    ),
                    StatCard(title: 'Pending Requests', value: '$pending', icon: LucideIcons.clipboardClock),
                    StatCard(title: 'Technicians Available', value: '$available / ${techs.length}', icon: LucideIcons.hardHat),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
                SectionCard(title: 'Open Alerts', icon: LucideIcons.triangleAlert, child: alertList),
              ],
            );
          },
        ),
      ),
    );
  }
}
