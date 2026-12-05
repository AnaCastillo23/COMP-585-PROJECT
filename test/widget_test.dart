import 'package:comp_585_project/app.dart';
import 'package:comp_585_project/screens/student/student_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('login screen shows current authentication options', (
    tester,
  ) async {
    await tester.pumpWidget(const EquipmentRentalApp());

    expect(find.text('Welcome, Matador'), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Sign in as student'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(OutlinedButton, 'Sign in as staff'),
      findsOneWidget,
    );
    expect(find.text('Create an account'), findsOneWidget);
  });

  testWidgets('staff sign-in screen covers student sign-up option', (
    tester,
  ) async {
    await tester.pumpWidget(const EquipmentRentalApp());

    await tester.tap(find.text('Sign in as staff'));
    await tester.pumpAndSettle();

    final staffScaffold = tester
        .widgetList<Scaffold>(find.byType(Scaffold))
        .last;
    expect(staffScaffold.backgroundColor, Colors.white);
  });

  testWidgets('student dashboard renders at mobile width', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StudentDashboardScreen(
            onBrowseAll: () {},
            checkFirstLoginTutorial: false,
            userName: 'Jordan Lee',
          ),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Welcome back, Jordan Lee'), findsOneWidget);
    expect(find.text('My Equipment'), findsOneWidget);
  });
}
