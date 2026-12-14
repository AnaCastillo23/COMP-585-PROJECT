import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/loan.dart';
import '../../services/equipment_service.dart';
import '../../services/loan_service.dart';
import 'lending_dialogs.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatDate(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

class CheckoutsScreen extends StatefulWidget {
  const CheckoutsScreen({
    super.key,
    this.equipmentService,
    this.loanService,
    this.initialUnitId,
    this.focusLoanId,
  });

  final EquipmentService? equipmentService;
  final StaffLendingService? loanService;
  final String? initialUnitId;
  final String? focusLoanId;

  @override
  State<CheckoutsScreen> createState() => _CheckoutsScreenState();
}

class _CheckoutsScreenState extends State<CheckoutsScreen> {
  static const _allLoans = 'All active loans';
  static const _overdueOnly = 'Overdue only';
  static const _pageSize = 5;

  late final EquipmentService _equipment =
      widget.equipmentService ?? FirestoreEquipmentService();
  late final StaffLendingService _loans = widget.loanService ?? LoanService();

  // Created once so typing in the search box doesn't restart the stream.
  late final Stream<List<Loan>> _stream = _loans.watchActiveLoans();

  late final _searchController = TextEditingController(
    text: widget.initialUnitId,
  );
  String _filter = _allLoans;
  int _page = 0;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<Loan> _applyFilters(List<Loan> all) {
    final q = _searchController.text.trim().toLowerCase();

    final list = all.where((loan) {
      final matchesFilter = _filter == _allLoans || loan.isOverdue;
      final matchesSearch =
          q.isEmpty ||
          loan.studentName.toLowerCase().contains(q) ||
          loan.studentId.contains(q) ||
          loan.equipmentName.toLowerCase().contains(q) ||
          loan.unitId.toLowerCase().contains(q);
      return matchesFilter && matchesSearch;
    }).toList();

    // Soonest due first, so overdue loans float to the top.
    list.sort((a, b) => a.dueAt.compareTo(b.dueAt));
    return list;
  }

  void _updateFilter(VoidCallback update) {
    setState(() {
      update();
      _page = 0;
    });
  }

  void _clearFilters() => _updateFilter(() {
    _searchController.clear();
    _filter = _allLoans;
  });

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _newCheckout() async {
    final done = await showNewCheckoutDialog(
      context: context,
      equipmentService: _equipment,
      loans: _loans,
    );
    if (done == true && mounted) _showMessage('Checkout created');
  }

  Future<void> _quickReturn() =>
      showQuickReturnFlow(context: context, loans: _loans);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<List<Loan>>(
        stream: _stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Could not load checkouts.\n${snapshot.error}'),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final all = snapshot.data!;
          final filtered = _applyFilters(all);
          final focusedLoan = filtered
              .where((loan) => loan.id == widget.focusLoanId && loan.isActive)
              .firstOrNull;
          final overdueCount = all.where((l) => l.isOverdue).length;

          final pageCount = filtered.isEmpty
              ? 1
              : (filtered.length / _pageSize).ceil();
          final page = _page.clamp(0, pageCount - 1);
          final start = page * _pageSize;
          final end = (start + _pageSize).clamp(0, filtered.length);
          final pageItems = filtered.sublist(start, end);

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Checkouts',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  '${all.length} active loan${all.length == 1 ? '' : 's'}'
                  '${overdueCount > 0 ? ' • $overdueCount overdue' : ''}',
                  style: TextStyle(color: AppPalette.of(context).muted),
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _newCheckout,
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('New checkout'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.csunRed,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: focusedLoan == null
                          ? _quickReturn
                          : () => showQuickReturnFlow(
                              context: context,
                              loans: _loans,
                              initialLoan: focusedLoan,
                            ),
                      icon: const Icon(Icons.assignment_return, size: 16),
                      label: Text(
                        focusedLoan == null
                            ? 'New Return'
                            : 'Return ${focusedLoan.unitId}',
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _CheckoutFilters(
                  searchController: _searchController,
                  selectedFilter: _filter,
                  filters: const [_allLoans, _overdueOnly],
                  onSearchChanged: (_) => _updateFilter(() {}),
                  onFilterChanged: (v) => _updateFilter(() => _filter = v!),
                  onClear: _clearFilters,
                ),
                const SizedBox(height: 18),
                if (all.isEmpty)
                  const _EmptyState()
                else if (filtered.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: Text('No loans match your filters.')),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) => _CheckoutTable(
                      loans: pageItems,
                      isWide: constraints.maxWidth >= 700,
                    ),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      'Showing ${pageItems.length} of ${filtered.length} loans',
                      style: TextStyle(
                        color: AppPalette.of(context).muted,
                        fontSize: 12,
                      ),
                    ),
                    Wrap(
                      children: [
                        _PageButton(
                          icon: Icons.chevron_left,
                          onPressed: page > 0
                              ? () => setState(() => _page = page - 1)
                              : null,
                        ),
                        for (var i = 0; i < pageCount; i++)
                          _PageButton(
                            label: '${i + 1}',
                            active: i == page,
                            onPressed: () => setState(() => _page = i),
                          ),
                        _PageButton(
                          icon: Icons.chevron_right,
                          onPressed: page < pageCount - 1
                              ? () => setState(() => _page = page + 1)
                              : null,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ───────────────────────── Filters ─────────────────────────

class _CheckoutFilters extends StatelessWidget {
  const _CheckoutFilters({
    required this.searchController,
    required this.selectedFilter,
    required this.filters,
    required this.onSearchChanged,
    required this.onFilterChanged,
    required this.onClear,
  });

  final TextEditingController searchController;
  final String selectedFilter;
  final List<String> filters;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String?> onFilterChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final search = TextField(
      controller: searchController,
      onChanged: onSearchChanged,
      decoration: InputDecoration(
        hintText: 'Search student, student ID, item, or unit ID',
        prefixIcon: Icon(Icons.search, size: 20),
        contentPadding: EdgeInsets.symmetric(horizontal: 12),
        suffixIcon: searchController.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  searchController.clear();
                  onSearchChanged('');
                },
              ),
      ),
    );
    final dropdown = DropdownButtonFormField<String>(
      key: ValueKey(selectedFilter),
      initialValue: selectedFilter,
      isExpanded: true,
      decoration: const InputDecoration(
        contentPadding: EdgeInsets.symmetric(horizontal: 12),
      ),
      items: [
        for (final f in filters) DropdownMenuItem(value: f, child: Text(f)),
      ],
      onChanged: onFilterChanged,
    );
    final clear = TextButton(
      onPressed: onClear,
      style: TextButton.styleFrom(
        foregroundColor: AppPalette.of(context).softActionForeground,
        backgroundColor: AppPalette.of(context).softActionBackground,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: const StadiumBorder(),
      ),
      child: const Text('Clear filters'),
    );

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        border: Border.all(color: AppPalette.of(context).border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 760) {
            return Row(
              children: [
                Expanded(flex: 3, child: search),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: dropdown),
                const SizedBox(width: 10),
                clear,
              ],
            );
          }
          return Column(
            children: [
              search,
              const SizedBox(height: 10),
              dropdown,
              const SizedBox(height: 6),
              Align(alignment: Alignment.centerRight, child: clear),
            ],
          );
        },
      ),
    );
  }
}

