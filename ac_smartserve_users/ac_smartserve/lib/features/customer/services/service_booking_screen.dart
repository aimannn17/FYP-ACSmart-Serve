import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/location/address_form.dart';
import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/services/questionnaire_screen.dart';

// =====================================================
// BOOK SERVICE (step 1 of 2)
// Service type, which AC, preferred date + time, service location
// (the saved address by default, or a different one for this booking)
// and the problem. Step 2 (questionnaire + photo) saves the request and
// returns its new number (e.g. SR-1042), which we show here.
// This page is shown inside the RoleShell, so no Scaffold.
//
// With [reServiceOf] it books a free workmanship re-service of an
// earlier job: same service type and same AC unit (the security rules
// check that the plan's re-service period has not ended).
// =====================================================

class ServiceBookingScreen extends StatefulWidget {
  const ServiceBookingScreen({super.key, this.reServiceOf});

  /// The completed job to re-service (null = a normal booking).
  final ServiceRequest? reServiceOf;

  @override
  State<ServiceBookingScreen> createState() => _ServiceBookingScreenState();
}

class _ServiceBookingScreenState extends State<ServiceBookingScreen> {
  String? _service;
  String _acId = ''; // '' = not chosen / not sure
  DateTime? _preferredAt;

  // Created once, so typing in the form does not restart the queries.
  late final Stream<List<AcUnit>> _units = AcControlService.ownedBy(currentUid);
  late final Stream<List<String>> _categories = AppSettingsService.serviceCategories();

  final _problemController = TextEditingController();
  final _timeNoteController = TextEditingController();

  // ---------- service location ----------
  // The address saved in the profile is used by default. The customer
  // can pick "A different address" for this booking only, and can save
  // a newly typed address to their profile.
  ServiceAddress _saved = ServiceAddress.empty;
  bool _addressLoaded = false;
  bool _useSaved = true;
  bool _saveToProfile = false;
  final _otherAddress = AddressFormController();

  bool get _hasSaved => _saved.isComplete;

  ServiceRequest? get _original => widget.reServiceOf;

  @override
  void initState() {
    super.initState();
    final original = _original;
    if (original != null) {
      _service = original.issue;
      _acId = original.airConditionerId;
    }
    _loadSavedAddress();
  }

  @override
  void dispose() {
    _problemController.dispose();
    _timeNoteController.dispose();
    _otherAddress.dispose();
    super.dispose();
  }

  Future<void> _loadSavedAddress() async {
    try {
      final data = await AccountService.watchUser(currentUid).first;
      _saved = ServiceAddress.fromUser(data);
    } catch (_) {
      // Could not read the profile: the customer types the address.
    }
    if (!mounted) return;
    setState(() {
      _addressLoaded = true;
      _useSaved = _hasSaved;
      // No complete saved address: offer to save the one typed now.
      _saveToProfile = !_hasSaved;
      // The form starts from the saved address (or an old one-line
      // address, so the customer can tidy it up).
      _otherAddress.set(_saved);
    });
  }

  Future<void> _pickTime() async {
    final picked = await pickFutureDateTime(context, initial: _preferredAt, helpText: tr('Preferred service date'));
    if (picked != null) setState(() => _preferredAt = picked);
  }

