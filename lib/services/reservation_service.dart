import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/utils/lending_category.dart';
import '../models/reservation.dart';
import '../models/waitlist_entry.dart';

abstract interface class ReservationService implements Listenable {
  Future<Reservation> createReservation({
    required String studentUid,
    required String equipmentId,
    required String equipmentName,
    String? category,
  });

  Future<WaitlistEntry> joinWaitlist({
    required String studentUid,
    required String equipmentId,
    required String equipmentName,
    String? category,
  });

  Future<List<Reservation>> getReservationsForStudent(String studentUid);

  Future<List<Reservation>> getAllReservations();

  Stream<List<Reservation>> watchReservationsForStudent(String studentUid);

  Stream<List<Reservation>> watchAllReservations();

  Future<void> cancelReservation(Reservation reservation);

  Future<List<WaitlistEntry>> getWaitlistEntriesForStudent(String studentUid);
  Stream<void> watchWaitlistChanges(String studentUid);

  Future<void> leaveWaitlist(WaitlistEntry entry);
}

class ReservationServiceException implements Exception {
  const ReservationServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class InMemoryReservationService extends ChangeNotifier
    implements ReservationService {
  InMemoryReservationService({
    DateTime Function()? clock,
    Map<String, int> initialWaitlistCounts = const {},
  }) : _clock = clock ?? DateTime.now,
       _waitlistCounts = Map<String, int>.from(initialWaitlistCounts);

  // Two students are already waiting for the unavailable recorder.
  // This is temporary demo data for the weekly video.
  static final shared = InMemoryReservationService(
    initialWaitlistCounts: const {'EQ-1003': 2},
  );

  final DateTime Function() _clock;
  final List<Reservation> _reservations = [];
  final List<WaitlistEntry> _waitlistEntries = [];
  final Map<String, int> _waitlistCounts;
  final _categoryByModel = <String, String>{};

  int _nextReservationId = 1;
  int _nextWaitlistId = 1;

  @override
  Future<Reservation> createReservation({
    required String studentUid,
    required String equipmentId,
    required String equipmentName,
    String? category,
  }) async {
    final currentTime = _clock();
    final group = _registerCategory(equipmentId, category);

    _throwIfStudentAlreadyRequestedEquipment(
      studentUid: studentUid,
      equipmentId: equipmentId,
      currentTime: currentTime,
      category: group,
    );

    final reservation = Reservation.create(
      id: 'reservation-${_nextReservationId++}',
      studentUid: studentUid,
      equipmentId: equipmentId,
      equipmentName: equipmentName,
      category: group,
      reservedAt: currentTime,
    );

    _reservations.add(reservation);
    final superseded = _waitlistEntries
        .where(
          (entry) =>
              entry.studentUid == studentUid &&
              _categoryByModel[entry.equipmentId] == group,
        )
        .toList();
    for (final entry in superseded) {
      _removeQueuePosition(entry);
    }
    notifyListeners();

    return reservation;
  }

  @override
  Future<WaitlistEntry> joinWaitlist({
    required String studentUid,
    required String equipmentId,
    required String equipmentName,
    String? category,
  }) async {
    final currentTime = _clock();

    _throwIfStudentAlreadyRequestedEquipment(
      studentUid: studentUid,
      equipmentId: equipmentId,
      currentTime: currentTime,
      category: _registerCategory(equipmentId, category),
    );

    final position = (_waitlistCounts[equipmentId] ?? 0) + 1;
    _waitlistCounts[equipmentId] = position;

    final entry = WaitlistEntry(
      id: 'waitlist-${_nextWaitlistId++}',
      studentUid: studentUid,
      equipmentId: equipmentId,
      equipmentName: equipmentName,
      joinedAt: currentTime,
      position: position,
    );

    _waitlistEntries.add(entry);
    notifyListeners();

    return entry;
  }

  @override
  Future<List<Reservation>> getReservationsForStudent(String studentUid) async {
    final studentReservations =
        _reservations
            .where((reservation) => reservation.studentUid == studentUid)
            .toList()
          ..sort((a, b) => b.reservedAt.compareTo(a.reservedAt));

    return List<Reservation>.unmodifiable(studentReservations);
  }

  @override
  Future<List<Reservation>> getAllReservations() async {
    final reservations = [..._reservations]
      ..sort((a, b) => a.pickupDeadline.compareTo(b.pickupDeadline));
    return List<Reservation>.unmodifiable(reservations);
  }

  @override
  Stream<List<Reservation>> watchReservationsForStudent(String studentUid) =>
      _watch(() => getReservationsForStudent(studentUid));

  @override
  Stream<List<Reservation>> watchAllReservations() =>
      _watch(getAllReservations);

  Stream<List<Reservation>> _watch(Future<List<Reservation>> Function() load) =>
      Stream.multi((events) {
        void refresh() => unawaited(
          load().then((value) {
            if (!events.isClosed) events.add(value);
          }, onError: events.addError),
        );
        addListener(refresh);
        events.onCancel = () => removeListener(refresh);
        refresh();
      });

  @override
  Future<void> cancelReservation(Reservation reservation) async {
    _reservations.removeWhere(
      (r) => r.id == reservation.id && r.studentUid == reservation.studentUid,
    );
    notifyListeners();
  }

  @override
  Future<List<WaitlistEntry>> getWaitlistEntriesForStudent(
    String studentUid,
  ) async {
    final studentEntries =
        _waitlistEntries
            .where((entry) => entry.studentUid == studentUid)
            .toList()
          ..sort((a, b) => b.joinedAt.compareTo(a.joinedAt));

    return List<WaitlistEntry>.unmodifiable(studentEntries);
  }

  @override
  Future<void> leaveWaitlist(WaitlistEntry entry) async {
    if (_removeQueuePosition(entry)) notifyListeners();
  }

  bool _removeQueuePosition(WaitlistEntry entry) {
    final index = _waitlistEntries.indexWhere(
      (e) => e.id == entry.id && e.studentUid == entry.studentUid,
    );
    if (index < 0) return false;
    final removed = _waitlistEntries.removeAt(index);
    for (var i = 0; i < _waitlistEntries.length; i++) {
      final e = _waitlistEntries[i];
      if (e.equipmentId == removed.equipmentId &&
          e.position > removed.position) {
        _waitlistEntries[i] = WaitlistEntry(
          id: e.id,
          studentUid: e.studentUid,
          equipmentId: e.equipmentId,
          equipmentName: e.equipmentName,
          joinedAt: e.joinedAt,
          position: e.position - 1,
        );
      }
    }
    final count = _waitlistCounts[entry.equipmentId] ?? 0;
    if (count > 0) _waitlistCounts[entry.equipmentId] = count - 1;
    return true;
  }

  @override
  Stream<void> watchWaitlistChanges(String studentUid) => const Stream.empty();

  String _registerCategory(String equipmentId, String? category) =>
      _categoryByModel[equipmentId] ??= lendingCategory(
        category ?? equipmentId,
      );

  void _throwIfStudentAlreadyRequestedEquipment({
    required String studentUid,
    required String equipmentId,
    required DateTime currentTime,
    required String category,
  }) {
    final hasActiveReservation = _reservations.any(
      (reservation) =>
          reservation.studentUid == studentUid &&
          reservation.category == category &&
          reservation.status == ReservationStatus.pendingPickup &&
          !reservation.isExpiredAt(currentTime),
    );

    final isAlreadyWaitlisted = _waitlistEntries.any(
      (entry) =>
          entry.studentUid == studentUid && entry.equipmentId == equipmentId,
    );

    if (hasActiveReservation || isAlreadyWaitlisted) {
      throw const ReservationServiceException(
        'You already have an active reservation or waitlist entry '
        'for this item.',
      );
    }
  }
}
