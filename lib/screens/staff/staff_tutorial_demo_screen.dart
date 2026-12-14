import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/lending_codes.dart';
import '../../models/equipment.dart';
import '../../models/loan.dart';
import '../../models/reservation.dart';
import '../../services/equipment_service.dart';
import '../../services/loan_service.dart';
import '../../services/ready_waitlist_pickups.dart';
import 'lending_dialogs.dart';
import 'waitlist_ready_panel.dart';

enum _Exercise {
  checkout(
    'Check out equipment',
    'Find Sample Matador by scanning the sample student QR or entering '
        '900000001. Pick a camera and a tripod, then confirm checkout. '
        'You can lend one item per category.',
    'The sample student now has a two-week loan for each selected unit.',
  ),
  returns(
    'Process a return',
    'Find an active checkout by scanning the sample unit or typing the start '
        'of its EQ tag. Verify the unit and student before confirming.',
    'The return was recorded in practice. In the real app, flag damaged units '
        'for maintenance instead of making them available.',
  ),
  waitlist(
    'Offer the next pickup',
    'Use Waitlist ready to offer the available audio recorder to the next '
        'student in line.',
    'The student now has a 24-hour pickup hold. You can also practice '
        'checking it out from the reservation.',
  );

  const _Exercise(this.title, this.instructions, this.success);

  final String title;
  final String instructions;
  final String success;
}

/// Exercises use the real staff dialogs and a disposable, local fixture.
/// Scans supply sample IDs and do not open a camera or contact Firebase.
class StaffTutorialDemoScreen extends StatefulWidget {
  const StaffTutorialDemoScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<StaffTutorialDemoScreen> createState() =>
      _StaffTutorialDemoScreenState();
}

class _StaffTutorialDemoScreenState extends State<StaffTutorialDemoScreen> {
  final _session = _PracticeLending();
  int _index = 0;

  _Exercise get _exercise => _Exercise.values[_index];
  bool get _last => _index == _Exercise.values.length - 1;
  bool get _completed => switch (_exercise) {
    _Exercise.checkout => _session.didCheckout,
    _Exercise.returns => _session.didReturn,
    _Exercise.waitlist => _session.didOffer,
  };

  Future<void> _checkout({Reservation? pickup}) async {
    await showNewCheckoutDialog(
      context: context,
      equipmentService: _session,
      loans: _session,
      pickup: pickup,
      scan: (_, kind) async => kind == LendingCodeKind.student
          ? _practiceStudent.uid
          : pickup?.id ?? _session.firstAvailableUnit,
    );
    if (mounted) setState(() {});
  }

  Future<void> _return() async {
    await showQuickReturnFlow(
      context: context,
      loans: _session,
      scan: (_, _) async => _session.firstActiveUnit,
    );
    if (mounted) setState(() {});
  }

  void _next() {
    if (_last) {
      widget.onFinished();
    } else {
      setState(() => _index++);
    }
  }

  Widget _practiceAction() => switch (_exercise) {
    _Exercise.checkout => FilledButton.icon(
      onPressed: () => _checkout(),
      icon: const Icon(Icons.qr_code_scanner),
      label: const Text('Start checkout'),
    ),
    _Exercise.returns => FilledButton.icon(
      onPressed: _session.firstActiveUnit == null ? null : _return,
      icon: const Icon(Icons.assignment_return_outlined),
      label: const Text('Return'),
    ),
    _Exercise.waitlist => _waitlistAction(),
  };

