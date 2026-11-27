import 'dart:async';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/care_helpers.dart';

// =====================================================
// AC CARE PLANS EDITOR (Settings → AC Care Plans)
// Edits settings/plans: the ONE place the prices and benefits live.
// The phone app, the security rules and the payment server all read
// this document. Money is saved in sen (RM15.00 = 1500); the boxes
// show RM. CareSettings.problems() checks the values before saving.
// =====================================================

class CarePlansEditor extends StatefulWidget {
  const CarePlansEditor({super.key});

  @override
  State<CarePlansEditor> createState() => _CarePlansEditorState();
}

/// The text boxes and switches of one plan.
class _PlanFields {
  _PlanFields(this.id);

  final String id;
  final name = TextEditingController();
  final price = TextEditingController();
  final freeServices = TextEditingController();
  final discount = TextEditingController();
  final reServiceDays = TextEditingController();
  final intervalMonths = TextEditingController();
  int priority = 0;
  bool freeTransport = false;
  bool sameTechnician = false;
  bool gasCheck = false;
  bool detailedHistory = false;
  bool fastVisitTarget = false;

  void load(CarePlan p) {
    name.text = p.name;
    price.text = senToRmText(p.priceSen);
    freeServices.text = '${p.freeServicesPerYear}';
    discount.text = '${p.discountPercent}';
    reServiceDays.text = '${p.reServiceDays}';
    intervalMonths.text = '${p.intervalMonths}';
    priority = p.priority;
    freeTransport = p.freeTransport;
    sameTechnician = p.sameTechnician;
    gasCheck = p.gasCheck;
    detailedHistory = p.detailedHistory;
    fastVisitTarget = p.fastVisitTarget;
  }

  /// null when a box does not hold a number (the reason goes to [errors]).
  CarePlan? toPlan(CarePlan base, List<String> errors) {
    final label = name.text.trim().isEmpty ? tierLabel(id) : name.text.trim();
    int? whole(TextEditingController c, String what) {
      final v = int.tryParse(c.text.trim());
      if (v == null) errors.add('$label: $what must be a whole number.');
      return v;
    }

    final priceSen = parseRmToSen(price.text);
    if (priceSen == null) errors.add('$label: the monthly price is not a valid amount (example: 25 or 25.50).');
    final free = whole(freeServices, 'free services per year');
    final pct = whole(discount, 'the discount');
    final days = whole(reServiceDays, 're-service days');
    final months = whole(intervalMonths, 'the maintenance interval');
    if (priceSen == null || free == null || pct == null || days == null || months == null) return null;
    return base.copyWith(
      name: name.text.trim(),
      priceSen: priceSen,
      freeServicesPerYear: free,
      discountPercent: pct,
      reServiceDays: days,
      intervalMonths: months,
      priority: priority,
      freeTransport: freeTransport,
      sameTechnician: sameTechnician,
      gasCheck: gasCheck,
      detailedHistory: detailedHistory,
      fastVisitTarget: fastVisitTarget,
    );
  }

  void dispose() {
    for (final c in [name, price, freeServices, discount, reServiceDays, intervalMonths]) {
      c.dispose();
    }
  }
}

/// The customer-facing terms, in the order CareTerms.sections uses.
const List<String> _termKeys = ['generalService', 'exclusions', 'allowance', 'discount', 'reService', 'priority', 'renewal'];
const Map<String, String> _termTitles = {
  'generalService': 'What a free general service includes',
  'exclusions': 'Not included (charged separately)',
  'allowance': 'Free services each year',
  'discount': 'Plan discount',
  'reService': 'Workmanship re-service',
  'priority': 'Booking priority',
  'renewal': 'Payment and renewal',
};

class _CarePlansEditorState extends State<CarePlansEditor> {
  final Map<String, _PlanFields> _plans = {for (final id in PlanIds.all) id: _PlanFields(id)};
  final _generalFee = TextEditingController();
  final _transportFee = TextEditingController();
  final _maxUnits = TextEditingController();
  final _renewDays = TextEditingController();
  final Map<String, TextEditingController> _terms = {for (final k in _termKeys) k: TextEditingController()};
  final Set<String> _states = {};

  StreamSubscription<CareSettings>? _sub;
  CareSettings? _latest;
  Object? _loadError;
  bool _loaded = false;
  bool _saving = false;
  List<String> _problems = const [];