// ───────────────────────── Table ─────────────────────────

class _CheckoutTable extends StatelessWidget {
  const _CheckoutTable({required this.loans, required this.isWide});

  final List<Loan> loans;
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
          if (isWide) const _CheckoutHeader(),
          if (isWide) Divider(height: 1, color: AppPalette.of(context).border),
          for (var i = 0; i < loans.length; i++) ...[
            isWide
                ? _CheckoutWideRow(loan: loans[i])
                : _CheckoutCompactRow(loan: loans[i]),
            if (i != loans.length - 1)
              Divider(height: 1, color: AppPalette.of(context).border),
          ],
        ],
      ),
    );
  }
}

class _CheckoutHeader extends StatelessWidget {
  const _CheckoutHeader();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          Expanded(flex: 4, child: _HeaderLabel('STUDENT')),
          Expanded(flex: 4, child: _HeaderLabel('EQUIPMENT')),
          Expanded(flex: 2, child: _HeaderLabel('DUE')),
          Expanded(flex: 2, child: _HeaderLabel('STATUS')),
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

class _TwoLine extends StatelessWidget {
  const _TwoLine({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          title,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppPalette.of(context).ink,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          subtitle,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: AppPalette.of(context).muted, fontSize: 11),
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.loan});

  final Loan loan;

  @override
  Widget build(BuildContext context) {
    final overdue = loan.isOverdue;
    return _Pill(
      label: overdue ? 'Overdue' : 'Checked out',
      foreground: overdue ? AppColors.csunRed : const Color(0xFF1377C9),
      background: overdue ? const Color(0xFFFFE0E4) : const Color(0xFFDCEEFF),
    );
  }
}

class _CheckoutWideRow extends StatelessWidget {
  const _CheckoutWideRow({required this.loan});

  final Loan loan;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 72,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: _TwoLine(
                title: loan.studentName,
                subtitle: 'ID ${loan.studentId}',
              ),
            ),
            Expanded(
              flex: 4,
              child: _TwoLine(title: loan.equipmentName, subtitle: loan.unitId),
            ),
            Expanded(
              flex: 2,
              child: Text(
                _formatDate(loan.dueAt),
                style: TextStyle(
                  color: AppPalette.of(context).muted,
                  fontSize: 12,
                ),
              ),
            ),
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _StatusPill(loan: loan),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CheckoutCompactRow extends StatelessWidget {
  const _CheckoutCompactRow({required this.loan});

  final Loan loan;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _TwoLine(
            title: '${loan.equipmentName} • ${loan.unitId}',
            subtitle: '${loan.studentName} (ID ${loan.studentId})',
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _StatusPill(loan: loan),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Due ${_formatDate(loan.dueAt)}',
                  style: TextStyle(
                    color: AppPalette.of(context).muted,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.foreground,
    required this.background,
  });

  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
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
    );
  }
}

class _PageButton extends StatelessWidget {
  const _PageButton({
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

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: AppPalette.of(context).surface,
        border: Border.all(color: AppPalette.of(context).border),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Column(
        children: [
          Icon(
            Icons.assignment_return_outlined,
            size: 44,
            color: AppPalette.of(context).muted,
          ),
          const SizedBox(height: 12),
          Text(
            'Nothing checked out',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Start a checkout to see active loans here.',
            style: TextStyle(color: AppPalette.of(context).muted),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
