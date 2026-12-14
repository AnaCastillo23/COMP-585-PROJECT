import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/mock_data.dart';
import '../../models/equipment.dart';
import '../../models/loan.dart';
import '../../models/rental_focus.dart';
import '../../models/reservation.dart';
import '../../models/waitlist_entry.dart';
import '../../services/equipment_service.dart';
import '../../services/reservation_service.dart';
import '../../widgets/equipment_card.dart';
import '../../widgets/equipment_reservation_flow.dart';

class StudentDashboardScreen extends StatefulWidget {
  const StudentDashboardScreen({
    super.key,
    required this.onBrowseAll,
    this.onOpenRental,
    this.reservationService,
    this.equipmentService,
    this.loanStream,
    this.studentUid = 'prototype-student',
    this.userName = '',
  });

  final VoidCallback onBrowseAll;
  final ValueChanged<RentalFocus>? onOpenRental;
  final ReservationService? reservationService;
  final EquipmentService? equipmentService;
  final Stream<List<Loan>>? loanStream;
  final String studentUid;
  final String userName;

  @override
  State<StudentDashboardScreen> createState() => _StudentDashboardScreenState();
}

class _StudentDashboardScreenState extends State<StudentDashboardScreen> {
  late final ReservationService _reservationService;
  late final Stream<List<Loan>> _loanStream =
      widget.loanStream ?? const Stream<List<Loan>>.empty();
  StreamSubscription<List<Reservation>>? _reservationSub;
  StreamSubscription<List<Equipment>>? _inventorySub;
  StreamSubscription<void>? _waitlistSub;
  int _waitlistRevision = 0;
  Timer? _clock;

  List<Reservation> _reservations = [];
  List<WaitlistEntry> _waitlistEntries = [];
  bool _holdLoadFailed = false;
  bool _waitlistLoadFailed = false;
  bool _inventoryLoadFailed = false;
  List<Equipment>? _inventory;

