import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/app/admin_gate.dart';
import 'package:ac_smartserve/app/admin_login_page.dart';
import 'package:ac_smartserve/app/admin_shell.dart';

/// The admin desktop / web app.
class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuilds the whole app whenever light / dark mode changes.
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'AC Smart Admin',
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: ThemeController.instance.mode,
        // Signed in already (the session persists)? Straight to the
        // dashboard. Otherwise the login page.
        home: StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Scaffold(body: LoadingView());
            }
            if (snapshot.hasData) {
              // Only accounts whose users/{uid} has role "admin" get past
              // this point (see admin_gate.dart).
              return AdminGate(user: snapshot.data!, child: const AdminShell());
            }
            return const AdminLoginPage();
          },
        ),
      ),
    );
  }
}
