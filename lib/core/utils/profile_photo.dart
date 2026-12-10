import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../../models/account_profile.dart';

// Called with a bounded input by the photo picker. Only the JPEG thumbnail is
// persisted; neither the original bytes nor any image metadata is uploaded.
Uint8List? makeProfileThumbnail(Uint8List bytes) {
  final source = img.decodeImage(bytes);
  if (source == null) return null;
  final oriented = img.bakeOrientation(source);
  final square = img.copyResizeCropSquare(oriented, size: 256);
  final thumbnail = img.Image(width: 256, height: 256);
  img.compositeImage(thumbnail, square);

  for (final quality in [85, 70, 55, 40]) {
    final encoded = img.encodeJpg(thumbnail, quality: quality);
    if (encoded.length <= maxProfilePhotoBytes) {
      return Uint8List.fromList(encoded);
    }
  }
  return null;
}
