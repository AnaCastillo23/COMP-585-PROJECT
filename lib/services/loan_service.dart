import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/equipment.dart';
import '../models/loan.dart';
import '../models/reservation.dart';
import 'activity_service.dart';

/// Minimal student info needed to start a checkout.
class StudentInfo {
  const StudentInfo({
    required this.uid,
    required this.studentId,
    required this.name,
  });

  final String uid;
  final String studentId;
  final String name;
}

abstract interface class StaffLendingService {
  Future<StudentInfo?> findStudent(String csunId);
  Future<StudentInfo?> findStudentByUid(String uid);
  Future<List<StudentInfo>> suggestPastBorrowers(String prefix);
  Stream<List<Loan>> watchActiveLoans();
  Stream<List<Reservation>> watchCheckoutHolds();
  Future<void> checkOut({
    required StudentInfo student,
    required Equipment item,
    required EquipmentUnit unit,
  });
  Future<void> returnUnit(
    Loan loan, {
    EquipmentStatus unitStatusAfter = EquipmentStatus.available,
  });
}

class LoanService implements StaffLendingService {
  LoanService({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;

  /// Staff: find a student by their 9-digit CSUN ID.
  @override
  Future<StudentInfo?> findStudent(String csunId) async {
    final id = csunId.trim();
    if (!RegExp(r'^[0-9]{9}$').hasMatch(id)) return null;

    final snap = await _db
        .collection('users')
        .where('studentId', isEqualTo: id)
        .where('role', isEqualTo: 'student')
        .limit(1)
        .get();
    if (snap.docs.isEmpty) return null;

    return _studentFromProfile(snap.docs.first);
  }

  /// Resolve the reference on an app-generated student QR. This does not sign
  /// the student in or grant access; staff still confirms the checkout.
  @override
  Future<StudentInfo?> findStudentByUid(String uid) async {
    if (uid.isEmpty || uid.contains('/')) return null;
    return _studentFromProfile(await _db.collection('users').doc(uid).get());
  }

  StudentInfo? _studentFromProfile(
    DocumentSnapshot<Map<String, dynamic>> profile,
  ) {
    final data = profile.data();
    final id = data?['studentId'];
    if (data?['role'] != 'student' ||
        id is! String ||
        !RegExp(r'^[0-9]{9}$').hasMatch(id)) {
      return null;
    }
    return StudentInfo(
      uid: profile.id,
      studentId: id,
      name: (data?['name'] ?? data?['displayName'] ?? 'Student').toString(),
    );
  }

  /// A bounded prefix query against past and current loans, not the full
  /// student directory. Firestore only permits staff to run this query.
  @override
  Future<List<StudentInfo>> suggestPastBorrowers(String prefix) async {
    if (!RegExp(r'^[0-9]{1,9}$').hasMatch(prefix)) return const [];
    final matches = await _db
        .collection('loans')
        .orderBy('studentId')
        .startAt([prefix])
        .endAt(['$prefix\uf8ff'])
        .limit(40)
        .get();
    final students = <String, StudentInfo>{};
    for (final doc in matches.docs) {
      final data = doc.data();
      final uid = data['studentUid'];
      final id = data['studentId'];
      if (uid is! String || id is! String || !id.startsWith(prefix)) continue;
      students.putIfAbsent(
        id,
        () => StudentInfo(
          uid: uid,
          studentId: id,
          name: (data['studentName'] ?? 'Student').toString(),
        ),
      );
    }
    return students.values.take(6).toList();
  }

  @override
  Stream<List<Loan>> watchActiveLoans() => _db
      .collection('loans')
      .where('returnedAt', isNull: true)
      .snapshots()
      .asyncMap((snapshot) async {
        final loans = snapshot.docs.map(Loan.fromDoc).toList();
        final equipmentIds = loans.map((loan) => loan.equipmentId).toSet();
        if (equipmentIds.isEmpty) return <Loan>[];

        final existing = <String>{};
        const firestoreWhereInLimit = 30;
        final ids = equipmentIds.toList();
        for (var i = 0; i < ids.length; i += firestoreWhereInLimit) {
          final chunk = ids.sublist(
            i,
            i + firestoreWhereInLimit > ids.length
                ? ids.length
                : i + firestoreWhereInLimit,
          );
          final types = await _db
              .collection('equipment')
              .where(FieldPath.documentId, whereIn: chunk)
              .get();
          existing.addAll(types.docs.map((doc) => doc.id));
        }

        return loans
            .where((loan) => existing.contains(loan.equipmentId))
            .toList();
      });

  @override
  Stream<List<Reservation>> watchCheckoutHolds() => _db
      .collection('reservations')
      .snapshots()
      .map(
        (snapshot) => [
          for (final doc in snapshot.docs)
            ?Reservation.fromFirestore(doc.id, doc.data()),
        ],
      );

  /// Newest first. Sorting locally avoids requiring a composite index.
  Stream<List<Loan>> watchStudentLoans(String studentUid) => _db
      .collection('loans')
      .where('studentUid', isEqualTo: studentUid)
      .snapshots()
      .map((s) {
        final loans = s.docs.map(Loan.fromDoc).toList()
          ..sort((a, b) => b.checkedOutAt.compareTo(a.checkedOutAt));
        return loans;
      }); 
  /// Creates the loan and marks the unit unavailable in one transaction, so
  /// two staff members can't check out the same unit.
  @override
  Future<void> checkOut({
    required StudentInfo student,
    required Equipment item,
    required EquipmentUnit unit,
  }) {
    final unitRef = _db.collection('equipmentUnits').doc(unit.id);
    final loanRef = _db.collection('loans').doc();
    final reservationRef = _db.collection('reservations').doc(unit.id);
    final now = DateTime.now();
    final dueAt = DateTime(now.year, now.month, now.day + 14, 23, 59);

    return _db.runTransaction((tx) async {
      final snap = await tx.get(unitRef);
      if (snap.data()?['status'] != 'available' ||
          snap.data()?['equipmentId'] != item.id) {
        throw StateError('${unit.id} is no longer available.');
      }

      // A live hold for someone else blocks the checkout; the student's own
      // hold is consumed by this pickup.
      final hold = await tx.get(reservationRef);
      if (hold.exists) {
        final d = hold.data()!;
        final created = (d['createdAt'] as Timestamp?)?.toDate();
        final live =
            created != null &&
            DateTime.now().isBefore(created.add(const Duration(hours: 24)));
        if (live && d['studentUid'] != student.uid) {
          throw StateError('${unit.id} is reserved for another student.');
        }
        tx.delete(reservationRef);
        tx.delete(_db.collection('reservationSlots').doc(unit.id));
      }

      tx.update(unitRef, {'status': 'unavailable'});
      tx.set(loanRef, {
        'studentUid': student.uid,
        'studentId': student.studentId,
        'studentName': student.name,
        'equipmentId': item.id,
        'equipmentName': item.name,
        'unitId': unit.id,
        'checkedOutAt': FieldValue.serverTimestamp(),
        'dueAt': Timestamp.fromDate(dueAt),
        'returnedAt': null,
      });
      tx.set(
        _db.collection('activity').doc(),
        ActivityService.record(
          type: 'Checkout',
          title: '${item.name} ${unit.id}',
          detail:
              '${ActivityService.maskedStudent(student.studentId)}'
              ' • due ${ActivityService.shortDate(dueAt)}',
          status: 'Checked out',
          unitId: unit.id,
        ),
      );
    });
  }

  /// Closes the loan and sets the unit's new status. Defaults to available;
  /// pass [EquipmentStatus.maintenance] when it comes back damaged.
  @override
  Future<void> returnUnit(
    Loan loan, {
    EquipmentStatus unitStatusAfter = EquipmentStatus.available,
  }) {
    final unitRef = _db.collection('equipmentUnits').doc(loan.unitId);
    final loanRef = _db.collection('loans').doc(loan.id);

    return _db.runTransaction((tx) async {
      final current = (await tx.get(loanRef)).data();
      if (current == null ||
          current['returnedAt'] != null ||
          current['unitId'] != loan.unitId) {
        throw StateError('${loan.unitId} no longer has this active checkout.');
      }
      tx.update(loanRef, {'returnedAt': FieldValue.serverTimestamp()});
      tx.update(unitRef, {'status': unitStatusAfter.name});

      final damaged = unitStatusAfter == EquipmentStatus.maintenance;
      final activity = _db.collection('activity');

      // The return is always logged as completed...
      tx.set(
        activity.doc('${loan.id}_1return'),
        ActivityService.record(
          type: 'Return',
          title: '${loan.equipmentName} ${loan.unitId}',
          detail: ActivityService.maskedStudent(loan.studentId),
          status: 'Returned',
          unitId: loan.unitId,
        ),
      );

      // ...and a damaged return adds its own maintenance entry. Both get the
      // same server timestamp, so the doc IDs (_1 / _2) break the tie and
      // put the maintenance entry on top, since it happens after the return.
      if (damaged) {
        tx.set(
          activity.doc('${loan.id}_2maintenance'),
          ActivityService.record(
            type: 'Maintenance',
            title: '${loan.equipmentName} ${loan.unitId}',
            detail:
                'Reported damaged on return • '
                '${ActivityService.maskedStudent(loan.studentId)}',
            status: 'In Maintenance',
            unitId: loan.unitId,
          ),
        );
      }
    });
  }
}
