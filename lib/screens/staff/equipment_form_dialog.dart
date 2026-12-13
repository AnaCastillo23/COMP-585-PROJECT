import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/image_compress.dart';
import '../../models/equipment.dart';
import '../../services/equipment_service.dart';
import '../../widgets/staff_dialog_title.dart';

Future<void> showEquipmentFormDialog(
  BuildContext context,
  EquipmentService service, {
  Equipment? existing,
}) {
  return showDialog(
    context: context,
    builder: (_) => _EquipmentFormDialog(service: service, existing: existing),
  );
}

class _EquipmentFormDialog extends StatefulWidget {
  const _EquipmentFormDialog({required this.service, this.existing});

  final EquipmentService service;
  final Equipment? existing;

  @override
  State<_EquipmentFormDialog> createState() => _EquipmentFormDialogState();
}

class _EquipmentFormDialogState extends State<_EquipmentFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();

  late final _name = TextEditingController(text: widget.existing?.name);
  late final _description = TextEditingController(
    text: widget.existing?.description,
  );
  late final _units = TextEditingController(
    text: (widget.existing?.totalUnits ?? 1).toString(),
  );

  late String _category =
      Equipment.categories.contains(widget.existing?.category)
      ? widget.existing!.category
      : Equipment.categories.first;

  // Applies to units created by this save.
  final EquipmentStatus _status = EquipmentStatus.available;

  late final List<Uint8List> _images =
      widget.existing?.imageBytesList.isNotEmpty == true
      ? List<Uint8List>.from(widget.existing!.imageBytesList)
      : widget.existing?.imageBytes != null
      ? [widget.existing!.imageBytes!]
      : <Uint8List>[];
  bool _processingImage = false;
  bool _saving = false;

  bool get _isNew => widget.existing == null;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _units.dispose();
    super.dispose();
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _pickImages() async {
    if (_images.length >= 5) {
      _showMessage('A maximum of 5 images is allowed.');
      return;
    }

    final files = await _picker.pickMultiImage();
    if (!mounted || files.isEmpty) return;

    setState(() => _processingImage = true);
    // Let the spinner paint before the (synchronous) compression runs.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final remaining = 5 - _images.length;
    var invalidCount = 0;
    for (final file in files.take(remaining)) {
      final original = await file.readAsBytes();
      final compressed = compressImage(original);
      if (compressed == null) {
        invalidCount++;
      } else {
        _images.add(compressed);
      }
    }

    if (!mounted) return;
    setState(() => _processingImage = false);

    if (_images.length == 5 && files.length > remaining) {
      _showMessage('Only the first 5 images were added.');
    } else if (invalidCount > 0) {
      _showMessage('One or more images could not be used.');
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final count = int.parse(_units.text.trim());
    final old = widget.existing;

    if (old != null && count < old.totalUnits) {
      final removing = old.totalUnits - count;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const StaffDialogTitle('Remove units?'),
          content: Text(
            'This deletes $removing unit${removing == 1 ? '' : 's'}, starting '
            'with units that are not available. Their IDs cannot be recovered.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final item = Equipment(
      id: old?.id ?? '', // new items get their ID from the service
      name: _name.text.trim(),
      category: _category,
      description: _description.text.trim(),
      availableUnits: old?.availableUnits ?? 0,
      totalUnits: old?.totalUnits ?? 0,
      imageBytes: _images.isNotEmpty ? _images.first : null,
      imageBytesList: _images,
      units: old?.units ?? const [],
    );

    setState(() => _saving = true);
    try {
      await widget.service.saveEquipment(
        item,
        unitCount: count,
        newUnitStatus: _status,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      const editNoticeDuration = Duration(seconds: 5);
      var noticeDismissedByUndo = false;
      final noticeController = messenger.showSnackBar(
        SnackBar(
          duration: editNoticeDuration,
          content: Text(
            _isNew
                ? 'Added ${item.name} with $count '
                      'unit${count == 1 ? '' : 's'}'
                : 'Saved ${item.name}',
          ),
          action: old == null
              ? null
              : SnackBarAction(
                  label: 'Undo',
                  onPressed: () async {
                    noticeDismissedByUndo = true;
                    messenger.hideCurrentSnackBar();
                    try {
                      await widget.service.restoreEquipment(old);
                      messenger.clearSnackBars();
                      messenger.showSnackBar(
                        const SnackBar(
                          duration: Duration(seconds: 5),
                          content: Text('Edit undone'),
                        ),
                      );
                    } catch (e) {
                      messenger.clearSnackBars();
                      messenger.showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 5),
                          content: Text('Could not undo: $e'),
                        ),
                      );
                    }
                  },
                ),
        ),
      );
      Future<void>.delayed(editNoticeDuration, () {
        if (!noticeDismissedByUndo) {
          noticeController.close();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('Could not save: $e');
    }
  }

  Widget _preview() {
    if (_processingImage) {
      return const SizedBox(
        height: 150,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_images.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 150,
          width: double.infinity,
          child: ColoredBox(
            color: AppPalette.of(context).neutral(Color(0xFFF1F3F6)),
            child: Center(
              child: Icon(
                Icons.image_outlined,
                size: 40,
                color: AppPalette.of(context).muted,
              ),
            ),
          ),
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var index = 0; index < _images.length; index++)
          Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 128,
                  height: 128,
                  child: Image.memory(_images[index], fit: BoxFit.cover),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: InkWell(
                  key: Key('remove-equipment-image-$index'),
                  onTap: () => setState(() => _images.removeAt(index)),
                  borderRadius: BorderRadius.circular(16),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color(0xCCFFFFFF),
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close, size: 18),
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = _images.isNotEmpty;

    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        backgroundColor: AppPalette.of(context).surface,
        title: StaffDialogTitle(
          _isNew ? 'Add equipment' : 'Edit equipment',
          closeEnabled: !_saving,
        ),
        content: SizedBox(
          width: 420,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _preview(),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed:
                        (_saving || _processingImage || _images.length >= 5)
                        ? null
                        : _pickImages,
                    icon: const Icon(Icons.upload_outlined),
                    label: Text(
                      hasImage
                          ? 'Add images (${_images.length}/5)'
                          : 'Upload images',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Name'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: [
                      for (final c in Equipment.categories)
                        DropdownMenuItem(value: c, child: Text(c)),
                    ],
                    onChanged: (v) => setState(() => _category = v!),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _description,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      helperText: 'Use one “Label: value” line per specification if needed.',
                      helperMaxLines: 2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _units,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _isNew ? 'Number of units' : 'Total units',
                      helperText: _isNew
                          ? 'Each unit gets its own ID (EQ-0000)'
                          : 'Raising adds units with new IDs. Lowering removes '
                                'units that are not available first.',
                      helperMaxLines: 3,
                    ),
                    validator: (v) {
                      final n = int.tryParse(v?.trim() ?? '');
                      if (n == null || n < 1 || n > Equipment.maxUnits) {
                        return 'Enter a number from 1 to ${Equipment.maxUnits}';
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: (_saving || _processingImage) ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save'),
          ),
        ],
      ),
    );
  }
}
