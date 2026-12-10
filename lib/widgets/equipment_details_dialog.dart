import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/equipment.dart';
import 'equipment_product_details.dart';

enum EquipmentDetailsAction { request, edit, manage }

class EquipmentDetailsDialog extends StatelessWidget {
  const EquipmentDetailsDialog({
    super.key,
    required this.equipment,
    this.staffUnits,
  });

  final Equipment equipment;
  final Widget? staffUnits;

  static Future<EquipmentDetailsAction?> show(
    BuildContext context,
    Equipment equipment, {
    Widget? staffUnits,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<EquipmentDetailsAction>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (_) =>
          EquipmentDetailsDialog(equipment: equipment, staffUnits: staffUnits),
    );
    final result = await navigator.push(route);
    // Finish the exit animation before opening a reservation or edit dialog.
    await route.completed;
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppPalette.of(context);
    final media = MediaQuery.of(context);
    final height = math.min(740.0, media.size.height * 0.90);
    final isStaff = staffUnits != null;
    return Dialog(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 820,
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EquipmentProductHeader(
              equipment: equipment,
              compact: height < 450,
              galleryKey: Key(
                isStaff
                    ? 'item-details-image-carousel'
                    : 'student-equipment-image-carousel',
              ),
              onClose: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: EquipmentDetailTabs(
                equipment: equipment,
                fillHeight: true,
                units: staffUnits,
              ),
            ),
            Divider(height: 1, color: colors.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              child: isStaff
                  ? Row(
                      children: [
                        IconButton.outlined(
                          tooltip: 'Edit equipment',
                          onPressed: () =>
                              Navigator.of(context)
                                  .pop(EquipmentDetailsAction.edit),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                Navigator.of(context)
                                    .pop(EquipmentDetailsAction.manage),
                            child: const Text(
                              'Waitlist & care guide',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: Text(
                            equipment.isAvailable
                                ? '${equipment.availableUnits} available'
                                : 'No units available',
                            style: TextStyle(color: colors.muted),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () =>
                              Navigator.of(context)
                                  .pop(EquipmentDetailsAction.request),
                          child: Text(
                            equipment.isAvailable ? 'Reserve' : 'Join waitlist',
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
