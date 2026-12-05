import 'package:comp_585_project/models/activity_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  ActivityEntry entry({
    required String type,
    required String title,
    required String status,
  }) {
    return ActivityEntry(
      id: 'activity-1',
      type: type,
      title: title,
      detail: '',
      status: status,
      at: DateTime.utc(2026),
    );
  }

  test('legacy completed returns display as returned', () {
    final activity = entry(
      type: 'Return',
      title: 'Camera EQ-1234 returned',
      status: 'Completed',
    );

    expect(activity.displayStatus, 'Returned');
    expect(activity.itemTitle, 'Camera EQ-1234');
  });

  test('legacy maintenance statuses display as in maintenance', () {
    for (final status in ['Needs attention', 'Damaged']) {
      final activity = entry(
        type: 'Maintenance',
        title: 'Camera EQ-1234',
        status: status,
      );

      expect(activity.displayStatus, 'In Maintenance');
    }
  });

  test('activity item titles without action suffixes are unchanged', () {
    final activity = entry(
      type: 'Checkout',
      title: 'Camera EQ-1234',
      status: 'Checked out',
    );

    expect(activity.itemTitle, 'Camera EQ-1234');
  });
}
