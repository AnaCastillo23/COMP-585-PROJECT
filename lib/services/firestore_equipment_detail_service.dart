// lib/services/firestore_equipment_detail_service.dart
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/loan.dart';
import 'equipment_detail_service.dart';
import 'firestore_waitlist_store.dart';

class FirestoreEquipmentDetailService implements EquipmentDetailService {
  FirestoreEquipmentDetailService({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _db;
  late final _waitlist = FirestoreWaitlistStore(_db);

  // ── Loans (from LoanService's `loans` collection) ──

  @override
  Future<Map<String, LoanInfo>> activeLoansByUnit(String equipmentId) async {
    final snap = await _db
        .collection('loans')
        .where('equipmentId', isEqualTo: equipmentId)
        .where('returnedAt', isNull: true)
        .get();

    final loans = <String, LoanInfo>{};
    for (final doc in snap.docs) {
      final loan = Loan.fromDoc(doc);
      loans[loan.unitId] = LoanInfo(
        studentName: loan.studentName,
        dueDate: loan.dueAt,
      );
    }
    return loans;
  }

  // ── Waitlist: one doc per (equipment, student) in `waitlist` ──

  @override
  Future<List<StudentRef>> getWaitlist(String equipmentId) async {
    final queue = await _waitlist.orderedForStaff(equipmentId);
    return Future.wait(
      queue.map((entry) async {
        final uid = entry.data()['studentRefId'] as String;
        final profile = (await _db.collection('users').doc(uid).get()).data();
        return StudentRef(
          id: uid,
          name: (profile?['name'] ?? entry.data()['name'] ?? 'Student')
              .toString(),
          email: (profile?['email'] ?? entry.data()['email'] ?? '').toString(),
        );
      }),
    );
  }

  @override
  Future<void> addToWaitlist(
    String equipmentId,
    StudentRef student, {
    String equipmentName = '',
  }) => _waitlist.add(equipmentId, student.id);

  @override
  Future<void> removeFromWaitlist(String equipmentId, String studentId) =>
      _waitlist.remove(equipmentId, studentId);

  // ── Students (from the `users` collection) ──

  @override
  Future<List<StudentRef>> searchStudents(String query) async {
    final snap = await _db
        .collection('users')
        .where('role', isEqualTo: 'student')
        .limit(300)
        .get();

    final q = query.trim().toLowerCase();
    final students = <StudentRef>[];
    for (final doc in snap.docs) {
      final d = doc.data();
      final name =
          (d['name'] ?? d['displayName'] ?? d['email'] ?? 'Student') as String;
      final email = (d['email'] ?? '') as String;
      final csunId = (d['studentId'] ?? '') as String;

      final matches =
          q.isEmpty ||
          name.toLowerCase().contains(q) ||
          email.toLowerCase().contains(q) ||
          csunId.contains(q);
      if (matches) {
        students.add(
          StudentRef(
            id: doc.id,
            name: name,
            email: email.isNotEmpty ? email : csunId,
          ),
        );
      }
    }
    students.sort((a, b) => a.name.compareTo(b.name));
    return students;
  }

  // ── Care guide: `equipmentGuides/{equipmentId}` ──

  @override
  Future<EquipmentGuide> getGuide(String equipmentId) async {
    final doc = await _db.collection('equipmentGuides').doc(equipmentId).get();
    final d = doc.data();
    if (d == null) return const EquipmentGuide();
    return EquipmentGuide(
      careInstructions: (d['careInstructions'] ?? '') as String,
      gettingToKnow: (d['gettingToKnow'] ?? '') as String,
    );
  }

  @override
  Future<void> saveGuide(String equipmentId, EquipmentGuide guide) {
    return _db.collection('equipmentGuides').doc(equipmentId).set({
      'careInstructions': guide.careInstructions,
      'gettingToKnow': guide.gettingToKnow,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