  Future<void> _continue(List<AcUnit> units) async {
    String? problem;
    if (_service == null) {
      problem = tr('Please choose a service type.');
    } else if (_preferredAt == null) {
      problem = tr('Please choose your preferred date and time.');
    } else if (!_preferredAt!.isAfter(DateTime.now())) {
      problem = tr('Your preferred time has already passed. Please choose it again.');
    } else if (!_addressLoaded) {
      problem = tr('Please wait, your saved address is still loading.');
    } else if (!(_useSaved && _hasSaved) && !_otherAddress.validate()) {
      problem = tr('Please complete the service address (the boxes marked in red).');
    }
    if (problem != null) {
      showSnack(context, problem, error: true);
      return;
    }
    final address = _useSaved && _hasSaved ? _saved : _otherAddress.value;
    final saveToProfile = !(_useSaved && _hasSaved) && _saveToProfile;

    final unit = units.where((u) => u.id == _acId).firstOrNull;
    final original = _original;

    // Step 2. It returns the new request number after saving.
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => QuestionnaireScreen(
          serviceType: _service!,
          preferredAt: _preferredAt!,
          preferredNote: _timeNoteController.text.trim(),
          address: address,
          saveAddressToProfile: saveToProfile,
          problemDescription: _problemController.text.trim(),
          airConditionerId: original?.airConditionerId ?? unit?.id ?? '',
          airConditionerName: original?.airConditionerName ?? unit?.name ?? '',
          reServiceOf: original,
        ),
      ),
    );
    if (code == null || !mounted) return;
    if (original != null) {
      _showSuccess(code);
      return;
    }

    // Clear the form for the next booking.
    if (saveToProfile) {
      _saved = address;
      _useSaved = true;
      _saveToProfile = false;
    }
    setState(() {
      _preferredAt = null;
      _acId = '';
      _problemController.clear();
      _timeNoteController.clear();
    });
    _showSuccess(code);
  }

  void _showSuccess(String code) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(LucideIcons.circleCheck, color: AppColors.success, size: 56),
        title: Text(tr('Request submitted'), textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(tr('Your request number is')),
            const SizedBox(height: 6),
            Text(code, style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: context.palette.accent)),
            const SizedBox(height: 10),
            Text(
              tr('The admin will assign a technician and confirm the actual appointment time. You will see every update in My Requests and Notifications.'),
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          if (_original == null)
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(tr('Book another'))),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              RoleShell.go(context, CustomerMenu.requests);
            },
            icon: const Icon(LucideIcons.list),
            label: Text(tr('Go to My Requests')),
          ),
        ],
      ),
    );
  }

  Widget _locationSection(BuildContext context) {
    final g = context.palette;
    if (!_addressLoaded) return const LoadingView();
    final form = AddressForm(controller: _otherAddress);
    final saveBox = CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: _saveToProfile,
      onChanged: (v) => setState(() => _saveToProfile = v ?? false),
      title: Text(_hasSaved ? tr('Also save this as my address') : tr('Save this as my address for next time')),
    );
    // The choices are list tiles on a glass card: their own (see-through)
    // Material lets the tap ripple show on the card.
    if (!_hasSaved) {
      return Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Where should the technician go?'), style: TextStyle(color: g.muted)),
            const SizedBox(height: 12),
            form,
            saveBox,
          ],
        ),
      );
    }
    final choices = RadioGroup<bool>(
      groupValue: _useSaved,
      onChanged: (v) => setState(() => _useSaved = v ?? true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RadioListTile<bool>(
            contentPadding: EdgeInsets.zero,
            value: true,
            title: Text(tr('My saved address')),
            subtitle: Text(_saved.formatted),
            secondary: _saved.hasPin ? const Icon(LucideIcons.pin, color: AppColors.success) : null,
          ),
          RadioListTile<bool>(
            contentPadding: EdgeInsets.zero,
            value: false,
            title: Text(tr('A different address for this booking')),
          ),
          if (!_useSaved) ...[
            const SizedBox(height: 8),
            form,
            saveBox,
          ],
        ],
      ),
    );
    return Material(type: MaterialType.transparency, child: choices);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return StreamBuilder<List<AcUnit>>(
      stream: _units,
      builder: (context, acSnap) {
        final units = acSnap.data ?? const <AcUnit>[];
        final original = _original;
        if (original == null && _acId.isNotEmpty && !units.any((u) => u.id == _acId)) _acId = '';

        return PageBody(
          maxWidth: 720,
          children: [
            PageHeader(
              title: original == null ? tr('Book Service') : tr('Book re-service'),
              subtitle: tr('Step 1 of 2 – tell us what you need.'),
            ),

            // ---------- re-service: fixed type + AC ----------
            if (original != null) ...[
              SectionCard(
                title: tr('Free workmanship re-service'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InfoRow(icon: LucideIcons.rotateCcw, label: tr('Re-service of'), value: original.code),
                    InfoRow(icon: LucideIcons.wrench, label: tr('Service type'), value: tr(original.issue)),
                    InfoRow(
                      icon: LucideIcons.snowflake,
                      label: tr('AC unit'),
                      value: original.airConditionerName.isEmpty ? tr('Not sure / not listed') : original.airConditionerName,
                    ),
                    const SizedBox(height: 8),
                    NoticeBox(
                      text: tr('Labour and the general service are free for this re-service. New spare parts, gas and other charges are still charged after the job is completed.'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // ---------- service type ----------
            if (original == null) SectionCard(
              title: tr('Service type'),
              child: StreamBuilder<List<String>>(
                stream: _categories,
                builder: (context, snap) {
                  // If the settings cannot be read we still offer the default list.
                  final types = snap.data ?? (snap.hasError ? defaultServiceCategories : null);
                  if (types == null) return const LoadingView();
                  if (_service != null && !types.contains(_service)) _service = null;
                  return RadioGroup<String>(
                    groupValue: _service,
                    onChanged: (v) => setState(() => _service = v),
                    child: Column(
                      children: [
                        for (final t in types)
                          RadioListTile<String>(
                            contentPadding: EdgeInsets.zero,
                            value: t,
                            title: Text(tr(t)),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            if (original == null) const SizedBox(height: 16),

            // ---------- which AC ----------
            if (original == null) SectionCard(
              title: tr('Which AC? (optional)'),
              child: units.isEmpty
                  ? Row(
                      children: [
                        Expanded(
                          child: Text(tr('You have not added any air conditioners yet.'), style: TextStyle(color: g.muted)),
                        ),
                        TextButton(onPressed: () => RoleShell.go(context, CustomerMenu.myAcs), child: Text(tr('Add one'))),
                      ],
                    )
                  : DropdownButtonFormField<String>(
                      key: ValueKey('ac-$_acId-${units.length}'),
                      initialValue: _acId,
                      isExpanded: true,
                      decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.snowflake)),
                      items: [
                        DropdownMenuItem(value: '', child: Text(tr('Not sure / not listed'))),
                        for (final u in units)
                          DropdownMenuItem(
                            value: u.id,
                            child: Text(u.location.isEmpty ? u.name : '${u.name} (${u.location})', overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) => setState(() => _acId = v ?? ''),
                    ),
            ),
            if (original == null) const SizedBox(height: 16),

            // ---------- preferred date + time ----------
            SectionCard(
              title: tr('Preferred date and time'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), alignment: Alignment.centerLeft),
                    onPressed: _pickTime,
                    icon: const Icon(LucideIcons.calendarDays),
                    label: Text(_preferredAt == null ? tr('Choose date and time') : formatDateTime(_preferredAt!)),
                  ),
                  const SizedBox(height: 12),
                  NoticeBox(
                    text: tr('This is your preferred time. The admin or technician will confirm the actual appointment.'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _timeNoteController,
                    maxLength: 120,
                    decoration: InputDecoration(
                      labelText: tr('Time note (optional)'),
                      hintText: tr('e.g. any time after 2 PM, or weekdays only'),
                      prefixIcon: const Icon(LucideIcons.notepadText),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // ---------- service location ----------
            SectionCard(title: tr('Service location'), child: _locationSection(context)),
            const SizedBox(height: 16),

            // ---------- problem ----------
            SectionCard(
              title: tr('Problem'),
              child: Column(
                children: [
                  TextField(
                    controller: _problemController,
                    maxLines: 4,
                    maxLength: 1000,
                    decoration: InputDecoration(
                      labelText: tr('Problem description (optional)'),
                      hintText: tr('Describe your AC problem'),
                      alignLabelWithHint: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: () => _continue(units),
              icon: const Icon(LucideIcons.arrowRight),
              label: Text(tr('Continue to questionnaire')),
            ),
          ],
        );
      },
    );
  }
}
