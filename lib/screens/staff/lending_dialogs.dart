import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/lending_codes.dart';
import '../../models/equipment.dart';
import '../../models/loan.dart';
import '../../models/reservation.dart';
import '../../services/equipment_service.dart';
import '../../services/loan_service.dart';
import '../../widgets/lending_qr.dart';

Future<bool?> showNewCheckoutDialog({
  required BuildContext context,
  required EquipmentService equipmentService,
  required StaffLendingService loans,
  LendingScanner scan = scanLendingCode,
  Reservation? pickup,
}) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _CheckoutDialog(
    equipment: equipmentService,
    loans: loans,
    scan: scan,
    pickup: pickup,
  ),
);

Future<void> showQuickReturnFlow({
  required BuildContext context,
  required StaffLendingService loans,
  LendingScanner scan = scanLendingCode,
}) async {
  final loan = await showDialog<Loan>(
    context: context,
    builder: (_) => _ReturnPicker(loans: loans, scan: scan),
  );
  if (loan == null || !context.mounted) return;
  final returned = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ReturnConfirmation(loans: loans, loan: loan),
  );
  if (returned == true && context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('${loan.unitId} returned')));
  }
}

String _errorMessage(Object error, String fallback) =>
    error is StateError ? error.message.toString() : fallback;

class _CheckoutDialog extends StatefulWidget {
  const _CheckoutDialog({
    required this.equipment,
    required this.loans,
    required this.scan,
    this.pickup,
  });

  final EquipmentService equipment;
  final StaffLendingService loans;
  final LendingScanner scan;
  final Reservation? pickup;

  @override
  State<_CheckoutDialog> createState() => _CheckoutDialogState();
}

typedef _Choice = ({Equipment item, EquipmentUnit unit, bool onHold});

class _CheckoutDialogState extends State<_CheckoutDialog> {
  final _id = TextEditingController();
  final _search = TextEditingController();
  Timer? _suggestionTimer;
  Timer? _holdTimer;
  int _revision = 0;
  bool _lookupBusy = false;
  bool _saving = false;
  bool _suggestionsFailed = false;
  String? _error;
  List<StudentInfo> _suggestions = const [];

  StudentInfo? _student;
  String? _selectedId;
  String _category = '';
  Stream<List<Equipment>>? _inventory;
  Stream<List<Reservation>>? _holds;

  @override
  void initState() {
    super.initState();
    if (widget.pickup case final pickup?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            _resolveStudent(
              () => widget.loans.findStudentByUid(pickup.studentUid),
              preselectedUnit: pickup.id,
            ),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _suggestionTimer?.cancel();
    _holdTimer?.cancel();
    _id.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onIdChanged(String prefix) {
    _suggestionTimer?.cancel();
    final revision = ++_revision;
    setState(() {
      _error = null;
      _suggestionsFailed = false;
      _suggestions = prefix.isEmpty
          ? const []
          : _suggestions.where((s) => s.studentId.startsWith(prefix)).toList();
    });
    if (prefix.isEmpty) return;
    _suggestionTimer = Timer(const Duration(milliseconds: 180), () async {
      try {
        final found = await widget.loans.suggestPastBorrowers(prefix);
        if (!mounted || revision != _revision) return;
        setState(() {
          _suggestions = found
              .where((s) => s.studentId.startsWith(prefix))
              .toList();
        });
      } catch (_) {
        if (mounted && revision == _revision) {
          setState(() => _suggestionsFailed = true);
        }
      }
    });
  }

  Future<void> _findStudent() async {
    final id = _id.text.trim();
    if (id.length != 9) return;
    await _resolveStudent(() => widget.loans.findStudent(id));
  }

  Future<void> _resolveStudent(
    Future<StudentInfo?> Function() lookup, {
    String? preselectedUnit,
  }) async {
    if (_lookupBusy) return;
    _suggestionTimer?.cancel();
    _revision++;
    setState(() {
      _lookupBusy = true;
      _error = null;
    });
    try {
      final student = await lookup();
      if (!mounted) return;
      if (student == null) {
        setState(
          () => _error = 'No registered student matches that ID or code.',
        );
        return;
      }
      FocusScope.of(context).unfocus();
      setState(() {
        _id.text = student.studentId;
        _student = student;
        _suggestions = const [];
        _inventory = widget.equipment.watchEquipment(includeImages: false);
        _holds = widget.loans.watchCheckoutHolds();
        _selectedId = preselectedUnit;
        _search.text = preselectedUnit ?? '';
        _category = '';
      });
      _holdTimer?.cancel();
      _holdTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not look up the student. Try again.');
      }
    } finally {
      if (mounted) setState(() => _lookupBusy = false);
    }
  }

  Future<void> _scanStudent() async {
    FocusScope.of(context).unfocus();
    final uid = await widget.scan(context, LendingCodeKind.student);
    if (!mounted || uid == null) return;
    await _resolveStudent(() => widget.loans.findStudentByUid(uid));
  }

  void _changeStudent() {
    _holdTimer?.cancel();
    setState(() {
      _student = null;
      _error = null;
      _suggestionsFailed = false;
      _selectedId = null;
      _category = '';
      _id.clear();
      _search.clear();
    });
  }

  Future<void> _scanUnit(List<_Choice> choices) async {
    FocusScope.of(context).unfocus();
    final id = await widget.scan(context, LendingCodeKind.unit);
    if (!mounted || id == null) return;
    setState(() {
      _category = '';
      _search.text = id;
      final eligible = choices.any((choice) => choice.unit.id == id);
      _selectedId = eligible ? id : null;
      _error = eligible ? null : '$id is not available for this student.';
    });
  }

  Future<void> _confirm(_Choice choice) async {
    final student = _student;
    if (_saving || student == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.loans.checkOut(
        student: student,
        item: choice.item,
        unit: choice.unit,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _errorMessage(
          error,
          'Could not check out this unit. Try again.',
        );
      });
    }
  }

