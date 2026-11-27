import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/my_ac/iot_control_screen.dart';
import 'package:ac_smartserve/features/customer/my_ac/widgets/ac_visuals.dart';

/// Home page card for the customer's air conditioner: live status,
/// temperatures, mode / fan, and a power button. The full controls are
/// on the IoT Control page.
class HomeAcCard extends StatefulWidget {
  const HomeAcCard({super.key, required this.units});

  final List<AcUnit> units;

  @override
  State<HomeAcCard> createState() => _HomeAcCardState();
}

class _HomeAcCardState extends State<HomeAcCard> {
  bool _sending = false;

  Future<void> _togglePower(AcUnit u, bool on) async {
    setState(() => _sending = true);
    try {
      await AcControlService.sendCommand(u, power: on);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _openControls(AcUnit u) {
    iotSelectedUnitId.value = u.id;
    RoleShell.go(context, CustomerMenu.iot);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final units = widget.units;
    if (units.isEmpty) {
      return AppCard(
        onTap: () => RoleShell.go(context, CustomerMenu.myAcs),
        child: Row(
          children: [
            const IconBox(LucideIcons.airVent, size: 48),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Add your first air conditioner'), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                  const SizedBox(height: 2),
                  Text(tr('Add your AC to see its status and control it from the app.'), style: TextStyle(color: p.muted, fontSize: 13)),
                ],
              ),
            ),
            Icon(LucideIcons.chevronRight, color: p.muted, size: 18),
          ],
        ),
      );
    }

    final u = units.firstWhere((x) => x.id == iotSelectedUnitId.value, orElse: () => units.first);
    final shown = AcShownState(u);
    final conn = AcConnection.of(u);
    final busy = u.isPending || _sending;
    final canSend = !busy && AcConnection.canControl(u);

    return AppCard(
      radius: AppRadius.large,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBox(LucideIcons.airVent, color: shown.power ? p.accent : p.muted),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                    StatusDot(label: tr(conn.label), color: conn.color),
                  ],
                ),
              ),
              if (busy)
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Switch(value: shown.power, onChanged: canSend ? (v) => _togglePower(u, v) : null),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shown.power ? '${shown.setTemp}°C' : tr('Off'),
                      style: TextStyle(
                        fontSize: 40,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -1.5,
                        color: shown.power ? p.text : p.muted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(tr('Set temperature'), style: TextStyle(color: p.muted, fontSize: 12.5)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    children: [
                      Icon(LucideIcons.thermometer, size: 16, color: p.muted),
                      const SizedBox(width: 4),
                      Text(
                        u.temperature == null ? '—' : '${u.temperature!.toStringAsFixed(1)}°C',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  Text(tr('Room temp'), style: TextStyle(color: p.muted, fontSize: 12.5)),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _Pill(icon: modeIcon(shown.mode), text: tr(shown.mode)),
              _Pill(icon: fanIcon(shown.fan), text: tr('Fan {speed}', {'speed': tr(shown.fan)})),
              _Pill(icon: LucideIcons.thermometerSnowflake, text: tr(coolingLevelLabel(shown.setTemp))),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: AppButton(
                  label: tr('Open controls'),
                  icon: LucideIcons.slidersHorizontal,
                  onPressed: () => _openControls(u),
                ),
              ),
              if (units.length > 1) ...[
                const SizedBox(width: AppSpacing.sm),
                AppButton.secondary(
                  label: tr('All ACs ({n})', {'n': units.length}),
                  onPressed: () => RoleShell.go(context, CustomerMenu.myAcs),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: p.surfaceAlt, borderRadius: BorderRadius.circular(AppRadius.pill), border: Border.all(color: p.border)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: p.accent),
          const SizedBox(width: 6),
          Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}
