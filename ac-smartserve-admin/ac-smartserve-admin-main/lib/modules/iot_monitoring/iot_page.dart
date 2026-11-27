import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/iot_monitoring/iot_widgets.dart';
import 'package:ac_smartserve/shared/admin_common.dart';

// =====================================================
// IOT MONITORING PAGE (live)
//
// For every AC unit the admin sees two things side by side:
//   * CONFIRMED state - what the AC itself last reported
//   * the latest DESIRED command - what the customer asked for, and
//     whether it worked (pending / success / failed)
//
// HONEST LABELS: no IoT hardware exists yet. Units marked "Simulated"
// get their confirmed values from the app's built-in simulator
// (AcControlService), not from a real air conditioner. The admin can
// only switch a unit to "Real device" - nothing on this page sends
// anything to hardware.
// =====================================================

/// Which units the table shows.
enum _IotFilter { all, online, offline, attention, simulated }

const Map<_IotFilter, String> _filterLabels = {
  _IotFilter.all: 'All',
  _IotFilter.online: 'Online',
  _IotFilter.offline: 'Offline',
  _IotFilter.attention: 'Needs attention',
  _IotFilter.simulated: 'Simulated',
};

bool _passes(AcUnit u, _IotFilter f) {
  switch (f) {
    case _IotFilter.all:
      return true;
    case _IotFilter.online:
      return u.online && u.deviceLooksConnected;
    case _IotFilter.offline:
      return !u.online || !u.deviceLooksConnected;
    case _IotFilter.attention:
      return u.needsAttention || u.commandStatus == AcCommandStatus.failed;
    case _IotFilter.simulated:
      return u.simulated;
  }
}

class IotMonitoringView extends StatefulWidget {
  const IotMonitoringView({super.key});

  @override
  State<IotMonitoringView> createState() => _IotMonitoringViewState();
}

