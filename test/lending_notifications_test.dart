import 'package:comp_585_project/models/loan.dart';
import 'package:comp_585_project/models/rental_focus.dart';
import 'package:comp_585_project/models/reservation.dart';
import 'package:comp_585_project/models/user_role.dart';
import 'package:comp_585_project/services/lending_notifications.dart';
import 'package:comp_585_project/widgets/lending_notification_center.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 10, 12);
  Loan loan({DateTime? returnedAt}) => Loan(
    id: 'loan',
    studentUid: 'student',
    studentId: '100000001',
    studentName: 'Student',
    equipmentId: 'camera',
    equipmentName: 'Camera',
    unitId: 'EQ-1001',
    checkedOutAt: now.subtract(const Duration(days: 12)),
    dueAt: now.add(const Duration(days: 2)),
    returnedAt: returnedAt,
  );

  test(
    'opening the bell clears current counts and a new pickup increments it',
    () {
      final pending = Reservation.create(
        id: 'EQ-1002',
        equipmentId: 'camera',
        equipmentName: 'Camera',
        studentUid: 'student',
        reservedAt: now.subtract(const Duration(minutes: 1)),
      );
      final seen = now.subtract(const Duration(minutes: 2));
      final records = buildLendingUpdates(
        role: UserRole.student,
        loans: [loan()],
        holds: [pending],
        now: now,
      );
      expect(records.map((record) => record.kind), [
        LendingUpdateKind.pendingPickup,
        LendingUpdateKind.dueSoon,
      ]);
      expect(records.map((record) => record.studentRentalFocus), [
        (kind: RentalEntryKind.pickup, id: 'EQ-1002'),
        (kind: RentalEntryKind.loan, id: 'loan'),
      ]);
      expect(unreadLendingUpdates(records, null), 2);
      expect(unreadLendingUpdates(records, seen), 1);
      expect(unreadLendingUpdates(records, records.first.at), 0);
    },
  );

  test(
    'overdue is a new update, and staff do not receive due-soon messages',
    () {
      final student = buildLendingUpdates(
        role: UserRole.student,
        loans: [loan()],
        holds: [],
        now: now,
      );
      final staffBefore = buildLendingUpdates(
        role: UserRole.staff,
        loans: [loan()],
        holds: [],
        now: now,
      );
      final staffAfter = buildLendingUpdates(
        role: UserRole.staff,
        loans: [loan()],
        holds: [],
        now: now.add(const Duration(days: 2, minutes: 1)),
      );
      expect(student.single.kind, LendingUpdateKind.dueSoon);
      expect(staffBefore, isEmpty);
      expect(staffAfter.single.kind, LendingUpdateKind.overdue);
      expect(staffAfter.single.unitId, 'EQ-1001');
      expect(staffAfter.single.loanId, 'loan');
      expect(staffAfter.single.studentRentalFocus, (
        kind: RentalEntryKind.loan,
        id: 'loan',
      ));
      expect(unreadLendingUpdates(staffAfter, student.single.at), 1);
    },
  );

  test('expired holds are removed and a return has its own event time', () {
    final returnedAt = now.subtract(const Duration(minutes: 4));
    final expired = Reservation.create(
      id: 'EQ-1002',
      equipmentId: 'camera',
      equipmentName: 'Camera',
      studentUid: 'student',
      reservedAt: now.subtract(const Duration(days: 2)),
    );
    final updates = buildLendingUpdates(
      role: UserRole.student,
      loans: [loan(returnedAt: returnedAt)],
      holds: [expired],
      now: now,
    );
    expect(updates.single.kind, LendingUpdateKind.returned);
    expect(updates.single.at, returnedAt);
    expect(updates.single.studentRentalFocus, (
      kind: RentalEntryKind.loan,
      id: 'loan',
    ));
  });

  test('loan alerts without a record ID fall back to the My Rentals list', () {
    final update = LendingUpdate(
      kind: LendingUpdateKind.dueSoon,
      title: 'Return due soon',
      message: 'Camera',
      at: now,
      unitId: 'EQ-1001',
    );
    expect(update.studentRentalFocus, isNull);
  });

  testWidgets('staff badge clears and a notification hands off its unit', (
    tester,
  ) async {
    final reservation = Reservation.create(
      id: 'EQ-1002',
      equipmentId: 'camera',
      equipmentName: 'Camera',
      studentUid: 'student',
      reservedAt: now.subtract(const Duration(minutes: 1)),
    );
    final updates = buildLendingUpdates(
      role: UserRole.staff,
      loans: [],
      holds: [reservation],
      now: now,
    );
    final feed = ValueNotifier(
      AsyncSnapshot.withData(ConnectionState.active, updates),
    );
    addTearDown(feed.dispose);
    LendingUpdate? opened;
    DateTime? seen;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Column(
              children: [
                LendingNotificationBell(
                  unread: unreadLendingUpdates(updates, seen),
                  onPressed: () => setState(() => seen = updates.first.at),
                ),
                if (seen != null)
                  LendingNotificationsPanel(
                    feed: feed,
                    onSeeMore: () {},
                    onOpen: (update) => opened = update,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Notifications (1 unread)'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Notifications (1 unread)'), findsNothing);
    expect(find.byTooltip('Notifications'), findsOneWidget);
    await tester.tap(find.text('Pickup pending'));
    expect(opened?.kind, LendingUpdateKind.pendingPickup);
    expect(opened?.unitId, 'EQ-1002');
  });

  testWidgets('notification history returns the tapped record', (tester) async {
    final update = LendingUpdate(
      kind: LendingUpdateKind.overdue,
      title: 'Return overdue',
      message: 'Camera · EQ-1001',
      unitId: 'EQ-1001',
      loanId: 'loan',
      at: now,
    );
    final feed = ValueNotifier(
      AsyncSnapshot.withData(ConnectionState.active, [update]),
    );
    addTearDown(feed.dispose);
    LendingUpdate? tapped;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                tapped = await showDialog<LendingUpdate>(
                  context: context,
                  builder: (_) => LendingNotificationHistory(feed: feed),
                );
              },
              child: const Text('See More'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('See More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Return overdue'));
    await tester.pumpAndSettle();
    expect(tapped, same(update));
  });
}
