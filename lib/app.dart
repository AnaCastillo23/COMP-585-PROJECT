import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'core/theme/app_theme.dart';
import 'models/account_profile.dart';
import 'models/user_role.dart';
import 'screens/login_screen.dart';
import 'services/account_profile_service.dart';
import 'widgets/responsive_app_shell.dart';

class EquipmentRentalApp extends StatefulWidget {
  const EquipmentRentalApp({super.key});

  @override
  State<EquipmentRentalApp> createState() => _EquipmentRentalAppState();
}

class _EquipmentRentalAppState extends State<EquipmentRentalApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  UserRole? _activeRole;
  AccountProfile? _profile;
  AccountProfileService? _profiles;
  StreamSubscription<AccountProfile>? _profileSubscription;

  void _continue(UserRole role) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final fallback = AccountProfile(
      uid: user.uid,
      name: user.displayName ?? 'User',
      email: user.email ?? 'No email available',
    );
    final service = AccountProfileService(fallback);
    unawaited(_profileSubscription?.cancel());
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    setState(() {
      _activeRole = role;
      _profile = fallback;
      _profiles = service;
    });
    _profileSubscription = service.watch().listen(
      (profile) {
        if (mounted && identical(_profiles, service)) {
          setState(() => _profile = profile);
        }
      },
      onError: (Object error) =>
          debugPrint('Could not sync account settings: $error'),
    );
  }

  void _signOut() {
    unawaited(_profileSubscription?.cancel());
    _profileSubscription = null;
    _navigatorKey.currentState?.popUntil((route) => route.isFirst);
    setState(() {
      _activeRole = null;
      _profile = null;
      _profiles = null;
    });
  }

  @override
  void dispose() {
    unawaited(_profileSubscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'CSUN Equipment Checkout',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: switch (_profile?.appearance) {
        AppAppearance.light || null => ThemeMode.light,
        AppAppearance.dark => ThemeMode.dark,
        AppAppearance.system => ThemeMode.system,
      },
      home: _activeRole == null
          ? LoginScreen(onContinue: _continue)
          : ResponsiveAppShell(
              key: ValueKey(_profile!.uid),
              initialRole: _activeRole!,
              profile: _profile!,
              profiles: _profiles!,
              onSignOut: _signOut,
            ),
    );
  }
}
