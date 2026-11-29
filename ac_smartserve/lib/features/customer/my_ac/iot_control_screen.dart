import 'dart:async';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/my_ac/widgets/ac_visuals.dart';

// =====================================================
// IOT CONTROL
//
// Reads the customer's units from the `airConditioners` collection in
// real time and sends every change through AcControlService.sendCommand().
//
// Two things are kept apart on purpose:
//   * CONFIRMED – what the AC itself reports (power, temperature...)
//   * REQUESTED – the last command, and whether the AC accepted it
//                 (pending / success / failed)
// Units marked "simulated" have no real hardware: the app plays the
// part of the AC, and the screen says so clearly.
// =====================================================

/// Which unit to show when the page opens (set by "Control" on the
/// My Air Conditioners page and by the Home page).
final ValueNotifier<String?> iotSelectedUnitId = ValueNotifier<String?>(null);

class IoTControlScreen extends StatefulWidget {
  const IoTControlScreen({super.key});

  @override
  State<IoTControlScreen> createState() => _IoTControlScreenState();
}

class _IoTControlScreenState extends State<IoTControlScreen> {
  String? _selectedId = iotSelectedUnitId.value;
  double? _tempDraft; // slider value while the finger is still moving
  bool _simulateFailure = false;
  bool _sending = false;
  AcUnit? _current;
  late final Stream<List<AcUnit>> _units = AcControlService.ownedBy(currentUid);

