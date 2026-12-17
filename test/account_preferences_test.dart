import 'package:comp_585_project/core/theme/app_theme.dart';
import 'package:comp_585_project/models/account_profile.dart';
import 'package:comp_585_project/models/user_role.dart';
import 'package:comp_585_project/screens/profile_screen.dart';
import 'package:comp_585_project/screens/settings_screen.dart';
import 'package:comp_585_project/screens/student/tutorial_screen.dart';
import 'package:comp_585_project/widgets/lending_notification_center.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('profile content is centered at desktop width', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ProfileScreen(
            role: UserRole.staff,
            profile: const AccountProfile(
              uid: 'staff',
              name: 'Test Staff',
              email: 'staff@example.test',
              loaded: true,
            ),
            onSave: ({required name, required replacePhoto, photo}) async {},
            onReplayTutorial: () {},
          ),
        ),
      ),
    );

    expect(tester.getCenter(find.byType(Card)).dx, 640);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings cards are centered at desktop width', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SettingsScreen(
            profile: const AccountProfile(
              uid: 'staff',
              name: 'Test Staff',
              email: 'staff@example.test',
              loaded: true,
            ),
            role: UserRole.staff,
            onAppearanceChanged: (_) async {},
            onReplayTutorial: () {},
          ),
        ),
      ),
    );

    for (final card in find.byType(Card).evaluate()) {
      expect(tester.getCenter(find.byWidget(card.widget)).dx, 640);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff can edit an existing profile at phone width', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    String? savedName;
    bool? replacePhotoValue;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ProfileScreen(
            role: UserRole.staff,
            profile: const AccountProfile(
              uid: 'staff',
              name: 'Test Staff',
              email: 'staff@example.test',
              loaded: true,
            ),
            onSave: ({required name, required replacePhoto, photo}) async {
              savedName = name;
              replacePhotoValue = replacePhoto;
            },
            onReplayTutorial: () {},
          ),
        ),
      ),
    );
    expect(find.text('Test Staff'), findsOneWidget);
    expect(find.text('CSUN ID'), findsNothing);
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.text('Add photo'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), ' ');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your name.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), ' New Staff ');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(savedName, 'New Staff');
    expect(replacePhotoValue, isFalse);
    expect(find.text('Profile updated.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('appearance radio updates the theme at phone width', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(380, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var appearance = AppAppearance.light;
    var replays = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: appearance == AppAppearance.dark
              ? ThemeMode.dark
              : ThemeMode.light,
          home: Scaffold(
            body: SettingsScreen(
              profile: AccountProfile(
                uid: 'student',
                name: 'Student',
                email: 'student@example.test',
                appearance: appearance,
                loaded: true,
              ),
              role: UserRole.student,
              onAppearanceChanged: (value) async =>
                  setState(() => appearance = value),
              onReplayTutorial: () => replays++,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Use device setting'), findsOneWidget);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(appearance, AppAppearance.dark);
    expect(
      Theme.of(tester.element(find.text('Settings'))).brightness,
      Brightness.dark,
    );
    await tester.tap(find.text('Replay tutorial'));
    expect(replays, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff tour explains pickup offers on a narrow screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: TutorialScreen(role: UserRole.staff, onFinished: () {}),
      ),
    );
    expect(find.text('Staff lending walkthrough'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Offer the next waitlist pickup'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bell only shows a badge when there are unread updates', (
    tester,
  ) async {
    var count = 2;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => LendingNotificationBell(
              unread: count,
              onPressed: () => setState(() => count = 0),
            ),
          ),
        ),
      ),
    );
    expect(find.text('2'), findsOneWidget);
    expect(find.byTooltip('Notifications (2 unread)'), findsOneWidget);
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(find.text('2'), findsNothing);
    expect(find.byTooltip('Notifications'), findsOneWidget);
  });
}
