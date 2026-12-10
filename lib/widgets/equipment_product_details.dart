import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/equipment_specifications.dart';
import '../models/equipment.dart';
import 'equipment_image.dart';

class EquipmentProductHeader extends StatelessWidget {
  const EquipmentProductHeader({
    super.key,
    required this.equipment,
    this.compact = false,
    this.onClose,
    this.galleryKey,
  });

  final Equipment equipment;
  final bool compact;
  final VoidCallback? onClose;
  final Key? galleryKey;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: compact ? 88 : (constraints.maxWidth < 490 ? 138 : 208),
            child: _EquipmentPhotoGallery(
              equipment: equipment,
              onClose: onClose,
              galleryKey: galleryKey,
            ),
          ),
          DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF2A2D36), Color(0xFF171A22)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                compact ? 9 : 14,
                20,
                compact ? 10 : 15,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    equipment.name,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleLarge
                        ?.copyWith(color: Colors.white),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    runSpacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: equipment.isAvailable
                              ? const Color(0xFFE3F6EA)
                              : const Color(0xFFF9E6C6),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          equipment.isAvailable ? 'Available' : 'Unavailable',
                          style: TextStyle(
                            color: equipment.isAvailable
                                ? const Color(0xFF1B6239)
                                : const Color(0xFF754617),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        equipment.category,
                        style: const TextStyle(
                          color: Color(0xFFD7DCE6),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _EquipmentPhotoGallery extends StatefulWidget {
  const _EquipmentPhotoGallery({
    required this.equipment,
    this.onClose,
    this.galleryKey,
  });

  final Equipment equipment;
  final VoidCallback? onClose;
  final Key? galleryKey;

  @override
  State<_EquipmentPhotoGallery> createState() => _EquipmentPhotoGalleryState();
}

class _EquipmentPhotoGalleryState extends State<_EquipmentPhotoGallery> {
  final _controller = PageController();
  int _selected = 0;

  @override
  void didUpdateWidget(covariant _EquipmentPhotoGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.equipment.id != widget.equipment.id ||
        (_selected > 0 &&
            _selected >= equipmentPhotos(widget.equipment).length)) {
      _selected = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controller.hasClients) {
          _controller.jumpToPage(0);
        }
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _move(int direction) {
    if (!_controller.hasClients) {
      return;
    }
    _controller.animateToPage(
      _selected + direction,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = equipmentPhotos(widget.equipment);
    final hasPages = photos.length > 1;
    final style = IconButton.styleFrom(
      backgroundColor: const Color(0xE0222530),
      foregroundColor: Colors.white,
      disabledBackgroundColor: const Color(0x60222530),
      disabledForegroundColor: const Color(0xFFC5CAD4),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          key: widget.galleryKey,
          controller: _controller,
          itemCount: photos.isEmpty ? 1 : photos.length,
          onPageChanged: (index) => setState(() => _selected = index),
          itemBuilder: (context, index) => EquipmentImage(
            equipment: widget.equipment,
            photo: photos.isEmpty ? null : photos[index],
            fit: BoxFit.contain,
            imageKey: Key('student-equipment-photo-$index'),
          ),
        ),
        if (hasPages) ...[
          Positioned.fill(
            left: 8,
            right: 8,
            child: Align(
              alignment: Alignment.centerLeft,
              child: IconButton.filled(
                tooltip: 'Previous image',
                onPressed: _selected > 0 ? () => _move(-1) : null,
                style: style,
                icon: const Icon(Icons.chevron_left),
              ),
            ),
          ),
          Positioned.fill(
            left: 8,
            right: 8,
            child: Align(
              alignment: Alignment.centerRight,
              child: IconButton.filled(
                tooltip: 'Next image',
                onPressed: _selected + 1 < photos.length
                    ? () => _move(1)
                    : null,
                style: style,
                icon: const Icon(Icons.chevron_right),
              ),
            ),
          ),
        ],
        if (photos.isNotEmpty)
          Positioned(
            left: 12,
            bottom: 10,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xE0222530),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                child: Text(
                  [
                    if (photos.first.url != null) 'Reference photo',
                    if (hasPages) '${_selected + 1} / ${photos.length}',
                    if (!hasPages && photos.first.url == null)
                      'Equipment photo',
                  ].join('  ·  '),
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
            ),
          ),
        if (widget.onClose case final close?)
          Positioned(
            top: 8,
            right: 8,
            child: IconButton.filled(
              tooltip: 'Close',
              onPressed: close,
              style: style,
              icon: const Icon(Icons.close),
            ),
          ),
      ],
    );
  }
}

