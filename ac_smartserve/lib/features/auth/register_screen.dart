import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:ac_shared/ac_shared.dart';

import 'package:ac_smartserve/features/location/address_form.dart';
import 'package:ac_smartserve/features/auth/registration_flow.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final nameController = TextEditingController();
  final emailController = TextEditingController();
  final phoneController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmPasswordController = TextEditingController();
  // Customers: where the AC is (technicians do not need this).
  final addressController = AddressFormController();

  String selectedRole = 'Customer';
  bool hidePassword = true;
  bool isLoading = false;

  Future<void> registerUser() async {
    final name = nameController.text.trim();
    final email = emailController.text.trim();
    final phone = phoneController.text.trim();
    final password = passwordController.text.trim();
    final confirmPassword = confirmPasswordController.text.trim();

    if (name.isEmpty || email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Please fill in name, email and password'))),
      );
      return;
    }

    if (password.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Password must be at least 6 characters'))),
      );
      return;
    }

    if (password != confirmPassword) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Passwords do not match'))),
      );
      return;
    }

    final isCustomer = selectedRole == 'Customer';
    // Checked BEFORE the login is made, so a wrong address never leaves
    // a half-made account behind.
    if (isCustomer && !addressController.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Please complete your service address (the boxes marked in red).'))),
      );
      return;
    }

    setState(() => isLoading = true);
    // Grab these now: this screen is closed before the success message shows.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    // Tell AuthGate to ignore the automatic login Firebase does on sign-up.
    registrationInProgress.value = true;

    try {
      // 1. Create the Firebase Auth account.
      final credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      // 2. Save their profile (and, for technicians, a 'pending'
      // technician card the admin must approve) in ONE transaction.
      await AccountService.createProfile(
        uid: credential.user!.uid,
        name: name,
        email: email,
        phone: phone,
        role: selectedRole,
        address: isCustomer ? addressController.value : null,
      );

      // 3. Firebase signed the new user in automatically. Sign them out so
      // they must log in themselves, then go back to the login page
      // (AuthGate shows LoginScreen at the root route).
      await AccountService.signOut();
      registrationInProgress.value = false;
      navigator.popUntil((route) => route.isFirst);
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Registration successful! Please log in with your email and password.'))),
      );
    } on FirebaseAuthException catch (e) {
      String message = tr('Registration failed. Please try again.');
      if (e.code == 'email-already-in-use') {
        message = tr('An account already exists with that email.');
      } else if (e.code == 'invalid-email') {
        message = tr('That email address looks invalid.');
      } else if (e.code == 'weak-password') {
        message = tr('That password is too weak (use at least 6 characters).');
      } else if (e.code == 'operation-not-allowed') {
        message = tr('Email/password sign-up is turned off in Firebase (Authentication > Sign-in method).');
      } else if (e.code == 'network-request-failed') {
        message = tr('No internet connection. Check the Wi-Fi and try again.');
      } else if (e.code == 'too-many-requests') {
        message = tr('Too many tries. Please wait a few minutes and try again.');
      } else {
        // Show the real reason so the problem can be found.
        message = tr('Registration failed ({code}): {message}', {'code': e.code, 'message': e.message ?? ''});
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (e) {
      // e.g. the profile write was blocked or the network dropped.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Registration failed: {error}', {'error': friendlyError(e)}))));
      }
    } finally {
      // On an error AuthGate goes back to normal: if the account was made
      // but the profile was not saved, it shows "Finish setting up your
      // account" after login, as before.
      registrationInProgress.value = false;
      if (mounted) setState(() => isLoading = false);
    }
  }

  @override
  void dispose() {
    nameController.dispose();
    emailController.dispose();
    phoneController.dispose();
    passwordController.dispose();
    confirmPasswordController.dispose();
    addressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AppPage(
      title: tr('Create Account'),
      actions: const [ThemeToggleButton(), SizedBox(width: 12)],
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isTablet = constraints.maxWidth >= 600;

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: isTablet ? 32 : 16, vertical: 16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 500),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Join AC Smart'),
                        style: TextStyle(fontSize: isTablet ? 26 : 23, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tr('Create an account to get started'),
                        style: TextStyle(fontSize: 14, color: g.muted),
                      ),
                      const SizedBox(height: 20),

                      AppCard(
                        hoverEffect: false,
                        padding: EdgeInsets.all(isTablet ? 28 : 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldLabel(tr('Full Name')),
                            const SizedBox(height: 8),
                            TextField(
                              controller: nameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: InputDecoration(
                                hintText: tr('Enter your full name'),
                                prefixIcon: const Icon(LucideIcons.user),
                              ),
                            ),
                            const SizedBox(height: 18),

                            _fieldLabel(tr('Email')),
                            const SizedBox(height: 8),
                            TextField(
                              controller: emailController,
                              keyboardType: TextInputType.emailAddress,
                              decoration: InputDecoration(
                                hintText: tr('Enter your email'),
                                prefixIcon: const Icon(LucideIcons.mail),
                              ),
                            ),
                            const SizedBox(height: 18),

                            _fieldLabel(tr('Phone Number')),
                            const SizedBox(height: 8),
                            TextField(
                              controller: phoneController,
                              keyboardType: TextInputType.phone,
                              decoration: InputDecoration(
                                hintText: tr('e.g. 012-3456789'),
                                prefixIcon: const Icon(LucideIcons.phone),
                              ),
                            ),
                            const SizedBox(height: 18),

                            _fieldLabel(tr('Password')),
                            const SizedBox(height: 8),
                            TextField(
                              controller: passwordController,
                              obscureText: hidePassword,
                              decoration: InputDecoration(
                                hintText: tr('At least 6 characters'),
                                prefixIcon: const Icon(LucideIcons.lock),
                                suffixIcon: IconButton(
                                  tooltip: hidePassword ? tr('Show password') : tr('Hide password'),
                                  onPressed: () => setState(() => hidePassword = !hidePassword),
                                  icon: Icon(
                                    hidePassword ? LucideIcons.eyeOff : LucideIcons.eye,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),

                            _fieldLabel(tr('Confirm Password')),
                            const SizedBox(height: 8),
                            TextField(
                              controller: confirmPasswordController,
                              obscureText: hidePassword,
                              decoration: InputDecoration(
                                hintText: tr('Re-enter your password'),
                                prefixIcon: const Icon(LucideIcons.lock),
                              ),
                            ),
                            const SizedBox(height: 18),

                            _fieldLabel(tr('Register As')),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              initialValue: selectedRole,
                              decoration: const InputDecoration(
                                prefixIcon: Icon(LucideIcons.idCard),
                              ),
                              items: [
                                DropdownMenuItem(value: 'Customer', child: Text(tr('Customer'))),
                                DropdownMenuItem(value: 'Technician', child: Text(tr('Technician'))),
                              ],
                              onChanged: (value) {
                                if (value != null) setState(() => selectedRole = value);
                              },
                            ),
                            const SizedBox(height: 10),
                            // Shown for everyone, so a technician knows what to expect.
                            NoticeBox(
                              icon: LucideIcons.shieldCheck,
                              color: selectedRole == 'Technician' ? AppColors.warning : null,
                              text: tr('Technician accounts must be approved by the admin before you can receive jobs.'),
                            ),
                            const SizedBox(height: 24),

                            // ---------- service location (customers) ----------
                            if (selectedRole == 'Customer') ...[
                              Row(
                                children: [
                                  Icon(LucideIcons.mapPin, color: g.accent),
                                  const SizedBox(width: 8),
                                  Text(tr('Service Location'),
                                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                tr('Where is your air conditioner? The technician uses this address. You can change it later in Settings, or for each booking.'),
                                style: TextStyle(fontSize: 13, color: g.muted),
                              ),
                              const SizedBox(height: 14),
                              AddressForm(controller: addressController, enabled: !isLoading),
                              const SizedBox(height: 24),
                            ],

                            FilledButton(
                              style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
                              onPressed: isLoading ? null : registerUser,
                              child: isLoading
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : Text(tr('Create Account'), style: const TextStyle(fontWeight: FontWeight.w600)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
  }
}
