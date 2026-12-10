import 'dart:typed_data';

/// Removes a plain white backdrop from a decoded, opaque reference photo.
///
/// Only near-white pixels reachable from the edge are cleared. This leaves
/// enclosed highlights, white lettering, and existing transparent art intact.
/// Returns false without changing [rgba] if no suitable backdrop is found.
bool clearReferencePhotoBackdrop(
  Uint8List rgba,
  int width,
  int height, {
  int whiteFloor = 247,
}) {
  final pixels = width * height;
  if (width < 3 || height < 3 || rgba.length != pixels * 4) {
    return false;
  }

  bool isWhite(int pixel) {
    final offset = pixel * 4;
    return rgba[offset] >= whiteFloor &&
        rgba[offset + 1] >= whiteFloor &&
        rgba[offset + 2] >= whiteFloor;
  }

  final right = width - 1;
  final bottom = (height - 1) * width;
  final corners = [0, right, bottom, bottom + right];
  if (corners.where(isWhite).length < 3) {
    return false;
  }

  // If the source already has alpha, trust its original cutout.
  for (var alpha = 3; alpha < rgba.length; alpha += 4) {
    if (rgba[alpha] != 255) return false;
  }

  final visited = Uint8List(pixels);
  final queue = Uint32List(pixels);
  var written = 0;

  void add(int pixel) {
    if (visited[pixel] != 0) return;
    visited[pixel] = 1;
    if (isWhite(pixel)) queue[written++] = pixel;
  }

  for (var x = 0; x < width; x++) {
    add(x);
    add(bottom + x);
  }
  for (var y = 1; y < height - 1; y++) {
    add(y * width);
    add(y * width + right);
  }
  for (var read = 0; read < written; read++) {
    final pixel = queue[read];
    final x = pixel % width;
    if (x > 0) add(pixel - 1);
    if (x < right) add(pixel + 1);
    if (pixel >= width) add(pixel - width);
    if (pixel < bottom) add(pixel + width);
  }

  // Don't cut an almost entirely white or only marginally white image.
  if (written * 100 < pixels * 8 || written * 100 >= pixels * 99) {
    return false;
  }
  for (var i = 0; i < written; i++) {
    rgba.fillRange(queue[i] * 4, queue[i] * 4 + 4, 0);
  }
  return true;
}
