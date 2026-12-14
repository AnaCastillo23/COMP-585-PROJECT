import 'package:comp_585_project/core/theme/app_theme.dart';
import 'package:comp_585_project/models/user_role.dart';
import 'package:comp_585_project/screens/staff/staff_tutorial_demo_screen.dart';
import 'package:comp_585_project/screens/student/tutorial_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the visual staff walkthrough opens practice mode', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTutorial(context, role: UserRole.staff),
              child: const Text('Replay staff walkthrough'),
            ),
          ),
        ),
      ),
    );
    await _tap(tester, 'Replay staff walkthrough');
    expect(find.text('Quick actions'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      await _tap(tester, 'Next');
    }
    await _tap(tester, 'Try it yourself');
    expect(find.text('Staff practice mode'), findsOneWidget);
    expect(find.textContaining('Sample data only'), findsOneWidget);
    await tester.tap(find.byTooltip('Exit practice'));
    await tester.pumpAndSettle();
    expect(find.text('Replay staff walkthrough'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'staff can practice checkout, return, and waitlist pickup offline',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var finished = false;
      await tester.pumpWidget(
        MaterialApp(
          home: StaffTutorialDemoScreen(onFinished: () => finished = true),
        ),
      );

      await _tap(tester, 'Start checkout');
      await _tap(tester, 'Scan student QR');
      await _tap(tester, 'Scan unit QR or barcode');
      final search = find.widgetWithText(
        TextField,
        'Search item name or unit ID',
      );
      await tester.enterText(search, '9002');
      await tester.pumpAndSettle();
      await _tap(tester, 'Practice Tripod');
      expect(find.textContaining('Selected: EQ-9001, EQ-9002'), findsOneWidget);
      await _tap(tester, 'Confirm checkout');
      expect(find.textContaining('two-week loan'), findsOneWidget);

      await _tap(tester, 'Next');
      await _tap(tester, 'Return');
      await _tap(tester, 'Scan unit QR');
      expect(find.text('Return EQ-9002?'), findsOneWidget);
      await _tap(tester, 'Confirm return');
      expect(
        find.textContaining('The return was recorded in practice'),
        findsOneWidget,
      );

      await _tap(tester, 'Next');
      await _tap(tester, 'Offer next pickup');
      expect(
        find.textContaining('now has a 24-hour pickup hold'),
        findsOneWidget,
      );
      await _tap(tester, 'Open practice pickup');
      expect(find.textContaining('Selected: EQ-9004'), findsOneWidget);
      await _tap(tester, 'Confirm checkout');
      expect(
        find.text('The sample pickup has been checked out.'),
        findsOneWidget,
      );
      await _tap(tester, 'Finish practice');
      expect(finished, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
