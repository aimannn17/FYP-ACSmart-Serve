import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/location/location_lookup.dart';
import 'package:ac_smartserve/features/location/location_picker_screen.dart';

// =====================================================
// ADDRESS FORM (service location)
// Used by: Create Account (customers), Settings → Profile and Book
// Service. The customer can
//   * type the address (house no., street, area, postcode, city, state),
//   * press "Use my current location" (GPS) or "Choose on map": the map
//     opens so they can move the pin onto the house, then the address
//     parts that OpenStreetMap knows are filled in to check and edit.
// Required parts are checked by ServiceAddress.problems().
// =====================================================

class AddressFormController extends ChangeNotifier {
  AddressFormController([ServiceAddress initial = ServiceAddress.empty]) {
    set(initial);
    for (final c in [unit, street, area, postcode, city]) {
      c.addListener(notifyListeners);
    }
  }

  final unit = TextEditingController();
  final street = TextEditingController();
  final area = TextEditingController();
  final postcode = TextEditingController();
  final city = TextEditingController();
  String state = '';
  double? latitude;
  double? longitude;

  /// Errors show only after the first "Save" / "Continue" press.
  bool showErrors = false;

  /// True when this was filled from an old one-line address.
  bool fromOldText = false;

  ServiceAddress get value => ServiceAddress(
        unit: unit.text,
        street: street.text,
        area: area.text,
        postcode: postcode.text,
        city: city.text,
        state: state,
        latitude: latitude,
        longitude: longitude,
      );

  void set(ServiceAddress a) {
    unit.text = a.unit;
    street.text = a.street;
    area.text = a.area;
    postcode.text = a.postcode;
    city.text = a.city;
    state = malaysianStates.contains(a.state) ? a.state : '';
    latitude = a.latitude;
    longitude = a.longitude;
    fromOldText = a.isOldOneLine;
    notifyListeners();
  }

  void setState(String value) {
    state = value;
    notifyListeners();
  }

  void clearPin() {
    latitude = null;
    longitude = null;
    notifyListeners();
  }

  /// Shows the errors and returns true when the address is complete.
  bool validate() {
    showErrors = true;
    notifyListeners();
    return value.isComplete;
  }

  String? errorFor(String key) {
    if (!showErrors) return null;
    final p = value.problems()[key];
    return p == null ? null : tr(p);
  }

  @override
  void dispose() {
    for (final c in [unit, street, area, postcode, city]) {
      c.dispose();
    }
    super.dispose();
  }
}

class AddressForm extends StatefulWidget {
  const AddressForm({super.key, required this.controller, this.enabled = true});

  final AddressFormController controller;
  final bool enabled;

  @override
  State<AddressForm> createState() => _AddressFormState();
}

class _AddressFormState extends State<AddressForm> {
  AddressFormController get c => widget.controller;

  /// What we are doing right now ('' = nothing). Already translated.
  String _busy = '';
  String _note = '';

