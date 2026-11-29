import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/location/address_form.dart';

// =====================================================
// CHANGE THE ADDRESS OF ONE REQUEST (customer)
// Allowed until the technician starts the work. The technician and the
// admin see the new address straight away and get a notification.
// =====================================================

class ChangeAddressScreen extends StatefulWidget {
  const ChangeAddressScreen({super.key, required this.request});

  final ServiceRequest request;

  @override
  State<ChangeAddressScreen> createState() => _ChangeAddressScreenState();
}

class _ChangeAddressScreenState extends State<ChangeAddressScreen> {
  late final _address = AddressFormController(ServiceAddress.fromRequest(widget.request.raw));
  bool _saving = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_address.validate()) {
      showSnack(context, tr('Please complete the service address (the boxes marked in red).'), error: true);
      return;
    }
    setState(() => _saving = true);
    final ok = await runWithFeedback(
      context,
      () async => RequestService.updateLocation(await Actor.current(), widget.request.id, _address.value),
      success: tr('Address updated for {code}.', {'code': widget.request.code}),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: tr('Change address'),
      body: PageBody(
        maxWidth: 640,
        children: [
          PageHeader(
            title: tr('Service location for {code}', {'code': widget.request.code}),
            subtitle: tr('You can change this until the technician starts the work.'),
          ),
          AppCard(hoverEffect: false, child: AddressForm(controller: _address, enabled: !_saving)),
        ],
      ),
      bottom: FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: _saving ? null : _save,
        icon: _saving
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(LucideIcons.save),
        label: Text(tr('Save address')),
      ),
    );
  }
}
