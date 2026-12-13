import 'package:flutter/material.dart';

import '../../core/utils/lending_codes.dart';
import '../../models/equipment.dart';
import '../../services/equipment_service.dart';
import '../../widgets/lending_qr.dart';
import '../../widgets/staff_dialog_title.dart';

typedef MaintenanceIssueReporter = Future<void> Function({
  required String unitId,
  required String equipmentName,
  required String details,
});

/// No reporter means this dialog is for releasing a unit from maintenance.
Future<bool?> showStaffMaintenanceDialog({
  required BuildContext context,
  required EquipmentService equipmentService,
  MaintenanceIssueReporter? reportIssue,
  LendingScanner scan = scanLendingCode,
}) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _MaintenanceDialog(
    equipmentService: equipmentService,
    reportIssue: reportIssue,
    scan: scan,
  ),
);

class _MaintenanceDialog extends StatefulWidget {
  const _MaintenanceDialog({
    required this.equipmentService,
    required this.reportIssue,
    required this.scan,
  });

  final EquipmentService equipmentService;
  final MaintenanceIssueReporter? reportIssue;
  final LendingScanner scan;

  @override
  State<_MaintenanceDialog> createState() => _MaintenanceDialogState();
}

typedef _UnitChoice = ({Equipment item, EquipmentUnit unit});

class _MaintenanceDialogState extends State<_MaintenanceDialog> {
  late final _inventory = widget.equipmentService.watchEquipment(
    includeImages: false,
  );
  final _form = GlobalKey<FormState>();
  final _search = TextEditingController();
  final _details = TextEditingController();
  String? _selectedId;
  String? _error;
  bool _saving = false;
  bool get _reporting => widget.reportIssue != null;

  @override
  void dispose() {
    _search.dispose();
    _details.dispose();
    super.dispose();
  }

  void _pick(String? id, List<_UnitChoice> eligible) {
    FocusScope.of(context).unfocus();
    setState(() {
      if (id != null) _search.text = id;
      final valid =
          id != null && eligible.any((choice) => choice.unit.id == id);
      _selectedId = valid ? id : null;
      _error = valid ? null : 'Choose a matching unit for this action.';
    });
  }

  Future<void> _scan(List<_UnitChoice> eligible) async {
    FocusScope.of(context).unfocus();
    final id = await widget.scan(context, LendingCodeKind.unit);
    if (mounted && id != null) _pick(id, eligible);
  }

  Future<void> _submit(_UnitChoice choice) async {
    if (_saving || _form.currentState?.validate() != true) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.reportIssue case final report?) {
        await report(
          unitId: choice.unit.id,
          equipmentName: choice.item.name,
          details: _details.text,
        );
      } else {
        await widget.equipmentService.setUnitStatus(
          choice.unit.id,
          EquipmentStatus.available,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not update ${choice.unit.id}. Try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Equipment>>(
    stream: _inventory,
    builder: (context, snapshot) {
      final eligible = [
        for (final item in snapshot.data ?? const <Equipment>[])
          for (final unit in item.units)
            if ((unit.status != EquipmentStatus.maintenance) == _reporting)
              (item: item, unit: unit),
      ]..sort((a, b) => a.unit.id.compareTo(b.unit.id));
      final selected = eligible
          .where((choice) => choice.unit.id == _selectedId)
          .firstOrNull;
      final query = _search.text.trim();
      final matches = eligible
          .where((choice) => unitIdStartsWith(choice.unit.id, query))
          .take(6);
      return PopScope(
        canPop: !_saving,
        child: AlertDialog(
          scrollable: true,
          title: StaffDialogTitle(
            _reporting
                ? 'Report an equipment issue'
                : 'Take equipment off maintenance',
            closeEnabled: !_saving,
          ),
          content: SizedBox(
            width: 480,
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (snapshot.hasError)
                    const Text('Could not load equipment. Reopen to try again.')
                  else if (!snapshot.hasData)
                    const LinearProgressIndicator()
                  else ...[
                    OutlinedButton.icon(
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Scan unit QR or barcode'),
                      onPressed: _saving ? null : () => _scan(eligible),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _search,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.characters,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (input) =>
                          _pick(completeUnitId(input), eligible),
                      onChanged: (_) => setState(() {
                        _selectedId = null;
                        _error = null;
                      }),
                      decoration: const InputDecoration(
                        labelText: 'Equipment unit ID',
                        hintText: 'e.g. EQ-0001',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (selected != null)
                      Text(
                        'Selected: ${selected.unit.id} · ${selected.item.name}',
                      )
                    else if (_selectedId != null)
                      const Text(
                        'That unit is no longer eligible for this action.',
                      )
                    else if (eligible.isEmpty)
                      Text(
                        _reporting
                            ? 'There are no reportable equipment units.'
                            : 'There are no units currently in maintenance.',
                      )
                    else if (query.isNotEmpty)
                      if (matches.isEmpty)
                        const Text('No eligible units match that ID.')
                      else
                        for (final choice in matches)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(choice.unit.id),
                            subtitle: Text(choice.item.name),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: _saving
                                ? null
                                : () => _pick(choice.unit.id, eligible),
                          ),
                    if (_reporting) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _details,
                        enabled: !_saving,
                        minLines: 3,
                        maxLines: 5,
                        maxLength: 500,
                        decoration: const InputDecoration(
                          labelText: 'Describe the issue',
                          alignLabelWithHint: true,
                        ),
                        validator: (value) => value?.trim().isNotEmpty == true
                            ? null
                            : 'Enter a description of the issue.',
                      ),
                    ],
                    if (_error case final message?) Text(message),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: _saving || selected == null || snapshot.hasError
                  ? null
                  : () => _submit(selected),
              child: Text(
                _saving
                    ? 'Saving…'
                    : _reporting
                    ? 'Submit report'
                    : 'Mark available',
              ),
            ),
          ],
        ),
      );
    },
  );
}