  void _problem(Object e) {
    if (!mounted) return;
    final fix = e is LocationProblem ? e.fix : LocationFix.none;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(e is LocationProblem ? e.message : friendlyError(e)),
        backgroundColor: Colors.red.shade700,
        duration: const Duration(seconds: 6),
        action: fix == LocationFix.none
            ? null
            : SnackBarAction(
                label: tr('Open settings'),
                textColor: Colors.white,
                onPressed: () => LocationLookup.openFix(fix),
              ),
      ));
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _busy = tr('Finding your location...'));
    LatLngPoint? here;
    try {
      here = await LocationLookup.currentPosition();
    } catch (e) {
      _problem(e);
    }
    if (!mounted) return;
    setState(() => _busy = '');
    if (here == null) return;
    // GPS can be a few metres off: let the customer check the pin.
    await _openMap(start: here, fromGps: true);
  }

  Future<void> _openMap({LatLngPoint? start, bool fromGps = false}) async {
    final v = c.value;
    final initial = start ?? (v.hasPin ? LatLngPoint(v.latitude!, v.longitude!) : null);
    final picked = await Navigator.push<LatLngPoint>(
      context,
      MaterialPageRoute(builder: (_) => LocationPickerScreen(initial: initial, fromGps: fromGps)),
    );
    if (picked == null || !mounted) return;
    c.latitude = picked.latitude;
    c.longitude = picked.longitude;
    setState(() => _busy = tr('Looking up the address...'));
    try {
      final found = await LocationLookup.addressAt(picked.latitude, picked.longitude);
      c.set(mergeLookedUp(c.value, found));
      _note = found.unit.isEmpty
          ? tr('Address filled in from the map. Please add your house or unit number and check the rest.')
          : tr('Address filled in from the map. Please check it before saving.');
    } catch (e) {
      // The pin is kept even when the lookup fails.
      c.set(c.value.copyWith(latitude: picked.latitude, longitude: picked.longitude));
      _problem(e);
    }
    if (mounted) setState(() => _busy = '');
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final enabled = widget.enabled && _busy.isEmpty;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final v = c.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                FilledButton.tonalIcon(
                  onPressed: enabled ? _useCurrentLocation : null,
                  icon: const Icon(LucideIcons.locateFixed),
                  label: Text(tr('Use my current location')),
                ),
                OutlinedButton.icon(
                  onPressed: enabled ? () => _openMap() : null,
                  icon: const Icon(LucideIcons.map),
                  label: Text(tr('Choose on map')),
                ),
              ],
            ),
            if (_busy.isNotEmpty) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(_busy, style: TextStyle(color: g.muted, fontSize: 13)),
            ],
            if (v.hasPin) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(LucideIcons.pin, color: AppColors.success, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(tr('Map pin saved. The technician can open it in Google Maps.'),
                        style: const TextStyle(fontSize: 13)),
                  ),
                  TextButton(onPressed: enabled ? c.clearPin : null, child: Text(tr('Remove pin'))),
                ],
              ),
            ],
            if (_note.isNotEmpty) ...[
              const SizedBox(height: 10),
              NoticeBox(text: _note, icon: LucideIcons.clipboardCheck),
            ],
            if (c.fromOldText) ...[
              const SizedBox(height: 10),
              NoticeBox(
                text: tr('Your old address is in "Street". Please split it into the boxes below.'),
                icon: LucideIcons.mapPinPen,
                color: AppColors.warning,
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('address-unit'),
              controller: c.unit,
              enabled: enabled,
              textCapitalization: TextCapitalization.words,
              maxLength: ServiceAddress.maxFieldLength,
              decoration: InputDecoration(
                labelText: tr('House / unit / building no. *'),
                hintText: tr('e.g. No. 12, or B-3-5 Residensi Harmoni'),
                prefixIcon: const Icon(LucideIcons.house),
                errorText: c.errorFor(ServiceAddress.kUnit),
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('address-street'),
              controller: c.street,
              enabled: enabled,
              textCapitalization: TextCapitalization.words,
              maxLength: ServiceAddress.maxFieldLength,
              decoration: InputDecoration(
                labelText: tr('Street *'),
                hintText: tr('e.g. Jalan Mawar 3'),
                prefixIcon: const Icon(LucideIcons.signpost),
                errorText: c.errorFor(ServiceAddress.kStreet),
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('address-area'),
              controller: c.area,
              enabled: enabled,
              textCapitalization: TextCapitalization.words,
              maxLength: ServiceAddress.maxFieldLength,
              decoration: InputDecoration(
                labelText: tr('Area / Taman (optional)'),
                hintText: tr('e.g. Taman Bunga Raya'),
                prefixIcon: const Icon(LucideIcons.house),
                errorText: c.errorFor(ServiceAddress.kArea),
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, box) {
              final postcode = TextField(
                key: const ValueKey('address-postcode'),
                controller: c.postcode,
                enabled: enabled,
                keyboardType: TextInputType.number,
                maxLength: 5,
                decoration: InputDecoration(
                  labelText: tr('Postcode *'),
                  hintText: '43000',
                  prefixIcon: const Icon(LucideIcons.mailbox),
                  errorText: c.errorFor(ServiceAddress.kPostcode),
                  counterText: '',
                ),
              );
              final city = TextField(
                key: const ValueKey('address-city'),
                controller: c.city,
                enabled: enabled,
                textCapitalization: TextCapitalization.words,
                maxLength: ServiceAddress.maxFieldLength,
                decoration: InputDecoration(
                  labelText: tr('City / town *'),
                  hintText: tr('e.g. Kajang'),
                  prefixIcon: const Icon(LucideIcons.building2),
                  errorText: c.errorFor(ServiceAddress.kCity),
                  counterText: '',
                ),
              );
              if (box.maxWidth < 420) return Column(children: [postcode, const SizedBox(height: 12), city]);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(flex: 2, child: postcode), const SizedBox(width: 12), Expanded(flex: 3, child: city)],
              );
            }),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('address-state-${c.state}'),
              initialValue: c.state.isEmpty ? null : c.state,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: tr('State *'),
                prefixIcon: const Icon(LucideIcons.flag),
                errorText: c.errorFor(ServiceAddress.kState),
              ),
              items: [for (final s in malaysianStates) DropdownMenuItem(value: s, child: Text(s))],
              onChanged: enabled ? (s) => c.setState(s ?? '') : null,
            ),
          ],
        );
      },
    );
  }
}
