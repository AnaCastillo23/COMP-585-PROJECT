import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/reservation.dart';
import '../../services/ready_waitlist_pickups.dart';
import '../../services/reservation_service.dart';

class WaitlistReadyPanel extends StatefulWidget {
  const WaitlistReadyPanel({
    super.key,
    required this.watch,
    required this.offerNext,
    this.studentName,
  });

  final Stream<List<ReadyWaitlistPickup>> Function() watch;
  final Future<Reservation> Function(ReadyWaitlistPickup pickup) offerNext;
  final Future<String?> Function(String uid)? studentName;

  @override
  State<WaitlistReadyPanel> createState() => _WaitlistReadyPanelState();
}

class _WaitlistReadyPanelState extends State<WaitlistReadyPanel> {
  late final _ready = widget.watch();
  final _offering = <String>{};

  Future<void> _offer(ReadyWaitlistPickup pickup) async {
    final id = pickup.equipmentId;
    if (_offering.contains(id)) return;
    setState(() => _offering.add(id));
    try {
      final hold = await widget.offerNext(pickup);
      if (!mounted) return;
      _message(
        'Pickup offered for ${hold.equipmentName}. '
        'The student has 24 hours. See Reservations.',
      );
    } on ReservationServiceException catch (error) {
      if (mounted) _message(error.message);
    } catch (_) {
      if (mounted) _message('Could not offer this pickup. Please try again.');
    } finally {
      if (mounted) setState(() => _offering.remove(id));
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<List<ReadyWaitlistPickup>>(
        stream: _ready,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text('Waitlist pickup status could not be loaded.'),
            );
          }
          final pickups = snapshot.data ?? const <ReadyWaitlistPickup>[];
          if (pickups.isEmpty) return const SizedBox.shrink();

          return Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 20),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppPalette.of(context).attention(Color(0xFFFFF1F2)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.csunRed.withValues(alpha: 0.22),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.event_available_outlined,
                      color: AppPalette.of(context).accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Waitlist ready',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Offer a 24-hour pickup to the first student in line.',
                  style: TextStyle(color: AppPalette.of(context).muted),
                ),
                for (final pickup in pickups) ...[
                  const SizedBox(height: 10),
                  Divider(height: 1, color: AppPalette.of(context).border),
                  const SizedBox(height: 8),
                  _pickupRow(pickup),
                ],
              ],
            ),
          );
        },
      );

  Widget _pickupRow(ReadyWaitlistPickup pickup) {
    final offering = _offering.contains(pickup.equipmentId);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          pickup.equipmentName,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(
          '${pickup.availableUnits} available · ${pickup.waitingStudents} waiting',
          style: TextStyle(color: AppPalette.of(context).muted),
        ),
        if (pickup.nextStudentUid case final uid?)
          if (widget.studentName case final load?)
            _NextStudentLabel(key: ValueKey(uid), uid: uid, load: load),
      ],
    );
    final offer = FilledButton(
      onPressed: offering ? null : () => _offer(pickup),
      child: Text(offering ? 'Offering…' : 'Offer next pickup'),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 450) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [details, const SizedBox(height: 8), offer],
          );
        }
        return Row(
          children: [
            Expanded(child: details),
            const SizedBox(width: 16),
            offer,
          ],
        );
      },
    );
  }
}

class _NextStudentLabel extends StatefulWidget {
  const _NextStudentLabel({super.key, required this.uid, required this.load});

  final String uid;
  final Future<String?> Function(String uid) load;

  @override
  State<_NextStudentLabel> createState() => _NextStudentLabelState();
}

class _NextStudentLabelState extends State<_NextStudentLabel> {
  late final _name = widget.load(widget.uid);

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _name,
    builder: (context, snapshot) {
      final name = snapshot.data;
      return name == null || name.trim().isEmpty
          ? const SizedBox.shrink()
          : Text('Next in line: $name');
    },
  );
}
