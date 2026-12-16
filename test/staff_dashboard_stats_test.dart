import 'package:comp_585_project/screens/staff/staff_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('staff totals and status pairs adapt to available space', (
    tester,
  ) async {
    Future<void> showAt(double width, {double scale = 1}) async {
      await tester.binding.setSurfaceSize(Size(width, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: const SingleChildScrollView(
                padding: EdgeInsets.all(24),
                child: StaffDashboardStats(
                  total: 1234,
                  available: 999,
                  checkedOut: 200,
                  reserved: 25,
                  maintenance: 10,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }

    addTearDown(() => tester.binding.setSurfaceSize(null));
    Offset at(String label) => tester.getTopLeft(find.text(label));
    for (final width in [320.0, 360.0, 390.0, 412.0, 432.0, 800.0]) {
      await showAt(width);
      expect(at('Total assets').dy, lessThan(at('Available').dy));
      expect(at('Available').dy, at('Checked out').dy);
      expect(at('Reserved').dy, at('In Maintenance').dy);
      expect(at('Available').dx, at('Reserved').dx);
      expect(at('Checked out').dx, greaterThan(at('Available').dx));
      expect(at('Checked out').dx, at('In Maintenance').dx);
    }
    await showAt(390, scale: 2);
    expect(at('Available').dy, lessThan(at('Checked out').dy));
    await showAt(1280);
    expect(at('Total assets').dy, at('In Maintenance').dy);
  });
}
