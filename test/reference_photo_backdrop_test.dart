import 'dart:typed_data';

import 'package:comp_585_project/core/utils/reference_photo_backdrop.dart';
import 'package:comp_585_project/data/equipment_photo_references.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _photo(int tone) {
  final rgba = Uint8List(7 * 7 * 4);
  for (var offset = 0; offset < rgba.length; offset += 4) {
    rgba.setRange(offset, offset + 4, [tone, tone, tone, 255]);
  }
  return rgba;
}

void main() {
  test(
    'clears the white border but keeps white details within the subject',
    () {
      final rgba = _photo(248);
      for (var y = 2; y <= 4; y++) {
        for (var x = 2; x <= 4; x++) {
          final offset = (y * 7 + x) * 4;
          if (x != 3 || y != 3) {
            rgba.setRange(offset, offset + 4, [20, 25, 30, 255]);
          }
        }
      }
      final subjectEdge = (2 * 7 + 2) * 4;
      final highlight = (3 * 7 + 3) * 4;
      expect(clearReferencePhotoBackdrop(rgba, 7, 7), isTrue);
      expect(rgba.sublist(0, 4), [0, 0, 0, 0]);
      expect(rgba.sublist(subjectEdge, subjectEdge + 4), [20, 25, 30, 255]);
      expect(rgba.sublist(highlight, highlight + 4), [248, 248, 248, 255]);
    },
  );

  test('retains existing alpha, dark backgrounds, and blank images', () {
    final cutout = _photo(255)..[5 * 4 + 3] = 150;
    final scene = _photo(35);
    final blank = _photo(255);
    for (final image in [cutout, scene, blank]) {
      final original = Uint8List.fromList(image);
      expect(clearReferencePhotoBackdrop(image, 7, 7), isFalse);
      expect(image, orderedEquals(original));
    }
  });

  test('an exact-white setting preserves a light-colored headset shell', () {
    final rgba = _photo(255);
    for (var y = 2; y <= 4; y++) {
      for (var x = 2; x <= 4; x++) {
        final offset = (y * 7 + x) * 4;
        rgba.setRange(offset, offset + 4, [248, 248, 248, 255]);
      }
    }
    expect(clearReferencePhotoBackdrop(rgba, 7, 7, whiteFloor: 255), isTrue);
    expect(rgba[(3 * 7 + 3) * 4 + 3], 255);
  });

  test(
    'both Quest 3 storage variants have the same verified headset gallery',
    () {
      final small = equipmentPhotoReferences(
        'META Quest 3 VR Headset (128GB)',
        'Virtual Reality',
      );
      final large = equipmentPhotoReferences(
        'META Quest 3 VR Headset (512GB)',
        'Virtual Reality',
      );
      expect(small, hasLength(2));
      expect(large, orderedEquals(small));
      expect(
        equipmentPhotoReferences(
          'META Quest 3S VR Headset (128GB)',
          'Virtual Reality',
        ),
        isEmpty,
      );
    },
  );

  test('exact model matches do not spill into upgraded versions or kits', () {
    expect(
      equipmentPhotoReferences(
        'RØDE VideoMic Pro+ Shotgun Microphone',
        'Audio Equipment',
      ),
      isNotEmpty,
    );
    expect(
      equipmentPhotoReferences(
        'RODE VideoMic Pro Shotgun Microphone',
        'Audio Equipment',
      ),
      isEmpty,
    );
    expect(
      equipmentPhotoReferences(
        'RODE VideoMic Pro+ with Boom Pole and Windmuff',
        'Audio Equipment',
      ),
      isEmpty,
    );
    expect(
      equipmentPhotoReferences('Zoom H5 Studio Recorder', 'Audio Equipment'),
      isEmpty,
    );
    expect(
      equipmentPhotoReferences(
        'Canon EF-S 55-250mm f/4-5.6 IS STM Lens',
        'Camera Accessories',
      ),
      hasLength(2),
    );
  });
}
