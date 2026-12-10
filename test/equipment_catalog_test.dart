import 'dart:typed_data';

import 'package:comp_585_project/screens/student/equipment_catalog.dart';
import 'package:comp_585_project/core/theme/app_theme.dart';
import 'package:comp_585_project/models/equipment.dart';
import 'package:comp_585_project/services/reservation_service.dart';
import 'package:comp_585_project/widgets/equipment_card.dart';
import 'package:comp_585_project/widgets/equipment_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('equipment image decoding can be skipped for stats', () {
    const equipmentData = {
      'name': 'Camera',
      'category': 'Cameras',
      'description': 'Camera body',
      'imageBase64': 'AQID',
      'imageBase64List': ['BAUG'],
    };

    final withImages = Equipment.fromMap('camera', equipmentData);
    final withoutImages = Equipment.fromMap(
      'camera',
      equipmentData,
      includeImages: false,
    );

    expect(withImages.imageBytes, isNotNull);
    expect(withImages.imageBytesList, hasLength(1));
    expect(withoutImages.imageBytes, isNull);
    expect(withoutImages.imageBytesList, isEmpty);
    expect(withoutImages.name, 'Camera');
  });

  testWidgets('category filter pills do not show checkmarks', (tester) async {
    final service = InMemoryReservationService();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EquipmentCatalogScreen(
            reservationService: service,
            studentUid: 'student-1',
          ),
        ),
      ),
    );

    final filterChips = tester.widgetList<FilterChip>(find.byType(FilterChip));

    expect(filterChips, isNotEmpty);
    expect(filterChips.every((chip) => chip.showCheckmark == false), isTrue);
    expect(filterChips.first.selected, isTrue);
  });

  testWidgets(
    'tapping an equipment card opens photos, specs, and the reservation action',
    (tester) async {
      var requests = 0;
      const description = 'Sensor: 24.2 MP APS-C\nVideo: 4K/30p';
      final equipment = Equipment(
        id: 'EQ-42',
        name: 'Studio Camera',
        category: 'Cameras',
        description: description,
        availableUnits: 2,
        totalUnits: 3,
        imageBytes: Uint8List.fromList([1, 2, 3]),
        imageBytesList: [
          Uint8List.fromList([1, 2, 3]),
          Uint8List.fromList([4, 5, 6]),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                height: 336,
                child: EquipmentCard(
                  equipment: equipment,
                  onReserve: () => requests++,
                ),
              ),
            ),
          ),
        ),
      );

      final thumbnail = tester.widget<Image>(
        find.byKey(const Key('equipment-card-image')),
      );
      expect(thumbnail.image, isA<MemoryImage>());
      expect(thumbnail.fit, BoxFit.contain);

      await tester.tap(find.byType(EquipmentCard));
      await tester.pumpAndSettle();

      final dialog = tester.widget<Dialog>(find.byType(Dialog));
      expect(dialog.backgroundColor, Colors.white);
      expect(dialog.surfaceTintColor, Colors.transparent);
      expect(find.text('Studio Camera'), findsNWidgets(2));
      expect(find.text(description), findsNWidgets(2));
      expect(find.text('Cameras'), findsOneWidget);
      expect(find.text('2 of 3 units available'), findsOneWidget);
      expect(
        find.byKey(const Key('student-equipment-photo-0')),
        findsOneWidget,
      );
      expect(find.text('360° View'), findsNothing);

      await tester.tap(find.byTooltip('Next image'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('student-equipment-photo-1')),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('Previous image'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('student-equipment-photo-0')),
        findsOneWidget,
      );

      await tester.tap(find.text('Specs'));
      await tester.pumpAndSettle();
      expect(find.text('Sensor'), findsOneWidget);
      expect(find.text('24.2 MP APS-C'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Reserve'));
      await tester.pumpAndSettle();
      expect(requests, 1);
      expect(find.byType(Dialog), findsNothing);
    },
  );

  test('uploaded photos take precedence over the exact-model fallback', () {
    const equipment = Equipment(
      id: 'canon-r50',
      name: 'Canon EOS R50',
      category: 'Cameras',
      description: '',
      availableUnits: 1,
      totalUnits: 1,
    );
    expect(equipmentPhotos(equipment), hasLength(2));
    expect(equipmentPhotos(equipment).first.url, isNotNull);
    final uploaded = Uint8List.fromList([0, 1, 2]);
    final photos = equipmentPhotos(
      equipment.copyWith(imageBytesList: [uploaded]),
    );
    expect(photos.single.bytes, same(uploaded));
    expect(photos.single.url, isNull);
  });

  testWidgets(
    'phone-width dark details handle missing photos and show waitlist',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(340, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var requests = 0;
      const equipment = Equipment(
        id: 'misc-kit',
        name: 'Production Accessory Kit',
        category: 'Accessory Kits',
        description: 'Includes: Carry bag, mounting hardware, and a long adjustable handle',
        availableUnits: 0,
        totalUnits: 1,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 302,
                height: 336,
                child: EquipmentCard(
                  equipment: equipment,
                  onReserve: () => requests++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text(equipment.name));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Specs'));
      await tester.pumpAndSettle();
      expect(find.text('Includes'), findsOneWidget);
      expect(
        find.text('Carry bag, mounting hardware, and a long adjustable handle'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Join waitlist'));
      await tester.pumpAndSettle();
      expect(requests, 1);
    },
  );

  testWidgets('unavailable equipment can be added to the waitlist', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final service = InMemoryReservationService(
      initialWaitlistCounts: const {'EQ-1003': 2},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EquipmentCatalogScreen(
            reservationService: service,
            studentUid: 'student-1',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final waitlistButton = find.widgetWithText(TextButton, 'Join waitlist');

    expect(waitlistButton, findsOneWidget);

    await tester.tap(waitlistButton);
    await tester.pumpAndSettle();

    expect(
      find.text('Join waitlist for Zoom H6 Audio Recorder?'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Join waitlist'));
    await tester.pumpAndSettle();

    final entries = await service.getWaitlistEntriesForStudent('student-1');

    expect(entries, hasLength(1));
    expect(entries.single.equipmentId, 'EQ-1003');
    expect(entries.single.position, 3);
  });
}
