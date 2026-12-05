import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/loan.dart';
import '../../models/reservation.dart';
import '../../models/waitlist_entry.dart';
import '../../services/reservation_service.dart';

class MyRentalsScreen extends StatefulWidget {
  const MyRentalsScreen({
    super.key,
    this.reservationService,
    this.loanStream,
    this.studentUid = 'prototype-student',
  });

  final ReservationService? reservationService;
  final Stream<List<Loan>>? loanStream;

  // Firebase Auth UID used to scope this student's loans.
  final String studentUid;

  @override
  State<MyRentalsScreen> createState() => _MyRentalsScreenState();
}

class _MyRentalsScreenState extends State<MyRentalsScreen> {
  late final ReservationService _reservationService;
  late final Stream<List<Loan>> _loanStream =
      widget.loanStream ?? const Stream<List<Loan>>.empty();

  List<Reservation> _reservations = [];
  List<WaitlistEntry> _waitlistEntries = [];
  bool _loadingReservations = true;
  bool _reservationLoadFailed = false;

  @override
  void initState() {
    super.initState();

    _reservationService =
        widget.reservationService ?? InMemoryReservationService.shared;

    _reservationService.addListener(_handleReservationsChanged);
    unawaited(_loadReservations());
  }

  @override
  void dispose() {
    _reservationService.removeListener(_handleReservationsChanged);
    super.dispose();
  }

  void _handleReservationsChanged() {
    unawaited(_loadReservations());
  }

  Future<void> _loadReservations() async {
    try {
      final reservationsFuture = _reservationService.getReservationsForStudent(
        widget.studentUid,
      );
      final waitlistEntriesFuture = _reservationService
          .getWaitlistEntriesForStudent(widget.studentUid);
      final reservations = await reservationsFuture;
      final waitlistEntries = await waitlistEntriesFuture;

      if (!mounted) {
        return;
      }

      setState(() {
        _reservations = reservations;
        _waitlistEntries = waitlistEntries;
        _loadingReservations = false;
        _reservationLoadFailed = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _loadingReservations = false;
        _reservationLoadFailed = true;
      });
    }
  }

  void _showReservationDetails(Reservation reservation) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            backgroundColor: const Color(0xFFFCFCFD),
            elevation: 2,
            shadowColor: Colors.black.withValues(alpha: 0.1),
            title: Text(reservation.equipmentName),
            content: Text(
              'Reservation: ${reservation.id}\n\n'
              'Pickup deadline: '
              '${_formatDateTime(reservation.pickupDeadline)}\n\n'
              'Bring your student ID when picking up the equipment. '
              'The two-week rental period begins after staff checks the item out.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showWaitlistDetails(WaitlistEntry entry) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            backgroundColor: const Color(0xFFFCFCFD),
            elevation: 2,
            shadowColor: Colors.black.withValues(alpha: 0.1),
            title: Text(entry.equipmentName),
            content: Text(
              'Waitlist request: ${entry.id}\n\n'
              'Current position: #${entry.position}\n\n'
              'You will be notified when equipment becomes available. '
              'Your one-day pickup window begins only after an item is '
              'assigned to you.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pendingReservations =
        _reservations
            .where(
              (reservation) =>
                  reservation.status == ReservationStatus.pendingPickup,
            )
            .toList()
          ..sort(
            (first, second) =>
                first.pickupDeadline.compareTo(second.pickupDeadline),
          );

    final sortedWaitlistEntries = List<WaitlistEntry>.of(_waitlistEntries)
      ..sort((first, second) {
        final positionComparison = first.position.compareTo(second.position);

        if (positionComparison != 0) {
          return positionComparison;
        }

        return first.joinedAt.compareTo(second.joinedAt);
      });

    return StreamBuilder<List<Loan>>(
      stream: _loanStream,
      builder: (context, loanSnapshot) {
        final loansLoaded =
            loanSnapshot.hasData ||
            (!loanSnapshot.hasError &&
                loanSnapshot.connectionState == ConnectionState.done);
        final loans = loanSnapshot.data ?? const <Loan>[];
        final activeLoans = loans.where((loan) => loan.isActive).toList()
          ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
        final returnedLoans = loans.where((loan) => !loan.isActive).toList()
          ..sort((a, b) => b.returnedAt!.compareTo(a.returnedAt!));

        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'My Rentals',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 6),
              const Text(
                'Checked-out items have a fixed 14-day rental period. '
                'Reservations expire if not picked up within one day. '
                'Waitlisted items show your current queue position.',
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 24),
              Text(
                'Checked Out',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (loanSnapshot.hasError)
                const _MessageCard(
                  icon: Icons.error_outline,
                  message: 'Your loans could not be loaded.',
                  color: AppColors.csunRed,
                )
              else if (!loansLoaded)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (activeLoans.isEmpty)
                const _MessageCard(
                  icon: Icons.inventory_2_outlined,
                  message:
                      'You do not currently have any checked-out equipment.',
                  color: AppColors.muted,
                )
              else
                for (final loan in activeLoans) ...[
                  _LoanCard(loan: loan),
                  const SizedBox(height: 14),
                ],
              const SizedBox(height: 28),
              Text(
                'Pending Pickup',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (_loadingReservations)
                const Center(child: CircularProgressIndicator())
              else if (_reservationLoadFailed)
                const _MessageCard(
                  icon: Icons.error_outline,
                  message: 'Equipment requests could not be loaded.',
                  color: AppColors.csunRed,
                )
              else if (pendingReservations.isEmpty)
                const _MessageCard(
                  icon: Icons.event_available_outlined,
                  message: 'You do not have any equipment waiting for pickup.',
                  color: AppColors.muted,
                )
              else
                for (final reservation in pendingReservations) ...[
                  _ReservationCard(
                    reservation: reservation,
                    onDetails: () => _showReservationDetails(reservation),
                  ),
                  const SizedBox(height: 14),
                ],
              const SizedBox(height: 28),
              Text('Waitlist', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (_loadingReservations)
                const Center(child: CircularProgressIndicator())
              else if (_reservationLoadFailed)
                const _MessageCard(
                  icon: Icons.error_outline,
                  message: 'Waitlist requests could not be loaded.',
                  color: AppColors.csunRed,
                )
              else if (sortedWaitlistEntries.isEmpty)
                const _MessageCard(
                  icon: Icons.format_list_numbered,
                  message: 'You are not currently on any equipment waitlists.',
                  color: AppColors.muted,
                )
              else
                for (final entry in sortedWaitlistEntries) ...[
                  _WaitlistCard(
                    entry: entry,
                    onDetails: () => _showWaitlistDetails(entry),
                  ),
                  const SizedBox(height: 14),
                ],
              if (loansLoaded && !loanSnapshot.hasError) ...[
                const SizedBox(height: 28),
                Text(
                  'Loan History',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                if (returnedLoans.isEmpty)
                  const _MessageCard(
                    icon: Icons.history,
                    message: 'You do not have any returned loans yet.',
                    color: AppColors.muted,
                  )
                else
                  for (final loan in returnedLoans) ...[
                    _LoanCard(loan: loan),
                    const SizedBox(height: 14),
                  ],
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ReservationCard extends StatelessWidget {
  const _ReservationCard({required this.reservation, required this.onDetails});

  final Reservation reservation;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final currentTime = DateTime.now();
    final expired = reservation.isExpiredAt(currentTime);
    final remaining = reservation.pickupTimeRemainingAt(currentTime);
    final accent = expired ? AppColors.csunRed : AppColors.warning;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 600;

          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                reservation.equipmentName,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 5),
              Text(
                reservation.id,
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  expired
                      ? 'Pickup window expired'
                      : _formatRemainingTime(remaining),
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          );

          final action = OutlinedButton.icon(
            onPressed: onDetails,
            icon: const Icon(Icons.qr_code_2),
            label: const Text('Pickup details'),
          );

          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [details, const SizedBox(height: 16), action],
            );
          }

          return Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.event_available_outlined, color: accent),
              ),
              const SizedBox(width: 18),
              Expanded(child: details),
              action,
            ],
          );
        },
      ),
    );
  }
}

