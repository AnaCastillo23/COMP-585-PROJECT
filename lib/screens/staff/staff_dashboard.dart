import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/activity_entry.dart';
import '../../models/equipment.dart';
import '../../models/loan.dart';
import '../../models/reservation.dart';
import '../../services/activity_service.dart';
import '../../services/equipment_service.dart';
import '../../services/firestore_reservation_service.dart';
import '../../services/loan_service.dart';
import '../../services/reservation_service.dart';
import 'equipment_form_dialog.dart';
import 'lending_dialogs.dart';
import 'waitlist_ready_panel.dart';

class StaffDashboardScreen extends StatelessWidget {
  const StaffDashboardScreen({
    super.key,
    this.equipmentService,
    this.userName = '',
    this.reservationService,
    this.activityService,
  });

  final EquipmentService? equipmentService;
  final String userName;
  final ReservationService? reservationService;
  final ActivityService? activityService;

  @override
  Widget build(BuildContext context) {
    final service = equipmentService ?? FirestoreEquipmentService();
    final reservations =
        reservationService ?? FirestoreReservationService.shared;
    final userName = this.userName.trim();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            userName.isEmpty ? 'Staff Dashboard' : 'Welcome back, $userName',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Monitor reservations, checkouts, returns, and equipment condition.',
            style: TextStyle(color: AppPalette.of(context).muted),
          ),
          const SizedBox(height: 22),
          _StatsRow(service: service, 
          reservationService: reservations,),
          if (reservations is FirestoreReservationService)
            WaitlistReadyPanel(
              watch: reservations.watchReadyWaitlistPickups,
              offerNext: reservations.offerNextPickup,
            ),
          const SizedBox(height: 28),
          _QuickActions(
            service: service,
            reservationService: reservations,
            activityService: activityService ?? ActivityService(),
          ),
          const SizedBox(height: 28),
          const _ActivityList(),
        ],
      ),
    );
  }
}

// ───────────────────────── Stats ─────────────────────────

/// Holds its streams in State so they aren't recreated on every rebuild.
class _StatsRow extends StatefulWidget {
  const _StatsRow({required this.service, required this.reservationService});

  final EquipmentService service;
  final ReservationService reservationService;

  @override
  State<_StatsRow> createState() => _StatsRowState();
}

class _StatsRowState extends State<_StatsRow> {
  late final Stream<List<Equipment>> _equipment = widget.service.watchEquipment(
    includeImages: false,
  );
  late final Stream<List<Loan>> _loans = LoanService().watchActiveLoans();

  late final Stream<List<Reservation>> _reservations = widget.reservationService.watchAllReservations();

 @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Equipment>>(
      stream: _equipment,
      builder: (context, equipmentSnap) {
        return StreamBuilder<List<Loan>>(
          stream: _loans,
          builder: (context, loanSnap) {
            return StreamBuilder<List<Reservation>>(
              stream: _reservations,
              builder: (context, reservationSnap) {
                final items =
                    equipmentSnap.data ?? const <Equipment>[];

                final total = items.fold<int>(
                  0,
                  (sum, item) => sum + item.totalUnits,
                );

                final available = items.fold<int>(
                  0,
                  (sum, item) => sum + item.availableUnits,
                );

                final maintenance = items.fold<int>(
                  0,
                  (sum, item) =>
                      sum +
                      item.countWithStatus(EquipmentStatus.maintenance),
                );

                final now = DateTime.now();

                final reserved = (reservationSnap.data ??
                        const <Reservation>[])
                    .where(
                      (reservation) =>
                          reservation.status ==
                              ReservationStatus.pendingPickup &&
                          !reservation.isExpiredAt(now),
                    )
                    .length;
                    
                final checkedOut = loanSnap.data?.length ?? 0;

                return Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    _StaffStat(
                      label: 'Total assets',
                      value: '$total',
                      icon: Icons.inventory_2_outlined,
                    ),
                    _StaffStat(
                      label: 'Available',
                      value: '$available',
                      icon: Icons.check_circle_outline,
                    ),
                    _StaffStat(
                      label: 'Checked out',
                      value: '$checkedOut',
                      icon: Icons.logout_outlined,
                    ),
                    _StaffStat(
                      label: 'Reserved',
                      value: '$reserved',
                      icon: Icons.event_outlined,
                    ),
                    _StaffStat(
                      label: 'In Maintenance',
                      value: '$maintenance',
                      icon: Icons.build_outlined,
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }
}

class _StaffStat extends StatelessWidget {
  const _StaffStat({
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
      width: 190,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppPalette.of(context).border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppPalette.of(context).accent),
          const SizedBox(height: 16),
          Text(
            value,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
          ),
          Text(label, style: TextStyle(color: AppPalette.of(context).muted)),
        ],
      ),
    );
  }
}

// ───────────────────────── Quick actions ─────────────────────────

// Builds the staff dashboard quick actions for checkout, returns, reservations,
// equipment management, and issue reporting.
class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.service,
    required this.reservationService,
    required this.activityService,
  });

