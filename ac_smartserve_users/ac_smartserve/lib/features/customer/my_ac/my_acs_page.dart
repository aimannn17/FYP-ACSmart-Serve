import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/my_ac/widgets/ac_connection_badge.dart';
import 'package:ac_smartserve/features/customer/my_ac/iot_control_screen.dart';

// =====================================================
// MY AIR CONDITIONERS
// The customer's own units (query: ownerId == my uid). Add, edit the
// name / location / brand, or remove a unit. Values shown are the
// CONFIRMED values (what the AC, or the simulator, reported).
// =====================================================

class MyAcsPage extends StatelessWidget {
  const MyAcsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AcUnit>>(
      stream: AcControlService.ownedBy(currentUid),
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final units = snap.data!;
        return PageBody(
          children: [
            PageHeader(
              title: tr('My Air Conditioners'),
              subtitle: units.isEmpty ? tr('Add your AC units to control them and pick them when booking.') : tr('{n} unit(s)', {'n': units.length}),
              trailing: FilledButton.icon(
                onPressed: () => showAcEditDialog(context),
                icon: const Icon(LucideIcons.plus),
                label: Text(tr('Add AC')),
              ),
            ),
            NoticeBox(
              icon: LucideIcons.flaskConical,
              color: AppColors.statusRefunded,
              text: tr('New units are SIMULATED: no real AC is connected yet, so the app pretends to be the AC when you use IoT Control.'),
            ),
            const SizedBox(height: 14),
            if (units.isEmpty)
              EmptyState(
                icon: LucideIcons.snowflake,
                title: tr('No air conditioners yet'),
                message: tr('Tap "Add AC" to add your first unit.'),
                action: FilledButton.icon(
                  onPressed: () => showAcEditDialog(context),
                  icon: const Icon(LucideIcons.plus),
                  label: Text(tr('Add AC')),
                ),
              )
            else
              for (final u in units) _AcCard(unit: u),
          ],
        );
      },
    );
  }
}

class _AcCard extends StatelessWidget {
  const _AcCard({required this.unit});
  final AcUnit unit;

  Future<void> _remove(BuildContext context) async {
    final ok = await confirmDialog(
      context,
      title: tr('Remove {name}?', {'name': unit.name}),
      message: tr('This AC will be removed from your list. Your past service requests are kept.'),
      confirmText: tr('Remove'),
      danger: true,
    );
    if (!ok || !context.mounted) return;
    await runWithFeedback(context, () => AcControlService.removeUnit(unit.id), success: tr('{name} removed.', {'name': unit.name}));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final u = unit;
    final details = [if (u.location.isNotEmpty) u.location, if (u.brand.isNotEmpty) u.brand].join(' • ');
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBox(LucideIcons.airVent, color: u.power ? p.accent : p.muted, size: 44),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                    if (details.isNotEmpty) Text(details, style: TextStyle(color: p.muted, fontSize: 13)),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: tr('More'),
                icon: const Icon(LucideIcons.ellipsisVertical),
                onSelected: (v) {
                  if (v == 'edit') showAcEditDialog(context, unit: u);
                  if (v == 'remove') _remove(context);
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
                  PopupMenuItem(value: 'remove', child: Text(tr('Remove'))),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: 6,
            children: [
              AcConnectionBadge(u),
              StatusBadge(u.status, color: acStatusColor(u.status)),
              if (u.isPending) StatusBadge('Command pending', color: AppColors.warning, icon: LucideIcons.hourglass),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Container(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            decoration: BoxDecoration(color: p.surfaceAlt, borderRadius: BorderRadius.circular(AppRadius.button)),
            child: Row(
              children: [
                _metric(context, tr('Power'), u.power ? tr('On') : tr('Off')),
                _metric(context, tr('Set'), u.setTemperature == null ? '–' : '${u.setTemperature!.round()}°C'),
                _metric(context, tr('Room'), u.temperature == null ? '–' : '${u.temperature!.toStringAsFixed(1)}°C'),
                _metric(context, tr('Last seen'), u.lastSeen == null ? tr('never') : timeAgo(u.lastSeen)),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppButton(
            label: tr('Control'),
            icon: LucideIcons.slidersHorizontal,
            expand: true,
            onPressed: () {
              // IoT Control opens with this unit already chosen.
              iotSelectedUnitId.value = u.id;
              RoleShell.go(context, CustomerMenu.iot);
            },
          ),
        ],
      ),
    );
  }

  Widget _metric(BuildContext context, String label, String value) {
    final p = context.palette;
    return Expanded(
      child: Column(
        children: [
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12)),
        ],
      ),
    );
  }
}
/// Add (unit == null) or edit an AC's name, location and brand.
Future<void> showAcEditDialog(BuildContext context, {AcUnit? unit}) {
  return showDialog<void>(context: context, builder: (_) => _AcEditDialog(unit: unit));
}

class _AcEditDialog extends StatefulWidget {
  const _AcEditDialog({this.unit});
  final AcUnit? unit;

  @override
  State<_AcEditDialog> createState() => _AcEditDialogState();
}

class _AcEditDialogState extends State<_AcEditDialog> {
  late final _name = TextEditingController(text: widget.unit?.name ?? '');
  late final _location = TextEditingController(text: widget.unit?.location ?? '');
  late final _brand = TextEditingController(text: widget.unit?.brand ?? '');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _location.dispose();
    _brand.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = tr('Please give the AC a name.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.unit == null) {
        await AcControlService.addUnit(await Actor.current(), name: _name.text, location: _location.text, brand: _brand.text);
      } else {
        await AcControlService.updateUnitInfo(widget.unit!.id, name: _name.text, location: _location.text, brand: _brand.text);
      }
      if (!mounted) return;
      Navigator.pop(context);
      showSnack(context, widget.unit == null ? tr('AC added.') : tr('AC updated.'));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.unit == null ? tr('Add air conditioner') : tr('Edit {name}', {'name': widget.unit!.name})),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                autofocus: widget.unit == null,
                maxLength: 40,
                decoration: InputDecoration(labelText: tr('Name'), hintText: tr('e.g. Living Room AC')),
              ),
              TextField(
                controller: _location,
                maxLength: 60,
                decoration: InputDecoration(labelText: tr('Location (optional)'), hintText: tr('e.g. Ground floor')),
              ),
              TextField(
                controller: _brand,
                maxLength: 40,
                decoration: InputDecoration(labelText: tr('Brand / model (optional)'), hintText: tr('e.g. Daikin 1.5HP')),
              ),
              if (widget.unit == null)
                Text(
                  tr('The new unit is simulated until a real device is connected.'),
                  style: TextStyle(color: context.palette.muted, fontSize: 12),
                ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: AppColors.danger)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(widget.unit == null ? tr('Add') : tr('Save')),
        ),
      ],
    );
  }
}
