import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'package:ac_smartserve/app/app.dart';
import 'package:ac_smartserve/features/tracking/ms_tracking.dart';
import 'package:ac_smartserve/firebase_options.dart';
import 'package:ac_smartserve/i18n/ms_app.dart';

/// The phone app has no web settings in firebase_options.dart. For local
/// testing in Chrome with the emulators only, placeholder settings are used
/// (the emulators do not check them). Normal builds are not affected.
FirebaseOptions _firebaseOptions() {
  if (kIsWeb && useLocalEmulators) {
    return const FirebaseOptions(apiKey: 'local-preview', appId: '1:0:web:0', messagingSenderId: '0', projectId: 'ac-smart-serve');
  }
  return DefaultFirebaseOptions.currentPlatform;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: _firebaseOptions());
  // Only with --dart-define=USE_EMULATOR=true (local testing).
  await connectToLocalEmulatorsIfAsked();
  // Remember light / dark mode on this phone.
  await ThemeController.instance.load(prefsKey: 'mobile_theme_mode');
  // English or Bahasa Melayu (chosen in Settings, saved on this phone).
  Translations.addMalay(malayApp);
  Translations.addMalay(malayTracking);
  await LanguageController.instance.load(prefsKey: 'mobile_language');
  runApp(const ACSmartServeApp());
}