  final EquipmentService service;
  final ReservationService reservationService;
  final ActivityService activityService;

  Future<void> _openIssueDialog(BuildContext context) async {
    final reported = await showDialog<bool>(
      context: context,
      builder: (_) => _IssueReportDialog(
        equipmentService: service,
        activityService: activityService,
      ),
    );
    if (reported != true || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Issue reported and equipment flagged for maintenance.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      // LayoutBuilder is used to determine the available width and adjust the layout of the quick action tiles
      builder: (context, constraints) {
        // if the width is greater than or equal to 620 pixels, the tiles are displayed in two rows of two tiles each;
        // 620 pixels was used based on the approximate space needed for two action tiles to fit side by side with some spacing between them.
        // because the tiles use Expanded widgets, they will automatically adjust their width to fill the available space in each row.
        // this width will be divided between the two tiles after accounting for a 12 pixel gap.
        // otherwise, they are displayed in a single column stcaked vertically.
        // The featured checkout action is always displayed at the top.
        // each _QuickActionTile receives an icon, title, and description as parameters, which are used to build the tile's content.
        final isWide = constraints.maxWidth >= 620;
        final loans = LoanService();
        final tiles = [
          _QuickActionTile(
            icon: Icons.assignment_return_outlined,
            title: 'Return',
            description: 'Scan a unit or find its active checkout',
            onTap: () => showQuickReturnFlow(context: context, loans: loans),
          ),
          _QuickActionTile(
            icon: Icons.event_outlined,
            title: 'Reservations',
            description: 'View upcoming pickups',
            onTap: () => _openReservations(context, loans),
          ),
          _QuickActionTile(
            icon: Icons.add_box_outlined,
            title: 'Add equipment',
            description: 'Register a new asset',
            onTap: () => showEquipmentFormDialog(context, service),
          ),
          _QuickActionTile(
            icon: Icons.build_outlined,
            title: 'Report issue',
            description: 'Flag  equipment as needing maintenance',
            onTap: () => _openIssueDialog(context),
          ),
        ];

        // The layout adapts to the available width, displaying the tiles in rows or columns.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Quick actions',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _FeaturedQuickAction(
              icon: Icons.add_shopping_cart,
              title: 'Start checkout',
              description: 'Scan or find a student, then choose a unit',
              onTap: () => _startCheckout(context, loans),
            ),
            const SizedBox(height: 12),
            if (isWide)
              Row(
                children: [
                  Expanded(child: tiles[0]),
                  const SizedBox(width: 12),
                  Expanded(child: tiles[1]),
                ],
              )
            else
              tiles[0],
            const SizedBox(height: 12),
            if (isWide)
              Row(
                children: [
                  Expanded(child: tiles[2]),
                  const SizedBox(width: 12),
                  Expanded(child: tiles[3]),
                ],
              )
            else
              Column(
                children: [tiles[1], const SizedBox(height: 12), tiles[2]],
              ),
            if (!isWide) ...[const SizedBox(height: 12), tiles[3]],
            const SizedBox(height: 12),
            _FeaturedQuickAction(
              icon: Icons.build_circle_outlined,
              title: 'Take equipment off maintenance',
              description: 'Mark a maintenance item as available',
              onTap: () => _openMaintenanceDialog(context),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openReservations(
    BuildContext context,
    LoanService loans,
  ) async {
    final pickup = await showDialog<Reservation>(
      context: context,
      builder: (_) => _ReservationsDialog(service: reservationService),
    );
    if (pickup != null && context.mounted) {
      await _startCheckout(context, loans, pickup: pickup);
    }
  }

  Future<void> _startCheckout(
    BuildContext context,
    LoanService loans, {
    Reservation? pickup,
  }) async {
    try {
      final done = await showNewCheckoutDialog(
        context: context,
        equipmentService: service,
        loans: loans,
        pickup: pickup,
      );
      if (done == true && context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Checkout created')));
      }
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not start checkout: $error')),
      );
    }
  }

  Future<void> _openMaintenanceDialog(BuildContext context) async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => _MaintenanceReleaseDialog(equipmentService: service),
    );
    if (updated != true || !context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Equipment marked available')));
  }
}

// The featured action is displayed above the smaller quick action tiles.
class _FeaturedQuickAction extends StatelessWidget {
  const _FeaturedQuickAction({
    required this.icon,
    required this.title,
    required this.description,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppPalette.of(context).surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppPalette.of(context).border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 74),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.csunRed,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(icon, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: AppPalette.of(context).ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      style: TextStyle(
                        color: AppPalette.of(context).muted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: AppPalette.of(context).muted),
            ],
          ),
        ),
      ),
    );
  }
}

