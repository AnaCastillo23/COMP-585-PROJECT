import 'package:comp_585_project/models/loan.dart';
import 'package:comp_585_project/models/rental_focus.dart';
import 'package:comp_585_project/models/user_role.dart';
import 'package:comp_585_project/screens/student/my_rentals.dart';
import 'package:comp_585_project/screens/student/student_dashboard.dart';
import 'package:comp_585_project/services/lending_notifications.dart';
import 'package:comp_585_project/services/reservation_service.dart';
import 'package:comp_585_project/widgets/lending_notification_center.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _student = 'test-student';

void main() {
  for (final kind in RentalEntryKind.values) {
    testWidgets('My Equipment opens and reveals its ${kind.name} card', (
      tester,
    ) async {
      final surface = kind == RentalEntryKind.loan
          ? const Size(1440, 900)
          : const Size(390, 760);
      await tester.binding.setSurfaceSize(surface);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final service = InMemoryReservationService();
      addTearDown(service.dispose);
      final now = DateTime.now();
      final loan = Loan(
        id: 'tripod-loan',
        studentUid: _student,
        studentId: '900000001',
        studentName: 'Sample Student',
        equipmentId: 'tripod-type',
        equipmentName: 'Sample Checked-out Tripod',
        unitId: 'EQ-0987',
        checkedOutAt: now.subtract(const Duration(days: 2)),
        dueAt: now.add(const Duration(days: 12)),
      );
      final hold = await service.createReservation(
        studentUid: _student,
        equipmentId: 'camera-type',
        equipmentName: 'Sample Pickup Camera',
        category: 'Cameras',
      );
      final wait = await service.joinWaitlist(
        studentUid: _student,
        equipmentId: 'audio-type',
        equipmentName: 'Sample Waitlisted Recorder',
        category: 'Audio Equipment',
      );
      final (name, id, detail) = switch (kind) {
        RentalEntryKind.loan => (loan.equipmentName, loan.id, null),
        RentalEntryKind.pickup => (
          hold.equipmentName,
          hold.id,
          'Pickup details',
        ),
        RentalEntryKind.waitlist => (
          wait.equipmentName,
          wait.id,
          'Waitlist details',
        ),
      };
      RentalFocus? focus;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => focus == null
                  ? StudentDashboardScreen(
                      studentUid: _student,
                      reservationService: service,
                      loanStream: Stream.value([loan]),
                      onBrowseAll: () {},
                      onOpenRental: (entry) => setState(() => focus = entry),
                    )
                  : MyRentalsScreen(
                      studentUid: _student,
                      reservationService: service,
                      loanStream: Stream.value([loan]),
                      focus: focus,
                    ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final item = find.text(name);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();

      expect(focus, (kind: kind, id: id));
      expect(find.text('My Rentals'), findsOneWidget);
      final selected = find.ancestor(
        of: item,
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.selected == true,
        ),
      );
      expect(selected, findsOneWidget);
      expect(tester.getRect(item).overlaps(Offset.zero & surface), isTrue);
      if (detail != null) {
        final button = find.descendant(
          of: selected,
          matching: find.text(detail),
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: find.byType(AlertDialog), matching: item),
          findsOneWidget,
        );
      } else {
        expect(
          find.descendant(of: selected, matching: find.textContaining('Due ')),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a missing deep link still opens the current rentals', (
    tester,
  ) async {
    final service = InMemoryReservationService();
    addTearDown(service.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MyRentalsScreen(
            studentUid: _student,
            reservationService: service,
            loanStream: const Stream<List<Loan>>.empty(),
            focus: (kind: RentalEntryKind.pickup, id: 'expired-pickup'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('My Rentals'), findsOneWidget);
    expect(
      find.textContaining('That entry is no longer listed'),
      findsOneWidget,
    );
    expect(find.text('Pending Pickup'), findsOneWidget);
  });

  testWidgets('reopening a return alert reveals the exact historical loan', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 570));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final service = InMemoryReservationService();
    addTearDown(service.dispose);
    final now = DateTime.now();
    Loan sampleLoan(String id, String name, {DateTime? returnedAt}) => Loan(
      id: id,
      studentUid: _student,
      studentId: '900000001',
      studentName: 'Sample Student',
      equipmentId: 'camera-type',
      equipmentName: name,
      // The same physical unit was borrowed again after the first return.
      unitId: 'EQ-0987',
      checkedOutAt: now.subtract(const Duration(days: 4)),
      dueAt: now.add(const Duration(days: 10)),
      returnedAt: returnedAt,
    );
    final oldLoan = sampleLoan(
      'old-loan',
      'Sample Returned Camera',
      returnedAt: now.subtract(const Duration(hours: 1)),
    );
    final loans = [
      oldLoan,
      sampleLoan('current-loan', 'Sample Current Camera'),
    ];
    final loanStream = Stream.value(loans);
    final feed = ValueNotifier(
      AsyncSnapshot.withData(
        ConnectionState.active,
        buildLendingUpdates(
          role: UserRole.student,
          loans: loans,
          holds: [],
          now: now,
        ),
      ),
    );
    addTearDown(feed.dispose);
    RentalFocus? focus;
    Object? request;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                TextButton(
                  onPressed: () async {
                    final update = await showDialog<LendingUpdate>(
                      context: context,
                      builder: (_) => LendingNotificationHistory(feed: feed),
                    );
                    if (update == null || !context.mounted) return;
                    setState(() {
                      focus = update.studentRentalFocus;
                      request = Object();
                    });
                  },
                  child: const Text('Open notification history'),
                ),
                Expanded(
                  child: MyRentalsScreen(
                    studentUid: _student,
                    reservationService: service,
                    loanStream: loanStream,
                    focus: focus,
                    focusRequest: request,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final returned = find.text(oldLoan.equipmentName);
    final screen = find.byType(MyRentalsScreen);
    bool returnedVisible() =>
        tester.getRect(returned).overlaps(tester.getRect(screen));
    Future<void> openAlert() async {
      await tester.tap(find.text('Open notification history'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rental returned'));
      await tester.pumpAndSettle();
    }

    expect(returnedVisible(), isFalse);
    await openAlert();
    expect(focus, (kind: RentalEntryKind.loan, id: 'old-loan'));
    expect(returnedVisible(), isTrue);
    expect(
      find.ancestor(
        of: returned,
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.selected == true,
        ),
      ),
      findsOneWidget,
    );

    await tester.drag(
      find.descendant(of: screen, matching: find.byType(SingleChildScrollView)),
      const Offset(0, 900),
    );
    await tester.pumpAndSettle();
    expect(returnedVisible(), isFalse);
    await openAlert();
    expect(returnedVisible(), isTrue);
    expect(tester.takeException(), isNull);
  });
}
