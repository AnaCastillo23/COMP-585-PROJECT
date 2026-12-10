// lib/screens/student/equipment_catalog.dart
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/mock_data.dart';
import '../../models/equipment.dart';
import '../../services/equipment_service.dart';
import '../../services/reservation_service.dart';
import '../../widgets/equipment_card.dart';
import '../../widgets/equipment_reservation_flow.dart';

class EquipmentCatalogScreen extends StatefulWidget {
  const EquipmentCatalogScreen({
    super.key,
    this.reservationService,
    this.equipmentService,
    this.studentUid = 'prototype-student',
  });

  final ReservationService? reservationService;

  /// When provided, the catalog shows the real inventory from this service.
  /// When null (widget tests), it falls back to [mockEquipment].
  final EquipmentService? equipmentService;

  // Temporary fallback until authentication passes the signed-in UID.
  final String studentUid;

  @override
  State<EquipmentCatalogScreen> createState() => _EquipmentCatalogScreenState();
}

class _EquipmentCatalogScreenState extends State<EquipmentCatalogScreen> {
  late final ReservationService _reservationService;

  // Created once so typing in the search box doesn't restart the stream.
  late final Stream<List<Equipment>>? _stream = widget.equipmentService
      ?.watchEquipment();

  String _query = '';
  String _category = 'All';

  @override
  void initState() {
    super.initState();
    _reservationService =
        widget.reservationService ?? InMemoryReservationService.shared;
  }

  List<String> _categoriesOf(List<Equipment> all) => [
    'All',
    ...{for (final item in all) item.category},
  ];

  List<Equipment> _filter(List<Equipment> all) {
    final normalizedQuery = _query.trim().toLowerCase();

    return all.where((item) {
      final matchesCategory = _category == 'All' || item.category == _category;
      final matchesSearch =
          normalizedQuery.isEmpty ||
          item.name.toLowerCase().contains(normalizedQuery) ||
          item.category.toLowerCase().contains(normalizedQuery);

      return matchesCategory && matchesSearch;
    }).toList();
  }

  void _requestEquipment(Equipment equipment) {
    unawaited(
      showEquipmentReservationFlow(
        context: context,
        equipment: equipment,
        reservationService: _reservationService,
        studentUid: widget.studentUid,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stream = _stream;
    if (stream == null) {
      return _buildCatalog(mockEquipment);
    }

    return StreamBuilder<List<Equipment>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('Could not load equipment.\n${snapshot.error}'),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return _buildCatalog(snapshot.data!);
      },
    );
  }

  Widget _buildCatalog(List<Equipment> all) {
    final filtered = _filter(all);
    final categories = _categoriesOf(all);

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1200
            ? 4
            : constraints.maxWidth >= 850
            ? 3
            : constraints.maxWidth >= 560
            ? 2
            : 1;

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Browse Equipment',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Search available cameras, audio kits, computers, and accessories.',
                style: TextStyle(color: AppPalette.of(context).muted),
              ),
              const SizedBox(height: 20),
              TextField(
                onChanged: (value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  hintText: 'Search by equipment name or category',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 16),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final category in categories) ...[
                      FilterChip(
                        label: Text(category),
                        selected: _category == category,
                        showCheckmark: false,
                        onSelected: (_) {
                          setState(() => _category = category);
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                '${filtered.length} items',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              if (filtered.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 64),
                  child: Center(
                    child: Text('No equipment matches your search.'),
                  ),
                )
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: filtered.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                    mainAxisExtent: 336,
                  ),
                  itemBuilder: (context, index) {
                    final equipment = filtered[index];

                    return EquipmentCard(
                      equipment: equipment,
                      onReserve: () => _requestEquipment(equipment),
                      isFeatured: true,
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}
