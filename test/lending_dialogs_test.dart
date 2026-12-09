import 'dart:async';

import 'package:comp_585_project/core/utils/lending_codes.dart';
import 'package:comp_585_project/models/equipment.dart';
import 'package:comp_585_project/models/loan.dart';
import 'package:comp_585_project/models/reservation.dart';
import 'package:comp_585_project/screens/staff/lending_dialogs.dart';
import 'package:comp_585_project/services/equipment_service.dart';
import 'package:comp_585_project/services/loan_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _past = StudentInfo(
  uid: 'past',
  studentId: '123456789',
  name: 'Past Borrower',
);
const _first = StudentInfo(
  uid: 'first',
  studentId: '123000000',
  name: 'New Borrower',
);

const _camera = Equipment(
  id: 'camera',
  name: 'Demo Camera',
  category: 'Cameras',
  description: '',
  availableUnits: 2,
  totalUnits: 3,
  units: [
    EquipmentUnit(id: 'EQ-0001', equipmentId: 'camera'),
    EquipmentUnit(id: 'EQ-0002', equipmentId: 'camera'),
    EquipmentUnit(
      id: 'EQ-0003',
      equipmentId: 'camera',
      status: EquipmentStatus.maintenance,
    ),
  ],
);
const _audio = Equipment(
  id: 'audio',
  name: 'Demo Microphone',
  category: 'Audio Equipment',
  description: '',
  availableUnits: 1,
  totalUnits: 1,
  units: [EquipmentUnit(id: 'EQ-0400', equipmentId: 'audio')],
);

Loan _loan(String unitId, {bool returned = false}) => Loan(
  id: 'loan-$unitId',
  studentUid: _past.uid,
  studentId: _past.studentId,
  studentName: _past.name,
  equipmentId: _camera.id,
  equipmentName: _camera.name,
  unitId: unitId,
  checkedOutAt: DateTime(2026, 12, 1),
  dueAt: DateTime(2026, 12, 15),
  returnedAt: returned ? DateTime(2026, 12, 8) : null,
);

class _Loans implements StaffLendingService {
  _Loans({this.suggest});

  final Future<List<StudentInfo>> Function(String)? suggest;
  StudentInfo? checkedOutTo;
  String? checkedOutUnit;
  String? returnedUnit;
  EquipmentStatus? returnedStatus;

  @override
  Future<StudentInfo?> findStudent(String csunId) async =>
      [_past, _first].where((s) => s.studentId == csunId).firstOrNull;

  @override
  Future<StudentInfo?> findStudentByUid(String uid) async =>
      [_past, _first].where((s) => s.uid == uid).firstOrNull;

  @override
  Future<List<StudentInfo>> suggestPastBorrowers(String prefix) =>
      suggest?.call(prefix) ??
      Future.value([if (_past.studentId.startsWith(prefix)) _past]);

  @override
  Stream<List<Reservation>> watchCheckoutHolds() => Stream.value([
    Reservation.create(
      id: 'EQ-0002',
      studentUid: _past.uid,
      equipmentId: _camera.id,
      equipmentName: _camera.name,
    ),
  ]);

  @override
  Stream<List<Loan>> watchActiveLoans() =>
      Stream.value([_loan('EQ-0401'), _loan('EQ-0402', returned: true)]);

  @override
  Future<void> checkOut({
    required StudentInfo student,
    required Equipment item,
    required EquipmentUnit unit,
  }) async {
    checkedOutTo = student;
    checkedOutUnit = unit.id;
  }

  @override
  Future<void> returnUnit(
    Loan loan, {
    EquipmentStatus unitStatusAfter = EquipmentStatus.available,
  }) async {
    returnedUnit = loan.unitId;
    returnedStatus = unitStatusAfter;
  }
}

class _Equipment implements EquipmentService {
  @override
  Stream<List<Equipment>> watchEquipment({bool includeImages = true}) =>
      Stream.value([_camera, _audio]);

  @override
  Future<void> deleteEquipment(String id) => throw UnimplementedError();
  @override
  Future<void> restoreEquipment(Equipment equipment) =>
      throw UnimplementedError();
  @override
  Future<void> setUnitStatus(String unitId, EquipmentStatus status) =>
      throw UnimplementedError();
  @override
  Future<String> saveEquipment(
    Equipment equipment, {
    required int unitCount,
    required EquipmentStatus newUnitStatus,
  }) => throw UnimplementedError();
}