  Widget _waitlistAction() {
    if (_session.hold case final pickup?) {
      return OutlinedButton.icon(
        onPressed: () => _checkout(pickup: pickup),
        icon: const Icon(Icons.event_available_outlined),
        label: const Text('Open practice pickup'),
      );
    }
    if (_session.didOffer) {
      return const Text('The sample pickup has been checked out.');
    }
    return WaitlistReadyPanel(
      watch: () => Stream.value([_practiceWaitlist]),
      studentName: (_) async => _practiceStudent.name,
      offerNext: (_) async {
        final pickup = _session.offerPickup();
        setState(() {});
        return pickup;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Staff practice mode'),
        actions: [
          IconButton(
            tooltip: 'Exit practice',
            onPressed: widget.onFinished,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Sample data only. Practice actions do not change the '
                    'shared database. Scan buttons use sample codes instead '
                    'of your camera.',
                    style: TextStyle(color: palette.muted),
                  ),
                  const SizedBox(height: 24),
                  Text('Step ${_index + 1} of ${_Exercise.values.length}'),
                  const SizedBox(height: 8),
                  Text(
                    _exercise.title,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(_exercise.instructions),
                  const SizedBox(height: 18),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _practiceAction(),
                  ),
                  if (_completed) ...[
                    const SizedBox(height: 18),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _exercise.success,
                        style: TextStyle(color: palette.success),
                      ),
                    ),
                  ],
                  const SizedBox(height: 26),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (_index > 0)
                        TextButton(
                          onPressed: () => setState(() => _index--),
                          child: const Text('Back'),
                        ),
                      FilledButton(
                        onPressed: _next,
                        child: Text(
                          _last
                              ? 'Finish practice'
                              : _completed
                              ? 'Next'
                              : 'Skip step',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _practiceStudent = StudentInfo(
  uid: 'tutorial-student',
  studentId: '900000001',
  name: 'Sample Matador',
);
const _practiceWaitlist = ReadyWaitlistPickup(
  equipmentId: 'practice-recorder',
  equipmentName: 'Practice Audio Recorder',
  availableUnits: 1,
  waitingStudents: 1,
  nextStudentUid: 'tutorial-student',
);

const _fixtures = [
  (
    id: 'practice-camera',
    name: 'Practice Camera',
    category: 'Cameras',
    unitId: 'EQ-9001',
  ),
  (
    id: 'practice-tripod',
    name: 'Practice Tripod',
    category: 'Tripods',
    unitId: 'EQ-9002',
  ),
  (
    id: 'practice-light',
    name: 'Practice LED Light',
    category: 'Lighting Equipment',
    unitId: 'EQ-9003',
  ),
  (
    id: 'practice-recorder',
    name: 'Practice Audio Recorder',
    category: 'Audio Equipment',
    unitId: 'EQ-9004',
  ),
];

class _PracticeLending implements EquipmentService, StaffLendingService {
  final _active = [
    _sampleLoan(
      equipmentId: 'practice-light',
      equipmentName: 'Practice LED Light',
      category: 'Lighting Equipment',
      unitId: 'EQ-9003',
    ),
  ];
  final _maintenance = <String>{};
  Reservation? hold;
  bool didCheckout = false;
  bool didReturn = false;
  bool didOffer = false;

  String? get firstActiveUnit => _active.lastOrNull?.unitId;
  String? get firstAvailableUnit => _fixtures
      .where(
        (item) =>
            item.id != _practiceWaitlist.equipmentId &&
            _status(item.unitId) == EquipmentStatus.available,
      )
      .firstOrNull
      ?.unitId;

  EquipmentStatus _status(String id) => _maintenance.contains(id)
      ? EquipmentStatus.maintenance
      : _active.any((loan) => loan.unitId == id)
      ? EquipmentStatus.unavailable
      : EquipmentStatus.available;

  @override
  Stream<List<Equipment>> watchEquipment({bool includeImages = true}) =>
      Stream.value([
        for (final item in _fixtures)
          if (item.id != _practiceWaitlist.equipmentId || hold != null)
            Equipment(
              id: item.id,
              name: item.name,
              category: item.category,
              description: 'Sample equipment for staff practice',
              availableUnits: _status(item.unitId) == EquipmentStatus.available
                  ? 1
                  : 0,
              totalUnits: 1,
              units: [
                EquipmentUnit(
                  id: item.unitId,
                  equipmentId: item.id,
                  status: _status(item.unitId),
                ),
              ],
            ),
      ]);

  @override
  Future<StudentInfo?> findStudent(String csunId) async =>
      csunId == _practiceStudent.studentId ? _practiceStudent : null;

  @override
  Future<StudentInfo?> findStudentByUid(String uid) async =>
      uid == _practiceStudent.uid ? _practiceStudent : null;

  @override
  Future<List<StudentInfo>> suggestPastBorrowers(String prefix) async => [
    if (_practiceStudent.studentId.startsWith(prefix)) _practiceStudent,
  ];

  @override
  Stream<List<Loan>> watchActiveLoans() => Stream.value(List.of(_active));

  @override
  Stream<List<Reservation>> watchCheckoutHolds() => Stream.value([?hold]);

  @override
  Future<bool> hasOtherWaitlistedStudents(
    String equipmentId,
    String studentUid,
  ) async => false;

  @override
  Future<void> checkOutItems({
    required StudentInfo student,
    required List<CheckoutUnit> units,
  }) async {
    final categories = {for (final loan in _active) loan.category};
    final pending = <Loan>[];
    for (final (:item, :unit) in units) {
      if (_status(unit.id) != EquipmentStatus.available ||
          !categories.add(item.category)) {
        throw StateError('Choose an available unit from a different category.');
      }
      pending.add(
        _sampleLoan(
          equipmentId: item.id,
          equipmentName: item.name,
          category: item.category,
          unitId: unit.id,
        ),
      );
    }
    if (pending.any((loan) => loan.unitId == hold?.id)) hold = null;
    _active.addAll(pending);
    didCheckout = didCheckout || pending.isNotEmpty;
  }

  @override
  Future<void> returnUnit(
    Loan loan, {
    EquipmentStatus unitStatusAfter = EquipmentStatus.available,
  }) async {
    _active.removeWhere((current) => current.id == loan.id);
    if (unitStatusAfter == EquipmentStatus.maintenance) {
      _maintenance.add(loan.unitId);
    }
    didReturn = true;
  }

  Reservation offerPickup() {
    didOffer = true;
    return hold = Reservation.create(
      id: 'EQ-9004',
      studentUid: _practiceStudent.uid,
      equipmentId: _practiceWaitlist.equipmentId,
      equipmentName: _practiceWaitlist.equipmentName,
      category: 'Audio Equipment',
    );
  }

  @override
  Future<String> saveEquipment(
    Equipment equipment, {
    required int unitCount,
    required EquipmentStatus newUnitStatus,
  }) async => throw UnsupportedError('Practice does not edit inventory.');

  @override
  Future<void> restoreEquipment(Equipment equipment) async =>
      throw UnsupportedError('Practice does not edit inventory.');

  @override
  Future<void> setUnitStatus(String unitId, EquipmentStatus status) async =>
      throw UnsupportedError('Practice does not edit inventory.');

  @override
  Future<void> deleteEquipment(String id) async =>
      throw UnsupportedError('Practice does not edit inventory.');
}

Loan _sampleLoan({
  required String equipmentId,
  required String equipmentName,
  required String category,
  required String unitId,
}) {
  final now = DateTime.now();
  return Loan(
    id: 'practice-$unitId',
    studentUid: _practiceStudent.uid,
    studentId: _practiceStudent.studentId,
    studentName: _practiceStudent.name,
    equipmentId: equipmentId,
    equipmentName: equipmentName,
    category: category,
    unitId: unitId,
    checkedOutAt: now,
    dueAt: now.add(const Duration(days: 14)),
  );
}
