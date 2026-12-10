import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../core/utils/reference_photo_backdrop.dart';

/// Composites a product reference with the card surface without changing
/// the hosted photo. ImageCache shares the processed result across views.
class ReferenceEquipmentImage extends ImageProvider<ReferenceEquipmentImage> {
  const ReferenceEquipmentImage(this.url, {this.whiteFloor = 247});

  final String url;
  final int whiteFloor;

  @override
  Future<ReferenceEquipmentImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    ReferenceEquipmentImage key,
    ImageDecoderCallback decode,
  ) {
    final source = NetworkImage(
      key.url,
      webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
    );
    final stream = source.loadImage(
      source,
      (buffer, {getTargetSize}) =>
          decode(buffer, getTargetSize: getTargetSize ?? _decodeSize),
    );
    return OneFrameImageStreamCompleter(
      _loadPhoto(stream, key.whiteFloor),
      informationCollector: () => [
        DiagnosticsProperty('Reference URL', key.url),
      ],
    );
  }

  static Future<ImageInfo> _loadPhoto(
    ImageStreamCompleter stream,
    int whiteFloor,
  ) async {
    final firstFrame = Completer<ImageInfo>();
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (image, _) {
        firstFrame.complete(image);
        stream.removeListener(listener);
      },
      onError: (error, stack) {
        firstFrame.completeError(error, stack);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    final original = await firstFrame.future;

    // A browser <img> can still show CORS-blocked photos, but exposes
    // no pixel data. If decoding or compositing fails, keep that photo.
    try {
      final image = original.image;
      final width = image.width;
      final height = image.height;
      if (width * height > 1000000) return original;
      final data = await image.toByteData();
      if (data == null) return original;
      final rgba = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      if (!clearReferencePhotoBackdrop(
        rgba,
        width,
        height,
        whiteFloor: whiteFloor,
      )) {
        return original;
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
      try {
        final descriptor = ui.ImageDescriptor.raw(
          buffer,
          width: width,
          height: height,
          pixelFormat: ui.PixelFormat.rgba8888,
        );
        try {
          final codec = await descriptor.instantiateCodec();
          try {
            final clean = await codec.getNextFrame();
            final result = ImageInfo(
              image: clean.image,
              scale: original.scale,
              debugLabel: original.debugLabel,
            );
            original.dispose();
            return result;
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (_) {
      return original;
    }
  }

  static ui.TargetImageSize _decodeSize(int width, int height) {
    const maxSide = 800;
    if (width <= maxSide && height <= maxSide) {
      return const ui.TargetImageSize();
    }
    return width >= height
        ? const ui.TargetImageSize(width: maxSide)
        : const ui.TargetImageSize(height: maxSide);
  }

  @override
  bool operator ==(Object other) =>
      other is ReferenceEquipmentImage &&
      other.url == url &&
      other.whiteFloor == whiteFloor;

  @override
  int get hashCode => Object.hash(url, whiteFloor);
}
