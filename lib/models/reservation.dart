import 'package:cloud_firestore/cloud_firestore.dart';

enum ReservationStatus { pendingPickup, fulfilled, expired, cancelled }

class Reservation {
  const Reservation({
    required this.id,
    required this.studentUid,
    required this.equipmentId,
    required this.equipmentName,
    required this.reservedAt,
    required this.pickupDeadline,
    required this.status,
    this.category,
  });

  factory Reservation.create({
    required String id,
    required String studentUid,
    required String equipmentId,
    required String equipmentName,
    String? category,
    DateTime? reservedAt,
  }) {
    final createdAt = reservedAt ?? DateTime.now();

    return Reservation(
      id: id,
      studentUid: studentUid,
      equipmentId: equipmentId,
      equipmentName: equipmentName,
      category: category,
      reservedAt: createdAt,
      pickupDeadline: createdAt.add(const Duration(days: 1)),
      status: ReservationStatus.pendingPickup,
    );
  }

  final String id;
  final String studentUid;
  final String equipmentId;
  final String equipmentName;
  final String? category;
  final DateTime reservedAt;
  final DateTime pickupDeadline;
  final ReservationStatus status;

  /// Firestore holds are keyed by the physical equipment unit ID.
  static Reservation? fromFirestore(String unitId, Map<String, dynamic> data) {
    final studentUid = data['studentUid'];
    final equipmentId = data['equipmentId'];
    final equipmentName = data['equipmentName'];
    final createdAt = data['createdAt'];
    if (studentUid is! String ||
        equipmentId is! String ||
        equipmentName is! String ||
        createdAt is! Timestamp) {
      return null;
    }
    return Reservation.create(
      id: unitId,
      studentUid: studentUid,
      equipmentId: equipmentId,
      equipmentName: equipmentName,
      category: data['category'] as String?,
      reservedAt: createdAt.toDate(),
    );
  }

  bool isExpiredAt(DateTime currentTime) {
    return status == ReservationStatus.pendingPickup &&
        !currentTime.isBefore(pickupDeadline);
  }

  Duration pickupTimeRemainingAt(DateTime currentTime) {
    if (status != ReservationStatus.pendingPickup ||
        !currentTime.isBefore(pickupDeadline)) {
      return Duration.zero;
    }

    return pickupDeadline.difference(currentTime);
  }
}
