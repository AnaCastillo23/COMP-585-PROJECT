import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:comp_585_project/models/equipment.dart';
import 'package:comp_585_project/services/firestore_reservation_service.dart';
import 'package:comp_585_project/services/reservation_service.dart';
import 'package:comp_585_project/widgets/equipment_reservation_flow.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _student = 'student-1';
const _camera = Equipment(
  id: 'another-camera',
  name: 'Another Camera',
  category: 'Cameras',
  description: '',
  availableUnits: 1,
  totalUnits: 1,
);

typedef _Documents = Map<String, Map<String, dynamic>>;

// Only individual reads are supported on purpose: known category conflicts
// should be understandable without going into a write transaction.
class _Firestore extends Fake implements FirebaseFirestore {
  _Firestore(this.documents);

  final _Documents documents;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _Collection(documents, collectionPath);
}

// ignore: subtype_of_sealed_class
class _Collection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _Collection(this.documents, this.location);

  final _Documents documents;
  final String location;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Document(documents, '$location/$path');
}

// ignore: subtype_of_sealed_class
class _Document extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  _Document(this.documents, this.location);

  final _Documents documents;
  final String location;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _Collection(documents, '$location/$collectionPath');

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    expect(options?.source, Source.server);
    return _Snapshot(documents[location]);
  }
}

// ignore: subtype_of_sealed_class
class _Snapshot extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _Snapshot(this.values);

  final Map<String, dynamic>? values;

  @override
  Map<String, dynamic>? data() => values;
}

void main() {
  testWidgets('reserve explains that a checked-out camera must be returned', (
    tester,
  ) async {
    final service = FirestoreReservationService(
      firestore: _Firestore({
        'equipment/another-camera': {'category': 'Cameras'},
        'studentLending/$_student/categories/Cameras': {
          'kind': 'loan',
          'targetId': 'camera-loan',
        },
        'loans/camera-loan': {'returnedAt': null},
      }),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showEquipmentReservationFlow(
                context: context,
                equipment: _camera,
                reservationService: service,
                studentUid: _student,
              ),
              child: const Text('Reserve'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Reserve'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm reservation'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('You already have a camera checked out.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Return it before requesting another'),
      findsOneWidget,
    );
  });

  test(
    'reserve and waitlist explain that a camera pickup is still open',
    () async {
      final created = Timestamp.now();
      final service = FirestoreReservationService(
        firestore: _Firestore({
          'equipment/another-camera': {'category': 'Cameras'},
          'studentLending/$_student/categories/Cameras': {
            'kind': 'hold',
            'targetId': 'EQ-0001',
            'changedAt': created,
          },
          'reservationSlots/EQ-0001': {'createdAt': created},
        }),
      );
      addTearDown(service.dispose);

      final explainsHold = throwsA(
        isA<ReservationServiceException>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('You already have a camera reserved.'),
            contains('Pick it up or cancel'),
          ),
        ),
      );
      await expectLater(
        service.createReservation(
          studentUid: _student,
          equipmentId: _camera.id,
          equipmentName: _camera.name,
        ),
        explainsHold,
      );
      await expectLater(
        service.joinWaitlist(
          studentUid: _student,
          equipmentId: _camera.id,
          equipmentName: _camera.name,
        ),
        explainsHold,
      );
    },
  );
}
