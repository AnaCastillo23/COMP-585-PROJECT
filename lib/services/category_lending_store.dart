import 'package:cloud_firestore/cloud_firestore.dart';

import 'reservation_service.dart';

typedef CategoryAccess = ({
  String category,
  DocumentReference<Map<String, dynamic>> lock,
  String? passId,
});

typedef _ReadDocument = Future<DocumentSnapshot<Map<String, dynamic>>> Function(
  DocumentReference<Map<String, dynamic>> reference,
);

/// One transaction lock per borrower and category. The referenced loan or
/// pickup decides whether that category is still occupied.
class CategoryLendingStore {
  const CategoryLendingStore(this.db);

  final FirebaseFirestore db;

  CollectionReference<Map<String, dynamic>> locks(String uid) =>
      db.collection('studentLending').doc(uid).collection('categories');

  CollectionReference<Map<String, dynamic>> get passes =>
      db.collection('waitlistPasses');

  Future<void> requireReady(Transaction tx) async {
    final config = await tx.get(db.collection('lendingPolicy').doc('config'));
    if (config.data()?['version'] != 1) {
      throw const ReservationServiceException(
        'Equipment lending is being updated. Please try again later.',
      );
    }
  }

  Future<CategoryAccess> readAccess(
    Transaction tx, {
    required String uid,
    required String category,
    String? pickupUnit,
    bool studentFacing = false,
  }) => _readAccess(
    (reference) => tx.get(reference),
    uid: uid,
    category: category,
    pickupUnit: pickupUnit,
    studentFacing: studentFacing,
  );

  /// Report a known category conflict before trying a write transaction.
  Future<CategoryAccess> checkAvailability({
    required String uid,
    required String category,
    String? pickupUnit,
    bool studentFacing = false,
  }) => _readAccess(
    (reference) => reference.get(const GetOptions(source: Source.server)),
    uid: uid,
    category: category,
    pickupUnit: pickupUnit,
    studentFacing: studentFacing,
    readQueuePass: false,
  );

  Future<CategoryAccess> _readAccess(
    _ReadDocument read, {
    required String uid,
    required String category,
    String? pickupUnit,
    bool studentFacing = false,
    bool readQueuePass = true,
  }) async {
    // Only the lock ID must be path-safe. Records retain the catalog label.
    final lock = locks(uid).doc(category.replaceAll('/', '-'));
    final state = (await read(lock)).data();
    final borrower = studentFacing
        ? 'You already have'
        : 'This student already has';
    final equipment = category == 'Cameras'
        ? 'a camera'
        : 'equipment in $category';
    String? passId;
    if (state != null) {
      final target = state['targetId'] as String;
      switch (state['kind']) {
        case 'loan':
          final loan = (await read(db.collection('loans').doc(target))).data();
          if (loan?['returnedAt'] == null) {
            throw ReservationServiceException(
              '$borrower $equipment checked out. '
              'Return it before requesting another item in that category.',
            );
          }
        case 'hold':
          final changedAt = state['changedAt'] as Timestamp;
          final deadline = changedAt.toDate().add(const Duration(days: 1));
          if (target != pickupUnit && DateTime.now().isBefore(deadline)) {
            final slot = (await read(
              db.collection('reservationSlots').doc(target),
            )).data();
            if (slot?['createdAt'] == changedAt) {
              throw ReservationServiceException(
                '$borrower $equipment reserved. '
                'Pick it up or cancel the reservation before requesting another item in that category.',
              );
            }
          }
        case 'queue' when readQueuePass:
          final pass = (await read(passes.doc(target))).data();
          if (pass != null && pass['revokedAt'] == null) {
            passId = target;
          }
      }
    }
    return (category: category, lock: lock, passId: passId);
  }

  void writeClaim(
    Transaction tx,
    CategoryAccess access, {
    required String kind,
    required String targetId,
  }) {
    if (access.passId case final passId?) {
      // This atomically forfeits every position that used the old pass. It
      // stays revoked after the hold expires, is canceled or becomes a loan.
      tx.update(passes.doc(passId), {
        'revokedAt': FieldValue.serverTimestamp(),
      });
    }
    _setLock(tx, access.lock, kind: kind, targetId: targetId);
  }

  String writeQueuePass(Transaction tx, CategoryAccess access) {
    if (access.passId case final passId?) return passId;
    final pass = passes.doc();
    tx.set(pass, {
      'category': access.category,
      'createdAt': FieldValue.serverTimestamp(),
      'revokedAt': null,
    });
    _setLock(tx, access.lock, kind: 'queue', targetId: pass.id);
    return pass.id;
  }

  void _setLock(
    Transaction tx,
    DocumentReference<Map<String, dynamic>> lock, {
    required String kind,
    required String targetId,
  }) {
    tx.set(lock, {
      'kind': kind,
      'targetId': targetId,
      'changedAt': FieldValue.serverTimestamp(),
    });
  }
}