Future<void> _open(
  WidgetTester tester,
  void Function(BuildContext) open,
) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => open(context),
              child: const Text('Open'),
            );
          },
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  test('QR labels are type-specific references', () {
    final unit = LendingCodeKind.unit;
    final student = LendingCodeKind.student;
    expect(unit.decode(unit.encode('EQ-0001')), 'EQ-0001');
    expect(unit.decode('eq-0001'), 'EQ-0001');
    expect(student.decode(student.encode('AbC123')), 'AbC123');
    expect(student.decode('123456789'), isNull);
    expect(student.decode(unit.encode('EQ-0001')), isNull);
    expect(unit.decode('https://example.com/EQ-0001'), isNull);
    expect(student.decode('CSUN:STUDENT:bad/path'), isNull);
  });

  testWidgets(
    'past borrower suggestions narrow; first-time student uses exact ID',
    (tester) async {
      final loans = _Loans();
      await _open(
        tester,
        (context) => showNewCheckoutDialog(
          context: context,
          equipmentService: _Equipment(),
          loans: loans,
        ),
      );
      final field = find.byType(TextField);
      await tester.enterText(field, '123');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text(_past.name), findsOneWidget);
      expect(find.text(_first.name), findsNothing);

      await tester.enterText(field, '1230');
      await tester.pump();
      expect(find.text(_past.name), findsNothing);
      await tester.enterText(field, _first.studentId);
      await tester.pump();
      await tester.tap(find.text('Find student'));
      await tester.pumpAndSettle();
      expect(find.textContaining(_first.name), findsOneWidget);
      expect(find.textContaining('EQ-0001'), findsOneWidget);
      expect(
        find.textContaining('EQ-0002'),
        findsNothing,
        reason: 'held for another student',
      );
      expect(
        find.textContaining('EQ-0003'),
        findsNothing,
        reason: 'in maintenance',
      );

      await tester.tap(find.text('All categories'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Audio Equipment').last);
      await tester.pumpAndSettle();
      expect(find.text('Demo Camera'), findsNothing);
      expect(find.text('Demo Microphone'), findsOneWidget);
      await tester.tap(find.text('Demo Microphone'));
      await tester.pumpAndSettle();
      expect(loans.checkedOutUnit, isNull);
      await tester.tap(find.text('Confirm checkout'));
      await tester.pumpAndSettle();
      expect(loans.checkedOutTo?.uid, _first.uid);
      expect(loans.checkedOutUnit, 'EQ-0400');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('late suggestion results never replace a more recent prefix', (
    tester,
  ) async {
    final previous = Completer<List<StudentInfo>>();
    final loans = _Loans(
      suggest: (prefix) => prefix == '123' ? previous.future : Future.value([]),
    );
    await _open(
      tester,
      (context) => showNewCheckoutDialog(
        context: context,
        equipmentService: _Equipment(),
        loans: loans,
      ),
    );
    await tester.enterText(find.byType(TextField), '123');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(find.byType(TextField), '1230');
    await tester.pump(const Duration(milliseconds: 200));
    previous.complete([_past]);
    await tester.pumpAndSettle();
    expect(find.text(_past.name), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('both checkout QR scans prefill a review without saving', (
    tester,
  ) async {
    final loans = _Loans();
    final scanned = <LendingCodeKind>[];
    Future<String?> scan(BuildContext context, LendingCodeKind kind) async {
      scanned.add(kind);
      return kind == LendingCodeKind.student ? _past.uid : 'EQ-0002';
    }

    await _open(
      tester,
      (context) => showNewCheckoutDialog(
        context: context,
        equipmentService: _Equipment(),
        loans: loans,
        scan: scan,
      ),
    );
    await tester.tap(find.text('Scan student QR'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan unit QR'));
    await tester.pumpAndSettle();
    expect(scanned, [LendingCodeKind.student, LendingCodeKind.unit]);
    expect(find.textContaining('Held for this student'), findsOneWidget);
    expect(find.textContaining('Selected: EQ-0002'), findsOneWidget);
    expect(loans.checkedOutUnit, isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('return suggestions match the prefix and exclude closed loans', (
    tester,
  ) async {
    final loans = _Loans();
    await _open(
      tester,
      (context) => showQuickReturnFlow(context: context, loans: loans),
    );
    final field = find.byType(TextField);
    await tester.enterText(field, '04');
    await tester.pumpAndSettle();
    expect(find.text('EQ-0401 · Demo Camera'), findsOneWidget);
    expect(find.textContaining('EQ-0402'), findsNothing);

    await tester.enterText(field, '0402');
    await tester.pumpAndSettle();
    expect(find.text('No active checkouts match that ID.'), findsOneWidget);
    await tester.enterText(field, 'eq-040');
    await tester.pumpAndSettle();
    await tester.tap(find.text('EQ-0401 · Demo Camera'));
    await tester.pumpAndSettle();
    expect(loans.returnedUnit, isNull);
    await tester.tap(find.text('Mark for maintenance'));
    await tester.tap(find.text('Confirm return'));
    await tester.pumpAndSettle();
    expect(loans.returnedUnit, 'EQ-0401');
    expect(loans.returnedStatus, EquipmentStatus.maintenance);
  });

  testWidgets('return QR opens a review and does not mark the loan returned', (
    tester,
  ) async {
    final loans = _Loans();
    Future<String?> scan(BuildContext context, LendingCodeKind kind) async {
      expect(kind, LendingCodeKind.unit);
      return 'EQ-0401';
    }

    await _open(
      tester,
      (context) =>
          showQuickReturnFlow(context: context, loans: loans, scan: scan),
    );
    await tester.tap(find.text('Scan unit QR'));
    await tester.pumpAndSettle();
    expect(find.text('Return EQ-0401?'), findsOneWidget);
    expect(loans.returnedUnit, isNull);
  });
}