  List<_Choice> _eligible(
    List<Equipment> items,
    List<Reservation> reservations,
    StudentInfo student,
  ) {
    final now = DateTime.now();
    final heldBy = {
      for (final hold in reservations)
        if (hold.status == ReservationStatus.pendingPickup &&
            !hold.isExpiredAt(now))
          hold.id: hold.studentUid,
    };
    return [
      for (final item in items)
        for (final unit in item.units)
          if (unit.status == EquipmentStatus.available &&
              (!heldBy.containsKey(unit.id) || heldBy[unit.id] == student.uid))
            (item: item, unit: unit, onHold: heldBy[unit.id] == student.uid),
    ]..sort((a, b) {
      if (a.onHold != b.onHold) return a.onHold ? -1 : 1;
      final order = a.item.name.compareTo(b.item.name);
      return order != 0 ? order : a.unit.id.compareTo(b.unit.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final student = _student;
    if (student == null) return _studentStep();
    return StreamBuilder<List<Equipment>>(
      stream: _inventory,
      builder: (context, inventory) => StreamBuilder<List<Reservation>>(
        stream: _holds,
        builder: (context, holds) {
          final failed = inventory.hasError || holds.hasError;
          final loading = !failed && (!inventory.hasData || !holds.hasData);
          return _equipmentStep(
            student,
            failed || loading
                ? []
                : _eligible(inventory.data!, holds.data!, student),
            loading: loading,
            failed: failed,
          );
        },
      ),
    );
  }

  Widget _studentStep() => AlertDialog(
    scrollable: true,
    title: const Text('Checkout: Find student'),
    content: SizedBox(
      width: 540,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Step 1 of 2. Scan the student’s app QR or type their CSUN ID. '
            'For a first-time borrower, enter all nine digits.',
          ),
          const SizedBox(height: 12),
          _ScanButton(
            label: 'Scan student QR',
            onPressed: _lookupBusy ? null : _scanStudent,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _id,
            enabled: !_lookupBusy,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(9),
            ],
            textInputAction: TextInputAction.search,
            onChanged: _onIdChanged,
            onSubmitted: (_) => _findStudent(),
            decoration: const InputDecoration(
              labelText: 'Student ID',
              hintText: '9-digit CSUN ID',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
          ),
          if (_suggestions.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Past borrowers'),
            _Choices(
              count: _suggestions.length,
              row: (index) {
                final student = _suggestions[index];
                return ListTile(
                  title: Text(student.name),
                  subtitle: Text(student.studentId),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _lookupBusy
                      ? null
                      : () {
                          _id.text = student.studentId;
                          unawaited(_findStudent());
                        },
                );
              },
            ),
          ],
          if (_suggestionsFailed)
            const Text(
              'Suggestions are unavailable. Enter the full student ID.',
            ),
          if (_lookupBusy) const LinearProgressIndicator(),
          if (_error != null) _FlowError(_error!),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: !_lookupBusy && _id.text.length == 9 ? _findStudent : null,
        child: const Text('Find student'),
      ),
    ],
  );

  Widget _equipmentStep(
    StudentInfo student,
    List<_Choice> choices, {
    required bool loading,
    required bool failed,
  }) {
    final categories =
        choices.map((choice) => choice.item.category).toSet().toList()..sort();
    final category = categories.contains(_category) ? _category : '';
    final query = _search.text.trim().toLowerCase();
    final matches = choices
        .where(
          (choice) =>
              (category.isEmpty || choice.item.category == category) &&
              (choice.item.name.toLowerCase().contains(query) ||
                  unitIdStartsWith(choice.unit.id, query)),
        )
        .toList();
    final selected = matches
        .where((choice) => choice.unit.id == _selectedId)
        .firstOrNull;
    final now = DateTime.now();
    final dueAt = DateTime(now.year, now.month, now.day + 14, 23, 59);
    final dueDate = MaterialLocalizations.of(context).formatMediumDate(dueAt);
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        title: const Text('Checkout: Choose equipment'),
        content: SizedBox(
          width: 600,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Step 2 of 2 · ${student.name} · ID ${student.studentId}'),
              const SizedBox(height: 12),
              _ScanButton(
                label: 'Scan unit QR',
                onPressed: _saving || loading || failed
                    ? null
                    : () => _scanUnit(choices),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _search,
                enabled: !_saving,
                onChanged: (_) => setState(() {
                  _error = null;
                  _selectedId = null;
                }),
                decoration: const InputDecoration(
                  labelText: 'Search item name or unit ID',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey(category),
                initialValue: category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('All categories'),
                  ),
                  for (final category in categories)
                    DropdownMenuItem(value: category, child: Text(category)),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                        _category = value ?? '';
                        _error = null;
                        _selectedId = null;
                      }),
              ),
              const SizedBox(height: 12),
              if (failed)
                const _FlowError(
                  'Could not load availability. Reopen checkout to retry.',
                )
              else if (loading)
                const LinearProgressIndicator()
              else if (matches.isEmpty)
                Text(
                  choices.isEmpty
                      ? 'No units are currently available for this student.'
                      : 'No available units match your filters.',
                )
              else ...[
                Text(
                  '${matches.length} eligible unit${matches.length == 1 ? '' : 's'}',
                ),
                _Choices(
                  count: matches.length,
                  row: (index) {
                    final choice = matches[index];
                    final picked = choice.unit.id == _selectedId;
                    return ListTile(
                      title: Text(choice.item.name),
                      subtitle: Text(
                        '${choice.unit.id} · ${choice.onHold ? 'Held for this student' : choice.item.category}',
                      ),
                      selected: picked,
                      trailing: Icon(
                        picked
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                      ),
                      onTap: _saving
                          ? null
                          : () {
                              FocusScope.of(context).unfocus();
                              setState(() {
                                _selectedId = choice.unit.id;
                                _error = null;
                              });
                            },
                    );
                  },
                ),
              ],
              if (selected != null)
                Text('Selected: ${selected.unit.id} · Return by $dueDate'),
              if (!loading &&
                  !failed &&
                  _selectedId != null &&
                  selected == null)
                const _FlowError(
                  'The selected unit is no longer available. Choose another unit.',
                ),
              if (_error != null) _FlowError(_error!),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: _saving ? null : _changeStudent,
            child: const Text('Change student'),
          ),
          FilledButton(
            onPressed: selected == null || _saving
                ? null
                : () => _confirm(selected),
            child: Text(_saving ? 'Checking out…' : 'Confirm checkout'),
          ),
        ],
      ),
    );
  }
}

