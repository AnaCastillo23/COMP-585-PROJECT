import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/user_display.dart';
import '../models/account_profile.dart';
import '../models/loan.dart';
import '../models/rental_focus.dart';
import '../models/user_role.dart';
import '../screens/profile_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/staff/checkout_screen.dart';
import '../screens/staff/manage_equipment_screen.dart';
import '../screens/staff/staff_dashboard.dart';
import '../screens/student/equipment_catalog.dart';
import '../screens/student/my_rentals.dart';
import '../screens/student/student_dashboard.dart';
import '../screens/student/tutorial_screen.dart';
import '../services/account_profile_service.dart';
import '../services/equipment_service.dart';
import '../services/firestore_reservation_service.dart';
import '../services/lending_notification_dismissal_store.dart';
import '../services/lending_notifications.dart';
import '../services/loan_service.dart';
import 'lending_notification_center.dart';
import 'profile_avatar.dart';

enum _AccountAction { profile, settings, signOut }

class ResponsiveAppShell extends StatefulWidget {
  const ResponsiveAppShell({
    super.key,
    required this.initialRole,
    required this.profile,
    required this.profiles,
    required this.onSignOut,
  });

  final UserRole initialRole;
  final AccountProfile profile;
  final AccountProfileService profiles;
  final VoidCallback onSignOut;

  @override
  State<ResponsiveAppShell> createState() => _ResponsiveAppShellState();
}

class _ResponsiveAppShellState extends State<ResponsiveAppShell> {
  final _feed = ValueNotifier<AsyncSnapshot<List<LendingUpdate>>>(
    const AsyncSnapshot.waiting(),
  );
  late final Stream<List<Loan>> _studentLoanStream;
  late final StreamSubscription<List<LendingUpdate>> _feedSubscription;
  late final StreamSubscription<LendingNotificationDismissals>
  _dismissalSubscription;
  late final _dismissalStore = LendingNotificationDismissalStore(_uid);
  late final FirestoreEquipmentService _studentEquipment;
  List<LendingUpdate>? _currentUpdates;
  LendingNotificationDismissals _savedDismissals =
      const LendingNotificationDismissals();
  final _localDismissals = <String>{};
  DateTime? _localClearThrough;
  bool _dismissalsLoaded = false;
  bool _clearingNotifications = false;
  int _selectedIndex = 0;
  String? _checkoutUnitId;
  String? _checkoutLoanId;
  Object? _checkoutFocus;
  RentalFocus? _rentalFocus;
  Object? _rentalFocusRequest;
  _AccountAction? _accountPage;
  bool _showNotifications = false;
  bool _mobileNotificationsOpen = false;
  bool _historyOpen = false;
  bool _tutorialScheduled = false;
  bool _markingRead = false;
  DateTime? _localSeenThrough;

  UserRole get _role => widget.initialRole;
  String get _uid => widget.profile.uid;
  DateTime? get _seenThrough {
    final saved = widget.profile.notificationsSeenThrough;
    final local = _localSeenThrough;
    return saved == null || (local != null && local.isAfter(saved))
        ? local
        : saved;
  }

  @override
  void initState() {
    super.initState();
    final loans = LoanService();
    final holds = FirestoreReservationService.shared;
    _studentEquipment = FirestoreEquipmentService(
      includeReservationHolds: true,
    );
    _studentLoanStream = _role == UserRole.student
        ? loans.watchStudentLoans(_uid)
        : const Stream<List<Loan>>.empty();
    _dismissalSubscription = _dismissalStore.watch().listen(
      (dismissals) {
        if (!mounted) return;
        _savedDismissals = dismissals;
        _dismissalsLoaded = true;
        _refreshNotificationFeed();
      },
      onError: (Object _) {
        if (!mounted) return;
        // Keep the original feed usable if dismissal preferences fail to load.
        _dismissalsLoaded = true;
        _refreshNotificationFeed();
      },
    );
    _feedSubscription =
        watchLendingUpdates(
          role: _role,
          loans: _role == UserRole.staff
              ? loans.watchActiveLoans()
              : loans.watchStudentLoans(_uid),
          holds: _role == UserRole.staff
              ? holds.watchAllReservations()
              : holds.watchReservationsForStudent(_uid),
        ).listen(
          (updates) {
            if (!mounted) return;
            _currentUpdates = updates;
            _refreshNotificationFeed();
          },
          onError: (Object error, StackTrace stack) {
            if (!mounted || _currentUpdates != null) return;
            _feed.value = AsyncSnapshot.withError(
              ConnectionState.active,
              error,
              stack,
            );
          },
        );
    _scheduleTutorial();
  }

