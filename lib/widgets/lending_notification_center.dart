import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../services/lending_notifications.dart';

typedef LendingFeed = ValueListenable<AsyncSnapshot<List<LendingUpdate>>>;

class LendingNotificationBell extends StatelessWidget {
  const LendingNotificationBell({
    super.key,
    required this.unread,
    required this.onPressed,
  });

  final int unread;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: unread == 0 ? 'Notifications' : 'Notifications ($unread unread)',
    icon: ExcludeSemantics(
      child: Badge.count(
        count: unread,
        maxCount: 99,
        isLabelVisible: unread > 0,
        child: const Icon(Icons.notifications_outlined),
      ),
    ),
  );
}

class LendingNotificationsPanel extends StatelessWidget {
  const LendingNotificationsPanel({
    super.key,
    required this.feed,
    required this.onSeeMore,
    required this.onOpen,
    this.onDismiss,
    this.onClearAll,
    this.isBottomSheet = false,
  });

  final LendingFeed feed;
  final VoidCallback onSeeMore;
  final ValueChanged<LendingUpdate> onOpen;
  final ValueChanged<LendingUpdate>? onDismiss;
  final VoidCallback? onClearAll;
  final bool isBottomSheet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 4,
      color: theme.colorScheme.surface,
      borderRadius: isBottomSheet
          ? const BorderRadius.vertical(top: Radius.circular(18))
          : BorderRadius.circular(12),
      child: SizedBox(
        width: isBottomSheet ? double.infinity : 340,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.53,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Notifications', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                const Divider(height: 1),
                Flexible(
                  child: _UpdatesList(
                    feed: feed,
                    onOpen: onOpen,
                    onDismiss: onDismiss,
                    limit: 3,
                  ),
                ),
                const Divider(height: 16),
                OverflowBar(
                  alignment: onClearAll == null
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.end,
                  spacing: 8,
                  overflowSpacing: 4,
                  children: [
                    TextButton(
                      onPressed: onSeeMore,
                      child: const Text('See More'),
                    ),
                    if (onClearAll case final clear?)
                      _ClearNotificationsButton(feed: feed, onPressed: clear),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LendingNotificationHistory extends StatefulWidget {
  const LendingNotificationHistory({
    super.key,
    required this.feed,
    this.onDismiss,
    this.onClearAll,
  });

  final LendingFeed feed;
  final ValueChanged<LendingUpdate>? onDismiss;
  final VoidCallback? onClearAll;

  @override
  State<LendingNotificationHistory> createState() =>
      _LendingNotificationHistoryState();
}

class _LendingNotificationHistoryState
    extends State<LendingNotificationHistory> {
  String _query = '';
  String _period = 'All';

  bool _matches(LendingUpdate update) {
    final age = update.ageInHours(DateTime.now());
    final matchesDate = switch (_period) {
      'Today' => age < 24,
      'Last 7 days' => age < 7 * 24,
      'Last 30 days' => age < 30 * 24,
      'Older than 30 days' => age >= 30 * 24,
      _ => true,
    };
    return matchesDate &&
        '${update.title} ${update.message}'.toLowerCase().contains(_query);
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'All notifications',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            TextField(
              onChanged: (query) =>
                  setState(() => _query = query.trim().toLowerCase()),
              decoration: const InputDecoration(
                hintText: 'Search notifications',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 8,
                children: [
                  for (final filter in const [
                    'All',
                    'Today',
                    'Last 7 days',
                    'Last 30 days',
                    'Older than 30 days',
                  ])
                    ChoiceChip(
                      label: Text(filter),
                      selected: filter == _period,
                      onSelected: (_) => setState(() => _period = filter),
                    ),
                ],
              ),
            ),
            Flexible(
              child: _UpdatesList(
                feed: widget.feed,
                filter: _matches,
                onOpen: (update) => Navigator.of(context).pop(update),
                onDismiss: widget.onDismiss,
              ),
            ),
            if (widget.onClearAll case final clear?) ...[
              const Divider(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: _ClearNotificationsButton(
                  feed: widget.feed,
                  onPressed: clear,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _ClearNotificationsButton extends StatelessWidget {
  const _ClearNotificationsButton({
    required this.feed,
    required this.onPressed,
  });

  final LendingFeed feed;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: feed,
    builder: (context, snapshot, _) => FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.csunRed,
        foregroundColor: Colors.white,
      ),
      onPressed: snapshot.data?.isNotEmpty == true ? onPressed : null,
      child: const Text('Clear All'),
    ),
  );
}

class _UpdatesList extends StatelessWidget {
  const _UpdatesList({
    required this.feed,
    required this.onOpen,
    this.onDismiss,
    this.filter,
    this.limit,
  });

  final LendingFeed feed;
  final ValueChanged<LendingUpdate> onOpen;
  final ValueChanged<LendingUpdate>? onDismiss;
  final bool Function(LendingUpdate)? filter;
  final int? limit;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: feed,
    builder: (context, snapshot, _) {
      if (snapshot.hasError) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text('Could not load equipment updates.'),
        );
      }
      if (!snapshot.hasData) return const LinearProgressIndicator();
      Iterable<LendingUpdate> items = snapshot.data!;
      if (filter case final matches?) items = items.where(matches);
      if (limit case final cap?) items = items.take(cap);
      final visible = items.toList();
      if (visible.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            snapshot.data!.isEmpty
                ? 'No equipment updates right now.'
                : 'No notifications match your filters.',
          ),
        );
      }
      final now = DateTime.now();
      return ListView.separated(
        primary: false,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: visible.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final update = visible[index];
          final icon = switch (update.kind) {
            LendingUpdateKind.pendingPickup => Icons.event_available_outlined,
            LendingUpdateKind.dueSoon ||
            LendingUpdateKind.overdue => Icons.assignment_return_outlined,
            LendingUpdateKind.returned => Icons.assignment_turned_in_outlined,
          };
          final dismiss = onDismiss;
          return ListTile(
            key: ValueKey(update.dismissalKey),
            contentPadding: EdgeInsets.zero,
            leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
            title: Text(
              update.title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text('${update.message}\n${update.ageLabel(now)}'),
            trailing: dismiss == null
                ? const Icon(Icons.chevron_right)
                : IconButton(
                    tooltip: 'Clear notification',
                    onPressed: () => dismiss(update),
                    icon: const Icon(Icons.delete_outline),
                  ),
            onTap: () => onOpen(update),
          );
        },
      );
    },
  );
}
