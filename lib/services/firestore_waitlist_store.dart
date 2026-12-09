import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/waitlist_entry.dart';
import 'reservation_service.dart';

/// Private queue membership, plus anonymous positions readable by a count
/// query. A public ticket stores only its enqueue time, never a profile ID.
class FirestoreWaitlistStore {
  const FirestoreWaitlistStore(this.db);

  final FirebaseFirestore db;

  CollectionReference<Map<String, dynamic>> get entries =>
      db.collection('waitlist');
  CollectionReference<Map<String, dynamic>> _positions(String equipmentId) =>
      db.collection('waitlistQueues').doc(equipmentId).collection('positions');

  DocumentReference<Map<String, dynamic>> entry(
    String equipmentId,
    String uid,
  ) => entries.doc('${equipmentId}_$uid');

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> orderedForStaff(
    String equipmentId,
  ) async {
    final snapshot = await entries
        .where('equipmentId', isEqualTo: equipmentId)
        .get(const GetOptions(source: Source.server));
    return snapshot.docs.toList()..sort((a, b) {
      final byTime = _created(a.data()).compareTo(_created(b.data()));
      if (byTime != 0) return byTime;
      final aId = (a.data()['ticketId'] ?? a.id).toString();
      final bId = (b.data()['ticketId'] ?? b.id).toString();
      return aId.compareTo(bId);
    });
  }

  Future<void> add(String equipmentId, String uid) async {
    final ref = entry(equipmentId, uid);
    final ticket = _positions(equipmentId).doc();
    final equipment = db.collection('equipment').doc(equipmentId);
    await db.runTransaction<void>((tx) async {
      if ((await tx.get(ref)).exists) {
        throw const ReservationServiceException(
          'This student is already on the waitlist.',
        );
      }
      final name = (await tx.get(equipment)).data()?['name'];
      if (name is! String) {
        throw const ReservationServiceException(
          'This item is no longer in the catalog.',
        );
      }
      tx.set(ref, {
        'equipmentId': equipmentId,
        'equipmentName': name,
        'studentRefId': uid,
        'ticketId': ticket.id,
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.set(ticket, {'createdAt': FieldValue.serverTimestamp()});
    });
  }

  void removeInTransaction(
    Transaction tx,
    DocumentSnapshot<Map<String, dynamic>> entry,
  ) {
    final data = entry.data();
    if (data == null) return;
    final ticket = data['ticketId'];
    final item = data['equipmentId'];
    if (ticket is String && item is String) {
      tx.delete(_positions(item).doc(ticket));
    }
    tx.delete(entry.reference);
  }

  Future<void> remove(String equipmentId, String uid) async {
    final ref = entry(equipmentId, uid);
    await db.runTransaction<void>((tx) async {
      final snapshot = await tx.get(ref);
      removeInTransaction(tx, snapshot);
    });
  }

  static Timestamp _created(Map<String, dynamic> data) =>
      data['createdAt'] as Timestamp? ??
      Timestamp.fromMillisecondsSinceEpoch(0);

  Future<WaitlistEntry> withPosition(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) async {
    final data = doc.data()!;
    final equipmentId = data['equipmentId'] as String;
    final ticketId = data['ticketId'];
    final created = _created(data);
    // Older rows do not have an anonymous ticket. Staff can still offer or
    // remove those rows, but don't invent a numeric position for them.
    var position = 0;
    if (ticketId is String) {
      final ahead = await _positions(equipmentId)
          .orderBy('createdAt')
          .orderBy(FieldPath.documentId)
          .endBefore([created, ticketId])
          .count()
          .get();
      if (ahead.count case final count?) position = count + 1;
    }
    return WaitlistEntry(
      id: doc.id,
      studentUid: data['studentRefId'] as String,
      equipmentId: equipmentId,
      equipmentName: data['equipmentName'] as String? ?? equipmentId,
      joinedAt: created.toDate(),
      position: position,
    );
  }

  Future<List<WaitlistEntry>> forStudent(String studentUid) async {
    final mine = await entries
        .where('studentRefId', isEqualTo: studentUid)
        .get();
    final list = await Future.wait(mine.docs.map(withPosition));
    return list..sort((a, b) => b.joinedAt.compareTo(a.joinedAt));
  }
}
