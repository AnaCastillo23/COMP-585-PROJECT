import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/equipment.dart';
import 'equipment_details_dialog.dart';

class EquipmentCard extends StatelessWidget {
  const EquipmentCard({
    super.key,
    required this.equipment,
    required this.onReserve,
    this.isFeatured = false,
  });

  final Equipment equipment;
  final VoidCallback onReserve;
  final bool isFeatured;

  @override
  Widget build(BuildContext context) {
    final available = equipment.isAvailable;
    final previewImage = equipment.imageBytesList.isNotEmpty
        ? equipment.imageBytesList.first
        : equipment.imageBytes;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: isFeatured ? AppPalette.of(context).panel : null,
      elevation: isFeatured ? 2 : 1,
      shadowColor: Colors.black.withValues(alpha: isFeatured ? 0.1 : 0.12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppPalette.of(context).border),
      ),
      child: InkWell(
        onTap: () => EquipmentDetailsDialog.show(context, equipment),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 112,
              width: double.infinity,
              color: previewImage == null ? AppColors.ink : Colors.white,
              alignment: Alignment.center,
              child: previewImage == null
                  ? Icon(equipment.icon, color: Colors.white, size: 52)
                  : Image.memory(
                      previewImage,
                      key: const Key('equipment-card-image'),
                      fit: BoxFit.contain,
                      width: double.infinity,
                      height: 112,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) =>
                          Icon(equipment.icon, color: Colors.black38, size: 52),
                    ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      equipment.category.toUpperCase(),
                      style: TextStyle(
                        color: AppPalette.of(context).accent,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      equipment.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 7),
                    Text(
                      equipment.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppPalette.of(context).muted,
                        fontSize: 13,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: available
                                ? AppPalette.of(context).success
                                : AppColors.csunRed,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            available
                                ? '${equipment.availableUnits} of '
                                      '${equipment.totalUnits} available'
                                : 'Currently unavailable',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: onReserve,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            visualDensity: VisualDensity.compact,
                          ),
                          child: Text(
                            available ? 'Reserve' : 'Join waitlist',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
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
}
