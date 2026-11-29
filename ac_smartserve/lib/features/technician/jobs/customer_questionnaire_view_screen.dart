import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/widgets/request_image.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

/// Shows what the customer wrote when booking. The questionnaire screen
/// saves the free-text description and all the Q&A answers together in
/// the `description` field, so we show that text as-is (no fake
/// per-question cards), plus the AC photo if one was added.
///
/// The request is loaded by its DOCUMENT ID (RequestService.watch), which
/// is what the security rules allow for the assigned technician.
class CustomerQuestionnaireViewScreen extends StatelessWidget {
  const CustomerQuestionnaireViewScreen({super.key, required this.requestId});

  /// serviceRequests document id.
  final String requestId;

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: tr('Customer Questionnaire'),
      body: LiveBuilder<ServiceRequest?>(
        stream: () => RequestService.watch(requestId),
        onError: (context, e) => EmptyState(
          icon: LucideIcons.lock,
          title: tr('You cannot open this request'),
          message: tr('It may have been reassigned to another technician or cancelled.'),
        ),
        builder: (context, r) {
          if (r == null) {
            return EmptyState(icon: LucideIcons.searchX, title: tr('Request not found'), message: tr('This request no longer exists.'));
          }
          final g = context.palette;
          final hasPhoto = r.imageBase64.isNotEmpty || r.imageUrl.isNotEmpty;
          return PageBody(
            maxWidth: 700,
            children: [
              PageHeader(
                title: tr('Customer AC Information'),
                subtitle: tr('Review the customer\'s answers before starting the service.'),
                trailing: RequestCodeBadge(r),
              ),
              SectionCard(
                title: tr('Answers and description'),
                child: SelectableText(
                  r.description.isEmpty ? tr('The customer did not provide any additional information.') : r.description,
                  style: const TextStyle(height: 1.5),
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: tr('Customer photo'),
                child: hasPhoto
                    ? RequestImage(data: r.raw, height: 240)
                    : Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Column(
                            children: [
                              Icon(LucideIcons.imageOff, size: 48, color: g.muted),
                              const SizedBox(height: 8),
                              Text(tr('The customer did not add a photo.'), style: TextStyle(color: g.muted)),
                            ],
                          ),
                        ),
                      ),
              ),
              if (hasPhoto) ...[
                const SizedBox(height: 8),
                Text(tr('Tap the photo to view it full screen.'), style: TextStyle(color: g.muted, fontSize: 12)),
              ],
            ],
          );
        },
      ),
    );
  }
}
