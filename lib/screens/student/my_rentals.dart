import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/loan.dart';
import '../../models/rental_focus.dart';
import '../../models/reservation.dart';
import '../../models/waitlist_entry.dart';
import '../../services/reservation_service.dart';
import '../../services/loan_service.dart';

class MyRentalsScreen extends StatefulWidget {
  const MyRentalsScreen({
    super.key,
    this.reservationService,
    this.loanStream,
    this.focus,
    this.focusRequest,
    this.studentUid = 'prototype-student',
  });

  final ReservationService? reservationService;
  final Stream<List<Loan>>? loanStream;
  final RentalFocus? focus;
  // A new request can bring the same card back into view after user scrolling.
  final Object? focusRequest;

  // Firebase Auth UID used to scope this student's loans.
  final String studentUid;

  @override
  State<MyRentalsScreen> createState() => _MyRentalsScreenState();
}

class _MyRentalsScreenState extends State<MyRentalsScreen> {
  late final ReservationService _reservationService;
  late final Stream<List<Loan>> _loanStream =
      widget.loanStream ?? LoanService().watchStudentLoans(widget.studentUid);

  List<Reservation> _reservations = [];
  List<WaitlistEntry> _waitlistEntries = [];
  StreamSubscription<List<Reservation>>? _reservationSub;
  StreamSubscription<void>? _waitlistSub;
  int _waitlistRevision = 0;
  Timer? _clock;
  bool _loadingReservations = true;
  bool _reservationLoadFailed = false;
  bool _loadingWaitlist = true;
  bool _waitlistLoadFailed = false;
  final _focusedCard = GlobalKey(debugLabel: 'focused-rental-card');
  RentalFocus? _revealedFocus;