class _IotMonitoringViewState extends State<IotMonitoringView> {
  late final Stream<List<AcUnit>> _units = AcControlService.all();
  _IotFilter _filter = _IotFilter.all;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AcUnit>>(
      stream: _units,
      builder: (context, snap) {
        final units = snap.data ?? const <AcUnit>[];
        final online = units.where((u) => u.online && u.deviceLooksConnected).toList();
        final temps = online.map((u) => u.temperature).whereType<double>().toList();
        final avgTemp = temps.isEmpty ? null : temps.reduce((a, b) => a + b) / temps.length;
        final pending = units.where((u) => u.isPending).length;
        final failed = units.where((u) => u.commandStatus == AcCommandStatus.failed).length;
        final attention = units.where((u) => u.needsAttention).length;
        final q = _search.text.trim().toLowerCase();
        final shown = units
            .where((u) => _passes(u, _filter))
            .where((u) => q.isEmpty || [u.name, u.customerName, u.location, u.brand].any((v) => v.toLowerCase().contains(q)))
            .toList();

        Widget table;
        if (snap.hasError) {
          table = ErrorState(snap.error);
        } else if (!snap.hasData) {
          table = const LoadingView();
        } else if (units.isEmpty) {
          table = const EmptyState(
            icon: LucideIcons.airVent,
            title: 'No AC units registered yet',
            message: 'Customers add their units in the phone app.',
          );
        } else if (shown.isEmpty) {
          table = const EmptyState(icon: LucideIcons.searchX, title: 'No unit matches this filter');
        } else {
          table = Column(children: [const _IotTableHeader(), for (final u in shown) _IotRow(unit: u)]);
        }

        return ListView(
          children: [
            const AdminPageTitle('IoT Monitoring', subtitle: 'Live: this page updates by itself when a unit changes.'),
            TileGrid(
              minTileWidth: 220,
              maxColumns: 4,
              children: [
                StatCard(
                  title: 'Units online',
                  value: '${online.length} / ${units.length}',
                  icon: LucideIcons.wifi,
                  color: AppColors.success,
                  caption: '${units.where((u) => u.simulated).length} simulated',
                ),
                StatCard(
                  title: 'Avg room temp',
                  value: avgTemp == null ? '–' : '${avgTemp.toStringAsFixed(1)}°C',
                  icon: LucideIcons.thermometer,
                ),
                StatCard(
                  title: 'Commands waiting',
                  value: '$pending',
                  icon: LucideIcons.hourglass,
                  color: pending > 0 ? AppColors.warning : null,
                  caption: failed == 0 ? 'none failed' : '$failed last command failed',
                ),
                StatCard(
                  title: 'Need attention',
                  value: '$attention',
                  icon: LucideIcons.triangleAlert,
                  color: attention > 0 ? AppColors.warning : null,
                  caption: 'maintenance status',
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            const NoticeBox(
              icon: LucideIcons.flaskConical,
              color: AppColors.statusRefunded,
              text: 'Units marked "Simulated" get their reported values from the app\'s built-in simulator, not from a '
                  'real air conditioner. Open a unit to switch it to "Real device" once its firmware exists.',
            ),
            const SizedBox(height: AppSpacing.lg),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final f in _IotFilter.values)
                          ChoiceChip(
                            label: Text(_filterLabels[f]!),
                            selected: _filter == f,
                            showCheckmark: false,
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                        SizedBox(
                          width: 260,
                          child: TextField(
                            controller: _search,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: 'Search unit, owner or location',
                              prefixIcon: Icon(LucideIcons.search, size: 18),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  table,
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
          ],
        );
      },
    );
  }
}

// Table columns (flex values).
const _cDevice = 4, _cConn = 2, _cRoom = 2, _cSet = 2, _cFan = 2, _cMode = 2, _cSeen = 2, _cStatus = 3;

class _IotTableHeader extends StatelessWidget {
  const _IotTableHeader();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    Widget cell(String t, int flex) => Expanded(
          flex: flex,
          child: Text(t, style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.3)),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 10),
      decoration: BoxDecoration(color: p.surfaceAlt, border: Border.symmetric(horizontal: BorderSide(color: p.border))),
      child: Row(children: [
        cell('DEVICE', _cDevice),
        cell('CONNECTION', _cConn),
        cell('ROOM TEMP', _cRoom),
        cell('SET TEMP', _cSet),
        cell('FAN', _cFan),
        cell('COOLING MODE', _cMode),
        cell('LAST UPDATE', _cSeen),
        cell('STATUS', _cStatus),
      ]),
    );
  }
}

class _IotRow extends StatelessWidget {
  const _IotRow({required this.unit});
  final AcUnit unit;

