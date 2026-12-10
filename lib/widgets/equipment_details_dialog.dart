import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../models/equipment.dart';

class EquipmentDetailsDialog extends StatefulWidget {
  const EquipmentDetailsDialog({super.key, required this.equipment});

  final Equipment equipment;

  static Future<void> show(BuildContext context, Equipment equipment) {
    return showDialog<void>(
      context: context,
      builder: (_) => EquipmentDetailsDialog(equipment: equipment),
    );
  }

  @override
  State<EquipmentDetailsDialog> createState() => _EquipmentDetailsDialogState();
}

class _EquipmentDetailsDialogState extends State<EquipmentDetailsDialog> {
  final _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final equipment = widget.equipment;
    final images = equipment.imageBytesList.isNotEmpty
        ? equipment.imageBytesList
        : equipment.imageBytes == null
        ? const []
        : [equipment.imageBytes!];

    return AlertDialog(
      backgroundColor: AppPalette.of(context).surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 260,
                  width: double.infinity,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ColoredBox(
                          color: AppPalette.of(context)
                              .neutral(Color(0xFFF1F3F6)),
                          child: images.isEmpty
                              ? Center(
                                  child: Icon(
                                    equipment.icon,
                                    size: 56,
                                    color: AppPalette.of(context).muted,
                                  ),
                                )
                              : PageView.builder(
                                  key: const Key(
                                    'student-equipment-image-carousel',
                                  ),
                                  controller: _pageController,
                                  itemCount: images.length,
                                  onPageChanged: (index) {
                                    setState(() => _currentPage = index);
                                  },
                                  itemBuilder: (context, index) => Image.memory(
                                    images[index],
                                    key: Key('student-equipment-photo-$index'),
                                    fit: BoxFit.contain,
                                    gaplessPlayback: true,
                                    errorBuilder: (_, _, _) => Center(
                                      child: Icon(
                                        equipment.icon,
                                        size: 56,
                                        color: AppPalette.of(context).muted,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                      if (images.length > 1) ...[
                        Positioned(
                          left: 8,
                          top: 0,
                          bottom: 0,
                          child: Center(
                            child: IconButton.filled(
                              tooltip: 'Previous image',
                              onPressed: _currentPage == 0
                                  ? null
                                  : () => _pageController.previousPage(
                                      duration: const Duration(
                                        milliseconds: 250,
                                      ),
                                      curve: Curves.easeInOut,
                                    ),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.9,
                                ),
                                foregroundColor: AppPalette.of(context).ink,
                                minimumSize: const Size(40, 40),
                                padding: EdgeInsets.zero,
                              ),
                              icon: const Icon(Icons.chevron_left),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          top: 0,
                          bottom: 0,
                          child: Center(
                            child: IconButton.filled(
                              tooltip: 'Next image',
                              onPressed: _currentPage == images.length - 1
                                  ? null
                                  : () => _pageController.nextPage(
                                      duration: const Duration(
                                        milliseconds: 250,
                                      ),
                                      curve: Curves.easeInOut,
                                    ),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.9,
                                ),
                                foregroundColor: AppPalette.of(context).ink,
                                minimumSize: const Size(40, 40),
                                padding: EdgeInsets.zero,
                              ),
                              icon: const Icon(Icons.chevron_right),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (images.length > 1) ...[
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var index = 0; index < images.length; index++)
                      Container(
                        width: _currentPage == index ? 18 : 7,
                        height: 7,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: _currentPage == index
                              ? AppColors.csunRed
                              : const Color(0xFFC9CED6),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              Text(
                equipment.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                equipment.category,
                style: TextStyle(
                  color: AppPalette.of(context).accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (equipment.description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(equipment.description),
              ],
              const SizedBox(height: 12),
              Text(
                equipment.isAvailable
                    ? '${equipment.availableUnits} of ${equipment.totalUnits} '
                          'units available'
                    : 'Currently unavailable',
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
