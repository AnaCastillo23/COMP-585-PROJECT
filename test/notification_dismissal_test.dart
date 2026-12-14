import 'package:comp_585_project/core/theme/app_theme.dart';
import 'package:comp_585_project/models/reservation.dart';
import 'package:comp_585_project/models/user_role.dart';
import 'package:comp_585_project/services/lending_notifications.dart';
import 'package:comp_585_project/widgets/lending_notification_center.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a dismissal belongs to an event, not an equipment tag or loan', () {
    final now = DateTime.utc(2026, 12, 13, 10);
    LendingUpdate alert(LendingUpdateKind kind, DateTime at) => LendingUpdate(
      kind: kind,
      title: 'Equipment update',
      message: 'Camera · EQ-1001',
      at: at,
      unitId: 'EQ-1001',
    );
    final pickup = alert(LendingUpdateKind.pendingPickup, now);
    final replacement = alert(
      LendingUpdateKind.pendingPickup,
      now.add(const Duration(days: 1)),
    );
    final due = alert(LendingUpdateKind.dueSoon, now);
    final overdue = alert(LendingUpdateKind.overdue, now);
    final one = LendingNotificationDismissals(
      keys: {pickup.dismissalKey, due.dismissalKey},
    );
    expect(one.hides(alert(LendingUpdateKind.pendingPickup, now)), isTrue);
    expect(one.hides(replacement), isFalse);
    expect(one.hides(due), isTrue);
    expect(one.hides(overdue), isFalse);
    expect(const LendingNotificationDismissals().hides(pickup), isFalse);
    final cleared = LendingNotificationDismissals(clearedThrough: now);
    expect(cleared.hides(pickup), isTrue);
    expect(cleared.hides(due), isTrue);
    expect(cleared.hides(replacement), isFalse);
    expect(
      unreadLendingUpdates(
        [
          pickup,
          replacement,
          due,
        ].where((item) => !cleared.hides(item)).toList(),
        null,
      ),
      1,
    );
  });

  for (final role in UserRole.values) {
    testWidgets('${role.name} can discard one or all notices from the bell', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(
        role == UserRole.student ? const Size(360, 720) : const Size(1100, 760),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime.now();
      final updates = buildLendingUpdates(
        role: role,
        loans: [],
        now: now,
        holds: [
          for (var i = 1; i <= 5; i++)
            Reservation.create(
              id: 'EQ-100$i',
              studentUid: 'student',
              equipmentId: 'type-$i',
              equipmentName: 'Sample item $i',
              reservedAt: now.subtract(Duration(minutes: i)),
            ),
        ],
      );
      final feed = ValueNotifier(
        AsyncSnapshot.withData(ConnectionState.active, updates),
      );
      addTearDown(feed.dispose);
      LendingUpdate? opened;
      LendingUpdate? dismissed;
      int? clearedCount;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: LendingNotificationsPanel(
                feed: feed,
                isBottomSheet: role == UserRole.student,
                onSeeMore: () {},
                onOpen: (update) => opened = update,
                onDismiss: (update) {
                  dismissed = update;
                  feed.value = AsyncSnapshot.withData(ConnectionState.active, [
                    for (final current in feed.value.data!)
                      if (current.dismissalKey != update.dismissalKey) current,
                  ]);
                },
                onClearAll: () {
                  clearedCount = feed.value.data!.length;
                  feed.value = const AsyncSnapshot.withData(
                    ConnectionState.active,
                    [],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.ancestor(
        of: find.textContaining('Sample item 1'),
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byTooltip('Clear notification'),
        ),
      );
      await tester.pumpAndSettle();
      expect(dismissed, same(updates.first));
      expect(opened, isNull);
      expect(find.textContaining('Sample item 1'), findsNothing);
      expect(find.textContaining('Sample item 2'), findsOneWidget);

      final clearButton = find.widgetWithText(FilledButton, 'Clear All');
      expect(
        tester
            .widget<FilledButton>(clearButton)
            .style!
            .backgroundColor!
            .resolve({}),
        AppColors.csunRed,
      );
      await tester.tap(clearButton);
      await tester.pumpAndSettle();
      expect(
        clearedCount,
        4,
      ); // Includes notifications beyond the three-row preview.
      expect(find.text('No equipment updates right now.'), findsOneWidget);
      expect(tester.widget<FilledButton>(clearButton).onPressed, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Clear All in history also clears notices outside its search', (
    tester,
  ) async {
    final now = DateTime.now();
    final feed = ValueNotifier(
      AsyncSnapshot.withData(ConnectionState.active, [
        LendingUpdate(
          kind: LendingUpdateKind.returned,
          title: 'Rental returned',
          message: 'Camera',
          loanId: 'camera-loan',
          at: now,
        ),
        LendingUpdate(
          kind: LendingUpdateKind.pendingPickup,
          title: 'Pickup ready',
          message: 'Tripod',
          unitId: 'EQ-1002',
          at: now,
        ),
      ]),
    );
    addTearDown(feed.dispose);
    int? clearedCount;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LendingNotificationHistory(
            feed: feed,
            onDismiss: (_) {},
            onClearAll: () {
              clearedCount = feed.value.data!.length;
              feed.value = const AsyncSnapshot.withData(
                ConnectionState.active,
                [],
              );
            },
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Camera');
    await tester.pumpAndSettle();
    expect(find.text('Rental returned'), findsOneWidget);
    expect(find.text('Pickup ready'), findsNothing);
    await tester.tap(find.text('Clear All'));
    await tester.pumpAndSettle();
    expect(clearedCount, 2);
    expect(find.text('No equipment updates right now.'), findsOneWidget);
  });
}