  String _temp(double? t) => t == null ? '–' : '${t.toStringAsFixed(t % 1 == 0 ? 0 : 1)}°C';

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final u = unit;
    final conn = acConnectionOf(u);
    final on = u.online && u.power;
    return InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  // A live card: it keeps updating while the dialog is open.
                  StreamBuilder<AcUnit?>(
                    stream: AcControlService.watch(u.id),
                    initialData: u,
                    builder: (context, s) => s.data == null ? const AdminEmpty('This unit was removed.') : _AcUnitCard(unit: s.data!),
                  ),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
                ],
              ),
            ),
          ),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
        child: Row(
          children: [
            Expanded(
              flex: _cDevice,
              child: Row(
                children: [
                  IconBox(LucideIcons.airVent, color: on ? p.accent : p.muted, size: 34),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          [u.customerName.isEmpty ? 'No owner' : u.customerName, if (u.location.isNotEmpty) u.location].join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.muted, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(flex: _cConn, child: Align(alignment: Alignment.centerLeft, child: StatusDot(label: conn.label, color: conn.color))),
            Expanded(flex: _cRoom, child: Text(_temp(u.temperature), style: const TextStyle(fontWeight: FontWeight.w600))),
            Expanded(flex: _cSet, child: Text(u.power ? _temp(u.setTemperature) : 'Off', style: TextStyle(color: u.power ? null : p.muted))),
            Expanded(flex: _cFan, child: Text(u.fanSpeed.isEmpty ? '–' : u.fanSpeed)),
            Expanded(flex: _cMode, child: Text(u.mode.isEmpty ? '–' : u.mode)),
            Expanded(flex: _cSeen, child: Text(u.lastSeen == null ? 'Never' : timeAgo(u.lastSeen), style: TextStyle(color: p.muted))),
            Expanded(
              flex: _cStatus,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    StatusBadge(u.status, color: acStatusColor(u.status), dense: true),
                    if (u.isPending) const StatusBadge('Pending', color: AppColors.warning, icon: LucideIcons.hourglass, dense: true),
                    if (u.commandStatus == AcCommandStatus.failed)
                      const StatusBadge('Failed', color: AppColors.danger, icon: LucideIcons.circleAlert, dense: true),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
class _AcUnitCard extends StatelessWidget {
  const _AcUnitCard({required this.unit});
  final AcUnit unit;

  String _temp(double? t) => t == null ? '–' : '${t.toStringAsFixed(t % 1 == 0 ? 0 : 1)}°C';

  Future<void> _setRealDevice(BuildContext context, bool real) async {
    if (real) {
      final ok = await confirmDialog(
        context,
        title: 'Mark "${unit.name}" as a real device?',
        message:
            'Only do this when firmware (for example an ESP32) for this unit is written and listening to '
            'its document in "airConditioners".\n\n'
            'After this, the app stops simulating this unit. If no device answers, every command the customer sends '
            'will be marked "failed" after ${AcControlService.deviceTimeout.inSeconds} seconds.',
        confirmText: 'Yes, real device',
      );
      if (!ok || !context.mounted) return;
    }
    await runWithFeedback(
      context,
      () => unit.ref.update({'simulated': !real}),
      success: real ? '${unit.name} is now treated as a real device.' : '${unit.name} is simulated again.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = unit;
    final g = context.palette;
    final color = acStatusColor(u.status);

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconBox(LucideIcons.airVent, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(u.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  u.simulated
                      ? const StatusBadge('Simulated', color: AppColors.warning, icon: LucideIcons.flaskConical)
                      : const StatusBadge('Real device', color: AppColors.statusApproved, icon: LucideIcons.cpu),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                [
                  'Owner: ${u.customerName.isEmpty ? (u.ownerId.isEmpty ? 'none' : 'unknown') : u.customerName}',
                  if (u.location.isNotEmpty) u.location,
                  if (u.brand.isNotEmpty) u.brand,
                ].join('  •  '),
                style: TextStyle(color: g.muted, fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        // Maintenance status: an admin label, not an AC command.
        StatusMenuBadge(
          current: u.status,
          options: acStatuses,
          colorOf: acStatusColor,
          tooltip: 'Change maintenance status',
          onChanged: (s) => runWithFeedback(context, () => u.ref.update({'status': s}), success: '${u.name}: $s'),
        ),
      ],
    );

    final confirmed = _Panel(
      title: 'Reported by the AC',
      subtitle: u.simulated ? 'from the simulator' : 'from the device',
      values: [
        _Value('Power', u.power ? 'ON' : 'OFF', color: u.power ? AppColors.success : g.muted),
        _Value('Set temp', _temp(u.setTemperature)),
        _Value('Room temp', _temp(u.temperature)),
        _Value('Fan', u.fanSpeed.isEmpty ? '–' : u.fanSpeed),
        _Value('Mode', u.mode.isEmpty ? '–' : u.mode),
      ],
      footer: [
        Text(
          u.lastSeen == null ? 'Never reported' : 'Last report ${timeAgo(u.lastSeen)} (${formatDateTime(u.lastSeen!)})',
          style: TextStyle(color: g.muted, fontSize: 12),
        ),
        if (!u.deviceLooksConnected)
          const Text(
            'No data from the device for over 5 minutes – it may be switched off or disconnected.',
            style: TextStyle(color: AppColors.danger, fontSize: 12),
          ),
      ],
    );

    final hasCommand = u.commandRequestedAt != null || u.commandStatus != AcCommandStatus.idle;
    final stuck =
        u.isPending &&
        (u.commandRequestedAt == null ||
            DateTime.now().difference(u.commandRequestedAt!) >= AcControlService.deviceTimeout);

    final desired = _Panel(
      title: 'Latest command',
      subtitle: 'what the customer asked for',
      trailing: hasCommand ? _CommandChip(status: u.commandStatus) : null,
      values: hasCommand
          ? [
              _Value('Power', u.desiredPower == null ? '–' : (u.desiredPower! ? 'ON' : 'OFF')),
              _Value('Set temp', _temp(u.desiredSetTemperature)),
              _Value('Fan', u.desiredFanSpeed.isEmpty ? '–' : u.desiredFanSpeed),
              _Value('Mode', u.desiredMode.isEmpty ? '–' : u.desiredMode),
            ]
          : const [],
      footer: [
        if (!hasCommand) Text('No command sent yet.', style: TextStyle(color: g.muted, fontSize: 13)),
        if (u.commandRequestedAt != null)
          Text(
            'Sent ${formatDateTime(u.commandRequestedAt!)} (${timeAgo(u.commandRequestedAt)})',
            style: TextStyle(color: g.muted, fontSize: 12),
          ),
        if (u.commandAckAt != null)
          Text('Answered ${formatDateTime(u.commandAckAt!)}', style: TextStyle(color: g.muted, fontSize: 12)),
        if (u.commandStatus == AcCommandStatus.failed && u.commandError.isNotEmpty)
          Text('Error: ${u.commandError}', style: const TextStyle(color: AppColors.danger, fontSize: 12)),
        if (stuck)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'No answer for a long time (the app may have been closed).',
                    style: TextStyle(color: AppColors.warning, fontSize: 12),
                  ),
                ),
                TextButton(
                  onPressed: () => runWithFeedback(
                    context,
                    () => AcControlService.clearStuck(u),
                    success: 'Command marked as failed.',
                  ),
                  child: const Text('Mark as failed'),
                ),
              ],
            ),
          ),
      ],
    );

    return AppCard(
      radius: 14,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth < 640) return Column(children: [confirmed, const SizedBox(height: 10), desired]);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: confirmed),
                  const SizedBox(width: 12),
                  Expanded(child: desired),
                ],
              );
            },
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: !u.simulated,
            onChanged: (on) => _setRealDevice(context, on),
            title: const Text('Real device connected', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(
              u.simulated
                  ? 'Off: the app simulates this AC so the customer controls can be tested. Turn on only once firmware '
                        'for this unit exists – this switch does not connect anything by itself.'
                  : 'On: the app waits for a real device to answer each command. With no device, commands fail after '
                        '${AcControlService.deviceTimeout.inSeconds} seconds.',
              style: TextStyle(color: g.muted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.subtitle,
    required this.values,
    this.footer = const [],
    this.trailing,
  });

  final String title;
  final String subtitle;
  final List<Widget> values;
  final List<Widget> footer;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: g.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: title,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(
                        text: '  $subtitle',
                        style: TextStyle(color: g.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          if (values.isNotEmpty) ...[const SizedBox(height: 8), Wrap(spacing: 18, runSpacing: 8, children: values)],
          if (footer.isNotEmpty) ...[const SizedBox(height: 8), ...footer],
        ],
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value(this.label, this.value, {this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(color: context.palette.muted, fontSize: 11)),
        Text(
          value,
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: color),
        ),
      ],
    );
  }
}

class _CommandChip extends StatelessWidget {
  const _CommandChip({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case AcCommandStatus.pending:
        return const StatusBadge('Pending', color: AppColors.warning, icon: LucideIcons.hourglass);
      case AcCommandStatus.success:
        return const StatusBadge('Success', color: AppColors.success, icon: LucideIcons.circleCheck);
      case AcCommandStatus.failed:
        return const StatusBadge('Failed', color: AppColors.danger, icon: LucideIcons.circleAlert);
      default:
        return StatusBadge(status.isEmpty ? 'Idle' : status, color: Colors.grey);
    }
  }
}