  /// Changes each time the form is (re)filled, so the dropdowns show
  /// the new value.
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _sub = CareService.watchSettings().listen(
      (s) {
        if (!mounted) return;
        setState(() {
          _latest = s;
          _loadError = null;
          // Fill the boxes once; after that the admin's typing wins.
          if (!_loaded) {
            _fill(s);
            _loaded = true;
          }
        });
      },
      onError: (Object e) {
        if (mounted) setState(() => _loadError = e);
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final p in _plans.values) {
      p.dispose();
    }
    for (final c in [_generalFee, _transportFee, _maxUnits, _renewDays, ..._terms.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(CareSettings s) {
    for (final id in PlanIds.all) {
      final plan = s.plan(id) ?? CareSettings.defaults.plan(id);
      if (plan != null) _plans[id]!.load(plan);
    }
    _generalFee.text = senToRmText(s.generalServiceFeeSen);
    _transportFee.text = senToRmText(s.transportFeeSen);
    _maxUnits.text = '${s.maxUnits}';
    _renewDays.text = '${s.renewDays}';
    final t = s.terms.toMap();
    for (final k in _termKeys) {
      _terms[k]!.text = asText(t[k]);
    }
    _states
      ..clear()
      ..addAll(s.serviceAreaStates);
    _problems = const [];
    _version++;
  }

  /// The settings in the form, or null with the reasons in [errors].
  CareSettings? _collect(List<String> errors) {
    final base = _latest ?? CareSettings.defaults;
    final plans = <String, CarePlan>{};
    for (final id in PlanIds.all) {
      final p = _plans[id]!.toPlan(base.plan(id) ?? CareSettings.defaults.plan(id)!, errors);
      if (p != null) plans[id] = p;
    }
    final general = parseRmToSen(_generalFee.text);
    if (general == null) errors.add('The general service fee is not a valid amount (example: 80 or 80.50).');
    final transport = parseRmToSen(_transportFee.text);
    if (transport == null) errors.add('The transport fee is not a valid amount (example: 30).');
    final maxUnits = int.tryParse(_maxUnits.text.trim());
    if (maxUnits == null) errors.add('Most AC units per plan must be a whole number.');
    final renewDays = int.tryParse(_renewDays.text.trim());
    if (renewDays == null) errors.add('Days per paid period must be a whole number.');
    for (final k in _termKeys) {
      if (_terms[k]!.text.trim().isEmpty) errors.add('Terms: "${_termTitles[k]}" cannot be empty.');
    }
    if (errors.isNotEmpty) return null;
    String term(String k) => _terms[k]!.text.trim();
    return base.copyWith(
      plans: plans,
      generalServiceFeeSen: general,
      transportFeeSen: transport,
      // Same order as the address form list.
      serviceAreaStates: [for (final s in malaysianStates) if (_states.contains(s)) s],
      maxUnits: maxUnits,
      renewDays: renewDays,
      terms: CareTerms(
        generalService: term('generalService'),
        exclusions: term('exclusions'),
        reService: term('reService'),
        allowance: term('allowance'),
        priority: term('priority'),
        discount: term('discount'),
        renewal: term('renewal'),
      ),
    );
  }

  Future<void> _save() async {
    final errors = <String>[];
    final settings = _collect(errors);
    final problems = settings == null ? errors : settings.problems();
    setState(() => _problems = problems);
    if (settings == null || problems.isNotEmpty) {
      showSnack(context, 'Please fix the problems shown in red first.', error: true);
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Save the AC Care plan settings?',
      message:
          'New prices and benefits are used straight away for new payments, new bookings and new final quotations. '
          'Months that are already paid and quotations already made are not changed.',
      confirmText: 'Save plans',
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      final admin = await Actor.current();
      await CareService.saveSettings(admin, settings);
      if (mounted) showSnack(context, 'AC Care plan settings saved.');
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _box(
    TextEditingController c,
    String label, {
    double width = 190,
    String? prefix,
    String? suffix,
    String? helper,
    bool money = false,
    bool number = true,
  }) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: c,
        enabled: !_saving,
        keyboardType: number ? TextInputType.numberWithOptions(decimal: money) : TextInputType.text,
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          prefixText: prefix,
          suffixText: suffix,
          helperText: helper,
        ),
      ),
    );
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged) => FilterChip(
    label: Text(label),
    selected: value,
    onSelected: _saving ? null : (v) => setState(() => onChanged(v)),
  );

  Widget _planBlock(_PlanFields f) {
    final g = context.palette;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: planColor(f.id).withValues(alpha: 0.45)),
        color: planColor(f.id).withValues(alpha: 0.05),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusBadge(tierLabel(f.id), color: planColor(f.id), icon: planIcon(f.id)),
              const SizedBox(width: 10),
              Text('plan id: ${f.id}', style: TextStyle(color: g.muted, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _box(f.name, 'Plan name', width: 220, number: false),
              _box(f.price, 'Monthly price', prefix: 'RM ', helper: 'per AC unit, per month', money: true),
              _box(f.freeServices, 'Free general services', helper: 'per AC unit, per year'),
              _box(f.discount, 'Discount', suffix: '%', helper: 'on repair labour + parts', width: 170),
              _box(f.reServiceDays, 'Re-service period', suffix: 'days', helper: 'free workmanship re-service'),
              _box(f.intervalMonths, 'Maintenance every', suffix: 'months', helper: 'reminder interval'),
              SizedBox(
                width: 210,
                child: DropdownButtonFormField<int>(
                  key: ValueKey('priority-${f.id}-$_version'),
                  initialValue: f.priority.clamp(0, 2),
                  isExpanded: true,
                  decoration: const InputDecoration(isDense: true, labelText: 'Booking priority'),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('0 – Normal queue')),
                    DropdownMenuItem(value: 1, child: Text('1 – Priority')),
                    DropdownMenuItem(value: 2, child: Text('2 – Highest priority')),
                  ],
                  onChanged: _saving ? null : (v) => setState(() => f.priority = v ?? 0),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _toggle('Free transport (inside service area)', f.freeTransport, (v) => f.freeTransport = v),
              _toggle('Same technician when available', f.sameTechnician, (v) => f.sameTechnician = v),
              _toggle('Gas pressure & leak check', f.gasCheck, (v) => f.gasCheck = v),
              _toggle('Detailed service history', f.detailedHistory, (v) => f.detailedHistory = v),
              _toggle('Same / next day visit target', f.fastVisitTarget, (v) => f.fastVisitTarget = v),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    if (!_loaded) {
      return _loadError != null ? ErrorState(_loadError) : const LoadingView();
    }
    final saved = _latest;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Prices and benefits of the plans. The phone app, the final quotation and the payment server all use '
          'these values. Money is in RM.',
          style: TextStyle(color: g.muted, fontSize: 12),
        ),
        if (saved != null && !saved.exists) ...[
          const SizedBox(height: 10),
          const NoticeBox(
            icon: LucideIcons.triangleAlert,
            color: AppColors.warning,
            text:
                'The plans are not saved in the database yet, so the default values are shown. '
                'Technicians cannot complete jobs until the plans are saved. Press "Save plans".',
          ),
        ],
        const SizedBox(height: 14),
        for (final id in PlanIds.all) _planBlock(_plans[id]!),
        const SizedBox(height: 6),
        const Text('For all plans', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            _box(
              _generalFee,
              'General service fee',
              prefix: 'RM ',
              helper: 'one AC unit (free service covers this)',
              money: true,
              width: 240,
            ),
            _box(_transportFee, 'Transport fee', prefix: 'RM ', helper: 'one job', money: true),
            _box(_maxUnits, 'Most AC units per plan', helper: '1 to 10'),
            _box(_renewDays, 'Days per paid period', suffix: 'days', helper: '28 to 31 (one month)'),
          ],
        ),
        const SizedBox(height: 14),
        const Text('Free transport area (states)', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          'Free transport applies only when the service address is in one of these states.',
          style: TextStyle(color: g.muted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in malaysianStates)
              FilterChip(
                label: Text(s),
                selected: _states.contains(s),
                onSelected: _saving ? null : (v) => setState(() => v ? _states.add(s) : _states.remove(s)),
              ),
          ],
        ),
        if (_states.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'No state chosen: free transport will never apply.',
              style: TextStyle(color: AppColors.warning, fontSize: 12),
            ),
          ),
        const SizedBox(height: 10),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(LucideIcons.gavel),
          title: const Text('Plan terms shown to customers'),
          subtitle: const Text('Saved in English.'),
          children: [
            for (final k in _termKeys)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: _terms[k],
                  enabled: !_saving,
                  minLines: 2,
                  maxLines: 6,
                  maxLength: 1500,
                  decoration: InputDecoration(labelText: _termTitles[k], alignLabelWithHint: true),
                ),
              ),
          ],
        ),
        if (_problems.isNotEmpty) ...[
          const SizedBox(height: 8),
          NoticeBox(icon: LucideIcons.circleAlert, color: AppColors.danger, text: _problems.join('\n')),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(LucideIcons.save, size: 18),
              label: const Text('Save plans'),
            ),
            OutlinedButton.icon(
              onPressed: _saving || saved == null ? null : () => setState(() => _fill(saved)),
              icon: const Icon(LucideIcons.undo2, size: 18),
              label: const Text('Undo my changes'),
            ),
            TextButton.icon(
              onPressed: _saving ? null : () => setState(() => _fill(CareSettings.defaults)),
              icon: const Icon(LucideIcons.rotateCcw, size: 18),
              label: const Text('Fill in the default values'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '"Fill in the default values" only changes the boxes. Nothing is saved until you press "Save plans".',
          style: TextStyle(color: g.muted, fontSize: 12),
        ),
      ],
    );
  }
}
