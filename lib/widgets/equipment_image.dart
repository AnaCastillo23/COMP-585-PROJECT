import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../data/equipment_photo_references.dart';
import '../models/equipment.dart';
import 'reference_equipment_image.dart';

typedef EquipmentPhoto = ({Uint8List? bytes, String? url});

List<EquipmentPhoto> equipmentPhotos(Equipment equipment) {
  final uploaded = equipment.imageBytesList.where((image) => image.isNotEmpty);
  if (uploaded.isNotEmpty) {
    return [for (final bytes in uploaded) (bytes: bytes, url: null)];
  }
  if (equipment.imageBytes case final bytes? when bytes.isNotEmpty) {
    return [(bytes: bytes, url: null)];
  }
  return [
    for (final url in equipmentPhotoReferences(
      equipment.name,
      equipment.category,
    ))
      (bytes: null, url: url),
  ];
}

class EquipmentImage extends StatelessWidget {
  const EquipmentImage({
    super.key,
    required this.equipment,
    this.fit = BoxFit.cover,
    this.photo,
    this.imageKey,
  });

  final Equipment equipment;
  final BoxFit fit;
  final EquipmentPhoto? photo;
  final Key? imageKey;

  IconData get _placeholderIcon {
    if (equipment.icon != Icons.devices_other) {
      return equipment.icon;
    }
    return switch (equipment.category) {
      'Cameras' || 'Camera Accessories' => Icons.photo_camera_outlined,
      'Audio Equipment' || 'Audio' => Icons.mic_none,
      'Lighting Equipment' || 'Lighting' => Icons.lightbulb_outline,
      'Computers' => Icons.laptop_outlined,
      'Virtual Reality' => Icons.view_in_ar_outlined,
      _ => Icons.inventory_2_outlined,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppPalette.of(context);
    final placeholder = Center(
      child: Icon(_placeholderIcon, size: 42, color: colors.muted),
    );
    final selection = photo ?? equipmentPhotos(equipment).firstOrNull;
    final image = switch (selection) {
      (bytes: final bytes?, url: _) => Image.memory(
        bytes,
        key: imageKey,
        fit: fit,
        gaplessPlayback: true,
        semanticLabel: equipment.name,
        errorBuilder: (_, _, _) => placeholder,
      ),
      (bytes: _, url: final url?) => Image(
        image: ReferenceEquipmentImage(
          url,
          // VR and sewing bodies are light-colored: only remove pure white.
          whiteFloor: switch (equipment.category) {
            'Virtual Reality' || 'Sewing/Fiber Crafts' => 255,
            _ => 247,
          },
        ),
        key: imageKey,
        fit: fit,
        semanticLabel: 'Reference photo of ${equipment.name}',
        errorBuilder: (_, _, _) => placeholder,
      ),
      _ => placeholder,
    };
    return ColoredBox(
      color: colors.neutral(const Color(0xFFF1F3F6)),
      child: image,
    );
  }
}
