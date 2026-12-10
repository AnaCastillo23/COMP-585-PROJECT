import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/account_profile.dart';

class AccountProfileService {
  AccountProfileService(this.fallback, {FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final AccountProfile fallback;
  final FirebaseFirestore _firestore;
  DocumentReference<Map<String, dynamic>> get _profile =>
      _firestore.collection('users').doc(fallback.uid);

  Stream<AccountProfile> watch() => _profile.snapshots().map((snapshot) {
    final data = snapshot.data();
    if (data == null) return fallback;
    final seen = data['notificationsSeenThrough'];
    final tutorial = data['tutorialVersion'];
    return AccountProfile(
      uid: fallback.uid,
      name: _text(data['name'], fallback.name),
      email: _text(data['email'], fallback.email),
      studentId: _text(data['studentId'], ''),
      photo: _decodePhoto(data['profilePhoto']),
      appearance: AppAppearance.values.firstWhere(
        (value) => value.name == data['appearance'],
        orElse: () => AppAppearance.system,
      ),
      tutorialVersion: tutorial is int ? tutorial : 0,
      notificationsSeenThrough: seen is Timestamp ? seen.toDate() : null,
      loaded: true,
    );
  });

  static String _text(Object? value, String fallback) =>
      value is String && value.trim().isNotEmpty ? value.trim() : fallback;

  static Uint8List? _decodePhoto(Object? value) {
    const encodedLimit = 4 * ((maxProfilePhotoBytes + 2) ~/ 3);
    if (value is! String || value.isEmpty || value.length > encodedLimit) {
      return null;
    }
    try {
      return base64Decode(value);
    } on FormatException {
      return null;
    }
  }

  Future<void> savePresentation({
    required String name,
    required bool replacePhoto,
    Uint8List? photo,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > maxProfileNameLength) {
      throw ArgumentError('Enter a valid name.');
    }
    if (photo != null && photo.length > maxProfilePhotoBytes) {
      throw ArgumentError('The profile photo is too large.');
    }
    await _profile.update({
      'name': trimmed,
      if (replacePhoto)
        'profilePhoto': photo == null
            ? FieldValue.delete()
            : base64Encode(photo),
    });
  }

  Future<void> saveAppearance(AppAppearance appearance) =>
      _profile.update({'appearance': appearance.name});

  Future<void> markTutorialSeen(int version) =>
      _profile.update({'tutorialVersion': version});

  Future<void> markNotificationsSeen(DateTime through) async {
    // Prevent a stale device from moving this account's read cursor backwards.
    await _firestore.runTransaction<void>((transaction) async {
      final data = (await transaction.get(_profile)).data();
      final previous = data?['notificationsSeenThrough'];
      if (previous is Timestamp && !through.isAfter(previous.toDate())) return;
      transaction.update(_profile, {
        'notificationsSeenThrough': Timestamp.fromDate(through),
      });
    });
  }
}
