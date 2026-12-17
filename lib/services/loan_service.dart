import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/utils/lending_category.dart';
import '../models/equipment.dart';
import '../models/loan.dart';
import '../models/reservation.dart';
import 'activity_service.dart';
import 'category_lending_store.dart';
import 'firestore_waitlist_store.dart';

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

typedef CheckoutUnit = ({Equipment item, EquipmentUnit unit});

class PartialCheckoutException implements Exception {
  PartialCheckoutException(Iterable<CheckoutUnit> completed, this.cause)
    : completed = List.unmodifiable(completed);

  final List<CheckoutUnit> completed;
  final Object cause;
}

/// A staff cart has no item limit beyond one unit per category. Keep each
/// commit small so Firestore rules can validate all touched records.
Future<void> commitCheckoutCart({
  required List<CheckoutUnit> units,
  required Future<void> Function(List<CheckoutUnit>) reviewCart,
  required Future<void> Function(List<CheckoutUnit>) commitGroup,
}) async {
  const unitsPerTransaction = 2;
  final selections = List<CheckoutUnit>.unmodifiable(units);
  if (selections.isEmpty) {
    throw StateError('Select at least one equipment unit.');
  }
  final ids = <String>{};
  final categories = <String>{};
  for (final choice in selections) {
    if (!ids.add(choice.unit.id)) {
      throw StateError('Select each equipment unit only once.');
    }
    final category = lendingCategory(choice.item.category);
    if (!categories.add(category)) {
      throw StateError('Select only one item from $category.');
    }
  }

  // A small cart is already reviewed atomically by its commit. For a larger
  // cart, catch known conflicts everywhere before the first write.
  if (selections.length > unitsPerTransaction) await reviewCart(selections);
  final completed = <CheckoutUnit>[];
  for (var start = 0; start < selections.length; start += unitsPerTransaction) {
    final group = selections.skip(start).take(unitsPerTransaction).toList();
    try {
      await commitGroup(group);
      completed.addAll(group);
    } catch (error) {
      if (completed.isEmpty) rethrow;
      throw PartialCheckoutException(completed, error);
    }
  }
}

typedef _CheckoutAccess = ({
  DocumentReference<Map<String, dynamic>> unitRef,
  DocumentSnapshot<Map<String, dynamic>> hold,
  CategoryAccess category,
});

abstract interface class StaffLendingService {
  Future<StudentInfo?> findStudent(String csunId);
  Future<StudentInfo?> findStudentByUid(String uid);
  Future<List<StudentInfo>> suggestPastBorrowers(String prefix);
  Stream<List<Loan>> watchActiveLoans();
  Stream<List<Reservation>> watchCheckoutHolds();
  Future<bool> hasOtherWaitlistedStudents(
    String equipmentId,
    String studentUid,
  );
  Future<void> checkOutItems({
    required StudentInfo student,
    required List<CheckoutUnit> units,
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
  late final _categories = CategoryLendingStore(_db);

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
  @override
  Future<bool> hasOtherWaitlistedStudents(
    String equipmentId,
    String studentUid,
  ) => FirestoreWaitlistStore(_db).hasOtherStudents(equipmentId, studentUid);

  @override
  Future<void> checkOutItems({
    required StudentInfo student,
    required List<CheckoutUnit> units,
  }) {
    final now = DateTime.now();
    final dueAt = DateTime(now.year, now.month, now.day + 14, 23, 59);
    return commitCheckoutCart(
      units: units,
      reviewCart: (selections) async {
        for (final choice in selections) {
          await _inspectCheckoutUnit(student, choice);
        }
      },
      commitGroup: (group) => _commitCheckoutGroup(student, group, dueAt),
    );
  }

  Future<_CheckoutAccess> _inspectCheckoutUnit(
    StudentInfo student,
    CheckoutUnit choice, {
    Transaction? tx,
  }) async {
    Future<DocumentSnapshot<Map<String, dynamic>>> read(
      DocumentReference<Map<String, dynamic>> reference,
    ) => tx == null
        ? reference.get(const GetOptions(source: Source.server))
        : tx.get(reference);

    final (:item, :unit) = choice;
    final unitRef = _db.collection('equipmentUnits').doc(unit.id);
    final unitData = (await read(unitRef)).data();
    if (unitData?['status'] != 'available' ||
        unitData?['equipmentId'] != item.id) {
      throw StateError('${unit.id} is no longer available.');
    }
    final model = (await read(_db.collection('equipment').doc(item.id))).data();
    final catalogCategory = model?['category'];
    if (catalogCategory is! String) {
      throw StateError('${item.name} is no longer in the catalog.');
    }
    final category = lendingCategory(catalogCategory);
    if (category != lendingCategory(item.category)) {
      throw StateError('${item.name} changed category. Select it again.');
    }
    final access = tx == null
        ? await _categories.checkAvailability(
            uid: student.uid,
            category: category,
            pickupUnit: unit.id,
          )
        : await _categories.readAccess(
            tx,
            uid: student.uid,
            category: category,
            pickupUnit: unit.id,
          );
    final hold = await read(_db.collection('reservations').doc(unit.id));
    final data = hold.data();
    final created = (data?['createdAt'] as Timestamp?)?.toDate();
    final live =
        created != null &&
        DateTime.now().isBefore(created.add(const Duration(hours: 24)));
    if (live && data?['studentUid'] != student.uid) {
      throw StateError('${unit.id} is reserved for another student.');
    }
    if (live && data?['category'] != null && data?['category'] != category) {
      throw StateError(
        '${unit.id} changed category. Cancel its old reservation first.',
      );
    }
    return (unitRef: unitRef, hold: hold, category: access);
  }

  Future<void> _commitCheckoutGroup(
    StudentInfo student,
    List<CheckoutUnit> selections,
    DateTime dueAt,
  ) => _db.runTransaction<void>((tx) async {
    await _categories.requireReady(tx);
    // Revalidate against live records, reading every item before any writes.
    final records = [
      for (final choice in selections)
        await _inspectCheckoutUnit(student, choice, tx: tx),
    ];

    for (var i = 0; i < selections.length; i++) {
      final (:item, :unit) = selections[i];
      final (:unitRef, :hold, category: access) = records[i];
      final loan = _db.collection('loans').doc();
      if (hold.exists) {
        tx.delete(hold.reference);
        tx.delete(_db.collection('reservationSlots').doc(unit.id));
      }

      tx.update(unitRef, {'status': 'unavailable'});
      tx.set(loan, {
        'studentUid': student.uid,
        'studentId': student.studentId,
        'studentName': student.name,
        'equipmentId': item.id,
        'equipmentName': item.name,
        'category': access.category,
        'unitId': unit.id,
        'checkedOutAt': FieldValue.serverTimestamp(),
        'dueAt': Timestamp.fromDate(dueAt),
        'returnedAt': null,
      });
      _categories.writeClaim(tx, access, kind: 'loan', targetId: loan.id);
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
    }
  });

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