class _ReturnPicker extends StatefulWidget {
  const _ReturnPicker({required this.loans, required this.scan});

  final StaffLendingService loans;
  final LendingScanner scan;

  @override
  State<_ReturnPicker> createState() => _ReturnPickerState();
}

class _ReturnPickerState extends State<_ReturnPicker> {
  final _id = TextEditingController();
  late final _loans = widget.loans.watchActiveLoans();
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  void _chooseExact(List<Loan> active) {
    final id = completeUnitId(_id.text);
    final loan = active.where((loan) => loan.unitId == id).firstOrNull;
    if (loan != null) {
      Navigator.of(context).pop(loan);
    } else {
      setState(
        () => _error = id == null
            ? 'Choose a suggestion or enter the full unit ID.'
            : 'No active checkout was found for $id.',
      );
    }
  }

  Future<void> _scan(List<Loan> active) async {
    FocusScope.of(context).unfocus();
    final id = await widget.scan(context, LendingCodeKind.unit);
    if (!mounted || id == null) return;
    _id.text = id;
    _chooseExact(active);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Loan>>(
    stream: _loans,
    builder: (context, snapshot) {
      final active =
          (snapshot.data ?? const <Loan>[])
              .where((loan) => loan.isActive)
              .toList()
            ..sort((a, b) => a.unitId.compareTo(b.unitId));
      final query = _id.text.trim();
      final matches = active
          .where((loan) => unitIdStartsWith(loan.unitId, query))
          .take(8)
          .toList();
      return AlertDialog(
        scrollable: true,
        title: const Text('Return equipment'),
        content: SizedBox(
          width: 540,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Scan the label or type the unit ID. Only active checkouts are shown.',
              ),
              const SizedBox(height: 12),
              _ScanButton(
                label: 'Scan unit QR',
                onPressed: !snapshot.hasData || snapshot.hasError
                    ? null
                    : () => _scan(active),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _id,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _chooseExact(active),
                decoration: const InputDecoration(
                  labelText: 'Equipment unit ID',
                  hintText: 'e.g. EQ-0430 or 0430',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 12),
              if (snapshot.hasError)
                const _FlowError(
                  'Could not load active checkouts. Reopen Returns to retry.',
                )
              else if (!snapshot.hasData)
                const LinearProgressIndicator()
              else if (active.isEmpty)
                const Text('There are no active checkouts.')
              else if (query.isEmpty)
                const Text('Start typing to see matching units.')
              else if (matches.isEmpty)
                const Text('No active checkouts match that ID.')
              else
                _Choices(
                  count: matches.length,
                  row: (index) {
                    final loan = matches[index];
                    return ListTile(
                      title: Text('${loan.unitId} · ${loan.equipmentName}'),
                      subtitle: Text('Checked out to ${loan.studentName}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).pop(loan),
                    );
                  },
                ),
              if (_error != null) _FlowError(_error!),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed:
                !snapshot.hasData ||
                    snapshot.hasError ||
                    completeUnitId(query) == null
                ? null
                : () => _chooseExact(active),
            child: const Text('Review return'),
          ),
        ],
      );
    },
  );
}

class _ReturnConfirmation extends StatefulWidget {
  const _ReturnConfirmation({required this.loans, required this.loan});

