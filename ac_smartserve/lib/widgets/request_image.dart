import 'dart:convert';
import 'dart:typed_data';

import 'package:ac_shared/ac_shared.dart' show tr;
import 'package:flutter/material.dart';

/// Shows the AC photo attached to a service request.
///
/// Works with both storage options, so screens never need to change:
///  - Option B (current): 'imageBase64' field inside the Firestore document
///  - Option A (later):   'imageUrl' field pointing to Firebase Storage
///
/// Shows nothing if the request has no photo.
class RequestImage extends StatelessWidget {
  final Map<String, dynamic> data;
  final double height;

  const RequestImage({super.key, required this.data, this.height = 200});

  @override
  Widget build(BuildContext context) {
    final rawBase64 = data['imageBase64'];
    final rawUrl = data['imageUrl'];
    final String? url = rawUrl is String ? rawUrl : null;

    // Some older uploads were saved as "data:image/jpeg;base64,....".
    // A broken value must not crash the page, so decode safely.
    Uint8List? bytes;
    if (rawBase64 is String && rawBase64.isNotEmpty) {
      try {
        bytes = base64Decode(rawBase64.contains(',') ? rawBase64.split(',').last : rawBase64);
      } catch (_) {
        bytes = null;
      }
    }

    Widget? image;

    if (bytes != null) {
      image = Image.memory(
        bytes,
        height: height,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Text(tr('Could not show image')),
      );
    } else if (url != null && url.isNotEmpty) {
      image = Image.network(
        url,
        height: height,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Text(tr('Could not load image')),
      );
    }

    if (image == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: GestureDetector(
        // Tap to view the photo full screen
        onTap: () => showDialog(
          context: context,
          builder: (_) => Dialog(
            child: InteractiveViewer(
              child: bytes != null ? Image.memory(bytes) : Image.network(url!),
            ),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: image,
        ),
      ),
    );
  }
}