// Quick action tile: icon, title, description, and an optional tap action.
class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.title,
    required this.description,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppPalette.of(context).surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppPalette.of(context).border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          height: 104,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: AppPalette.of(context).accent, size: 21),
              const Spacer(),
              Text(
                title,
                style: TextStyle(
                  color: AppPalette.of(context).ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                description,
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReservationsDialog extends StatefulWidget {
  const _ReservationsDialog({required this.service});

  final ReservationService service;

  @override
  State<_ReservationsDialog> createState() => _ReservationsDialogState();
}

class _ReservationsDialogState extends State<_ReservationsDialog> {
  StreamSubscription<List<Reservation>>? _sub;
  Timer? _clock;
  bool _loading = true;
  Object? _error;
  List<Reservation> _reservations = [];

  @override
  void initState() {
    super.initState();
    _listen();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    _clock?.cancel();
    super.dispose();
  }

  void _listen() {
    unawaited(_sub?.cancel());
    _sub = widget.service.watchAllReservations().listen(
      (items) {
        if (!mounted) return;
        setState(() {
          _reservations = items;
          _loading = false;
          _error = null;
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = error;
        });
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 72)
        .clamp(0.0, 560.0)
        .toDouble();
    final now = DateTime.now();
    final upcoming = _reservations
        .where(
          (hold) =>
              hold.status == ReservationStatus.pendingPickup &&
              !hold.isExpiredAt(now),
        )
        .toList();

    return AlertDialog(
      backgroundColor: AppPalette.of(context).surface,
      surfaceTintColor: Colors.transparent,
      title: const Text('Upcoming reservations'),
      content: SizedBox(
        width: width,
        height: 320,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Text(
                  'Could not load reservations: $_error',
                  style: TextStyle(color: AppPalette.of(context).accent),
                ),
              )
            : upcoming.isEmpty
            ? Center(
                child: Text(
                  'There are no upcoming pickups.',
                  style: TextStyle(color: AppPalette.of(context).muted),
                ),
              )
            : ListView.separated(
                itemCount: upcoming.length,
                separatorBuilder: (context, index) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final reservation = upcoming[index];
                  final localizations = MaterialLocalizations.of(context);
                  final pickupDate = localizations.formatMediumDate(
                    reservation.pickupDeadline,
                  );
                  final pickupTime = localizations.formatTimeOfDay(
                    TimeOfDay.fromDateTime(reservation.pickupDeadline),
                  );

                  return ListTile(
                    leading: Icon(
                      Icons.event_outlined,
                      color: AppPalette.of(context).accent,
                    ),
                    title: Text(reservation.equipmentName),
                    subtitle: Text(
                      '${reservation.id}\nPickup by $pickupDate at $pickupTime',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).pop(reservation),
                    isThreeLine: true,
                  );
                },
              ),
      ),
      actions: [
        if (_error != null)
          TextButton(onPressed: _listen, child: const Text('Retry')),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

typedef _ReportableUnit = ({Equipment equipment, EquipmentUnit unit});
typedef _MaintenanceUnit = ({Equipment equipment, EquipmentUnit unit});

class _IssueReportDialog extends StatefulWidget {
  const _IssueReportDialog({
    required this.equipmentService,
    required this.activityService,
  });

  final EquipmentService equipmentService;
  final ActivityService activityService;

  @override
  State<_IssueReportDialog> createState() => _IssueReportDialogState();
}

class _IssueReportDialogState extends State<_IssueReportDialog> {
  final _formKey = GlobalKey<FormState>();
  final _detailsController = TextEditingController();
  final _unitIdController = TextEditingController();

  late final Stream<List<Equipment>> _equipmentStream;
  _ReportableUnit? _selectedUnit;
  String? _searchError;
  String? _error;
  bool _searched = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _equipmentStream = widget.equipmentService.watchEquipment();
  }

  @override
  void dispose() {
    _detailsController.dispose();
    _unitIdController.dispose();
    super.dispose();
  }

  void _searchUnit(List<_ReportableUnit> units) {
    final unitId = _unitIdController.text.trim().toLowerCase();
    if (unitId.isEmpty) return;

    final match = units
        .where((option) => option.unit.id.toLowerCase() == unitId)
        .firstOrNull;
    setState(() {
      _searched = true;
      _selectedUnit = match;
      _searchError = match == null
          ? 'No reportable unit found for ${_unitIdController.text.trim()}.'
          : null;
      _error = null;
    });
  }

  Future<void> _submit(_ReportableUnit unit) async {
    if (_formKey.currentState?.validate() != true) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await widget.activityService.reportMaintenanceIssue(
        unitId: unit.unit.id,
        equipmentName: unit.equipment.name,
        details: _detailsController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not report issue: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 72)
        .clamp(0.0, 560.0)
        .toDouble();

    return StreamBuilder<List<Equipment>>(
      stream: _equipmentStream,
      builder: (context, snapshot) {
        final reportableUnits = [
          for (final equipment in snapshot.data ?? const <Equipment>[])
            for (final unit in equipment.units)
              if (unit.status != EquipmentStatus.maintenance)
                (equipment: equipment, unit: unit),
        ];
        final selectedUnit = _selectedUnit;

        return AlertDialog(
          backgroundColor: AppPalette.of(context).surface,
          surfaceTintColor: Colors.transparent,
          title: const Text('Report an equipment issue'),
          content: SizedBox(
            width: width,
            child: snapshot.hasError
                ? Text(
                    'Could not load equipment: ${snapshot.error}',
                    style: TextStyle(color: AppPalette.of(context).accent),
                  )
                : !snapshot.hasData
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _unitIdController,
                                textCapitalization:
                                    TextCapitalization.characters,
                                textInputAction: TextInputAction.search,
                                onSubmitted: (_) =>
                                    _searchUnit(reportableUnits),
                                decoration: const InputDecoration(
                                  labelText: 'Equipment unit ID',
                                  hintText: 'e.g. EQ-0001',
                                  prefixIcon: Icon(Icons.search),
                                ),
                                onChanged: (_) => setState(() {
                                  _selectedUnit = null;
                                  _searched = false;
                                  _searchError = null;
                                  _error = null;
                                }),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.csunRed,
                              ),
                              onPressed:
                                  _saving ||
                                      _unitIdController.text.trim().isEmpty
                                  ? null
                                  : () => _searchUnit(reportableUnits),
                              child: const Text('Search'),
                            ),
                          ],
                        ),
                        if (_searched && _searchError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _searchError!,
                            style: TextStyle(
                              color: AppPalette.of(context).accent,
                            ),
                          ),
                        ],
                        if (reportableUnits.isEmpty)
                          Text(
                            'There are no equipment units available to report.',
                            style: TextStyle(
                              color: AppPalette.of(context).muted,
                            ),
                          )
                        else if (selectedUnit != null)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 12),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppPalette.of(context)
                                  .neutral(Color(0xFFF7F8FA)),
                              border: Border.all(
                                color: AppPalette.of(context).border,
                              ),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  selectedUnit.equipment.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Unit ID: ${selectedUnit.unit.id}',
                                  style: TextStyle(
                                    color: AppPalette.of(context).muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _detailsController,
                          minLines: 3,
                          maxLines: 5,
                          maxLength: 500,
                          decoration: const InputDecoration(
                            labelText: 'Describe the issue',
                            alignLabelWithHint: true,
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                              ? 'Enter a description of the issue.'
                              : null,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: AppPalette.of(context).accent,
                            ),
                          ),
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
              onPressed: _saving || selectedUnit == null
                  ? null
                  : () => _submit(selectedUnit),
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Submit report'),
            ),
          ],
        );
      },
    );
  }
}

