import 'dart:math' as math;

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

// =====================================================
// PHOTO COMPRESSOR (Before / After Service photos)
// Phone cameras make 3-10 MB photos. Firestore documents hold at most
// 1 MB, so every photo is made smaller before it is saved:
//   * turned the right way up (phones save "rotate me" as a tag),
//   * the long side made at most 1280 px,
//   * saved as JPEG (quality 75, lower only if still too big),
//   * the hidden photo details (EXIF: GPS position, phone model...)
//     are removed, so the customer's home position is not leaked.
// Runs in the background (compute) so the screen does not freeze.
// =====================================================

class PreparedPhoto {
  const PreparedPhoto(this.jpeg, this.width, this.height);
  final Uint8List jpeg;
  final int width;
  final int height;
}

enum PhotoProblemKind { unreadable, tooLarge, failed }

/// Thrown when a photo cannot be used. The kind is chosen in the
/// background isolate; the text is made here, in the chosen language.
class PhotoProblem implements Exception {
  PhotoProblem(this.kind);
  final PhotoProblemKind kind;

  String get message => switch (kind) {
        PhotoProblemKind.unreadable => tr('This file is not a photo we can read. Please choose a JPG or PNG photo.'),
        PhotoProblemKind.tooLarge => tr('This photo is too large to save. Please take it again.'),
        PhotoProblemKind.failed => tr('This photo could not be prepared. Please try again or choose another photo.'),
      };

  @override
  String toString() => message;
}

/// Shrinks a photo picked from the camera or gallery. Throws
/// [PhotoProblem] when the file is not a readable photo.
Future<PreparedPhoto> preparePhoto(Uint8List input) async {
  try {
    return await compute(shrinkPhoto, input);
  } on PhotoProblem {
    rethrow;
  } catch (_) {
    throw PhotoProblem(PhotoProblemKind.failed);
  }
}

/// The work itself (also used directly by the tests).
PreparedPhoto shrinkPhoto(Uint8List input) {
  final decoded = input.isEmpty ? null : img.decodeImage(input);
  if (decoded == null) {
    throw PhotoProblem(PhotoProblemKind.unreadable);
  }
  final upright = img.bakeOrientation(decoded);

  // Try good quality first; go smaller only if it does not fit.
  const tries = [(1280, 75), (1280, 60), (1024, 60), (800, 55), (640, 50)];
  for (final (side, quality) in tries) {
    var photo = upright;
    if (math.max(upright.width, upright.height) > side) {
      final landscape = upright.width >= upright.height;
      photo = img.copyResize(upright,
          width: landscape ? side : null, height: landscape ? null : side, interpolation: img.Interpolation.linear);
    }
    photo.exif = img.ExifData(); // remove GPS position, phone model, ...
    final jpeg = img.encodeJpg(photo, quality: quality);
    if (jpeg.length <= PhotoService.maxBytes) return PreparedPhoto(jpeg, photo.width, photo.height);
  }
  throw PhotoProblem(PhotoProblemKind.tooLarge);
}
