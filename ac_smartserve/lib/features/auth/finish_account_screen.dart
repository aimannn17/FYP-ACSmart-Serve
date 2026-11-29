import 'dart:async';

import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// Shown by AuthGate when someone is logged in but has no users/{uid}
/// profile.
///
/// Right after "Create Account" this is normal for a moment: the register
/// screen saves the profile just after the login is made. So we first
/// wait a few seconds. If the profile still has not arrived, the sign-up
/// was cut off (no internet, app closed, an error...). Instead of loading
/// forever, the user can finish the profile here or sign out.
class FinishAccountScreen extends StatefulWidget {
  const FinishAccountScreen({super.key, required this.user, this.wait = const Duration(seconds: 6)});

  final User user;

  /// How long to wait for the register screen before showing the form.
  final Duration wait;

  @override
  State<FinishAccountScreen> createState() => _FinishAccountScreenState();
}

class _FinishAccountScreenState extends State<FinishAccountScreen> {
  late final TextEditingController nameController =
      TextEditingController(text: widget.user.displayName ?? '');
  final phoneController = TextEditingController();
  String role = 'Customer';
  bool showForm = false;
  bool saving = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer(widget.wait, () {
      if (mounted) setState(() => showForm = true);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    nameController.dispose();
    phoneController.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (nameController.text.trim().isEmpty) {
      showSnack(context, tr('Please enter your name.'), error: true);
      return;
    }
    setState(() => saving = true);
    try {
      // AuthGate is listening: once the profile exists it switches to the
      // right home screen by itself.
      await AccountService.createProfile(
        uid: widget.user.uid,
        name: nameController.text,
        email: widget.user.email ?? '',
        phone: phoneController.text,
        role: role,
      );
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    if (!showForm) {
      return AppBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(tr('Setting up your account...')),
              ],
            ),
          ),
        ),
      );
    }

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 500),
                child: AppCard(
                  hoverEffect: false,
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(LucideIcons.userCog, size: 40, color: g.accent),
                      const SizedBox(height: 12),
                      Text(tr('Finish setting up your account'),
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(
                        tr('Your sign-up did not finish, so your profile was not saved. Fill this in to continue.'),
                        style: TextStyle(color: g.muted),
                      ),
                      const SizedBox(height: 6),
                      Text(tr('Signed in as {email}', {'email': widget.user.email ?? ''}),
                          style: TextStyle(color: g.muted, fontSize: 13)),
                      const SizedBox(height: 20),
                      TextField(
                        controller: nameController,
                        textCapitalization: TextCapitalization.words,
                        decoration: InputDecoration(
                          labelText: tr('Full Name'),
                          prefixIcon: const Icon(LucideIcons.user),
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: phoneController,
                        keyboardType: TextInputType.phone,
                        decoration: InputDecoration(
                          labelText: tr('Phone Number'),
                          hintText: tr('e.g. 012-3456789'),
                          prefixIcon: const Icon(LucideIcons.phone),
                        ),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: role,
                        decoration: InputDecoration(
                          labelText: tr('Register As'),
                          prefixIcon: const Icon(LucideIcons.idCard),
                        ),
                        items: [
                          DropdownMenuItem(value: 'Customer', child: Text(tr('Customer'))),
                          DropdownMenuItem(value: 'Technician', child: Text(tr('Technician'))),
                        ],
                        onChanged: (value) {
                          if (value != null) setState(() => role = value);
                        },
                      ),
                      if (role == 'Technician') ...[
                        const SizedBox(height: 10),
                        NoticeBox(
                          icon: LucideIcons.shieldCheck,
                          color: AppColors.warning,
                          text: tr('Technician accounts must be approved by the admin before you can receive jobs.'),
                        ),
                      ],
                      const SizedBox(height: 22),
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 50)),
                        onPressed: saving ? null : save,
                        child: saving
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(tr('Save and continue')),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: TextButton.icon(
                          onPressed: saving ? null : AccountService.signOut,
                          icon: const Icon(LucideIcons.logOut),
                          label: Text(tr('Sign out')),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
