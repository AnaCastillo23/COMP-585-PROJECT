import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/reservation.dart';
import '../models/waitlist_entry.dart';
import 'equipment_service.dart';
import 'firestore_waitlist_store.dart';
import 'ready_waitlist_pickups.dart';
import 'reservation_service.dart';

class FirestoreReservationService extends ChangeNotifier
    implements ReservationService {
  FirestoreReservationService({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  static final shared = FirestoreReservationService();

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _holds =>
      _db.collection('reservations');

  CollectionReference<Map<String, dynamic>> get _slots =>
      _db.collection('reservationSlots');

  late final _waitlist = FirestoreWaitlistStore(_db);

  DocumentReference<Map<String, dynamic>> _key(
    String uid,
    String equipmentId,
  ) => _db
      .collection('studentReservationKeys')
      .doc(uid)
      .collection('equipment')
      .doc(equipmentId);

  static bool _isActive(Object? created, DateTime now) =>
      created is Timestamp &&
      now.isBefore(created.toDate().add(const Duration(hours: 24)));

  @override
  Future<Reservation> createReservation({
    required String studentUid,
    required String equipmentId,
    required String equipmentName,
  }) => _reserve(studentUid: studentUid, equipmentId: equipmentId);

  /// Staff-only view of the next queues that can be served. Actual allocation
  /// still happens through offerNextPickup and rechecks stock in a transaction.
  Stream<List<ReadyWaitlistPickup>> watchReadyWaitlistPickups() {
    final stock =
        FirestoreEquipmentService(firestore: _db, includeReservationHolds: true)
            .watchEquipment(includeImages: false)
            .map(
              (items) => <WaitlistStock>[
                for (final item in items)
                  (
                    equipmentId: item.id,
                    equipmentName: item.name,
                    availableUnits: item.availableUnits,
                  ),
              ],
            );
    final queues = _waitlist.entries.snapshots().map((snapshot) {
      final counts = <String, int>{};
      for (final doc in snapshot.docs) {
        final id = doc.data()['equipmentId'];
        if (id is String && id.isNotEmpty) {
          counts.update(id, (currentCount) => currentCount + 1, ifAbsent: () => 1);
        }
      }
      return counts;
    });
    return combineReadyWaitlistPickups(stock, queues);
  }

  /// Staff offers the earliest waiting student the next available unit.
  /// The reservation replaces the queue entry in the same transaction.
  Future<Reservation> offerNextPickup(String equipmentId) async {
    final queue = await _waitlist.orderedForStaff(equipmentId);
    if (queue.isEmpty) {
      throw const ReservationServiceException(
        'No students are waiting for this item.',
      );
    }
    final next = queue.first;
    return _reserve(
      studentUid: next.data()['studentRefId'] as String,
      equipmentId: equipmentId,
      offer: next,
    );
  }

  Future<Reservation> _reserve({
    required String studentUid,
    required String equipmentId,
    QueryDocumentSnapshot<Map<String, dynamic>>? offer,
  }) async {
    if (studentUid.isEmpty || equipmentId.isEmpty) {
      throw const ReservationServiceException('Sign in to reserve equipment.');
    }
    final equipmentRef = _db.collection('equipment').doc(equipmentId);
    final units = await _db
        .collection('equipmentUnits')
        .where('equipmentId', isEqualTo: equipmentId)
        .get(const GetOptions(source: Source.server));
    final slots = await _slots
        .where('equipmentId', isEqualTo: equipmentId)
        .get(const GetOptions(source: Source.server));
    final now = DateTime.now();
    final occupied = {
      for (final slot in slots.docs)
        if (_isActive(slot.data()['createdAt'], now)) slot.id,
    };
    final candidates =
        units.docs
            .where(
              (unit) =>
                  unit.data()['status'] == 'available' &&
                  !occupied.contains(unit.id),
            )
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id));
    final keyRef = _key(studentUid, equipmentId);
    final waitRef = _waitlist.entry(equipmentId, studentUid);

    for (final candidate in candidates) {
      final slotRef = _slots.doc(candidate.id);
      final holdRef = _holds.doc(candidate.id);
      final saved = await _db.runTransaction<Reservation?>((tx) async {
        final key = (await tx.get(keyRef)).data();
        final previousId = key?['unitId'];
        final previousCreatedAt = key?['createdAt'];
        final at = DateTime.now();
        if (previousId is String && _isActive(previousCreatedAt, at)) {
          final previousSlot = (await tx.get(_slots.doc(previousId))).data();
          if (previousSlot?['createdAt'] == previousCreatedAt) {
            throw const ReservationServiceException(
              'You already have an active reservation for this item.',
            );
          }
        }
        final wait = await tx.get(waitRef);
        if (offer != null &&
            (!wait.exists ||
                wait.id != offer.id ||
                wait.data()?['createdAt'] != offer.data()['createdAt'])) {
          throw const ReservationServiceException(
            'The waitlist changed. Refresh and try again.',
          );
        }
        if (offer == null && wait.exists) {
          throw const ReservationServiceException(
            'You are already on the waitlist for this item.',
          );
        }
        final unit = (await tx.get(candidate.reference)).data();
        final slot = (await tx.get(slotRef)).data();
        if (unit?['status'] != 'available' ||
            unit?['equipmentId'] != equipmentId ||
            _isActive(slot?['createdAt'], at)) {
          return null; // The next eligible unit may still be free.
        }
        final name = (await tx.get(equipmentRef)).data()?['name'];
        if (name is! String) {
          throw const ReservationServiceException(
            'This item is no longer in the catalog.',
          );
        }
        tx.set(holdRef, {
          'studentUid': studentUid,
          'equipmentId': equipmentId,
          'equipmentName': name,
          'unitId': candidate.id,
          'createdAt': FieldValue.serverTimestamp(),
        });
        tx.set(slotRef, {
          'equipmentId': equipmentId,
          'createdAt': FieldValue.serverTimestamp(),
        });
        tx.set(keyRef, {
          'unitId': candidate.id,
          'createdAt': FieldValue.serverTimestamp(),
        });
        if (offer != null) _waitlist.removeInTransaction(tx, wait);
        return Reservation.create(
          id: candidate.id,
          studentUid: studentUid,
          equipmentId: equipmentId,
          equipmentName: name,
          reservedAt: at,
        );
      });
      if (saved != null) {
        notifyListeners();
        return saved;
      }
    }
    throw const ReservationServiceException(
      'No units are available for pickup right now.',
    );
  }

  Query<Map<String, dynamic>> _forStudent(String uid) =>
      _holds.where('studentUid', isEqualTo: uid);

  List<Reservation> _parseHolds(QuerySnapshot<Map<String, dynamic>> snapshot) =>
      [
        for (final doc in snapshot.docs)
          ?Reservation.fromFirestore(doc.id, doc.data()),
      ]..sort((a, b) => a.pickupDeadline.compareTo(b.pickupDeadline));

  @override
  Future<List<Reservation>> getReservationsForStudent(
    String studentUid,
  ) async => _parseHolds(await _forStudent(studentUid).get());

  @override
  Future<List<Reservation>> getAllReservations() async =>
      _parseHolds(await _holds.get());

  @override
  Stream<List<Reservation>> watchReservationsForStudent(String studentUid) =>
      _forStudent(studentUid).snapshots().map(_parseHolds);

  @override
  Stream<List<Reservation>> watchAllReservations() =>
      _holds.snapshots().map(_parseHolds);

  @override
  Future<void> cancelReservation(Reservation reservation) async {
    final ref = _holds.doc(reservation.id);
    await _db.runTransaction<void>((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final current = Reservation.fromFirestore(snap.id, snap.data()!);
      if (current == null ||
          current.studentUid != reservation.studentUid ||
          current.reservedAt != reservation.reservedAt) {
        throw const ReservationServiceException(
          'This reservation has changed. Refresh and try again.',
        );
      }
      tx.delete(ref);
      tx.delete(_slots.doc(reservation.id));
    });
    notifyListeners();
  }

  @override
  Future<WaitlistEntry> joinWaitlist({
    required String studentUid,
    required String equipmentId,
    required String equipmentName,
  }) async {
    if (studentUid.isEmpty || equipmentId.isEmpty) {
      throw const ReservationServiceException('Sign in to join a waitlist.');
    }
    final holds = await getReservationsForStudent(studentUid);
    final now = DateTime.now();
    if (holds.any(
      (hold) => hold.equipmentId == equipmentId && !hold.isExpiredAt(now),
    )) {
      throw const ReservationServiceException(
        'You already have a pickup hold for this item.',
      );
    }
    await _waitlist.add(equipmentId, studentUid);
    notifyListeners();
    try {
      final entry = await _waitlist.entry(equipmentId, studentUid).get();
      if (entry.exists) return await _waitlist.withPosition(entry);
    } on FirebaseException {
      // The write already succeeded. Don't ask the student to submit it twice
      // if the position lookup is temporarily unavailable.
    }
    return WaitlistEntry(
      id: _waitlist.entry(equipmentId, studentUid).id,
      studentUid: studentUid,
      equipmentId: equipmentId,
      equipmentName: equipmentName,
      joinedAt: now,
      position: 0,
    );
  }

  @override
  Future<List<WaitlistEntry>> getWaitlistEntriesForStudent(String studentUid) =>
      _waitlist.forStudent(studentUid);

  @override
  Future<void> leaveWaitlist(WaitlistEntry entry) async {
    await _waitlist.remove(entry.equipmentId, entry.studentUid);
    notifyListeners();
  }
}
