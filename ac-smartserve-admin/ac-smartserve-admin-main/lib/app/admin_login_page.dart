import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// Admin sign-in (Firebase Auth). After login, AdminGate checks that the
/// account really has role "admin".
class AdminLoginPage extends StatefulWidget {
  const AdminLoginPage({super.key});

  @override
  State<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends State<AdminLoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _hidePassword = true;
  bool _loading = false;

  Future<void> _login() async {
    final email = _email.text.trim();
    final password = _password.text.trim();
    if (email.isEmpty || password.isEmpty) {
      showSnack(context, 'Please enter both email and password', error: true);
      return;
    }

    setState(() => _loading = true);
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);
      // Navigation happens automatically via authStateChanges() in AdminApp.
    } on FirebaseAuthException catch (e) {
      var message = 'Login failed. Please try again.';
      if (e.code == 'user-not-found' || e.code == 'invalid-credential') {
        message = 'No account found with that email/password.';
      } else if (e.code == 'wrong-password') {
        message = 'Incorrect password.';
      } else if (e.code == 'invalid-email') {
        message = 'That email address looks invalid.';
      }
      if (mounted) showSnack(context, message, error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final form = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: _form(context),
        ),
      ),
    );
    return Scaffold(
      body: Stack(
        children: [
          wide ? Row(children: [const Expanded(child: _BrandPanel()), Expanded(child: form)]) : form,
          const Positioned(top: 16, right: 16, child: ThemeToggleButton()),
        ],
      ),
    );
  }

  Widget _form(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(14)),
          child: const Icon(LucideIcons.snowflake, color: Colors.white, size: 24),
        ),
        const SizedBox(height: AppSpacing.xl),
        const Text('Sign in to AC Smart Admin', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: -0.4)),
        const SizedBox(height: 6),
        Text('Administrator access only.', style: TextStyle(color: p.muted)),
        const SizedBox(height: AppSpacing.xxl),
        AppTextField(
          controller: _email,
          label: 'Email',
          hint: 'admin@example.com',
          icon: LucideIcons.mail,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(
          controller: _password,
          label: 'Password',
          icon: LucideIcons.lock,
          obscureText: _hidePassword,
          onSubmitted: (_) => _login(),
          autofillHints: const [AutofillHints.password],
          suffix: IconButton(
            tooltip: _hidePassword ? 'Show password' : 'Hide password',
            icon: Icon(_hidePassword ? LucideIcons.eyeOff : LucideIcons.eye, size: 18),
            onPressed: () => setState(() => _hidePassword = !_hidePassword),
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        AppButton(label: 'Sign in', icon: LucideIcons.logIn, loading: _loading, expand: true, onPressed: _login),
      ],
    );
  }
}

/// Left half of the wide login screen.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    const muted = Color(0xFFB7C6DB);
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: const Color(0xFF8EC0FF), size: 18),
              ),
              const SizedBox(width: 14),
              Expanded(child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 15))),
            ],
          ),
        );
    return Container(
      color: AppColors.navy,
      padding: const EdgeInsets.all(56),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(LucideIcons.snowflake, color: Color(0xFF8EC0FF)),
              SizedBox(width: 10),
              Text('AC Smart', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
            ],
          ),
          const Spacer(),
          const Text(
            'Smart home air conditioning,\nmanaged in one place.',
            style: TextStyle(color: Colors.white, fontSize: 32, height: 1.25, fontWeight: FontWeight.w600, letterSpacing: -0.6),
          ),
          const SizedBox(height: 16),
          const Text(
            'Service requests, technicians, AC Care plans, payments and connected AC units.',
            style: TextStyle(color: muted, fontSize: 15, height: 1.5),
          ),
          const SizedBox(height: 40),
          point(LucideIcons.clipboardList, 'Assign and track every service request'),
          point(LucideIcons.radioTower, 'Monitor connected air conditioners live'),
          point(LucideIcons.banknote, 'Follow plans, quotations and payments'),
          const Spacer(),
          const Text('AC SMART SERVE', style: TextStyle(color: muted, fontSize: 12, letterSpacing: 1.2)),
        ],
      ),
    );
  }
}
