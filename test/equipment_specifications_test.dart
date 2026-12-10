import 'package:comp_585_project/core/utils/equipment_specifications.dart';
import 'package:comp_585_project/data/equipment_photo_references.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, String> _specs(String text) => {
  for (final row in equipmentSpecifications(text)) row.label: row.value,
};

void main() {
  test('camera prose uses existing specs, without guessing additional details', () {
    final specs = _specs(
      '24.2 MP APS-C mirrorless kit with RF-S 18-45mm lens, DIGIC X processor, '
      'Dual Pixel CMOS AF II, uncropped 4K/30p video oversampled from 6K, Wi-Fi, and Bluetooth.',
    );
    expect(specs['Sensor'], '24.2 MP APS-C');
    expect(specs['Autofocus'], 'Dual Pixel CMOS AF II');
    expect(specs['Lens'], 'RF-S 18-45mm lens');
    expect(specs['Video'], 'uncropped 4K/30p video oversampled from 6K');
    expect(specs['Connectivity'], 'Wi-Fi • Bluetooth');
    expect(specs['ISO range'], isNull);
  });

  test('labeled rows keep commas inside values and skip blanks', () {
    final specs = _specs(
      'Video: 4K/30p; ISO range: 100–51,200\n\nLens: 18–45mm',
    );
    expect(specs, {
      'Video': '4K/30p',
      'ISO range': '100–51,200',
      'Lens': '18–45mm',
    });
    expect(_specs('  '), isEmpty);
  });

  test(
    'audio equipment uses audio-specific rows and preserves original values',
    () {
      final specs = _specs(
        'Portable stereo recorder with built-in X/Y microphones, WAV recording up to '
        '24-bit/96kHz, MP3 recording, microSD storage, and 3.5mm input/output.',
      );
      expect(
        specs['Audio recording'],
        'WAV recording up to 24-bit/96kHz • MP3 recording',
      );
      expect(specs['Storage'], 'microSD storage');
      expect(specs['Connectivity'], '3.5mm input/output');
    },
  );

  test('the reference gallery covers the six exact CSUN camera models', () {
    for (final model in const [
      'Canon Rebel T8i DSLR Camera with 18-55mm Lens',
      'Canon EOS R50 Mirrorless Camera with RF-S 18-45mm Lens',
      'Panasonic HC-V900 HD Camcorder',
      'Panasonic HC-VX981 4K Camcorder',
      'GoPro HERO11 Black Camera',
      'Insta360 X3 360 Camera',
    ]) {
      final refs = equipmentPhotoReferences(model, 'Cameras');
      expect(refs, isNotEmpty, reason: model);
      expect(refs.every((url) => Uri.parse(url).scheme == 'https'), isTrue);
    }
    expect(equipmentPhotoReferences('Canon EOS R50 V', 'Cameras'), isEmpty);
    expect(equipmentPhotoReferences('Canon EOS R5 Camera', 'Cameras'), isEmpty);
    expect(
      equipmentPhotoReferences('Canon EOS R50', 'Camera Accessories'),
      isEmpty,
    );
  });
}
