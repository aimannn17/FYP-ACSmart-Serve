import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/auth/finish_account_screen.dart';
import 'package:ac_smartserve/features/auth/login_screen.dart';
import 'package:ac_smartserve/features/auth/registration_flow.dart';
import 'package:ac_smartserve/features/customer/customer_shell.dart';
import 'package:ac_smartserve/features/technician/profile/technician_approval_screen.dart';
import 'package:ac_smartserve/features/technician/technician_shell.dart';
import 'package:ac_smartserve/services/notification_popups.dart';
/// Decides what to show based on login state AND role:
/// - Not logged in                         -> LoginScreen
/// - Logged in, role=customer              -> CustomerHomeScreen
/// - Logged in, role=technician, approved  -> TechnicianHomeScreen
/// - Logged in, role=technician, pending
///   or rejected                           -> TechnicianApprovalScreen
/// - Logged in, role=admin                 -> message to use the admin app
///
/// Uses Firestore STREAMS (not one-time gets), so the screen changes by
/// itself the moment the admin approves a technician.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuilds when registration starts/ends (services/registration_flow.dart).
    return ValueListenableBuilder<bool>(
      valueListenable: registrationInProgress,
      builder: (context, registering, _) => StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnapshot) {
        if (authSnapshot.connectionState == ConnectionState.waiting) {
          return const _Loading();
        }

        final user = authSnapshot.data;
        // While a new account is being created, Firebase has already
        // signed it in. Keep showing the login page instead of the home
        // screen: RegisterScreen signs the new user out and they log in
        // themselves.
        // currentUser is checked too: right after sign-out it is already
        // null even if this stream has not caught up yet, so the home
        // screen never flashes.
        if (user == null || registering || FirebaseAuth.instance.currentUser == null) {
          if (user == null) Actor.clearCache();
          return const LoginScreen();
        }

        return StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection('users').doc(user.uid).snapshots(),
          builder: (context, userSnapshot) {
            if (userSnapshot.hasError) {
              return _Message(
                icon: LucideIcons.circleAlert,
                title: tr('Could not load your account'),
                message: friendlyError(userSnapshot.error!),
              );
            }
            if (!userSnapshot.hasData) return const _Loading();

            if (!userSnapshot.data!.exists) {
              // Signed in but no profile doc yet. Right after registration
              // the register screen writes it a moment later; if it never
              // comes (sign-up cut off), the user can finish it here.
              return FinishAccountScreen(key: ValueKey(user.uid), user: user);
            }

            final data = userSnapshot.data!.data() as Map<String, dynamic>;
            final role = (data['role'] as String? ?? 'customer').trim().toLowerCase();
            if (role == 'admin') {
              return _Message(
                icon: LucideIcons.shieldUser,
                title: tr('This is an admin account'),
                message: tr('Please use the AC Smart Admin app on the computer.'),
              );
            }
            // New notifications also pop up on the phone while the app is
            // open or in the background (services/notification_popups.dart).
            return NotificationPopups(
              key: ValueKey(user.uid),
              uid: user.uid,
              child: role == 'technician' ? _TechnicianGate(uid: user.uid) : const CustomerShell(),
            );
          },
        );
      },
      ),
    );
  }
}

/// Technicians see their menu only after the admin approved them.
class _TechnicianGate extends StatelessWidget {
  const _TechnicianGate({required this.uid});
  final String uid;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<TechnicianProfile?>(
      stream: TechnicianService.watch(uid),
      builder: (context, techSnap) {
        if (techSnap.hasError) {
          return _Message(icon: LucideIcons.circleAlert, title: tr('Could not load your technician profile'), message: friendlyError(techSnap.error!));
        }
        if (!techSnap.hasData && techSnap.connectionState == ConnectionState.waiting) return const _Loading();
        final tech = techSnap.data;
        if (tech == null || !tech.isApproved) {
          return TechnicianApprovalScreen(profile: tech);
        }
        return const TechnicianHomeScreen();
      },
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) {
    return const AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.message});
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: EmptyState(
          icon: icon,
          title: title,
          message: message,
          action: FilledButton.icon(
            onPressed: AccountService.signOut,
            icon: const Icon(LucideIcons.logOut),
            label: Text(tr('Sign out')),
          ),
        ),
      ),
    );
  }
}
