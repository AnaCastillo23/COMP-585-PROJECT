import 'package:comp_585_project/screens/student/my_rentals.dart';
import 'package:comp_585_project/models/loan.dart';
import 'package:comp_585_project/services/reservation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('checked-out cards have consistent widths on mobile', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime.now();
    final loans = [
      Loan(
        id: 'loan-short',
        studentUid: 'student-1',
        studentId: '000000001',
        studentName: 'Student One',
        equipmentId: 'camera-short',
        equipmentName: 'Short Name',
        unitId: 'EQ-1001',
        checkedOutAt: now,
        dueAt: now.add(const Duration(days: 10)),
      ),
      Loan(
        id: 'loan-long',
        studentUid: 'student-1',
        studentId: '000000001',
        studentName: 'Student One',
        equipmentId: 'camera-long',
        equipmentName: 'A Much Longer Equipment Name',
        unitId: 'EQ-1002',
        checkedOutAt: now,
        dueAt: now.add(const Duration(days: 10)),
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MyRentalsScreen(
            reservationService: InMemoryReservationService(),
            studentUid: 'student-1',
            loanStream: Stream.value(loans),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder loanCardFor(String equipmentName) => find.ancestor(
      of: find.text(equipmentName),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).border != null,
      ),
    );

    expect(
      tester.getSize(loanCardFor('Short Name').first).width,
      tester.getSize(loanCardFor('A Much Longer Equipment Name').first).width,
    );
  });

  testWidgets('student sees active and returned loans from their account', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime.now();
    final activeLoan = Loan(
      id: 'loan-active',
      studentUid: 'student-1',
      studentId: '000000001',
      studentName: 'Student One',
      equipmentId: 'camera',
      equipmentName: 'Student One Camera',
      unitId: 'EQ-1001',
      checkedOutAt: now.subtract(const Duration(days: 4)),
      dueAt: now.add(const Duration(days: 10)),
    );
    final returnedLoan = Loan(
      id: 'loan-returned',
      studentUid: 'student-1',
      studentId: '000000001',
      studentName: 'Student One',
      equipmentId: 'recorder',
      equipmentName: 'Student One Recorder',
      unitId: 'EQ-1002',
      checkedOutAt: now.subtract(const Duration(days: 40)),
      dueAt: now.subtract(const Duration(days: 26)),
      returnedAt: now.subtract(const Duration(days: 27)),
    );
    final reservationService = InMemoryReservationService();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MyRentalsScreen(
            reservationService: reservationService,
            studentUid: 'student-1',
            loanStream: Stream.value([activeLoan, returnedLoan]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Student One Camera'), findsOneWidget);
    expect(find.text('Student One Recorder'), findsOneWidget);
    expect(find.text('Loan History'), findsOneWidget);
    expect(find.textContaining('Returned '), findsOneWidget);
    expect(find.text('Canon EOS R50 Camera'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Loan History')).dy,
      greaterThan(tester.getTopLeft(find.text('Waitlist')).dy),
    );
  });

  testWidgets('new reservation appears under pending pickup', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final currentTime = DateTime.now();
    final service = InMemoryReservationService(clock: () => currentTime);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MyRentalsScreen(
            reservationService: service,
            studentUid: 'student-1',
            loanStream: Stream.value(const <Loan>[]),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(
      find.text('You do not have any equipment waiting for pickup.'),
      findsOneWidget,
    );

    await service.createReservation(
      studentUid: 'student-1',
      equipmentId: 'test-camera',
      equipmentName: 'Test Reservation Camera',
    );

    await tester.pumpAndSettle();

    expect(find.text('Test Reservation Camera'), findsOneWidget);
    expect(find.text('Pickup details'), findsOneWidget);
  });

  testWidgets('new waitlist entry appears with its queue position', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final currentTime = DateTime.now();
    final service = InMemoryReservationService(
      clock: () => currentTime,
      initialWaitlistCounts: const {'EQ-1003': 2},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MyRentalsScreen(
            reservationService: service,
            studentUid: 'student-1',
            loanStream: Stream.value(const <Loan>[]),
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(
      find.text('You are not currently on any equipment waitlists.'),
      findsOneWidget,
    );

    await service.joinWaitlist(
      studentUid: 'student-1',
      equipmentId: 'EQ-1003',
      equipmentName: 'Zoom H6 Audio Recorder',
    );

    await tester.pumpAndSettle();

    expect(find.text('Zoom H6 Audio Recorder'), findsOneWidget);
    expect(find.text('Waitlist position #3'), findsOneWidget);
    expect(find.text('Waitlist details'), findsOneWidget);
  });
}
