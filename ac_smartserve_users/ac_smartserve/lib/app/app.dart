import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:ac_smartserve/app/auth_gate.dart';

/// The phone app (customers and technicians).
class ACSmartServeApp extends StatelessWidget {
  const ACSmartServeApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuilds the whole app when light/dark mode or the language changes.
    return ListenableBuilder(
      listenable: Listenable.merge([ThemeController.instance, LanguageController.instance]),
      builder: (context, _) => MaterialApp(
        // A new key when the language changes = every screen is built
        // again with the new words (the app goes back to its home page).
        key: ValueKey(LanguageController.instance.code),
        debugShowCheckedModeBanner: false,
        locale: Locale(LanguageController.instance.code),
        supportedLocales: const [Locale('en'), Locale('ms')],
        // Date pickers, OK/Cancel etc. from Flutter itself in Malay too.
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        title: 'AC Smart',
        // Same blue glass theme as the admin dashboard.
        theme: AppTheme.mobileLight,
        darkTheme: AppTheme.mobileDark,
        themeMode: ThemeController.instance.mode,
        home: const AuthGate(),
      ),
    );
  }
}