class _MaintenanceReleaseDialog extends StatefulWidget {
  const _MaintenanceReleaseDialog({required this.equipmentService});

  final EquipmentService equipmentService;

  @override
  State<_MaintenanceReleaseDialog> createState() =>
      _MaintenanceReleaseDialogState();
}

class _MaintenanceReleaseDialogState extends State<_MaintenanceReleaseDialog> {
  final _unitIdController = TextEditingController();

  late final Stream<List<Equipment>> _equipmentStream;
  _MaintenanceUnit? _selectedUnit;
  String? _error;
  bool _searched = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _equipmentStream = widget.equipmentService.watchEquipment();
  }

  @override
  void dispose() {
    _unitIdController.dispose();
    super.dispose();
  }

  void _searchUnit(List<_MaintenanceUnit> units) {
    final unitId = _unitIdController.text.trim().toLowerCase();
    if (unitId.isEmpty) return;

    final match = units
        .where((option) => option.unit.id.toLowerCase() == unitId)
        .firstOrNull;
    setState(() {
      _searched = true;
      _selectedUnit = match;
      _error = match == null
          ? 'No item in maintenance found for '
                '${_unitIdController.text.trim()}.'
          : null;
    });
  }

  Future<void> _markAvailable(_MaintenanceUnit unit) async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await widget.equipmentService.setUnitStatus(
        unit.unit.id,
        EquipmentStatus.available,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not update ${unit.unit.id}: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 72)
        .clamp(0.0, 480.0)
        .toDouble();

    return StreamBuilder<List<Equipment>>(
      stream: _equipmentStream,
      builder: (context, snapshot) {
        final maintenanceUnits = [
          for (final equipment in snapshot.data ?? const <Equipment>[])
            for (final unit in equipment.units)
              if (unit.status == EquipmentStatus.maintenance)
                (equipment: equipment, unit: unit),
        ];
        final selectedUnit = _selectedUnit;

        return AlertDialog(
          backgroundColor: AppPalette.of(context).surface,
          surfaceTintColor: Colors.transparent,
          title: const Text('Take equipment off maintenance'),
          content: SizedBox(
            width: width,
            child: snapshot.hasError
                ? Text(
                    'Could not load equipment: ${snapshot.error}',
                    style: TextStyle(color: AppPalette.of(context).accent),
                  )
                : !snapshot.hasData
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _unitIdController,
                              textCapitalization: TextCapitalization.characters,
                              textInputAction: TextInputAction.search,
                              onSubmitted: (_) => _searchUnit(maintenanceUnits),
                              onChanged: (_) => setState(() {
                                _selectedUnit = null;
                                _searched = false;
                                _error = null;
                              }),
                              decoration: const InputDecoration(
                                labelText: 'Equipment unit ID',
                                hintText: 'e.g. EQ-0001',
                                prefixIcon: Icon(Icons.search),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.csunRed,
                            ),
                            onPressed:
                                _saving || _unitIdController.text.trim().isEmpty
                                ? null
                                : () => _searchUnit(maintenanceUnits),
                            child: const Text('Search'),
                          ),
                        ],
                      ),
                      if (_searched && _error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: AppPalette.of(context).accent,
                          ),
                        ),
                      ],
                      if (maintenanceUnits.isEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          'There are no items currently in maintenance.',
                          style: TextStyle(color: AppPalette.of(context).muted),
                        ),
                      ] else if (selectedUnit != null)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppPalette.of(context)
                                .neutral(Color(0xFFF7F8FA)),
                            border: Border.all(
                              color: AppPalette.of(context).border,
                            ),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      selectedUnit.equipment.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const _ActivityPill(label: 'In Maintenance'),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Unit ID: ${selectedUnit.unit.id}',
                                style: TextStyle(
                                  color: AppPalette.of(context).muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.csunRed),
              onPressed: _saving || selectedUnit == null
                  ? null
                  : () => _markAvailable(selectedUnit),
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Mark available'),
            ),
          ],
        );
      },
    );
  }
}

