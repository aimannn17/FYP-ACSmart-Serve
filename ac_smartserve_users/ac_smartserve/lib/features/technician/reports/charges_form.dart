import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// =====================================================
// FINAL QUOTATION FORM (technician, "Complete Service")
// The technician enters what was done and what it costs:
//   general service (how many AC units, at the admin's price),
//   repair labour, spare parts (up to 8), gas top-up, one other charge,
//   and whether the transport fee applies.
// The plan benefits are NOT typed in: QuoteCalculator works them out
// from the customer's real subscription, and the security rules check
// the same calculation when the job is submitted.
// =====================================================

/// "12", "12.5", "RM12.50", "1,250" -> sen. Empty = 0. null = not a
/// valid amount.
int? parseRM(String text) {
  final t = text.trim().replaceAll(RegExp(r'^RM', caseSensitive: false), '').replaceAll(',', '').trim();
  if (t.isEmpty) return 0;
  if (!RegExp(r'^\d{1,6}(\.\d{0,2})?$').hasMatch(t)) return null;
  final parts = t.split('.');
  final ringgit = int.parse(parts[0]);
  final cents = parts.length > 1 && parts[1].isNotEmpty ? int.parse(parts[1].padRight(2, '0')) : 0;
  return ringgit * 100 + cents;
}

/// Only digits and one dot, at most 2 decimals.
final List<TextInputFormatter> moneyInput = [
  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
  TextInputFormatter.withFunction((oldValue, newValue) =>
      RegExp(r'^\d{0,6}(\.\d{0,2})?$').hasMatch(newValue.text) ? newValue : oldValue),
];

class _PartRow {
  final description = TextEditingController();
  final qty = TextEditingController(text: '1');
  final unit = TextEditingController();

  void dispose() {
    description.dispose();
    qty.dispose();
    unit.dispose();
  }
}

/// Holds what the technician typed and turns it into a [QuoteInput].
class ChargesController extends ChangeNotifier {
  ChargesController() {
    for (final c in [labour, labourNote, gas, gasNote, other, otherNote]) {
      c.addListener(notifyListeners);
    }
  }

  int _generalQty = 0;
  int get generalQty => _generalQty;
  set generalQty(int v) {
    _generalQty = v.clamp(0, QuoteLimits.maxGeneralQty);
    notifyListeners();
  }

  bool _transport = false;
  bool get transport => _transport;
  set transport(bool v) {
    _transport = v;
    notifyListeners();
  }

  final labour = TextEditingController();
  final labourNote = TextEditingController();
  final gas = TextEditingController();
  final gasNote = TextEditingController();
  final other = TextEditingController();
  final otherNote = TextEditingController();
  final List<_PartRow> _parts = [];

  int get partCount => _parts.length;

  void addPart() {
    if (_parts.length >= QuoteLimits.maxParts) return;
    final row = _PartRow();
    for (final c in [row.description, row.qty, row.unit]) {
      c.addListener(notifyListeners);
    }
    _parts.add(row);
    notifyListeners();
  }

  void removePart(int i) {
    _parts.removeAt(i).dispose();
    notifyListeners();
  }

  /// English problems with the typed numbers (empty = fine).
  List<String> numberProblems() => <String>{
        for (final c in [labour, gas, other])
          if (parseRM(c.text) == null) 'Enter amounts like 45 or 45.50.',
        for (final p in _parts) ...[
          if (parseRM(p.unit.text) == null) 'Enter amounts like 45 or 45.50.',
          if (int.tryParse(p.qty.text.trim()) == null) 'Quantity must be 1 to 99.',
        ],
      }.toList();

  /// The charges, with the general service at the admin's price.
  QuoteInput input(int generalUnitSen) => QuoteInput(
        generalQty: _generalQty,
        generalUnitSen: generalUnitSen,
        labourSen: parseRM(labour.text) ?? 0,
        labourNote: labourNote.text.trim(),
        parts: [
          for (final p in _parts)
            QuotePart(
              description: p.description.text.trim(),
              qty: int.tryParse(p.qty.text.trim()) ?? 0,
              unitSen: parseRM(p.unit.text) ?? 0,
            ),
        ],
        gasSen: parseRM(gas.text) ?? 0,
        gasNote: gasNote.text.trim(),
        otherSen: parseRM(other.text) ?? 0,
        otherNote: otherNote.text.trim(),
        transportApplies: _transport,
      );