  @override
  void initState() {
    super.initState();

    _reservationService =
        widget.reservationService ?? InMemoryReservationService.shared;

    _reservationSub = _reservationService
        .watchReservationsForStudent(widget.studentUid)
        .listen(
          (reservations) {
            if (!mounted) return;
            setState(() {
              _reservations = reservations;
              _loadingReservations = false;
              _reservationLoadFailed = false;
            });
            if (_waitlistEntries.isNotEmpty) _handleRequestsChanged();
          },
          onError: (Object _) {
            if (!mounted) return;
            setState(() {
              _loadingReservations = false;
              _reservationLoadFailed = true;
            });
          },
        );
    _reservationService.addListener(_handleRequestsChanged);
    _waitlistSub = _reservationService
        .watchWaitlistChanges(widget.studentUid)
        .listen((_) => _handleRequestsChanged(), onError: (Object _) {});
    _handleRequestsChanged();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (_waitlistEntries.isNotEmpty) _handleRequestsChanged();
    });
  }

  @override
  void didUpdateWidget(covariant MyRentalsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focus != widget.focus ||
        oldWidget.focusRequest != widget.focusRequest) {
      _revealedFocus = null;
    }
  }

  @override
  void dispose() {
    unawaited(_reservationSub?.cancel());
    unawaited(_waitlistSub?.cancel());
    _clock?.cancel();
    _reservationService.removeListener(_handleRequestsChanged);
    super.dispose();
  }

  void _handleRequestsChanged() {
    unawaited(_loadWaitlist());
  }

  Future<void> _loadWaitlist() async {
    final revision = ++_waitlistRevision;
    try {
      final waitlistEntries = await _reservationService
          .getWaitlistEntriesForStudent(widget.studentUid);

      if (!mounted || revision != _waitlistRevision) {
        return;
      }

      setState(() {
        _waitlistEntries = waitlistEntries;
        _loadingWaitlist = false;
        _waitlistLoadFailed = false;
      });
    } catch (_) {
      if (!mounted || revision != _waitlistRevision) {
        return;
      }

      setState(() {
        _loadingWaitlist = false;
        _waitlistLoadFailed = true;
      });
    }
  }

  Future<void> _showReservationDetails(Reservation reservation) async {
    final release = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppPalette.of(context).panel,
          elevation: 2,
          shadowColor: Colors.black.withValues(alpha: 0.1),
          title: Text(reservation.equipmentName),
          content: Text(
            'Reserved unit: ${reservation.id}\n\n'
            'Pickup deadline: '
            '${_formatDateTime(reservation.pickupDeadline)}\n\n'
            'Bring your student ID when picking up the equipment. '
            'The two-week rental period begins after staff checks the item out.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Cancel reservation'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done'),
            ),
          ],
        );
      },
    );
    if (release != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _reservationService.cancelReservation(reservation);
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Reservation cancelled.')),
        );
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not cancel this reservation.')),
        );
      }
    }
  }

  Future<void> _showWaitlistDetails(WaitlistEntry entry) async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppPalette.of(context).panel,
          elevation: 2,
          shadowColor: Colors.black.withValues(alpha: 0.1),
          title: Text(entry.equipmentName),
          content: Text(
            '${entry.position > 0 ? 'Current position: #${entry.position}' : 'Position not available yet.'}\n\n'
            'Check Pending Pickup here when staff offers you a unit. '
            'Your 24-hour pickup window starts when a unit is offered.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Leave waitlist'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Done'),
            ),
          ],
        );
      },
    );
    if (leave != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _reservationService.leaveWaitlist(entry);
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Removed from waitlist.')),
        );
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not leave the waitlist.')),
        );
      }
    }
  }

  Widget _reveal(RentalFocus entry, Widget card) {
    if (widget.focus != entry) return card;

    // A direct link may render before its stream emits. Scroll once when the
    // matching card actually mounts, not on every countdown or data refresh.
    if (_revealedFocus != entry) {
      _revealedFocus = entry;
      final request = widget.focusRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            widget.focus != entry ||
            widget.focusRequest != request) {
          return;
        }
        final target = _focusedCard.currentContext;
        if (target == null) return;
        unawaited(
          Scrollable.ensureVisible(
            target,
            alignment: 0.08,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
          ),
        );
      });
    }

    return Semantics(
      key: _focusedCard,
      container: true,
      selected: true,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border.all(color: AppPalette.of(context).accent, width: 2),
          borderRadius: BorderRadius.circular(12),
        ),
        child: card,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final pendingReservations =
        _reservations
            .where(
              (reservation) =>
                  reservation.status == ReservationStatus.pendingPickup &&
                  !reservation.isExpiredAt(now),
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
        final focus = widget.focus;
        final missingFocus =
            focus != null &&
            (switch (focus.kind) {
              RentalEntryKind.loan =>
                loansLoaded &&
                    !loanSnapshot.hasError &&
                    !loans.any((loan) => loan.id == focus.id),
              RentalEntryKind.pickup =>
                !_loadingReservations &&
                    !_reservationLoadFailed &&
                    !pendingReservations.any((hold) => hold.id == focus.id),
              RentalEntryKind.waitlist =>
                !_loadingWaitlist &&
                    !_waitlistLoadFailed &&
                    !sortedWaitlistEntries.any((entry) => entry.id == focus.id),
            });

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
              Text(
                'Checked-out items have a fixed 14-day rental period. '
                'Reservations expire if not picked up within one day. '
                'Waitlisted items show your current queue position.',
                style: TextStyle(color: AppPalette.of(context).muted),
              ),
              if (missingFocus) ...[
                const SizedBox(height: 14),
                _MessageCard(
                  icon: Icons.info_outline,
                  message:
                      'That entry is no longer listed in this section. '
                      'Check your current activity below.',
                  color: AppPalette.of(context).muted,
                ),
              ],
              const SizedBox(height: 24),
              Text(
                'Checked Out',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (loanSnapshot.hasError)
                _MessageCard(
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
                _MessageCard(
                  icon: Icons.inventory_2_outlined,
                  message:
                      'You do not currently have any checked-out equipment.',
                  color: AppPalette.of(context).muted,
                )
              else
                for (final loan in activeLoans) ...[
                  _reveal((
                    kind: RentalEntryKind.loan,
                    id: loan.id,
                  ), _LoanCard(loan: loan)),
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
                _MessageCard(
                  icon: Icons.event_available_outlined,
                  message: 'You do not have any equipment waiting for pickup.',
                  color: AppPalette.of(context).muted,
                )
              else
                for (final reservation in pendingReservations) ...[
                  _reveal(
                    (kind: RentalEntryKind.pickup, id: reservation.id),
                    _ReservationCard(
                      reservation: reservation,
                      onDetails: () => _showReservationDetails(reservation),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
              const SizedBox(height: 28),
              Text('Waitlist', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (_loadingWaitlist)
                const Center(child: CircularProgressIndicator())
              else if (_waitlistLoadFailed)
                const _MessageCard(
                  icon: Icons.error_outline,
                  message: 'Waitlist requests could not be loaded.',
                  color: AppColors.csunRed,
                )
              else if (sortedWaitlistEntries.isEmpty)
                _MessageCard(
                  icon: Icons.format_list_numbered,
                  message: 'You are not currently on any equipment waitlists.',
                  color: AppPalette.of(context).muted,
                )
              else
                for (final entry in sortedWaitlistEntries) ...[
                  _reveal(
                    (kind: RentalEntryKind.waitlist, id: entry.id),
                    _WaitlistCard(
                      entry: entry,
                      onDetails: () => _showWaitlistDetails(entry),
                    ),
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
                  _MessageCard(
                    icon: Icons.history,
                    message: 'You do not have any returned loans yet.',
                    color: AppPalette.of(context).muted,
                  )
                else
                  for (final loan in returnedLoans) ...[
                    _reveal((
                      kind: RentalEntryKind.loan,
                      id: loan.id,
                    ), _LoanCard(loan: loan)),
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
    final accent = expired
        ? AppPalette.of(context).accent
        : AppPalette.of(context).warning;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.of(context).border),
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
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 13,
                ),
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
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.of(context).border),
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
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 13,
                ),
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
                  entry.position > 0
                      ? 'Waitlist position #${entry.position}'
                      : 'On waitlist',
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
              ? AppPalette.of(context).accent
              : AppPalette.of(context).success
        : AppPalette.of(context).muted;
    final status = isActive
        ? loan.isOverdue
              ? 'Return overdue'
              : '$remainingDays days remaining'
        : 'Returned ${_formatDate(loan.returnedAt!)}';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.of(context).border),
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
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 13,
                ),
              ),
              if (isActive) ...[
                const SizedBox(height: 4),
                Text('Due ${_formatDateTime(loan.dueAt)}'),
              ],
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
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.of(context).border),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: AppPalette.of(context).muted),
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