  @override
  void initState() {
    super.initState();

    _reservationService =
        widget.reservationService ?? InMemoryReservationService.shared;

    if (widget.equipmentService case final inventory?) {
      _inventorySub = inventory.watchEquipment().listen(
        (items) {
          if (mounted) {
            setState(() {
              _inventory = items;
              _inventoryLoadFailed = false;
            });
          }
        },
        onError: (Object _) {
          if (mounted) setState(() => _inventoryLoadFailed = true);
        },
      );
    } else {
      _inventory = mockEquipment;
    }
    _reservationSub = _reservationService
        .watchReservationsForStudent(widget.studentUid)
        .listen(
          (reservations) {
            if (!mounted) return;
            setState(() {
              _reservations = reservations;
              _holdLoadFailed = false;
            });
            if (_waitlistEntries.isNotEmpty) _handleRequestsChanged();
          },
          onError: (Object _) {
            if (mounted) setState(() => _holdLoadFailed = true);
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
  void dispose() {
    unawaited(_reservationSub?.cancel());
    unawaited(_inventorySub?.cancel());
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
      final entries = await _reservationService.getWaitlistEntriesForStudent(
        widget.studentUid,
      );
      if (mounted && revision == _waitlistRevision) {
        setState(() {
          _waitlistEntries = entries;
          _waitlistLoadFailed = false;
        });
      }
    } catch (_) {
      if (mounted && revision == _waitlistRevision) {
        setState(() => _waitlistLoadFailed = true);
      }
    }
  }

  void _requestEquipment(Equipment equipment) {
    unawaited(
      showEquipmentReservationFlow(
        context: context,
        equipment: equipment,
        reservationService: _reservationService,
        studentUid: widget.studentUid,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentTime = DateTime.now();
    final userName = widget.userName.trim();

    final activeReservationCount = _reservations.where((reservation) {
      return reservation.status == ReservationStatus.pendingPickup &&
          !reservation.isExpiredAt(currentTime);
    }).length;

    final activeRequestCount = activeReservationCount + _waitlistEntries.length;

    return StreamBuilder<List<Loan>>(
      stream: _loanStream,
      builder: (context, snapshot) {
        final loans = snapshot.data ?? const <Loan>[];

        final activeLoans = loans
            .where(
              (loan) => loan.studentUid == widget.studentUid && loan.isActive,
            )
            .toList();
        final loanLoading =
            !snapshot.hasData &&
            snapshot.connectionState == ConnectionState.waiting;

        return LayoutBuilder(
          builder: (context, constraints) {
            final showSidePanel = constraints.maxWidth >= 1120;

            final dashboard = _DashboardContent(
              onBrowseAll: widget.onBrowseAll,
              onRequestEquipment: _requestEquipment,
              activeRequestCount: activeRequestCount,
              inventory: _inventory,
              inventoryLoadFailed: _inventoryLoadFailed,
              checkedOutLoans: activeLoans,
              loanLoading: loanLoading,
              loanLoadFailed: snapshot.hasError,
            );

            final equipmentPanel = _EquipmentSummaryPanel(
              onOpenRental: widget.onOpenRental,
              reservations: _reservations,
              waitlistEntries: _waitlistEntries,
              activeLoans: activeLoans,
              loanLoading: loanLoading,
              loanLoadFailed: snapshot.hasError,
              requestLoadFailed: _holdLoadFailed || _waitlistLoadFailed,
            );

            return SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    userName.isEmpty
                        ? 'Welcome back'
                        : 'Welcome back, $userName',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Find equipment for your next class project and keep track of every due date.',
                    style: TextStyle(
                      color: AppPalette.of(context).muted,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 22),
                  const _PolicyBanner(),
                  const SizedBox(height: 22),
                  if (showSidePanel)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: dashboard),
                        const SizedBox(width: 24),
                        SizedBox(width: 330, child: equipmentPanel),
                      ],
                    )
                  else ...[
                    dashboard,
                    const SizedBox(height: 24),
                    equipmentPanel,
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _PolicyBanner extends StatelessWidget {
  const _PolicyBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppPalette.of(context).attention(Color(0xFFFFF1F2)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.csunRed.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: AppPalette.of(context).accent),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Reservations are held for one day. After pickup, the standard rental period is 14 days.',
              style: TextStyle(fontWeight: FontWeight.w600, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({
    required this.onBrowseAll,
    required this.onRequestEquipment,
    required this.activeRequestCount,
    required this.inventory,
    required this.inventoryLoadFailed,
    required this.checkedOutLoans,
    required this.loanLoading,
    required this.loanLoadFailed,
  });

  final VoidCallback onBrowseAll;
  final ValueChanged<Equipment> onRequestEquipment;
  final int activeRequestCount;
  final List<Equipment>? inventory;
  final bool inventoryLoadFailed;
  final List<Loan> checkedOutLoans;
  final bool loanLoading;
  final bool loanLoadFailed;

  @override
  Widget build(BuildContext context) {
    final availableItemCount = inventory
        ?.where((item) => item.isAvailable)
        .length;
    final featured = inventory?.take(3).toList() ?? const <Equipment>[];
    final dueSoonCount = checkedOutLoans
        .where((loan) => loan.dueAt.difference(DateTime.now()).inHours <= 120)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _StatCard(
              label: 'Available items',
              value: availableItemCount?.toString() ?? '—',
              icon: Icons.inventory_2_outlined,
            ),
            _StatCard(
              label: 'Checked out',
              value: loanLoading || loanLoadFailed
                  ? '—'
                  : '${checkedOutLoans.length}',
              icon: Icons.assignment_return_outlined,
            ),
            _StatCard(
              label: 'Reservations',
              value: '$activeRequestCount',
              icon: Icons.event_available_outlined,
            ),
            _StatCard(
              label: 'Due soon',
              value: loanLoading || loanLoadFailed ? '—' : '$dueSoonCount',
              icon: Icons.schedule_outlined,
            ),
          ],
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            Expanded(
              child: Text(
                'Featured equipment',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton(
              onPressed: onBrowseAll,
              style: TextButton.styleFrom(
                foregroundColor: AppPalette.of(context).softActionForeground,
                backgroundColor: AppPalette.of(context).softActionBackground,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: const StadiumBorder(),
              ),
              child: const Text('Browse all'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (inventoryLoadFailed)
          const Text('Could not load equipment. Try Browse.')
        else if (inventory == null)
          const LinearProgressIndicator()
        else if (featured.isEmpty)
          const Text('There is no equipment in the catalog yet.')
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 820
                  ? 3
                  : constraints.maxWidth >= 520
                  ? 2
                  : 1;

              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: featured.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 16,
                  mainAxisSpacing: 16,
                  mainAxisExtent: 336,
                ),
                itemBuilder: (context, index) {
                  final equipment = featured[index];

                  return EquipmentCard(
                    equipment: equipment,
                    onReserve: () => onRequestEquipment(equipment),
                    isFeatured: true,
                  );
                },
              );
            },
          ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 175,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.of(context).border),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.csunRed.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: AppPalette.of(context).accent, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppPalette.of(context).muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EquipmentSummaryPanel extends StatelessWidget {
  const _EquipmentSummaryPanel({
    required this.onOpenRental,
    required this.reservations,
    required this.waitlistEntries,
    required this.activeLoans,
    required this.loanLoading,
    required this.loanLoadFailed,
    required this.requestLoadFailed,
  });

  final ValueChanged<RentalFocus>? onOpenRental;
  final List<Reservation> reservations;
  final List<WaitlistEntry> waitlistEntries;
  final List<Loan> activeLoans;
  final bool loanLoading;
  final bool loanLoadFailed;
  final bool requestLoadFailed;

  @override
  Widget build(BuildContext context) {
    final actions = _buildSortedActions();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.of(context).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.assignment_outlined,
                color: AppPalette.of(context).accent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'My Equipment',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            onOpenRental == null
                ? 'Ordered by the next required action'
                : 'Select an item to see it in My Rentals',
            style: TextStyle(color: AppPalette.of(context).muted),
          ),
          const SizedBox(height: 16),
          if (requestLoadFailed)
            Text(
              'Some equipment requests could not be loaded.',
              style: TextStyle(color: AppPalette.of(context).accent),
            ),
          if (loanLoading)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Loading your checked-out items…',
                style: TextStyle(color: AppPalette.of(context).muted),
              ),
            )
          else if (loanLoadFailed)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Your checked-out items could not be loaded.',
                style: TextStyle(color: AppPalette.of(context).accent),
              ),
            )
          else if (actions.isEmpty)
            Text(
              'You do not currently have any equipment activity.',
              style: TextStyle(color: AppPalette.of(context).muted),
            )
          else
            for (var index = 0; index < actions.length; index++) ...[
              _EquipmentSummaryItem(
                action: actions[index],
                onOpenRental: onOpenRental,
              ),
              if (index != actions.length - 1) const Divider(height: 28),
            ],
        ],
      ),
    );
  }

  List<_EquipmentAction> _buildSortedActions() {
    final now = DateTime.now();
    final actions = <_EquipmentAction>[
      for (final loan in activeLoans) _EquipmentAction.fromLoan(loan),
      for (final reservation in reservations)
        if (reservation.status == ReservationStatus.pendingPickup &&
            !reservation.isExpiredAt(now))
          _EquipmentAction.fromReservation(reservation),
      for (final entry in waitlistEntries) _EquipmentAction.fromWaitlist(entry),
    ];

    actions.sort((first, second) {
      final firstDeadline = first.deadline;
      final secondDeadline = second.deadline;

      if (firstDeadline != null && secondDeadline != null) {
        final deadlineComparison = firstDeadline.compareTo(secondDeadline);

        if (deadlineComparison != 0) {
          return deadlineComparison;
        }

        return first.equipmentName.compareTo(second.equipmentName);
      }

      if (firstDeadline != null) {
        return -1;
      }

      if (secondDeadline != null) {
        return 1;
      }

      final positionComparison = (first.waitlistPosition ?? 0).compareTo(
        second.waitlistPosition ?? 0,
      );

      if (positionComparison != 0) {
        return positionComparison;
      }

      return first.equipmentName.compareTo(second.equipmentName);
    });

    return actions;
  }
}

class _EquipmentAction {
  const _EquipmentAction({
    required this.equipmentName,
    required this.subtitle,
    required this.focus,
    this.deadline,
    this.waitlistPosition,
  });

  factory _EquipmentAction.fromLoan(Loan loan) {
    return _EquipmentAction(
      equipmentName: loan.equipmentName,
      subtitle: loan.unitId,
      focus: (kind: RentalEntryKind.loan, id: loan.id),
      deadline: loan.dueAt,
    );
  }

  factory _EquipmentAction.fromReservation(Reservation reservation) {
    return _EquipmentAction(
      equipmentName: reservation.equipmentName,
      subtitle: reservation.id,
      focus: (kind: RentalEntryKind.pickup, id: reservation.id),
      deadline: reservation.pickupDeadline,
    );
  }

  factory _EquipmentAction.fromWaitlist(WaitlistEntry entry) {
    return _EquipmentAction(
      equipmentName: entry.equipmentName,
      subtitle: entry.id,
      focus: (kind: RentalEntryKind.waitlist, id: entry.id),
      waitlistPosition: entry.position,
    );
  }

  final String equipmentName;
  final String subtitle;
  final RentalFocus focus;
  final DateTime? deadline;
  final int? waitlistPosition;
}

class _EquipmentSummaryItem extends StatelessWidget {
  const _EquipmentSummaryItem({
    required this.action,
    required this.onOpenRental,
  });

  final _EquipmentAction action;
  final ValueChanged<RentalFocus>? onOpenRental;

  @override
  Widget build(BuildContext context) {
    final currentTime = DateTime.now();

    late final Color color;
    late final IconData icon;
    late final String statusText;

    switch (action.focus.kind) {
      case RentalEntryKind.loan:
        icon = Icons.inventory_2_outlined;

        if (action.deadline == null) {
          color = AppPalette.of(context).muted;
          statusText = 'Return date unavailable';
        } else {
          final remaining = action.deadline!.difference(currentTime);
          final urgent = remaining.inHours <= 120;

          color = urgent
              ? AppPalette.of(context).accent
              : AppPalette.of(context).success;
          statusText = _formatReturnTime(remaining);
        }

      case RentalEntryKind.pickup:
        icon = Icons.event_outlined;

        if (action.deadline == null) {
          color = AppPalette.of(context).muted;
          statusText = 'Pickup deadline unavailable';
        } else {
          final remaining = action.deadline!.difference(currentTime);

          color = remaining.inSeconds <= 0
              ? AppPalette.of(context).accent
              : AppPalette.of(context).warning;
          statusText = _formatPickupTime(remaining);
        }

      case RentalEntryKind.waitlist:
        icon = Icons.format_list_numbered;
        color = AppPalette.of(context).info;
        final position = action.waitlistPosition ?? 0;
        statusText = position > 0
            ? 'Waitlist position #$position'
            : 'On waitlist';
    }

    final open = onOpenRental;
    final contents = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                action.equipmentName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              Text(
                action.subtitle,
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                statusText,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        if (open != null) ...[
          const SizedBox(width: 8),
          Icon(Icons.chevron_right, color: AppPalette.of(context).muted),
        ],
      ],
    );
    if (open == null) return contents;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () => open(action.focus),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: contents,
        ),
      ),
    );
  }
}

String _formatReturnTime(Duration remaining) {
  if (remaining.inSeconds <= 0) {
    return 'Return overdue';
  }

  final days = (remaining.inHours / 24).ceil();
  return '$days ${days == 1 ? 'day' : 'days'} remaining';
}

String _formatPickupTime(Duration remaining) {
  if (remaining.inSeconds <= 0) {
    return 'Pickup window expired';
  }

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