  @override
  void dispose() {
    for (final c in [labour, labourNote, gas, gasNote, other, otherNote]) {
      c.dispose();
    }
    for (final p in _parts) {
      p.dispose();
    }
    super.dispose();
  }
}

class ChargesForm extends StatelessWidget {
  const ChargesForm({super.key, required this.controller, required this.settings, required this.enabled});

  final ChargesController controller;
  final CareSettings settings;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final c = controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ---------------- general service ----------------
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('General service'), style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      tr('{price} per AC unit (set by the admin)', {'price': formatRM(settings.generalServiceFeeSen)}),
                      style: TextStyle(color: g.muted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Less'),
                onPressed: enabled && c.generalQty > 0 ? () => c.generalQty = c.generalQty - 1 : null,
                icon: const Icon(LucideIcons.circleMinus),
              ),
              SizedBox(
                width: 28,
                child: Text('${c.generalQty}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                tooltip: tr('More'),
                onPressed: enabled && c.generalQty < QuoteLimits.maxGeneralQty ? () => c.generalQty = c.generalQty + 1 : null,
                icon: const Icon(LucideIcons.circlePlus),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // ---------------- labour ----------------
          _amountRow(context, c.labour, c.labourNote, tr('Repair labour (RM)'), tr('What was repaired')),
          const SizedBox(height: 14),

          // ---------------- spare parts ----------------
          Text(tr('Spare parts used'), style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          for (var i = 0; i < c.partCount; i++) _partRow(context, i),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: enabled && c.partCount < QuoteLimits.maxParts ? c.addPart : null,
              icon: const Icon(LucideIcons.plus),
              label: Text(c.partCount == 0 ? tr('Add a spare part') : tr('Add another spare part')),
            ),
          ),
          const SizedBox(height: 8),

          // ---------------- gas / other ----------------
          _amountRow(context, c.gas, c.gasNote, tr('Gas (refrigerant) top-up (RM)'), tr('Gas type / amount')),
          const SizedBox(height: 14),
          _amountRow(context, c.other, c.otherNote, tr('Other charge (RM)'), tr('What it is for (needed if there is a charge)')),
          const SizedBox(height: 8),

          // ---------------- transport ----------------
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: c.transport,
            onChanged: enabled ? (v) => c.transport = v : null,
            title: Text(tr('Transport fee')),
            subtitle: Text(tr('{fee} for this job. Free for plans with free transport inside the service area.',
                {'fee': formatRM(settings.transportFeeSen)})),
          ),
        ],
      ),
    );
  }

  Widget _amountRow(BuildContext context, TextEditingController amount, TextEditingController note, String label, String noteLabel) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 130,
          child: TextField(
            controller: amount,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: moneyInput,
            decoration: InputDecoration(labelText: label, prefixText: 'RM '),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: note,
            enabled: enabled,
            maxLength: QuoteLimits.maxText,
            decoration: InputDecoration(labelText: noteLabel, counterText: ''),
          ),
        ),
      ],
    );
  }

  Widget _partRow(BuildContext context, int i) {
    final row = controller._parts[i];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: TextField(
              controller: row.description,
              enabled: enabled,
              maxLength: QuoteLimits.maxText,
              decoration: InputDecoration(labelText: tr('Spare part'), counterText: ''),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 56,
            child: TextField(
              controller: row.qty,
              enabled: enabled,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
              decoration: InputDecoration(labelText: tr('Qty')),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 100,
            child: TextField(
              controller: row.unit,
              enabled: enabled,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: moneyInput,
              decoration: InputDecoration(labelText: tr('Price each'), prefixText: 'RM '),
            ),
          ),
          IconButton(
            tooltip: tr('Remove'),
            onPressed: enabled ? () => controller.removePart(i) : null,
            icon: const Icon(LucideIcons.trash2, color: AppColors.danger),
          ),
        ],
      ),
    );
  }
}
