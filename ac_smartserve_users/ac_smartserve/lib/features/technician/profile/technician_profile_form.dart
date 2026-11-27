import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

// =====================================================
// TECHNICIAN PROFILE FORM
// Phone, skills and service areas (and the name, in Settings).
// Used on the approval screen (so the admin has good information) and
// in Settings. Saving uses:
//   AccountService.updateProfile       -> users/{uid} (+ technician card name/phone)
//   TechnicianService.updateWorkProfile -> technicians/{uid} skills + areas
// =====================================================

class TechnicianProfileForm extends StatefulWidget {
  const TechnicianProfileForm({
    super.key,
    required this.uid,
    required this.profile,
    this.initialName = '',
    this.initialPhone = '',
    this.showName = false,
  });

  final String uid;
  final TechnicianProfile profile;
  final String initialName;

  /// Phone from the users doc (used if the technician card has none).
  final String initialPhone;
  final bool showName;

  @override
  State<TechnicianProfileForm> createState() => _TechnicianProfileFormState();
}

class _TechnicianProfileFormState extends State<TechnicianProfileForm> {
  late final _name = TextEditingController(text: widget.initialName.isNotEmpty ? widget.initialName : widget.profile.name);
  late final _phone = TextEditingController(text: widget.profile.phone.isNotEmpty ? widget.profile.phone : widget.initialPhone);
  final _areaInput = TextEditingController();
  late final Set<String> _skills = {...widget.profile.skills};
  late final List<String> _areas = [...widget.profile.serviceAreas];
  bool _saving = false;
  String? _error;

  static const int _maxAreas = 15;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _areaInput.dispose();
    super.dispose();
  }

  void _addArea() {
    final text = _areaInput.text.trim();
    if (text.isEmpty) return;
    if (text.length > 40) {
      setState(() => _error = tr('Please keep each area name under 40 letters.'));
      return;
    }
    if (_areas.any((a) => a.toLowerCase() == text.toLowerCase())) {
      _areaInput.clear();
      return;
    }
    if (_areas.length >= _maxAreas) {
      setState(() => _error = tr('You can add up to {max} areas.', {'max': _maxAreas}));
      return;
    }
    setState(() {
      _areas.add(text);
      _areaInput.clear();
      _error = null;
    });
  }

  /// Malaysian style numbers like 012-3456789 or +60 12 345 6789.
  bool _phoneLooksValid(String p) {
    final digits = p.replaceAll(RegExp(r'[^0-9]'), '');
    return RegExp(r'^[0-9+\-\s()]+$').hasMatch(p) && digits.length >= 9 && digits.length <= 15;
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    _error = null;
    if (widget.showName && name.isEmpty) {
      setState(() => _error = tr('Name cannot be empty.'));
      return;
    }
    if (phone.isNotEmpty && !_phoneLooksValid(phone)) {
      setState(() => _error = tr('That phone number does not look right (e.g. 012-3456789).'));
      return;
    }
    // Add whatever is still typed in the area box.
    if (_areaInput.text.trim().isNotEmpty) {
      _addArea();
      if (_error != null) return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    await runWithFeedback(
      context,
      () async {
        await AccountService.updateProfile(widget.uid, name: widget.showName ? name : null, phone: phone);
        await TechnicianService.updateWorkProfile(
          widget.uid,
          // Keep the same order as the options list.
          skills: technicianSkillOptions.where(_skills.contains).toList(),
          serviceAreas: List<String>.from(_areas),
        );
      },
      success: tr('Profile saved'),
    );
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showName) ...[
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: tr('Full name'), prefixIcon: const Icon(LucideIcons.user)),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(
            labelText: tr('Phone number'),
            hintText: tr('e.g. 012-3456789'),
            prefixIcon: const Icon(LucideIcons.phone),
          ),
        ),
        const SizedBox(height: 18),
        Text(tr('Skills'), style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(tr('Choose what you can do. The admin uses this when giving out jobs.'), style: TextStyle(color: g.muted, fontSize: 12)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in technicianSkillOptions)
              FilterChip(
                label: Text(tr(s)),
                selected: _skills.contains(s),
                onSelected: _saving
                    ? null
                    : (on) => setState(() {
                          if (on) {
                            _skills.add(s);
                          } else {
                            _skills.remove(s);
                          }
                        }),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Text(tr('Service areas'), style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(tr('Towns or areas you can travel to (e.g. Shah Alam, Klang).'), style: TextStyle(color: g.muted, fontSize: 12)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _areaInput,
                textCapitalization: TextCapitalization.words,
                onSubmitted: (_) => _addArea(),
                decoration: InputDecoration(hintText: tr('Add an area'), prefixIcon: const Icon(LucideIcons.mapPin), isDense: true),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(onPressed: _saving ? null : _addArea, icon: const Icon(LucideIcons.plus), tooltip: tr('Add area')),
          ],
        ),
        const SizedBox(height: 8),
        if (_areas.isEmpty)
          Text(tr('No areas added yet.'), style: TextStyle(color: g.muted, fontSize: 13))
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final a in _areas)
                InputChip(
                  label: Text(a),
                  onDeleted: _saving ? null : () => setState(() => _areas.remove(a)),
                ),
            ],
          ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(color: AppColors.danger)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
              : const Icon(LucideIcons.save),
          label: Text(_saving ? tr('Saving...') : tr('Save profile')),
        ),
      ],
    );
  }
}
