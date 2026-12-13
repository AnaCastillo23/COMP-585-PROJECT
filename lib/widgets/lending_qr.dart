import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/utils/lending_codes.dart';

typedef LendingScanner = Future<String?> Function(
  BuildContext context,
  LendingCodeKind kind,
);

Future<void> showLendingQr(
  BuildContext context, {
  required LendingCodeKind kind,
  required String id,
}) {
  final isStudent = kind == LendingCodeKind.student;
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(isStudent ? 'Student QR code' : 'Unit label: $id'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 200,
            child: QrImageView(
              data: kind.encode(id),
              backgroundColor: Colors.white,
              semanticsLabel: '${kind.label} QR code',
            ),
          ),
          Text(
            isStudent
                ? 'Show this at the equipment desk and have your CSUN ID ready. '
                      'The code helps staff find your account.'
                : 'Attach a copy of this label to this specific unit. Staff '
                      'can scan it or enter $id.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

Future<String?> scanLendingCode(
  BuildContext context,
  LendingCodeKind kind,
) async {
  final supported =
      kIsWeb ||
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      }.contains(defaultTargetPlatform);

  if (!supported) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Camera unavailable'),
        content: const Text('Enter the ID manually on this device.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return null;
  }

  final route = MaterialPageRoute<String>(
    fullscreenDialog: true,
    builder: (_) => _ScanPage(kind: kind),
  );
  final result = await Navigator.of(
    context,
    rootNavigator: true,
  ).push<String>(route);
  await route.completed;
  return result;
}

class _ScanPage extends StatefulWidget {
  const _ScanPage({required this.kind});

  final LendingCodeKind kind;

  @override
  State<_ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<_ScanPage> {
  late final _controller = MobileScannerController(
    formats: [
      BarcodeFormat.qrCode,
      if (widget.kind == LendingCodeKind.unit) ...[
        BarcodeFormat.code128,
        BarcodeFormat.code39,
      ],
    ],
  );
  bool _finishing = false;
  bool _wrongCode = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish([String? id]) async {
    if (_finishing || !mounted) return;
    setState(() => _finishing = true);

    try {
      await _controller.stop().timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('Camera did not stop cleanly: $error');
    }

    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(id);
    }
  }

  Future<void> _detect(BarcodeCapture capture) async {
    if (!mounted || _finishing || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      final id = raw == null
          ? null
          : widget.kind.decode(raw) ??
                (widget.kind == LendingCodeKind.unit &&
                        barcode.format != BarcodeFormat.qrCode
                    ? completeUnitId(raw)
                    : null);
      if (id != null) {
        await _finish(id);
        return;
      }
    }

    if (!_wrongCode) setState(() => _wrongCode = true);
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.kind == LendingCodeKind.unit
        ? 'equipment QR code or barcode'
        : 'student QR code';
    return Scaffold(
      appBar: AppBar(
        title: Text('Scan $label'),
        leading: IconButton(
          tooltip: 'Return to manual entry',
          onPressed: _finishing ? null : () => _finish(),
          icon: const Icon(Icons.close),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Expanded(
                    child: MobileScanner(
                      controller: _controller,
                      onDetect: _detect,
                      errorBuilder: (_, _) => const Center(
                        child: Text(
                          'Camera unavailable. Close to enter the ID manually.',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _finishing
                        ? 'Closing camera…'
                        : _wrongCode
                        ? 'This is not a recognized $label.'
                        : 'Point the camera at the $label.',
                    textAlign: TextAlign.center,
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
