import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/app/admin_app.dart';
import 'package:ac_smartserve/firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Only with --dart-define=USE_EMULATOR=true (local testing).
  await connectToLocalEmulatorsIfAsked();
  // Remembers light / dark from last time (own key, so the admin PC keeps
  // its choice separately from the phone app).
  await ThemeController.instance.load(prefsKey: 'admin_theme_mode');
  runApp(const AdminApp());
}