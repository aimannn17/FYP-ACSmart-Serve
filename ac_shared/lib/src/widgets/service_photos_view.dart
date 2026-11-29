import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../i18n/translator.dart';
import '../models/service_photo.dart';
import '../services/photo_service.dart';
import '../design/design.dart';
import '../utils/formatters.dart';

// =====================================================
// BEFORE / AFTER SERVICE PHOTOS (viewing)
// Used in the customer's report, the technician's report and the
// admin app. Side by side when there is room, one under the other on
// narrow phones. Tap a photo to see it full screen (pinch to zoom).
// =====================================================

/// Full-screen photo with pinch-to-zoom.
Future<void> showPhotoViewer(BuildContext context, {required String title, Uint8List? bytes, String? url}) {
  return showDialog<void>(
    context: context,
    useSafeArea: false,
    builder: (dialogContext) => Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Center(
                child: bytes != null
                    ? Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true)
                    : Image.network(url ?? '', fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => Text(tr('Could not load image'), style: const TextStyle(color: Colors.white))),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: tr('Close'),
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(LucideIcons.x),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Two photo panels next to each other when the space is wide enough
/// (about 2 x 200 px), otherwise one under the other.
class BeforeAfterLayout extends StatelessWidget {
  const BeforeAfterLayout({super.key, required this.before, required this.after, this.minSideBySide = 420});

  final Widget before;
  final Widget after;
  final double minSideBySide;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= minSideBySide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Expanded(child: before), const SizedBox(width: 14), Expanded(child: after)],
        );
      }
      return Column(children: [before, const SizedBox(height: 14), after]);
    });
  }
}

/// One labelled photo box. Give [bytes] (or [url]) to show a photo;
/// otherwise it shows [loading], an [error] or the [emptyText].
class PhotoFrame extends StatelessWidget {
  const PhotoFrame({
    super.key,
    required this.label,
    this.bytes,
    this.url,
    this.caption = '',
    this.loading = false,
    this.error,
    this.emptyText = 'No photo',
    this.overlay,
  });

  /// Already translated, e.g. tr('Before Service').
  final String label;
  final Uint8List? bytes;
  final String? url;
  final String caption;
  final bool loading;
  final String? error;

  /// English (translated here).
  final String emptyText;

  /// Drawn on top of the photo (e.g. upload progress).
  final Widget? overlay;

  bool get hasImage => bytes != null || (url != null && url!.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final g = context.palette;

    Widget message(IconData icon, String text, {Color? color}) => Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 34, color: color ?? g.muted),
                const SizedBox(height: 6),
                Text(text, textAlign: TextAlign.center, style: TextStyle(color: color ?? g.muted, fontSize: 13)),
              ],
            ),
          ),
        );

    Widget body;
    if (hasImage) {
      body = bytes != null
          ? Image.memory(bytes!, fit: BoxFit.cover, gaplessPlayback: true,
              errorBuilder: (_, _, _) => message(LucideIcons.imageOff, tr('Could not show image')))
          : Image.network(url!, fit: BoxFit.cover,
              loadingBuilder: (context, child, progress) => progress == null ? child : const Center(child: CircularProgressIndicator()),
              errorBuilder: (_, _, _) => message(LucideIcons.imageOff, tr('Could not load image')));
    } else if (loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (error != null) {
      body = message(LucideIcons.circleAlert, error!, color: AppColors.danger);
    } else {
      body = message(LucideIcons.imageOff, tr(emptyText));
    }

    final box = AspectRatio(
      aspectRatio: 4 / 3,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: g.accent.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: g.border),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            body,
            if (hasImage)
              Positioned(
                right: 8,
                bottom: 8,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(8)),
                    child: const Icon(LucideIcons.maximize2, size: 18, color: Colors.white),
                  ),
                ),
              ),
            ?overlay,
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        const SizedBox(height: 8),
        if (hasImage)
          Semantics(
            button: true,
            label: tr('{photo} photo. Tap to enlarge.', {'photo': label}),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => showPhotoViewer(context, title: label, bytes: bytes, url: url),
              child: box,
            ),
          )
        else
          box,
        if (caption.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(caption, style: TextStyle(color: g.muted, fontSize: 12)),
        ],
      ],
    );
  }
}

/// "Uploaded 16 Oct 2026, 2:10 PM by Tariq"
String photoCaption(ServicePhoto p) {
  final parts = <String>[
    if (p.uploadedAt != null) tr('Uploaded {date}', {'date': formatDateTime(p.uploadedAt!)}),
    if (p.technicianName.isNotEmpty) tr('by {name}', {'name': p.technicianName}),
  ];
  return parts.join(' ');
}

/// Live Before / After photos of one job, read from Firestore.
/// [legacyBefore] / [legacyAfter]: image links or base64 text that very
/// old reports may hold (beforeImageUrl ...), shown when there is no
/// photo document.
class ServicePhotosView extends StatefulWidget {
  const ServicePhotosView({super.key, required this.requestId, this.legacyBefore = '', this.legacyAfter = ''});

  final String requestId;
  final String legacyBefore;
  final String legacyAfter;

  @override
  State<ServicePhotosView> createState() => _ServicePhotosViewState();
}

class _ServicePhotosViewState extends State<ServicePhotosView> {
  // Created once, so rebuilding the page does not restart the listeners.
  late final Stream<ServicePhoto?> _before = PhotoService.watch(widget.requestId, PhotoKind.before);
  late final Stream<ServicePhoto?> _after = PhotoService.watch(widget.requestId, PhotoKind.after);

  @override
  Widget build(BuildContext context) {
    if (widget.requestId.isEmpty) {
      return NoticeBox(text: tr('No photos were saved with this report.'));
    }
    return StreamBuilder<ServicePhoto?>(
      stream: _before,
      builder: (context, b) => StreamBuilder<ServicePhoto?>(
        stream: _after,
        builder: (context, a) {
          bool missing(AsyncSnapshot<ServicePhoto?> s) =>
              s.connectionState != ConnectionState.waiting && !s.hasError && s.data == null;
          final bothMissing = missing(b) && missing(a) && widget.legacyBefore.isEmpty && widget.legacyAfter.isEmpty;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (bothMissing) ...[
                NoticeBox(text: tr('No photos were saved with this report. Reports made before photos were added have none.')),
                const SizedBox(height: 12),
              ],
              BeforeAfterLayout(
                before: _frame(PhotoKind.before, b, widget.legacyBefore),
                after: _frame(PhotoKind.after, a, widget.legacyAfter),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _frame(String kind, AsyncSnapshot<ServicePhoto?> snap, String legacy) {
    final label = tr(PhotoKind.label(kind));
    final photo = snap.data;
    if (photo != null && photo.bytes != null) {
      return PhotoFrame(label: label, bytes: photo.bytes, caption: photoCaption(photo));
    }
    if (photo != null) return PhotoFrame(label: label, error: tr('Could not read this photo.'));
    if (legacy.isNotEmpty) {
      return legacy.startsWith('http')
          ? PhotoFrame(label: label, url: legacy)
          : PhotoFrame(label: label, bytes: decodeBase64Image(legacy), error: tr('Could not read this photo.'));
    }
    if (snap.hasError) {
      final denied = snap.error.toString().contains('permission-denied') || snap.error.toString().contains('PERMISSION_DENIED');
      return PhotoFrame(label: label, error: denied ? tr('You do not have access to this photo.') : tr('Could not load this photo.'));
    }
    if (snap.connectionState == ConnectionState.waiting) return PhotoFrame(label: label, loading: true);
    return PhotoFrame(label: label);
  }
}
