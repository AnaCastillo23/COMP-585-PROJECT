import 'dart:typed_data';

enum AppAppearance { system, light, dark }

const maxProfileNameLength = 80;
const maxProfilePhotoBytes = 60 * 1024;

class AccountProfile {
  const AccountProfile({
    required this.uid,
    required this.name,
    required this.email,
    this.studentId = '',
    this.photo,
    this.appearance = AppAppearance.system,
    this.tutorialVersion = 0,
    this.notificationsSeenThrough,
    this.loaded = false,
  });

  final String uid;
  final String name;
  final String email;
  final String studentId;
  final Uint8List? photo;
  final AppAppearance appearance;
  final int tutorialVersion;
  final DateTime? notificationsSeenThrough;
  final bool loaded;
}

typedef SaveProfile = Future<void> Function({
  required String name,
  required bool replacePhoto,
  Uint8List? photo,
});
