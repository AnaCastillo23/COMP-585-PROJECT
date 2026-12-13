import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../core/utils/lending_category.dart';
import '../models/reservation.dart';
import '../models/waitlist_entry.dart';
import 'category_lending_store.dart';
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
  late final _categories = CategoryLendingStore(_db);

  static bool _isActive(Object? created, DateTime now) =>
      created is Timestamp &&
      now.isBefore(created.toDate().add(const Duration(hours: 24)));

  Future<void> _checkCategoryAvailability(
    DocumentReference<Map<String, dynamic>> equipment,
    String studentUid, {
    required bool studentFacing,
  }) async {
    final model = (await equipment.get(const GetOptions(source: Source.server)))
        .data();
    final category = model?['category'];
    if (category is! String) {
      throw const ReservationServiceException(
        'This item is no longer in the catalog.',
      );
    }
    await _categories.checkAvailability(
      uid: studentUid,
      category: lendingCategory(category),
      studentFacing: studentFacing,
    );
  }

  @override
  Future<Reservation> createReservation({
    required String studentUid,
    required String equipmentId,
    required String equipmentName,
    String? category,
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
    final queues = _waitlist.watchActiveForStaff().map((members) {
      final byEquipment =
          <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
      for (final doc in members) {
        final id = doc.data()['equipmentId'];
        if (id is String && id.isNotEmpty) {
          (byEquipment[id] ??= []).add(doc);
        }
      }
      return byEquipment.map((id, entries) {
        entries.sort(FirestoreWaitlistStore.compareEntries);
        final uid = entries.first.data()['studentRefId'];
        return MapEntry<String, WaitlistQueue>(id, (
          count: entries.length,
          nextStudentUid: uid is String ? uid : null,
        ));
      });
    });
    return combineReadyWaitlistPickups(stock, queues);
  }

  /// Staff offers the earliest waiting student the next available unit.
  /// The reservation replaces the queue entry in the same transaction.
  Future<Reservation> offerNextPickup(
    String equipmentId, {
    String? expectedStudentUid,
  }) async {
    final queue = await _waitlist.orderedForStaff(equipmentId);
    if (queue.isEmpty) {
      throw const ReservationServiceException(
        'No students are waiting for this item.',
      );
    }
    final next = queue.first;
    final uid = next.data()['studentRefId'] as String;
    if (expectedStudentUid != null && expectedStudentUid != uid) {
      throw const ReservationServiceException(
        'The queue has changed. Review the next student and try again.',
      );
    }
    return _reserve(studentUid: uid, equipmentId: equipmentId, offer: next);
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
    // Explain an existing loan or hold before checking stock or trying a
    // transaction. SDK transaction failures can hide the underlying reason.
    await _checkCategoryAvailability(
      equipmentRef,
      studentUid,
      studentFacing: offer == null,
    );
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
    final waitRef = _waitlist.entry(equipmentId, studentUid);

    for (final candidate in candidates) {
      final slotRef = _slots.doc(candidate.id);
      final holdRef = _holds.doc(candidate.id);
      final saved = await _db.runTransaction<Reservation?>((tx) async {
        await _categories.requireReady(tx);
        final at = DateTime.now();
        final model = (await tx.get(equipmentRef)).data();
        final name = model?['name'];
        final catalogCategory = model?['category'];
        if (name is! String || catalogCategory is! String) {
          throw const ReservationServiceException(
            'This item is no longer in the catalog.',
          );
        }
        final category = lendingCategory(catalogCategory);
        final access = await _categories.readAccess(
          tx,
          uid: studentUid,
          category: category,
          studentFacing: offer == null,
        );
        final wait = await tx.get(waitRef);
        if (offer != null &&
            (!wait.exists ||
                wait.id != offer.id ||
                wait.data()?['createdAt'] != offer.data()['createdAt'] ||
                access.passId == null ||
                wait.data()?['passId'] != access.passId)) {
          throw const ReservationServiceException(
            'The waitlist changed. Refresh and try again.',
          );
        }
        if (offer == null &&
            access.passId != null &&
            wait.data()?['passId'] == access.passId) {
          throw const ReservationServiceException(
            'You are already waiting for this model. '
            'Staff will offer its next available pickup.',
          );
        }
        final unit = (await tx.get(candidate.reference)).data();
        final slot = (await tx.get(slotRef)).data();
        if (unit?['status'] != 'available' ||
            unit?['equipmentId'] != equipmentId ||
            _isActive(slot?['createdAt'], at)) {
          return null; // The next eligible unit may still be free.
        }
        tx.set(holdRef, {
          'studentUid': studentUid,
          'equipmentId': equipmentId,
          'equipmentName': name,
          'category': category,
          'unitId': candidate.id,
          'createdAt': FieldValue.serverTimestamp(),
        });
        tx.set(slotRef, {
          'equipmentId': equipmentId,
          'createdAt': FieldValue.serverTimestamp(),
        });
        _categories.writeClaim(
          tx,
          access,
          kind: 'hold',
          targetId: candidate.id,
        );
        return Reservation.create(
          id: candidate.id,
          studentUid: studentUid,
          equipmentId: equipmentId,
          equipmentName: name,
          category: category,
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
    String? category,
  }) async {
    if (studentUid.isEmpty || equipmentId.isEmpty) {
      throw const ReservationServiceException('Sign in to join a waitlist.');
    }
    final now = DateTime.now();
    await _checkCategoryAvailability(
      _db.collection('equipment').doc(equipmentId),
      studentUid,
      studentFacing: true,
    );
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
  Stream<void> watchWaitlistChanges(String studentUid) =>
      Stream.multi((output) {
        final locks = _categories
            .locks(studentUid)
            .snapshots()
            .listen((_) => output.add(null), onError: output.addError);
        final memberships = _waitlist.entries
            .where('studentRefId', isEqualTo: studentUid)
            .snapshots()
            .listen((_) => output.add(null), onError: output.addError);
        output.onCancel = () async {
          await Future.wait([locks.cancel(), memberships.cancel()]);
        };
      });

  @override
  Future<void> leaveWaitlist(WaitlistEntry entry) async {
    await _waitlist.remove(entry.equipmentId, entry.studentUid);
    notifyListeners();
  }
}
