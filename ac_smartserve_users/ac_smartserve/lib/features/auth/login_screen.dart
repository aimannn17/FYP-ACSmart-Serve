import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'package:ac_smartserve/features/auth/register_screen.dart';

// Note: no need to import customer_home_screen.dart / technician_home_screen.dart
// here anymore — AuthGate in main.dart handles routing to the right home screen
// automatically based on the logged-in user's role in Firestore.

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  bool hidePassword = true;
  bool isLoading = false;

  Future<void> loginUser() async {
    final email = emailController.text.trim();
    final password = passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      showSnack(context, tr('Please enter email and password'), error: true);
      return;
    }

    setState(() => isLoading = true);

    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);
      // No manual navigation needed — AuthGate in main.dart reacts to the
      // auth state change and routes to the right home screen automatically.
    } on FirebaseAuthException catch (e) {
      String message = tr('Login failed. Please try again.');
      if (e.code == 'user-not-found' || e.code == 'invalid-credential') {
        message = tr('No account found with that email/password.');
      } else if (e.code == 'wrong-password') {
        message = tr('Incorrect password.');
      } else if (e.code == 'invalid-email') {
        message = tr('That email address looks invalid.');
      }
      if (mounted) showSnack(context, message, error: true);
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final isTablet = constraints.maxWidth >= 600;
                  return SingleChildScrollView(
                    padding: EdgeInsets.symmetric(horizontal: isTablet ? 32 : 16, vertical: 32),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight - 64),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // ---------------- logo + title ----------------
                              Container(
                                width: isTablet ? 90 : 82,
                                height: isTablet ? 90 : 82,
                                decoration: BoxDecoration(
                                  color: g.accent,
                                  borderRadius: BorderRadius.circular(22),
                                ),
                                child: const Icon(LucideIcons.snowflake, size: 45, color: Colors.white),
                              ),
                              const SizedBox(height: 22),
                              Text(
                                tr('Welcome Back'),
                                style: TextStyle(fontSize: isTablet ? 28 : 25, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                tr('Login to continue using AC Smart'),
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 15, color: g.muted),
                              ),
                              const SizedBox(height: 26),

                              // ---------------- form ----------------
                              AppCard(
                                hoverEffect: false,
                                padding: EdgeInsets.all(isTablet ? 28 : 20),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(tr('Email'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                    const SizedBox(height: 8),
                                    TextField(
                                      controller: emailController,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.next,
                                      decoration: InputDecoration(
                                        hintText: tr('Enter your email'),
                                        prefixIcon: const Icon(LucideIcons.mail),
                                      ),
                                    ),
                                    const SizedBox(height: 18),
                                    Text(tr('Password'), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                    const SizedBox(height: 8),
                                    TextField(
                                      controller: passwordController,
                                      obscureText: hidePassword,
                                      onSubmitted: (_) => loginUser(),
                                      decoration: InputDecoration(
                                        hintText: tr('Enter your password'),
                                        prefixIcon: const Icon(LucideIcons.lock),
                                        suffixIcon: IconButton(
                                          tooltip: hidePassword ? tr('Show password') : tr('Hide password'),
                                          onPressed: () => setState(() => hidePassword = !hidePassword),
                                          icon: Icon(hidePassword ? LucideIcons.eyeOff : LucideIcons.eye),
                                        ),
                                      ),
                                    ),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        onPressed: () => showForgotPasswordDialog(context, initialEmail: emailController.text),
                                        child: Text(tr('Forgot password?')),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    FilledButton(
                                      style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
                                      onPressed: isLoading ? null : loginUser,
                                      child: isLoading
                                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                                          : Text(tr('Login'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(tr('Don\'t have an account?'), style: TextStyle(color: g.muted)),
                                  TextButton(
                                    onPressed: () {
                                      Navigator.push(context, MaterialPageRoute(builder: (context) => const RegisterScreen()));
                                    },
                                    child: Text(tr('Register')),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                tr('Smart Air Conditioner Service Management'),
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12, color: g.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              // Light / dark switch in the top-right corner.
              const Positioned(top: 12, right: 12, child: ThemeToggleButton()),
            ],
          ),
        ),
      ),
    );
  }
}