  // Commands we already asked AcControlService.clearStuck() to clean up.
  final Set<String> _clearAsked = {};
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // A pending command can become "stale" without any new data
    // arriving, so we look again every few seconds while one is pending.
    _ticker = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted && (_current?.isPending ?? false)) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  /// Pending for longer than the device timeout = nobody answered.
  /// (commandRequestedAt is null for a moment right after sending,
  /// until the server time arrives – that is NOT stale.)
  bool _isStale(AcUnit u) =>
      u.isPending &&
      u.commandRequestedAt != null &&
      DateTime.now().difference(u.commandRequestedAt!) >= AcControlService.deviceTimeout;

  Future<void> _send(AcUnit u, {bool? power, int? temp, String? fan, String? mode}) async {
    setState(() => _sending = true);
    try {
      await AcControlService.sendCommand(
        u,
        power: power,
        setTemperature: temp,
        fanSpeed: fan,
        mode: mode,
        simulateFailure: u.simulated && _simulateFailure,
      );
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _tempDraft = null;
        });
      }
    }
  }

  void _select(String id) => setState(() {
        _selectedId = id;
        iotSelectedUnitId.value = id;
        _tempDraft = null;
      });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AcUnit>>(
      stream: _units,
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final units = snap.data!;
        if (units.isEmpty) {
          _current = null;
          return EmptyState(
            icon: LucideIcons.snowflake,
            title: tr('No air conditioners yet'),
            message: tr('Add your AC on the My Air Conditioners page first, then control it here.'),
            action: AppButton(
              label: tr('Go to My Air Conditioners'),
              icon: LucideIcons.plus,
              onPressed: () => RoleShell.go(context, CustomerMenu.myAcs),
            ),
          );
        }

        final unit = units.firstWhere((u) => u.id == _selectedId, orElse: () => units.first);
        _current = unit;

        // Clean up a command that has been "pending" for too long
        // (for example the app was closed while waiting).
        if (_isStale(unit) && _clearAsked.add(unit.commandId)) {
          WidgetsBinding.instance.addPostFrameCallback((_) => AcControlService.clearStuck(unit));
        }

        final busy = unit.isPending || _sending;
        final locked = busy || !AcConnection.canControl(unit);
        final shown = AcShownState(unit);

        return PageBody(
          maxWidth: 760,
          children: [
            if (units.length > 1) ...[
              _UnitPicker(units: units, selectedId: unit.id, onSelect: _select),
              const SizedBox(height: AppSpacing.lg),
            ],
            _HeroCard(
              unit: unit,
              shown: shown,
              locked: locked,
              stale: _isStale(unit),
              onPower: () => _send(unit, power: !shown.power),
              onTemp: (t) => _send(unit, temp: t),
            ),
            const SizedBox(height: AppSpacing.lg),
            _Readings(unit: unit, shown: shown),
            if (!unit.simulated && !unit.online) ...[
              const SizedBox(height: AppSpacing.md),
              NoticeBox(
                icon: LucideIcons.cloudOff,
                color: AppColors.danger,
                text: tr('This AC is marked Offline, so it cannot be controlled.'),
              ),
            ] else if (!unit.simulated && !unit.deviceLooksConnected) ...[
              const SizedBox(height: AppSpacing.md),
              NoticeBox(
                icon: LucideIcons.wifiOff,
                color: AppColors.warning,
                text: tr('The device has not reported in the last 5 minutes, so commands will probably fail.'),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            _coolingLevelCard(unit, shown, locked),
            const SizedBox(height: AppSpacing.lg),
            _OptionsCard(
              title: tr('Cooling mode'),
              icon: LucideIcons.snowflake,
              options: acModes,
              selected: shown.mode,
              iconOf: modeIcon,
              enabled: !locked,
              onSelect: (m) => _send(unit, mode: m),
            ),
            const SizedBox(height: AppSpacing.lg),
            _OptionsCard(
              title: tr('Fan speed'),
              icon: LucideIcons.fan,
              options: acFanSpeeds,
              selected: shown.fan,
              iconOf: fanIcon,
              enabled: !locked,
              onSelect: (f) => _send(unit, fan: f),
            ),
            const SizedBox(height: AppSpacing.lg),
            _LastCommandCard(unit: unit),
            if (unit.simulated) ...[
              const SizedBox(height: AppSpacing.lg),
              _testModeCard(),
            ],
          ],
        );
      },
    );
  }

  Widget _coolingLevelCard(AcUnit u, AcShownState shown, bool locked) {
    final p = context.palette;
    final temp = (_tempDraft ?? shown.setTemp.toDouble()).clamp(acMinTemp.toDouble(), acMaxTemp.toDouble());
    return SectionCard(
      title: tr('Cooling level'),
      icon: LucideIcons.thermometerSnowflake,
      trailing: Text(
        '${tr(coolingLevelLabel(temp.round()))} • ${temp.round()}°C',
        style: TextStyle(color: p.accent, fontWeight: FontWeight.w600),
      ),
      child: Column(
        children: [
          Slider(
            value: temp,
            min: acMinTemp.toDouble(),
            max: acMaxTemp.toDouble(),
            divisions: acMaxTemp - acMinTemp,
            label: '${temp.round()}°C',
            onChanged: locked ? null : (v) => setState(() => _tempDraft = v),
            onChangeEnd: locked
                ? null
                : (v) {
                    if (v.round() == shown.setTemp) {
                      setState(() => _tempDraft = null);
                    } else {
                      _send(u, temp: v.round());
                    }
                  },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${tr('Strong')} • $acMinTemp°C', style: TextStyle(color: p.muted, fontSize: 12)),
                Text('${tr('Light')} • $acMaxTemp°C', style: TextStyle(color: p.muted, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _testModeCard() {
    return SectionCard(
      title: tr('Test mode'),
      icon: LucideIcons.flaskConical,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NoticeBox(
            icon: LucideIcons.flaskConical,
            color: AppColors.statusRefunded,
            text: tr('SIMULATED – no real AC is connected yet; the app pretends to be the AC. Commands are "answered" by this app after about 1.5 seconds, so nothing in your home changes.'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Test a failed command')),
            subtitle: Text(tr('When on, your next commands are answered with "failed", so you can see what happens. Nothing is sent to a real AC.')),
            value: _simulateFailure,
            onChanged: (v) => setState(() => _simulateFailure = v),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Unit picker (only when the customer has more than one AC)
// ---------------------------------------------------------------------

class _UnitPicker extends StatelessWidget {
  const _UnitPicker({required this.units, required this.selectedId, required this.onSelect});

  final List<AcUnit> units;
  final String selectedId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final u in units)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ChoiceChip(
                avatar: Icon(LucideIcons.snowflake, size: 16, color: u.power ? context.palette.accent : context.palette.muted),
                label: Text(u.location.isEmpty ? u.name : '${u.name} • ${u.location}'),
                selected: u.id == selectedId,
                showCheckmark: false,
                onSelected: (_) => onSelect(u.id),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Hero: name, connection, the dial, power and +/-
// ---------------------------------------------------------------------

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.unit,
    required this.shown,
    required this.locked,
    required this.stale,
    required this.onPower,
    required this.onTemp,
  });

  final AcUnit unit;
  final AcShownState shown;
  final bool locked;
  final bool stale;
  final VoidCallback onPower;
  final ValueChanged<int> onTemp;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final conn = AcConnection.of(unit);
    final temp = shown.setTemp;
    return AppCard(
      radius: AppRadius.large,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        children: [
          Row(
            children: [
              IconBox(LucideIcons.airVent, size: 44),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(unit.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    Text(
                      [if (unit.location.isNotEmpty) unit.location, if (unit.brand.isNotEmpty) unit.brand].join(' • '),
                      style: TextStyle(color: p.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              StatusBadge(conn.label, color: conn.color, icon: conn.icon),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          TemperatureDial(
            temperature: temp,
            active: shown.power,
            caption: shown.power
                ? tr('Cooling level: {level}', {'level': tr(coolingLevelLabel(temp))})
                : tr('The AC is switched off'),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _RoundButton(
                icon: LucideIcons.minus,
                tooltip: tr('Colder'),
                onPressed: locked || temp <= acMinTemp ? null : () => onTemp(temp - 1),
              ),
              const SizedBox(width: AppSpacing.xl),
              _PowerButton(on: shown.power, onPressed: locked ? null : onPower),
              const SizedBox(width: AppSpacing.xl),
              _RoundButton(
                icon: LucideIcons.plus,
                tooltip: tr('Warmer'),
                onPressed: locked || temp >= acMaxTemp ? null : () => onTemp(temp + 1),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          _SyncStatus(unit: unit, stale: stale),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton.outlined(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 22,
      style: IconButton.styleFrom(
        fixedSize: const Size(52, 52),
        shape: const CircleBorder(),
        side: BorderSide(color: context.palette.border),
      ),
      icon: Icon(icon),
    );
  }
}

class _PowerButton extends StatelessWidget {
  const _PowerButton({required this.on, required this.onPressed});

  final bool on;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: on ? tr('Turn off') : tr('Turn on'),
      child: Material(
        color: on ? p.accent : p.surfaceAlt,
        shape: CircleBorder(side: BorderSide(color: on ? p.accent : p.border)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 72,
            height: 72,
            child: Icon(LucideIcons.power, size: 30, color: on ? Colors.white : p.text.withValues(alpha: onPressed == null ? 0.4 : 1)),
          ),
        ),
      ),
    );
  }
}

/// One line under the dial: is the last change confirmed by the AC?
class _SyncStatus extends StatelessWidget {
  const _SyncStatus({required this.unit, required this.stale});

  final AcUnit unit;
  final bool stale;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final u = unit;
    late final Widget leading;
    late final String text;
    late final Color color;
    switch (u.commandStatus) {
      case AcCommandStatus.pending:
        leading = const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2));
        color = p.accent;
        text = stale
            ? tr('No answer in time – marking this command as failed…')
            : u.simulated
                ? tr('Pending – waiting for the (simulated) AC to confirm…')
                : tr('Pending – waiting for the device to confirm (up to {n} s)…', {'n': AcControlService.deviceTimeout.inSeconds});
      case AcCommandStatus.failed:
        leading = Icon(LucideIcons.circleAlert, size: 16, color: p.danger);
        color = p.danger;
        text = tr('Failed – {error}', {'error': u.commandError.isEmpty ? tr('the AC did not confirm the change.') : tr(u.commandError)});
      case AcCommandStatus.success:
        leading = Icon(LucideIcons.circleCheck, size: 16, color: p.success);
        color = p.success;
        text = u.commandAckAt == null
            ? tr('Success – the AC confirmed the change.')
            : tr('Success – the AC confirmed the change {time}.', {'time': timeAgo(u.commandAckAt)});
      default:
        leading = Icon(LucideIcons.info, size: 16, color: p.muted);
        color = p.muted;
        text = tr('No command sent yet.');
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(AppRadius.button)),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Live readings
// ---------------------------------------------------------------------

class _Readings extends StatelessWidget {
  const _Readings({required this.unit, required this.shown});

  final AcUnit unit;
  final AcShownState shown;

  @override
  Widget build(BuildContext context) {
    final u = unit;
    return TileGrid(
      minTileWidth: 150,
      maxColumns: 4,
      children: [
        _ReadingTile(
          icon: LucideIcons.thermometer,
          label: tr('Room temp'),
          value: u.temperature == null ? '—' : '${u.temperature!.toStringAsFixed(1)}°C',
          caption: u.simulated ? tr('(simulated)') : tr('Live'),
        ),
        _ReadingTile(icon: modeIcon(u.mode), label: tr('Mode'), value: tr(u.mode)),
        _ReadingTile(icon: fanIcon(u.fanSpeed), label: tr('Fan speed'), value: tr(u.fanSpeed.isEmpty ? 'Auto' : u.fanSpeed)),
        _ReadingTile(
          icon: LucideIcons.clockArrowUp,
          label: tr('Last seen'),
          value: u.lastSeen == null ? tr('Never') : timeAgo(u.lastSeen),
          caption: tr(u.status),
          captionColor: acStatusColor(u.status),
        ),
      ],
    );
  }
}

class _ReadingTile extends StatelessWidget {
  const _ReadingTile({required this.icon, required this.label, required this.value, this.caption = '', this.captionColor});

  final IconData icon;
  final String label;
  final String value;
  final String caption;
  final Color? captionColor;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: p.muted),
              const SizedBox(width: 6),
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12.5))),
            ],
          ),
          const SizedBox(height: 8),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          if (caption.isNotEmpty)
            Text(caption, style: TextStyle(color: captionColor ?? p.muted, fontSize: 11.5, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Mode / fan options
// ---------------------------------------------------------------------

class _OptionsCard extends StatelessWidget {
  const _OptionsCard({
    required this.title,
    required this.icon,
    required this.options,
    required this.selected,
    required this.iconOf,
    required this.enabled,
    required this.onSelect,
  });

  final String title;
  final IconData icon;
  final List<String> options;
  final String selected;
  final IconData Function(String) iconOf;
  final bool enabled;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: title,
      icon: icon,
      child: Row(
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _OptionTile(
                icon: iconOf(options[i]),
                label: tr(options[i]),
                selected: options[i] == selected,
                onTap: enabled && options[i] != selected ? () => onSelect(options[i]) : null,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = selected ? p.accent : p.text;
    return Material(
      color: selected ? p.accentSoft : p.surfaceAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.button),
        side: BorderSide(color: selected ? p.accent : p.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.button),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          child: Column(
            children: [
              Icon(icon, size: 22, color: fg),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Last command (REQUESTED vs CONFIRMED)
// ---------------------------------------------------------------------

class _LastCommandCard extends StatelessWidget {
  const _LastCommandCard({required this.unit});
  final AcUnit unit;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final u = unit;
    if (u.commandId.isEmpty) return const SizedBox.shrink();
    final requested = [
      (u.desiredPower ?? u.power) ? tr('On') : tr('Off'),
      '${(u.desiredSetTemperature ?? u.setTemperature ?? 24).round()}°C',
      tr('Fan {speed}', {'speed': tr(u.desiredFanSpeed.isEmpty ? (u.fanSpeed.isEmpty ? 'Auto' : u.fanSpeed) : u.desiredFanSpeed)}),
      tr(u.desiredMode.isEmpty ? u.mode : u.desiredMode),
    ].join(' • ');
    final confirmed = [
      u.power ? tr('On') : tr('Off'),
      '${(u.setTemperature ?? 24).round()}°C',
      tr('Fan {speed}', {'speed': tr(u.fanSpeed.isEmpty ? 'Auto' : u.fanSpeed)}),
      tr(u.mode),
    ].join(' • ');
    return SectionCard(
      title: tr('Last command'),
      icon: LucideIcons.send,
      child: Column(
        children: [
          InfoRow(icon: LucideIcons.send, label: tr('Requested'), value: requested),
          InfoRow(icon: LucideIcons.circleCheck, label: tr('Confirmed'), value: confirmed),
          if (u.commandRequestedAt != null)
            InfoRow(icon: LucideIcons.clock, label: tr('Sent'), value: timeAgo(u.commandRequestedAt)),
          if (u.commandStatus == AcCommandStatus.failed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(tr('The confirmed values above did not change.'), style: TextStyle(color: p.muted, fontSize: 12.5)),
            ),
        ],
      ),
    );
  }
}
