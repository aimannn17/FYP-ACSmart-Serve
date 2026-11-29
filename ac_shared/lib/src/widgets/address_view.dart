import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../i18n/translator.dart';
import '../models/service_address.dart';
import '../design/design.dart';

// =====================================================
// SERVICE ADDRESS VIEW
// Shows where the job is, for the technician, the admin and the
// customer: the full address, whether it has a map pin, and buttons
// to open it in Google Maps or copy it.
// =====================================================

/// Opens [address] in Google Maps (the app if installed, else the
/// website). Shows a message when the phone / PC cannot open links.
Future<void> openAddressInMaps(BuildContext context, ServiceAddress address) async {
  var opened = false;
  try {
    opened = await launchUrl(address.mapsUri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    showSnack(context, tr('Could not open Google Maps. Copy the address instead.'), error: true);
  }
}

class ServiceAddressView extends StatelessWidget {
  const ServiceAddressView({super.key, required this.address, this.label = 'Service address', this.showButtons = true});

  final ServiceAddress address;

  /// English label (translated here).
  final String label;
  final bool showButtons;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final text = address.formatted;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.mapPin, size: 20, color: g.accent),
              const SizedBox(width: 12),
              Expanded(child: Text(tr(label), style: TextStyle(color: g.muted))),
              if (address.hasPin)
                Tooltip(
                  message: tr('The customer marked this spot on the map.'),
                  // StatusBadge translates its text itself.
                  child: const StatusBadge('Map pin', icon: LucideIcons.pin, color: AppColors.success),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 6, 0, 0),
            child: text.isEmpty
                ? Text(tr('Not given'), style: TextStyle(color: g.muted, fontStyle: FontStyle.italic))
                : SelectableText(text, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.4)),
          ),
          if (showButtons && text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 6, 0, 0),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: () => openAddressInMaps(context, address),
                    icon: const Icon(LucideIcons.map, size: 18),
                    label: Text(tr('Open in Google Maps')),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: text));
                      if (context.mounted) showSnack(context, tr('Address copied.'));
                    },
                    icon: const Icon(LucideIcons.copy, size: 18),
                    label: Text(tr('Copy')),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
