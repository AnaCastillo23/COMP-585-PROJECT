import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/equipment.dart';

class EquipmentImage extends StatelessWidget {
  const EquipmentImage({
    super.key,
    required this.equipment,
    this.fit = BoxFit.cover,
  });

  final Equipment equipment;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    Widget placeholder() => ColoredBox(
      color: AppPalette.of(context).neutral(Color(0xFFF1F3F6)),
      child: Center(
        child: Icon(
          equipment.icon,
          size: 40,
          color: AppPalette.of(context).muted,
        ),
      ),
    );

    final bytes = equipment.imageBytes;
    if (bytes == null) return placeholder();

    return Image.memory(
      bytes,
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => placeholder(),
    );
  }
}
