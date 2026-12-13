import 'dart:async';

import '../models/loan.dart';
import '../models/reservation.dart';
import '../models/user_role.dart';

enum LendingUpdateKind { pendingPickup, dueSoon, overdue, returned }

class LendingUpdate {
  const LendingUpdate({
    required this.kind,
    required this.title,
    required this.message,
    required this.at,
    this.unitId,
    this.loanId,
  });

  final LendingUpdateKind kind;
  final String title;
  final String message;
  final DateTime at;
  final String? unitId;
  final String? loanId;

  int ageInHours(DateTime now) => now.difference(at).inHours.clamp(0, 87600);

  String ageLabel(DateTime now) {
    final hours = ageInHours(now);
    if (hours == 0) return 'Just now';
    if (hours == 1) return '1 hour ago';
    if (hours < 24) return '$hours hours ago';
    final days = hours ~/ 24;
    return days == 1 ? '1 day ago' : '$days days ago';
  }
}

int unreadLendingUpdates(List<LendingUpdate> items, DateTime? seenThrough) =>
    items
        .where((item) => seenThrough == null || item.at.isAfter(seenThrough))
        .length;

List<LendingUpdate> buildLendingUpdates({
  required UserRole role,
  required List<Loan> loans,
  required List<Reservation> holds,
  required DateTime now,
}) {
  final staff = role == UserRole.staff;
  String date(DateTime at) {
    final local = at.toLocal();
    return '${local.month}/${local.day}/${local.year}';
  }

  final updates = <LendingUpdate>[
    for (final hold in holds)
      if (hold.status == ReservationStatus.pendingPickup &&
          !hold.isExpiredAt(now))
        LendingUpdate(
          kind: LendingUpdateKind.pendingPickup,
          title: staff ? 'Pickup pending' : 'Pickup ready',
          message:
              '${hold.equipmentName} · ${hold.id}. Pickup by ${date(hold.pickupDeadline)}.',
          at: hold.reservedAt,
          unitId: hold.id,
        ),
  ];
  for (final loan in loans) {
    if (loan.returnedAt case final returned?) {
      if (!staff) {
        updates.add(
          LendingUpdate(
            kind: LendingUpdateKind.returned,
            title: 'Rental returned',
            message: '${loan.equipmentName} · ${loan.unitId} was returned.',
            at: returned,
            unitId: loan.unitId,
            loanId: loan.id,
          ),
        );
      }
      continue;
    }

    final overdue = !now.isBefore(loan.dueAt);
    final soonAt = loan.dueAt.subtract(const Duration(days: 3));
    if (overdue || (!staff && !now.isBefore(soonAt))) {
      // Timestamp each status when it first becomes due, not on every refresh.
      final transition = overdue ? loan.dueAt : soonAt;
      updates.add(
        LendingUpdate(
          kind: overdue ? LendingUpdateKind.overdue : LendingUpdateKind.dueSoon,
          title: overdue ? 'Return overdue' : 'Return due soon',
          message:
              '${loan.equipmentName} · ${loan.unitId}. Due ${date(loan.dueAt)}.',
          at: transition.isBefore(loan.checkedOutAt)
              ? loan.checkedOutAt
              : transition,
          unitId: loan.unitId,
          loanId: loan.id,
        ),
      );
    }
  }
  return updates..sort((a, b) => b.at.compareTo(a.at));
}

Stream<List<LendingUpdate>> watchLendingUpdates({
  required UserRole role,
  required Stream<List<Loan>> loans,
  required Stream<List<Reservation>> holds,
  DateTime Function()? clock,
}) => Stream.multi((output) {
  final now = clock ?? DateTime.now;
  List<Loan>? currentLoans;
  List<Reservation>? currentHolds;

  void emit() {
    if (currentLoans case final loans? when currentHolds != null) {
      output.add(
        buildLendingUpdates(
          role: role,
          loans: loans,
          holds: currentHolds!,
          now: now(),
        ),
      );
    }
  }

  final loanSubscription = loans.listen((data) {
    currentLoans = data;
    emit();
  }, onError: output.addError);
  final holdSubscription = holds.listen((data) {
    currentHolds = data;
    emit();
  }, onError: output.addError);
  // Expiry and due-soon/overdue transitions also happen without a database write.
  final timer = Timer.periodic(const Duration(minutes: 1), (_) => emit());
  output.onCancel = () async {
    timer.cancel();
    await Future.wait([loanSubscription.cancel(), holdSubscription.cancel()]);
  };
});