  @override
  void didUpdateWidget(covariant ResponsiveAppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scheduleTutorial();
    if (!oldWidget.profile.loaded &&
        widget.profile.loaded &&
        _notificationCenterOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _notificationCenterOpen) unawaited(_markRead());
      });
    }
  }

  bool get _notificationCenterOpen =>
      _showNotifications || _mobileNotificationsOpen || _historyOpen;

  void _scheduleTutorial() {
    if (_tutorialScheduled ||
        !widget.profile.loaded ||
        widget.profile.tutorialVersion >= currentTutorialVersion) {
      return;
    }
    _tutorialScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_replayTutorial());
    });
  }

  Future<void> _replayTutorial() async {
    _tutorialScheduled = true;
    await showTutorial(context, role: _role);
    if (!mounted ||
        !widget.profile.loaded ||
        widget.profile.tutorialVersion >= currentTutorialVersion) {
      return;
    }
    try {
      await widget.profiles.markTutorialSeen(currentTutorialVersion);
    } catch (_) {
      // The walkthrough is still useful when the account cannot sync.
    }
  }

  @override
  void dispose() {
    unawaited(_feedSubscription.cancel());
    unawaited(_dismissalSubscription.cancel());
    _feed.dispose();
    super.dispose();
  }

  List<_Destination> get _destinations => _role == UserRole.student
      ? const [
          _Destination('Dashboard', Icons.dashboard_outlined, Icons.dashboard),
          _Destination('Browse', Icons.search, Icons.search),
          _Destination(
            'My Rentals',
            Icons.assignment_outlined,
            Icons.assignment,
          ),
        ]
      : const [
          _Destination('Dashboard', Icons.dashboard_outlined, Icons.dashboard),
          _Destination(
            'Inventory',
            Icons.inventory_2_outlined,
            Icons.inventory_2,
          ),
          _Destination(
            'Checkouts / Returns',
            Icons.qr_code_scanner,
            Icons.qr_code_scanner,
          ),
        ];

  void _selectDestination(
    int index, {
    String? unitId,
    String? loanId,
    RentalFocus? rentalFocus,
  }) => setState(() {
    _selectedIndex = index;
    _checkoutUnitId = unitId;
    _checkoutLoanId = loanId;
    _checkoutFocus = unitId == null ? null : Object();
    _rentalFocus = rentalFocus;
    _rentalFocusRequest = rentalFocus == null ? null : Object();
    _accountPage = null;
    _showNotifications = false;
  });

  Widget _selectedScreen() {
    final profile = widget.profile;
    if (_accountPage == _AccountAction.profile) {
      return ProfileScreen(
        role: _role,
        profile: profile,
        onSave: widget.profiles.savePresentation,
        onReplayTutorial: _replayTutorial,
      );
    }
    if (_accountPage == _AccountAction.settings) {
      return SettingsScreen(
        role: _role,
        profile: profile,
        onAppearanceChanged: widget.profiles.saveAppearance,
        onReplayTutorial: _replayTutorial,
      );
    }

    if (_role == UserRole.student) {
      return switch (_selectedIndex) {
        1 => EquipmentCatalogScreen(
          studentUid: _uid,
          equipmentService: _studentEquipment,
          reservationService: FirestoreReservationService.shared,
        ),
        2 => MyRentalsScreen(
          studentUid: _uid,
          reservationService: FirestoreReservationService.shared,
          focus: _rentalFocus,
          focusRequest: _rentalFocusRequest,
        ),
        _ => StudentDashboardScreen(
          onBrowseAll: () => _selectDestination(1),
          onOpenRental: (focus) => _selectDestination(2, rentalFocus: focus),
          reservationService: FirestoreReservationService.shared,
          equipmentService: _studentEquipment,
          studentUid: _uid,
          loanStream: _studentLoanStream,
          userName: profile.name,
        ),
      };
    }

    return switch (_selectedIndex) {
      1 => const ManageEquipmentScreen(),
      2 => CheckoutsScreen(
        key: ValueKey(_checkoutFocus),
        initialUnitId: _checkoutUnitId,
        focusLoanId: _checkoutLoanId,
      ),
      _ => StaffDashboardScreen(userName: profile.name),
    };
  }

  Future<void> _signOut() async {
    try {
      await FirebaseAuth.instance.signOut();
      if (mounted) widget.onSignOut();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not sign out. Please try again.'),
          ),
        );
      }
    }
  }

  void _handleAccountAction(_AccountAction action) {
    if (action == _AccountAction.signOut) {
      unawaited(_signOut());
    } else {
      setState(() {
        _accountPage = action;
        _showNotifications = false;
      });
    }
  }

  void _refreshNotificationFeed() {
    final updates = _currentUpdates;
    if (updates == null || !_dismissalsLoaded) return;
    final localCutoff = _localClearThrough;
    _feed.value = AsyncSnapshot.withData(ConnectionState.active, [
      for (final update in updates)
        if ((localCutoff == null || update.at.isAfter(localCutoff)) &&
            !_localDismissals.contains(update.dismissalKey) &&
            !_savedDismissals.hides(update))
          update,
    ]);
    if (_notificationCenterOpen) unawaited(_markRead());
  }

  Future<void> _dismissNotification(LendingUpdate update) async {
    final key = update.dismissalKey;
    if (!_localDismissals.add(key)) return;
    _refreshNotificationFeed();
    try {
      await _dismissalStore.dismiss(update);
    } catch (_) {
      if (!mounted) return;
      _localDismissals.remove(key);
      _refreshNotificationFeed();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not clear this notification.')),
      );
    }
  }

  Future<void> _clearNotifications() async {
    final items = _feed.value.data;
    if (_clearingNotifications || items == null || items.isEmpty) return;

    // Only clear through the latest event shown now. Updates arriving after
    // the click still appear, even if the write takes a moment.
    final previous = _localClearThrough;
    final cutoff = items.first.at;
    _clearingNotifications = true;
    _localClearThrough = cutoff;
    _refreshNotificationFeed();
    try {
      await _dismissalStore.clearThrough(cutoff);
    } catch (_) {
      if (!mounted) return;
      _localClearThrough = previous;
      _refreshNotificationFeed();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not clear notifications.')),
      );
    } finally {
      _clearingNotifications = false;
    }
  }

  Future<void> _markRead() async {
    final items = _feed.value.data;
    if (_markingRead ||
        !widget.profile.loaded ||
        items == null ||
        items.isEmpty) {
      return;
    }
    final latest = items.first.at;
    if (_seenThrough case final seen? when !latest.isAfter(seen)) return;

    final previous = _localSeenThrough;
    _markingRead = true;
    setState(() => _localSeenThrough = latest);
    try {
      await widget.profiles.markNotificationsSeen(latest);
    } catch (_) {
      if (mounted) {
        setState(() => _localSeenThrough = previous);
      }
      return;
    } finally {
      _markingRead = false;
    }
    if (mounted && _notificationCenterOpen) unawaited(_markRead());
  }

  void _toggleNotifications() {
    setState(() => _showNotifications = !_showNotifications);
    if (_showNotifications) unawaited(_markRead());
  }

  Future<void> _showMobileNotifications() async {
    _mobileNotificationsOpen = true;
    unawaited(_markRead());
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: LendingNotificationsPanel(
          feed: _feed,
          isBottomSheet: true,
          onSeeMore: () => Navigator.of(sheetContext).pop(true),
          onOpen: (update) => Navigator.of(sheetContext).pop(update),
          onDismiss: _dismissNotification,
          onClearAll: _clearNotifications,
        ),
      ),
    );
    _mobileNotificationsOpen = false;
    if (!mounted) return;
    if (result == true) {
      await _showNotificationHistory();
    } else if (result is LendingUpdate) {
      await _openUpdate(result);
    }
  }

  Future<void> _showNotificationHistory() async {
    if (_showNotifications) setState(() => _showNotifications = false);
    _historyOpen = true;
    unawaited(_markRead());
    final update = await showDialog<LendingUpdate>(
      context: context,
      builder: (_) => LendingNotificationHistory(
        feed: _feed,
        onDismiss: _dismissNotification,
        onClearAll: _clearNotifications,
      ),
    );
    _historyOpen = false;
    if (mounted && update != null) await _openUpdate(update);
  }

  Future<void> _openUpdate(LendingUpdate update) async {
    if (_role == UserRole.student) {
      _selectDestination(2, rentalFocus: update.studentRentalFocus);
    } else if (update.kind == LendingUpdateKind.pendingPickup) {
      _selectDestination(0);
      await openStaffReservations(
        context: context,
        equipmentService: FirestoreEquipmentService(),
        reservationService: FirestoreReservationService.shared,
        loans: LoanService(),
        initialUnitId: update.unitId,
      );
    } else {
      _selectDestination(2, unitId: update.unitId, loanId: update.loanId);
    }
  }

  Widget _bell(VoidCallback onTap) => ValueListenableBuilder(
    valueListenable: _feed,
    builder: (context, snapshot, _) => LendingNotificationBell(
      unread: unreadLendingUpdates(snapshot.data ?? const [], _seenThrough),
      onPressed: onTap,
    ),
  );

  Widget _accountMenu({required bool compact}) => _AccountMenu(
    profile: widget.profile,
    role: _role,
    compact: compact,
    onAction: _handleAccountAction,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth >= 900
        ? _buildDesktop(context)
        : _buildMobile(context),
  );

  Widget _buildDesktop(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: Row(
        children: [
          _DesktopSidebar(
            destinations: _destinations,
            selectedIndex: _accountPage != null ? null : _selectedIndex,
            onSelected: _selectDestination,
          ),
          Expanded(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Column(
                  children: [
                    Container(
                      height: 76,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        border: Border(
                          bottom: BorderSide(color: colors.outlineVariant),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Spacer(),
                          _bell(_toggleNotifications),
                          const SizedBox(width: 8),
                          _accountMenu(compact: false),
                        ],
                      ),
                    ),
                    Expanded(child: _selectedScreen()),
                  ],
                ),
                if (_showNotifications) ...[
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _toggleNotifications,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: 0.10),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 68,
                    right: 24,
                    child: LendingNotificationsPanel(
                      feed: _feed,
                      onSeeMore: _showNotificationHistory,
                      onOpen: _openUpdate,
                      onDismiss: _dismissNotification,
                      onClearAll: _clearNotifications,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobile(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          color: AppColors.csunRed,
          child: const Text(
            'CSUN',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
        ),
        actions: [
          _bell(_showMobileNotifications),
          _accountMenu(compact: true),
          const SizedBox(width: 8),
        ],
      ),
      body: _selectedScreen(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _selectDestination,
        destinations: [
          for (final destination in _destinations)
            NavigationDestination(
              icon: Icon(destination.icon),
              selectedIcon: Icon(destination.selectedIcon),
              label: destination.label,
            ),
        ],
      ),
    );
  }
}

class _AccountMenu extends StatelessWidget {
  const _AccountMenu({
    required this.profile,
    required this.role,
    required this.compact,
    required this.onAction,
  });

  final AccountProfile profile;
  final UserRole role;
  final bool compact;
  final ValueChanged<_AccountAction> onAction;

  @override
  Widget build(BuildContext context) {
    final avatar = ProfileAvatar(
      name: profile.name,
      photo: profile.photo,
      radius: compact ? 17 : 20,
    );
    return PopupMenuButton<_AccountAction>(
      tooltip: 'Account menu',
      offset: const Offset(0, 48),
      onSelected: onAction,
      itemBuilder: (context) => [
        for (final (value, icon, label) in const [
          (_AccountAction.profile, Icons.person_outline, 'Profile'),
          (_AccountAction.settings, Icons.settings_outlined, 'Settings'),
          (_AccountAction.signOut, Icons.logout, 'Log out'),
        ])
          PopupMenuItem(
            value: value,
            child: Row(
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 12),
                Text(label),
              ],
            ),
          ),
      ],
      child: compact
          ? SizedBox(width: 48, height: 48, child: Center(child: avatar))
          : Row(
              children: [
                avatar,
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 176),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        shortName(profile.name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        role.label,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<_Destination> destinations;
  final int? selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 108,
      child: ColoredBox(
        color: AppColors.charcoal,
        child: SafeArea(
          child: Column(
            children: [
              Container(
                height: 86,
                color: AppColors.csunRed,
                alignment: Alignment.center,
                child: const Text(
                  'CSUN',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              for (var index = 0; index < destinations.length; index++)
                _SidebarItem(
                  destination: destinations[index],
                  selected: selectedIndex == index,
                  onTap: () => onSelected(index),
                ),
              const Spacer(),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : const Color(0xFFD3D3D3);

    return Material(
      color: selected
          ? Colors.white.withValues(alpha: 0.1)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: selected ? AppColors.csunRed : Colors.transparent,
                width: 4,
              ),
            ),
          ),
          child: Column(
            children: [
              Icon(
                selected ? destination.selectedIcon : destination.icon,
                color: color,
                size: 25,
              ),
              const SizedBox(height: 6),
              Text(
                destination.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
