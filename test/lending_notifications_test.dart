import 'package:comp_585_project/models/loan.dart';
import 'package:comp_585_project/models/reservation.dart';
import 'package:comp_585_project/models/user_role.dart';
import 'package:comp_585_project/services/lending_notifications.dart';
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
  });
}
