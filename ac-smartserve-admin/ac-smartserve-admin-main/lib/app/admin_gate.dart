import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:ac_shared/ac_shared.dart';

// =====================================================
// ADMIN GATE
// Firebase Auth only proves WHO someone is. Customers and
// technicians have accounts too, so after login we also check
// that users/{uid} has  role: "admin"  before showing the
// dashboard. Anyone else sees a "not an admin" screen and can
// only sign out.
// =====================================================

class AdminGate extends StatelessWidget {
  const AdminGate({super.key, required this.user, required this.child});

  final User user;
  final Widget child; // the admin dashboard

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('users').doc(user.uid).snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return _Blocked(
            user: user,
            title: 'Could not check your account',
            message: 'The app could not read your user profile, so access is blocked. '
                'Check your internet connection or your Firestore rules, then try again.',
          );
        }
        if (!snap.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        final role = (snap.data!.data()?['role'] ?? '').toString().trim().toLowerCase();
        if (role == 'admin') return child;

        return _Blocked(
          user: user,
          title: 'This account is not an admin',
          message: snap.data!.exists
              ? 'Only admin accounts can use AC Smart Admin. Customers and technicians '
                  'should use the mobile app instead.'
              : 'This account has no user profile yet, so it cannot be confirmed as an admin.',
        );
      },
    );
  }
}

class _Blocked extends StatelessWidget {
  const _Blocked({required this.user, required this.title, required this.message});

  final User user;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(30),
          child: SizedBox(
            width: 460,
            child: AppCard(
              hoverEffect: false,
              radius: 24,
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.lock, size: 46, color: AppColors.warning),
                  const SizedBox(height: 16),
                  Text(title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Text(message, textAlign: TextAlign.center, style: TextStyle(color: g.muted)),
                  const SizedBox(height: 18),
                  // Shown so the real admin can fix their own profile in the
                  // Firebase console: users/<this uid>, field role = "admin".
                  Text('Signed in as ${user.email ?? 'unknown email'}',
                      style: TextStyle(color: g.muted, fontSize: 13)),
                  const SizedBox(height: 4),
                  SelectableText('User ID: ${user.uid}', style: TextStyle(color: g.muted, fontSize: 12)),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: FilledButton.icon(
                      onPressed: () => FirebaseAuth.instance.signOut(),
                      icon: const Icon(LucideIcons.logOut),
                      label: const Text('Sign out'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