  final StaffLendingService loans;
  final Loan loan;

  @override
  State<_ReturnConfirmation> createState() => _ReturnConfirmationState();
}

class _ReturnConfirmationState extends State<_ReturnConfirmation> {
  bool _saving = false;
  bool _damaged = false;
  String? _error;

  Future<void> _return() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.loans.returnUnit(
        widget.loan,
        unitStatusAfter: _damaged
            ? EquipmentStatus.maintenance
            : EquipmentStatus.available,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _errorMessage(
            error,
            'Could not record the return. Try again.',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      scrollable: true,
      title: Text('Return ${widget.loan.unitId}?'),
      content: SizedBox(
        width: 430,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.loan.equipmentName} from ${widget.loan.studentName}',
            ),
            CheckboxListTile(
              value: _damaged,
              contentPadding: EdgeInsets.zero,
              title: const Text('Mark for maintenance'),
              subtitle: const Text('Select this if the unit is damaged.'),
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _damaged = value ?? false),
            ),
            if (_error != null) _FlowError(_error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _return,
          child: Text(_saving ? 'Returning…' : 'Confirm return'),
        ),
      ],
    ),
  );
}

class _Choices extends StatelessWidget {
  const _Choices({required this.count, required this.row});

  final int count;
  final Widget Function(int index) row;

  @override
  Widget build(BuildContext context) => SizedBox(
    // AlertDialog measures its intrinsic size; a viewport needs a tight height
    // here even when there is only one match.
    height: (count * 82.0).clamp(0.0, 220.0),
    child: ListView.separated(
      primary: false,
      itemCount: count,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, index) => row(index),
    ),
  );
}

class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    icon: const Icon(Icons.qr_code_scanner),
    label: Text(label),
  );
}

class _FlowError extends StatelessWidget {
  const _FlowError(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(message, style: const TextStyle(color: AppColors.csunRed)),
  );
}
