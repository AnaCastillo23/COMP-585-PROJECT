import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const localDemo = bool.fromEnvironment('CSUN_DEMO_EMULATORS');
  if (localDemo) {
    // A demo project has no production backend to fall back to.
    const firestorePort = int.fromEnvironment(
      'CSUN_FIRESTORE_EMULATOR_PORT',
      defaultValue: 8080,
    );
    await Firebase.initializeApp(
      name: kIsWeb ? '[DEFAULT]' : null,
      demoProjectId: 'demo-csun-lending',
    );
    final host = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? '10.0.2.2'
        : '127.0.0.1';
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(
      host,
      firestorePort,
      automaticHostMapping: false,
    );
  } else {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  }
  runApp(const EquipmentRentalApp());
}
