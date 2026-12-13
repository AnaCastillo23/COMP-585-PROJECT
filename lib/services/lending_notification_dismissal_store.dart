import 'package:cloud_firestore/cloud_firestore.dart';

import 'lending_notifications.dart';

/// Dismissals are private to the account and never write to a loan or hold.
class LendingNotificationDismissalStore {
  LendingNotificationDismissalStore(this._uid, {FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  static const _cursorId = 'clearAll';
  final FirebaseFirestore _db;
  final String _uid;

  CollectionReference<Map<String, dynamic>> get _entries =>
      _db.collection('users').doc(_uid).collection('notificationDismissals');

  Stream<LendingNotificationDismissals> watch() =>
      _entries.snapshots().map((snapshot) {
        DateTime? clearedThrough;
        final keys = <String>{};
        for (final document in snapshot.docs) {
          final data = document.data();
          if (document.id == _cursorId) {
            if (data['through'] case final Timestamp timestamp) {
              clearedThrough = timestamp.toDate();
            }
          } else if (data['dismissed'] == true) {
            keys.add(document.id);
          }
        }
        return LendingNotificationDismissals(
          clearedThrough: clearedThrough,
          keys: keys,
        );
      });

  Future<void> dismiss(LendingUpdate update) =>
      _entries.doc(update.dismissalKey).set({'dismissed': true});

  Future<void> clearThrough(DateTime at) async {
    final cursor = _entries.doc(_cursorId);
    await _db.runTransaction<void>((transaction) async {
      final before = (await transaction.get(cursor)).data()?['through'];
      if (before is Timestamp && !at.isAfter(before.toDate())) return;
      transaction.set(cursor, {'through': Timestamp.fromDate(at)});
    });
  }
}