class _StudentLookupDialog extends StatefulWidget {
  const _StudentLookupDialog({required this.loans});

  final LoanService loans;

  @override
  State<_StudentLookupDialog> createState() => _StudentLookupDialogState();
}

class _StudentLookupDialogState extends State<_StudentLookupDialog> {
  final _idController = TextEditingController();

  StudentInfo? _student;
  Stream<List<Loan>>? _studentLoans;
  String? _error;
  bool _searching = false;
  bool _showReturnedLoans = false;

  @override
  void dispose() {
    _idController.dispose();
    super.dispose();
  }

  Future<void> _findStudent() async {
    final id = _idController.text.trim();
    if (!RegExp(r'^[0-9]{9}$').hasMatch(id)) {
      setState(() => _error = 'Enter a 9-digit student ID.');
      return;
    }

    setState(() {
      _searching = true;
      _student = null;
      _studentLoans = null;
      _error = null;
    });

    try {
      final student = await widget.loans.findStudent(id);
      if (!mounted) return;
      setState(() {
        _student = student;
        if (student == null) {
          _error = 'No student found for that ID.';
        } else {
          _studentLoans = widget.loans.watchStudentLoans(student.uid);
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Student lookup failed: $error');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final popupWidth = (MediaQuery.sizeOf(context).width - 32)
        .clamp(0.0, 760.0)
        .toDouble();

    return AlertDialog(
      title: const Text('Find student'),
      backgroundColor: AppPalette.of(context).surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      constraints: BoxConstraints.tightFor(width: popupWidth),
      content: SizedBox(
        width: popupWidth - 48,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _idController,
                          keyboardType: TextInputType.number,
                          maxLength: 9,
                          enabled: !_searching,
                          onSubmitted: (_) => _findStudent(),
                          onChanged: (_) {
                            setState(() {
                              _student = null;
                              _studentLoans = null;
                              _error = null;
                            });
                          },
                          decoration: const InputDecoration(
                            labelText: 'Student ID',
                            hintText: '9-digit CSUN ID',
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.csunRed,
                        ),
                        onPressed: _searching ? null : _findStudent,
                        child: _searching
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Find'),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(color: AppPalette.of(context).accent),
                    ),
                  ],
                  if (_student case final student?) ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppPalette.of(context)
                            .neutral(Color(0xFFF7F8FA)),
                        border: Border.all(
                          color: AppPalette.of(context).border,
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            student.name,
                            style: TextStyle(
                              color: AppPalette.of(context).ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Student ID: ${student.studentId}',
                            style: TextStyle(
                              color: AppPalette.of(context).muted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Loans',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Checkouts'),
                          selected: !_showReturnedLoans,
                          showCheckmark: false,
                          onSelected: (_) {
                            setState(() => _showReturnedLoans = false);
                          },
                        ),
                        ChoiceChip(
                          label: const Text('Returns'),
                          selected: _showReturnedLoans,
                          showCheckmark: false,
                          onSelected: (_) {
                            setState(() => _showReturnedLoans = true);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    StreamBuilder<List<Loan>>(
                      stream: _studentLoans,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return Text(
                            'Could not load this student\'s loans.\n${snapshot.error}',
                            style: TextStyle(
                              color: AppPalette.of(context).accent,
                            ),
                          );
                        }
                        if (!snapshot.hasData) {
                          return const Padding(
                            padding: EdgeInsets.all(12),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        final checkedOutLoans = snapshot.data!
                            .where((loan) => loan.isActive)
                            .toList();
                        final returnedLoans = snapshot.data!
                            .where((loan) => !loan.isActive)
                            .toList();
                        final displayedLoans = _showReturnedLoans
                            ? returnedLoans
                            : checkedOutLoans;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (displayedLoans.isEmpty)
                              Text(
                                _showReturnedLoans
                                    ? 'No returned loans.'
                                    : 'No items currently checked out.',
                                style: TextStyle(
                                  color: AppPalette.of(context).muted,
                                ),
                              )
                            else
                              for (final loan in displayedLoans) ...[
                                _StudentLoanTile(loan: loan),
                                const SizedBox(height: 8),
                              ],
                          ],
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _StudentLoanTile extends StatelessWidget {
  const _StudentLoanTile({required this.loan});

  final Loan loan;

  @override
  Widget build(BuildContext context) {
    final status = loan.isActive ? 'Checked out' : 'Returned';
    final statusColor = loan.isActive
        ? const Color(0xFF1377C9)
        : const Color(0xFF247A4A);
    final statusBackground = loan.isActive
        ? const Color(0xFFDCEEFF)
        : const Color(0xFFDDF3E5);
    final statusDate = loan.isActive
        ? 'Due ${_studentLoanDate(loan.dueAt)}'
        : 'Returned ${_studentLoanDate(loan.returnedAt!)}';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: AppPalette.of(context).border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            loan.equipmentName,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            '${loan.unitId} • Checked out ${_studentLoanDate(loan.checkedOutAt)}',
            style: TextStyle(color: AppPalette.of(context).muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBackground,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                statusDate,
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _studentLoanDate(DateTime date) =>
    '${date.month}/${date.day}/${date.year}';

// ───────────────────────── Recent activity ─────────────────────────

class _ActivityList extends StatefulWidget {
  const _ActivityList();

  @override
  State<_ActivityList> createState() => _ActivityListState();
}

class _ActivityListState extends State<_ActivityList> {
  static const _pageSize = 5;

  // Created once so typing in the search box doesn't restart the stream.
  late final Stream<List<ActivityEntry>> _stream = ActivityService()
      .watchRecent();

  final _searchController = TextEditingController();
  String _selectedStatus = 'All statuses';
  String _selectedRange = 'Last 7 days';
  int _page = 0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<ActivityEntry> _filter(List<ActivityEntry> all) {
    final query = _searchController.text.trim().toLowerCase();
    final now = DateTime.now();
    final cutoff = switch (_selectedRange) {
      'Last 7 days' => now.subtract(const Duration(days: 7)),
      'Last 30 days' => now.subtract(const Duration(days: 30)),
      _ => null, // All time
    };

    return all.where((e) {
      final matchesSearch =
          query.isEmpty ||
          '${e.title} ${e.detail}'.toLowerCase().contains(query);
      final matchesStatus =
          _selectedStatus == 'All statuses' ||
          e.displayStatus == _selectedStatus;
      final matchesRange = cutoff == null || e.at.isAfter(cutoff);
      return matchesSearch && matchesStatus && matchesRange;
    }).toList();
  }

  void _updateFilter(VoidCallback update) {
    setState(() {
      update();
      _page = 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignment: 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _clearFilters() {
    _updateFilter(() {
      _searchController.clear();
      _selectedStatus = 'All statuses';
      _selectedRange = 'Last 7 days';
    });
  }

  void _viewAllActivity() {
    _updateFilter(() {
      _searchController.clear();
      _selectedStatus = 'All statuses';
      _selectedRange = 'All time';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Recent activity',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton.icon(
              onPressed: _viewAllActivity,
              icon: const Icon(Icons.arrow_forward, size: 16),
              label: const Text('View all'),
              style: TextButton.styleFrom(
                foregroundColor: AppPalette.of(context).softActionForeground,
                backgroundColor: AppPalette.of(context).softActionBackground,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: const StadiumBorder(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _ActivityFilters(
          searchController: _searchController,
          selectedStatus: _selectedStatus,
          selectedRange: _selectedRange,
          onSearchChanged: (_) => _updateFilter(() {}),
          onStatusChanged: (v) => _updateFilter(() => _selectedStatus = v!),
          onRangeChanged: (v) => _updateFilter(() => _selectedRange = v!),
          onClear: _clearFilters,
        ),
        const SizedBox(height: 18),
        StreamBuilder<List<ActivityEntry>>(
          stream: _stream,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text('Could not load activity.\n${snapshot.error}');
            }
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator()),
              );
            }

            final all = snapshot.data!;
            final filtered = _filter(all);

            final pageCount = filtered.isEmpty
                ? 1
                : (filtered.length / _pageSize).ceil();
            final page = _page.clamp(0, pageCount - 1);
            final start = page * _pageSize;
            final end = (start + _pageSize).clamp(0, filtered.length);
            final pageItems = filtered.sublist(start, end);

            // Show at most 5 page buttons, centered on the current page.
            final first = (page - 2).clamp(
              0,
              (pageCount - 5).clamp(0, pageCount),
            );
            final last = (first + 5).clamp(0, pageCount);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (filtered.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    decoration: BoxDecoration(
                      color: AppPalette.of(context).surface,
                      border: Border.all(color: AppPalette.of(context).border),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Center(
                      child: Text(
                        all.isEmpty
                            ? 'No activity yet. Checkouts and returns will appear here.'
                            : 'No activity matches your filters.',
                        style: TextStyle(color: AppPalette.of(context).muted),
                      ),
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) => _ActivityTable(
                      activities: [for (final e in pageItems) _toUi(e)],
                      isWide: constraints.maxWidth >= 700,
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      'Showing ${pageItems.length} of ${filtered.length} activities',
                      style: TextStyle(
                        color: AppPalette.of(context).muted,
                        fontSize: 12,
                      ),
                    ),
                    const Spacer(),
                    _ActivityPageButton(
                      icon: Icons.chevron_left,
                      onPressed: page > 0
                          ? () => setState(() => _page = page - 1)
                          : null,
                    ),
                    for (var i = first; i < last; i++)
                      _ActivityPageButton(
                        label: '${i + 1}',
                        active: i == page,
                        onPressed: () => setState(() => _page = i),
                      ),
                    _ActivityPageButton(
                      icon: Icons.chevron_right,
                      onPressed: page < pageCount - 1
                          ? () => setState(() => _page = page + 1)
                          : null,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

// Maps a Firestore activity entry onto the row widgets' display model.
_ActivityEntry _toUi(ActivityEntry e) {
  final icon = switch (e.type) {
    'Return' => Icons.assignment_return_outlined,
    'Checkout' => Icons.inventory_2_outlined,
    'Reservation' => Icons.event_outlined,
    'Maintenance' => Icons.build_outlined,
    _ => Icons.history,
  };
  final status = e.displayStatus;
  final (fg, bg) = switch (status) {
    'Returned' => (const Color(0xFF247A4A), const Color(0xFFDDF3E5)),
    'Pickup pending' => (const Color(0xFFB36B00), const Color(0xFFFFEBCB)),
    'In Maintenance' => (AppColors.csunRed, const Color(0xFFFFE0E4)),
    'Checked out' => (const Color(0xFF1377C9), const Color(0xFFDCEEFF)),
    _ => (AppColors.muted, const Color(0xFFE9EDF2)),
  };

  return _ActivityEntry(
    title: e.itemTitle,
    detail: e.detail,
    status: status,
    timestamp: _timeAgo(e.at),
    icon: icon,
    statusColor: fg,
    statusBackground: bg,
  );
}

String _timeAgo(DateTime t) {
  final diff = DateTime.now().difference(t);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} hr ago';
  if (diff.inDays < 7) {
    return '${diff.inDays} day${diff.inDays == 1 ? '' : 's'} ago';
  }
  return ActivityService.shortDate(t);
}

class _ActivityFilters extends StatelessWidget {
  const _ActivityFilters({
    required this.searchController,
    required this.selectedStatus,
    required this.selectedRange,
    required this.onSearchChanged,
    required this.onStatusChanged,
    required this.onRangeChanged,
    required this.onClear,
  });

  final TextEditingController searchController;
  final String selectedStatus;
  final String selectedRange;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String?> onStatusChanged;
  final ValueChanged<String?> onRangeChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        border: Border.all(color: AppPalette.of(context).border),
        borderRadius: BorderRadius.circular(9),
      ),
      // LayoutBuilder is used to determine the available width and adjust the layout of the search and filter controls
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 760;
          final search = TextField(
            controller: searchController,
            onChanged: onSearchChanged,
            decoration: const InputDecoration(
              hintText: 'Search activity or asset ID',
              prefixIcon: Icon(Icons.search, size: 20),
              contentPadding: EdgeInsets.symmetric(horizontal: 12),
            ),
          );
          final controls = [
            Expanded(flex: 2, child: search),
            const SizedBox(width: 12),
            Expanded(
              child: _ActivityDropdown(
                value: selectedStatus,
                items: const [
                  'All statuses',
                  'Checked out',
                  'Returned',
                  'Pickup pending',
                  'In Maintenance',
                ],
                onChanged: onStatusChanged,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ActivityDropdown(
                value: selectedRange,
                items: const ['Last 7 days', 'Last 30 days', 'All time'],
                onChanged: onRangeChanged,
              ),
            ),
            const SizedBox(width: 10),
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(
                foregroundColor: AppPalette.of(context).softActionForeground,
                backgroundColor: AppPalette.of(context).softActionBackground,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: const StadiumBorder(),
              ),
              child: const Text('Clear filters'),
            ),
          ];

          if (isWide) {
            return Row(children: controls);
          }

          return Column(
            children: [
              search,
              const SizedBox(height: 10),
              Row(children: [controls[2], controls[3], controls[4]]),
              const SizedBox(height: 10),
              Row(children: [controls[6]]),
            ],
          );
        },
      ),
    );
  }
}

class _ActivityDropdown extends StatelessWidget {
  const _ActivityDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String value;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      // Key forces a rebuild so "Clear filters" resets the displayed value.
      key: ValueKey(value),
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(
        contentPadding: EdgeInsets.symmetric(horizontal: 12),
      ),
      items: [
        for (final item in items)
          DropdownMenuItem(value: item, child: Text(item)),
      ],
      onChanged: onChanged,
    );
  }
}

class _ActivityTable extends StatelessWidget {
  const _ActivityTable({required this.activities, required this.isWide});

  final List<_ActivityEntry> activities;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        border: Border.all(color: AppPalette.of(context).border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        children: [
          if (isWide) const _ActivityHeader(),
          for (var index = 0; index < activities.length; index++) ...[
            isWide
                ? _ActivityWideRow(activity: activities[index])
                : _ActivityCompactRow(activity: activities[index]),
            if (index != activities.length - 1)
              Divider(height: 1, color: AppPalette.of(context).border),
          ],
        ],
      ),
    );
  }
}

class _ActivityHeader extends StatelessWidget {
  const _ActivityHeader();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          Expanded(flex: 5, child: _HeaderLabel('ACTIVITY')),
          Expanded(flex: 2, child: _HeaderLabel('STATUS')),
          Expanded(flex: 2, child: _HeaderLabel('TIMESTAMP')),
          SizedBox(width: 20),
        ],
      ),
    );
  }
}

class _HeaderLabel extends StatelessWidget {
  const _HeaderLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        color: AppPalette.of(context).muted,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
      ),
    );
  }
}

class _ActivityWideRow extends StatelessWidget {
  const _ActivityWideRow({required this.activity});

  final _ActivityEntry activity;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 72,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            Expanded(flex: 5, child: _ActivitySummary(activity: activity)),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _ActivityPill(
                  // activity pills are for easy identification of the activity type and status, with different colors for each status
                  label: activity.status,
                  foreground: activity.statusColor,
                  background: activity.statusBackground,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                activity.timestamp,
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 12,
                ),
              ),
            ),
            SizedBox(
              // Would open an activity details page (not implemented yet).
              width: 20,
              child: Icon(
                Icons.chevron_right,
                color: AppPalette.of(context).muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityCompactRow extends StatelessWidget {
  const _ActivityCompactRow({required this.activity});

  final _ActivityEntry activity;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _ActivitySummary(activity: activity)),
              Text(
                activity.timestamp,
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 12,
                ),
              ),
              Icon(Icons.chevron_right, color: AppPalette.of(context).muted),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _ActivityPill(
                label: activity.status,
                foreground: activity.statusColor,
                background: activity.statusBackground,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActivitySummary extends StatelessWidget {
  const _ActivitySummary({required this.activity});

  final _ActivityEntry activity;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppColors.csunRed.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(
            activity.icon,
            color: AppPalette.of(context).accent,
            size: 19,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                activity.title,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppPalette.of(context).ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                activity.detail,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ActivityPill extends StatelessWidget {
  const _ActivityPill({
    required this.label,
    this.foreground = AppColors.csunRed,
    this.background = const Color(0xFFFFE7EA),
  });

  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

/// Display model for one table row (built from a Firestore [ActivityEntry]).
class _ActivityEntry {
  const _ActivityEntry({
    required this.title,
    required this.detail,
    required this.status,
    required this.timestamp,
    required this.icon,
    required this.statusColor,
    required this.statusBackground,
  });

  final String title;
  final String detail;
  final String status;
  final String timestamp;
  final IconData icon;
  final Color statusColor;
  final Color statusBackground;
}

class _ActivityPageButton extends StatelessWidget {
  const _ActivityPageButton({
    this.label,
    this.icon,
    this.active = false,
    this.onPressed,
  });

  final String? label;
  final IconData? icon;
  final bool active;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 5),
      child: SizedBox(
        width: 28,
        height: 28,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: Size.zero,
            backgroundColor: active
                ? AppColors.csunRed
                : AppPalette.of(context).surface,
            foregroundColor: active ? Colors.white : AppPalette.of(context).ink,
            side: BorderSide(color: AppPalette.of(context).border),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(5),
            ),
          ),
          child: icon != null
              ? Icon(icon, size: 16)
              : Text(
                  label!,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
      ),
    );
  }
}