class _WaitlistCard extends StatelessWidget {
  const _WaitlistCard({required this.entry, required this.onDetails});

  final WaitlistEntry entry;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF1565C0);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 600;

          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.equipmentName,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 5),
              Text(
                entry.id,
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Waitlist position #${entry.position}',
                  style: const TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          );

          final action = OutlinedButton.icon(
            onPressed: onDetails,
            icon: const Icon(Icons.format_list_numbered),
            label: const Text('Waitlist details'),
          );

          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [details, const SizedBox(height: 16), action],
            );
          }

          return Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.format_list_numbered, color: accent),
              ),
              const SizedBox(width: 18),
              Expanded(child: details),
              action,
            ],
          );
        },
      ),
    );
  }
}

class _LoanCard extends StatelessWidget {
  const _LoanCard({required this.loan});

  final Loan loan;

  @override
  Widget build(BuildContext context) {
    final isActive = loan.isActive;
    final remainingDays = (loan.dueAt.difference(DateTime.now()).inHours / 24)
        .ceil();
    final accent = isActive
        ? loan.isOverdue || remainingDays <= 5
              ? AppColors.csunRed
              : AppColors.success
        : AppColors.muted;
    final status = isActive
        ? loan.isOverdue
              ? 'Return overdue'
              : '$remainingDays days remaining'
        : 'Returned ${_formatDate(loan.returnedAt!)}';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 600;

          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                loan.equipmentName,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 5),
              Text(
                '${loan.unitId}  •  Checked out ${_formatDate(loan.checkedOutAt)}',
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          );

          if (compact) {
            return details;
          }

          return Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isActive ? Icons.inventory_2_outlined : Icons.history,
                  color: accent,
                ),
              ),
              const SizedBox(width: 18),
              Expanded(child: details),
            ],
          );
        },
      ),
    );
  }
}

String _formatDate(DateTime date) => '${date.month}/${date.day}/${date.year}';

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.message,
    required this.color,
  });

  final IconData icon;
  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatRemainingTime(Duration remaining) {
  final hours = remaining.inHours;
  final minutes = remaining.inMinutes.remainder(60);

  if (hours > 0) {
    return '$hours hr $minutes min remaining to pick up';
  }

  if (remaining.inMinutes > 0) {
    return '${remaining.inMinutes} min remaining to pick up';
  }

  return 'Less than 1 minute remaining to pick up';
}

String _formatDateTime(DateTime value) {
  final localValue = value.toLocal();
  final hour = localValue.hour % 12 == 0 ? 12 : localValue.hour % 12;
  final minute = localValue.minute.toString().padLeft(2, '0');
  final period = localValue.hour >= 12 ? 'PM' : 'AM';

  return '${localValue.month}/${localValue.day}/${localValue.year} '
      'at $hour:$minute $period';
}
