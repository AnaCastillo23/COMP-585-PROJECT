import 'package:flutter/material.dart';

/// A consistent exit for staff dialogs, including long forms on small screens.
class StaffDialogTitle extends StatelessWidget {
  const StaffDialogTitle(this.label, {super.key, this.closeEnabled = true});

  final String label;
  final bool closeEnabled;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        IconButton(
          tooltip: 'Close dialog',
          onPressed: closeEnabled ? () => Navigator.of(context).pop() : null,
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }
}