class EquipmentDetailTabs extends StatelessWidget {
  const EquipmentDetailTabs({
    super.key,
    required this.equipment,
    this.fillHeight = false,
    this.units,
  });

  final Equipment equipment;
  final bool fillHeight;
  final Widget? units;

  @override
  Widget build(BuildContext context) {
    final pages = [
      _EquipmentOverview(equipment: equipment),
      _EquipmentSpecs(description: equipment.description),
      ?units,
    ];

    Widget page(int index) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: pages[index],
    );

    return DefaultTabController(
      length: pages.length,
      child: Builder(
        builder: (context) {
          final controller = DefaultTabController.of(context);
          return Column(
            mainAxisSize: fillHeight ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerColor: AppPalette.of(context).border,
                indicatorColor: AppPalette.of(context).accent,
                tabs: [
                  const Tab(text: 'Overview'),
                  const Tab(text: 'Specs'),
                  if (units != null) const Tab(text: 'Units'),
                ],
              ),
              if (fillHeight)
                Expanded(
                  child: TabBarView(
                    children: [
                      for (var index = 0; index < pages.length; index++)
                        ListView(
                          key: PageStorageKey('equipment-details-tab-$index'),
                          primary: false,
                          padding: EdgeInsets.zero,
                          children: [page(index)],
                        ),
                    ],
                  ),
                )
              else
                AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) => page(controller.index),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _EquipmentOverview extends StatelessWidget {
  const _EquipmentOverview({required this.equipment});

  final Equipment equipment;

  @override
  Widget build(BuildContext context) {
    final colors = AppPalette.of(context);
    final description = equipment.description.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          description.isEmpty
              ? 'No description has been added yet.'
              : description,
          style: TextStyle(color: colors.ink, height: 1.45),
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: colors.panel,
            border: Border.all(color: colors.border),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Availability',
                style: TextStyle(color: colors.muted, fontSize: 12),
              ),
              const SizedBox(height: 5),
              Text(
                '${equipment.availableUnits} of ${equipment.totalUnits} units available',
                style: TextStyle(
                  color: equipment.isAvailable ? colors.success : colors.muted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _EquipmentSpecs extends StatelessWidget {
  const _EquipmentSpecs({required this.description});

  final String description;

  @override
  Widget build(BuildContext context) {
    final rows = equipmentSpecifications(description);
    final colors = AppPalette.of(context);
    if (rows.isEmpty) {
      return Text(
        'No specifications have been added for this item.',
        style: TextStyle(color: colors.muted),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 450;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Specifications',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'From the equipment description.',
              style: TextStyle(color: colors.muted, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Table(
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              columnWidths: const {
                0: FlexColumnWidth(0.39),
                1: FlexColumnWidth(0.61),
              },
              border: TableBorder(
                horizontalInside: BorderSide(color: colors.border),
              ),
              children: [
                for (var index = 0; index < rows.length; index++)
                  TableRow(
                    decoration: index.isEven
                        ? BoxDecoration(color: colors.panel)
                        : null,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        child: Text(
                          rows[index].label,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: colors.muted,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        child: Text(
                          rows[index].value,
                          textAlign: wide ? TextAlign.end : TextAlign.start,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
