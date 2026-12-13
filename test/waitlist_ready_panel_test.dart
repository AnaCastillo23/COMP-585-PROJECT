import 'dart:async';

import 'package:comp_585_project/models/reservation.dart';
import 'package:comp_585_project/screens/staff/waitlist_ready_panel.dart';
import 'package:comp_585_project/services/ready_waitlist_pickups.dart';
import 'package:comp_585_project/services/reservation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _recorder = ReadyWaitlistPickup(
  equipmentId: 'recorder',
  equipmentName: 'Demo Audio Recorder',
  availableUnits: 1,
  waitingStudents: 2,
);

void main() {
  testWidgets(
    'an offer starts once and the card clears when no pickup is ready',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final rows = StreamController<List<ReadyWaitlistPickup>>();
      addTearDown(rows.close);
      final pendingOffer = Completer<Reservation>();
      final offers = <String>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WaitlistReadyPanel(
                watch: () => rows.stream,
                offerNext: (pickup) {
                  offers.add(pickup.equipmentId);
                  return pendingOffer.future;
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('Waitlist ready'), findsNothing);

      rows.add(const [_recorder]);
      await tester.pumpAndSettle();
      expect(find.text('Waitlist ready'), findsOneWidget);
      expect(find.text('1 available · 2 waiting'), findsOneWidget);
      await tester.tap(find.text('Offer next pickup'));
      await tester.pumpAndSettle();
      expect(offers, ['recorder']);
      final busyButton = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Offering…'),
      );
      expect(busyButton.onPressed, isNull);

      rows.add(const []);
      pendingOffer.complete(
        Reservation.create(
          id: 'EQ-2001',
          studentUid: 'demo-student',
          equipmentId: 'recorder',
          equipmentName: 'Demo Audio Recorder',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Waitlist ready'), findsNothing);
      expect(find.textContaining('The student has 24 hours.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a rejected offer reports instead of hiding the queue', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WaitlistReadyPanel(
            watch: () => Stream.value(const [_recorder]),
            offerNext: (_) async {
              throw const ReservationServiceException(
                'No units are available.',
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Offer next pickup'));
    await tester.pumpAndSettle();
    expect(find.text('No units are available.'), findsOneWidget);
    expect(find.text('Offer next pickup'), findsOneWidget);
  });

  testWidgets('release and queue cancellation update the next student live', (
    tester,
  ) async {
    final stock = StreamController<List<WaitlistStock>>();
    final queues = StreamController<Map<String, WaitlistQueue>>();
    addTearDown(stock.close);
    addTearDown(queues.close);
    final ready = combineReadyWaitlistPickups(stock.stream, queues.stream);
    void availability(int units) => stock.add([
      (
        equipmentId: 'recorder',
        equipmentName: 'Demo Audio Recorder',
        availableUnits: units,
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WaitlistReadyPanel(
            watch: () => ready,
            studentName: (uid) async =>
                {'a': 'Student A', 'b': 'Student B'}[uid],
            offerNext: (_) async => throw UnimplementedError(),
          ),
        ),
      ),
    );
    queues.add({'recorder': (count: 2, nextStudentUid: 'a')});
    availability(0);
    await tester.pumpAndSettle();
    expect(find.text('Waitlist ready'), findsNothing);

    availability(1); // A cancellation released a held unit.
    await tester.pumpAndSettle();
    expect(find.text('Next in line: Student A'), findsOneWidget);

    queues.add({'recorder': (count: 1, nextStudentUid: 'b')});
    await tester.pumpAndSettle();
    expect(find.text('Next in line: Student A'), findsNothing);
    expect(find.text('Next in line: Student B'), findsOneWidget);

    queues.add({});
    await tester.pumpAndSettle();
    expect(find.text('Waitlist ready'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
