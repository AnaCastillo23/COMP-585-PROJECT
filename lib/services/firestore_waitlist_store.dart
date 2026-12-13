import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/utils/lending_category.dart';
import '../models/waitlist_entry.dart';
import 'category_lending_store.dart';
import 'reservation_service.dart';

/// Private queue membership and anonymous tickets. A random category pass
/// makes tickets disappear from every queue in that category in one write.
class FirestoreWaitlistStore {
  const FirestoreWaitlistStore(this.db);

  final FirebaseFirestore db;
  CategoryLendingStore get _categories => CategoryLendingStore(db);

  CollectionReference<Map<String, dynamic>> get entries =>
      db.collection('waitlist');
  CollectionReference<Map<String, dynamic>> _positions(String equipmentId) =>
      db.collection('waitlistQueues').doc(equipmentId).collection('positions');

  DocumentReference<Map<String, dynamic>> entry(
    String equipmentId,
    String uid,
  ) => entries.doc('${equipmentId}_$uid');

  Future<bool> hasOtherStudents(String equipmentId, String studentUid) async {
    final queue = await orderedForStaff(equipmentId);
    return queue.any((doc) => doc.data()['studentRefId'] != studentUid);
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> orderedForStaff(
    String equipmentId,
  ) async {
    final snapshot = await entries
        .where('equipmentId', isEqualTo: equipmentId)
        .get(const GetOptions(source: Source.server));
    final live = await _activePasses(snapshot.docs, fromServer: true);
    return snapshot.docs.where((doc) => _visible(doc, live)).toList()
      ..sort(compareEntries);
  }

  // Staff dashboard reacts to both membership changes and category claims.
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  watchActiveForStaff() => Stream.multi((output) {
    List<QueryDocumentSnapshot<Map<String, dynamic>>>? members;
    Set<String>? active;
    void emit() {
      final rows = members;
      final passes = active;
      if (rows == null || passes == null) return;
      output.add(rows.where((doc) => _visible(doc, passes)).toList());
    }

    final memberSub = entries.snapshots().listen((snapshot) {
      members = snapshot.docs;
      emit();
    }, onError: output.addError);
    final passSub = _categories.passes
        .where('revokedAt', isNull: true)
        .snapshots()
        .listen((snapshot) {
          active = snapshot.docs.map((doc) => doc.id).toSet();
          emit();
        }, onError: output.addError);
    output.onCancel = () async {
      await Future.wait([memberSub.cancel(), passSub.cancel()]);
    };
  });

  bool _visible(DocumentSnapshot<Map<String, dynamic>> doc, Set<String> live) {
    final pass = doc.data()?['passId'];
    // Preserve existing queue display until those rows are backfilled.
    return pass == null || (pass is String && live.contains(pass));
  }

  Future<Set<String>> _activePasses(
    Iterable<DocumentSnapshot<Map<String, dynamic>>> docs, {
    bool fromServer = false,
  }) async {
    final ids = docs
        .map((row) => row.data()?['passId'])
        .whereType<String>()
        .toSet()
        .toList();
    const chunkSize = 30;
    final results = await Future.wait([
      for (var i = 0; i < ids.length; i += chunkSize)
        _categories.passes
            .where(
              FieldPath.documentId,
              whereIn: ids.skip(i).take(chunkSize).toList(),
            )
            .get(fromServer ? const GetOptions(source: Source.server) : null),
    ]);
    return {
      for (final result in results)
        for (final doc in result.docs)
          if (doc.data()['revokedAt'] == null) doc.id,
    };
  }

  static int compareEntries(
    QueryDocumentSnapshot<Map<String, dynamic>> a,
    QueryDocumentSnapshot<Map<String, dynamic>> b,
  ) {
    final byTime = _created(a.data()).compareTo(_created(b.data()));
    if (byTime != 0) return byTime;
    final aId = (a.data()['ticketId'] ?? a.id).toString();
    final bId = (b.data()['ticketId'] ?? b.id).toString();
    return aId.compareTo(bId);
  }

  Future<void> add(String equipmentId, String uid) async {
    final ref = entry(equipmentId, uid);
    final ticket = _positions(equipmentId).doc();
    final equipment = db.collection('equipment').doc(equipmentId);
    await db.runTransaction<void>((tx) async {
      await _categories.requireReady(tx);
      final original = await tx.get(ref);
      final model = (await tx.get(equipment)).data();
      final name = model?['name'];
      final category = model?['category'];
      if (name is! String || category is! String) {
        throw const ReservationServiceException(
          'This item is no longer in the catalog.',
        );
      }
      final lendingGroup = lendingCategory(category);
      final access = await _categories.readAccess(
        tx,
        uid: uid,
        category: lendingGroup,
      );
      if (original.exists) {
        final oldPassId = original.data()?['passId'];
        if (oldPassId == null ||
            oldPassId == access.passId ||
            (oldPassId is String &&
                (await tx.get(_categories.passes.doc(oldPassId)))
                        .data()?['revokedAt'] ==
                    null)) {
          throw const ReservationServiceException(
            'This student is already on the waitlist.',
          );
        }
        final oldTicket = original.data()?['ticketId'];
        if (oldTicket is String) {
          tx.delete(_positions(equipmentId).doc(oldTicket));
        }
      }
      final pass = _categories.writeQueuePass(tx, access);
      tx.set(ref, {
        'equipmentId': equipmentId,
        'equipmentName': name,
        'category': lendingGroup,
        'studentRefId': uid,
        'ticketId': ticket.id,
        'passId': pass,
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.set(ticket, {
        'passId': pass,
        'createdAt': FieldValue.serverTimestamp(),
      });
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
          .get();
      final active = await _activePasses(ahead.docs);
      position = ahead.docs.where((doc) => _visible(doc, active)).length + 1;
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
    final active = await _activePasses(mine.docs);
    final list = await Future.wait(
      mine.docs.where((doc) => _visible(doc, active)).map(withPosition),
    );
    return list..sort((a, b) => b.joinedAt.compareTo(a.joinedAt));
  }
}
