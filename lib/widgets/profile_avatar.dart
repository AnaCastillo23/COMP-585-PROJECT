import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/user_display.dart';

class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    required this.radius,
    this.photo,
  });

  final String name;
  final double radius;
  final Uint8List? photo;

  @override
  Widget build(BuildContext context) {
    final initials = CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.csunRed,
      foregroundColor: Colors.white,
      child: Text(
        initialsFor(name),
        style: TextStyle(fontSize: radius * 0.6, fontWeight: FontWeight.w700),
      ),
    );

    return ExcludeSemantics(
      child: photo == null
          ? initials
          : ClipOval(
              child: Image.memory(
                photo!,
                width: radius * 2,
                height: radius * 2,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => initials,
              ),
            ),
    );
  }
}
