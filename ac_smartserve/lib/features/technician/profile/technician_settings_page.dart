import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/technician_widgets.dart';
import 'package:ac_smartserve/features/technician/profile/technician_profile_form.dart';
import 'package:ac_smartserve/features/technician/reports/customer_feedback_page.dart';

// =====================================================
// TECHNICIAN SETTINGS (shell page, content only)
// Every switch / button here really saves something:
//   profile        -> AccountService.updateProfile + TechnicianService.updateWorkProfile
//   feedback       -> ratings customers gave me (read only)
//   (Available / Off Duty is the button in the top bar.)
//   password       -> AccountService.changePassword (asks for the current one)
//   reset e-mail   -> AccountService.sendPasswordReset
//   dark mode      -> ThemeController (saved on this phone)
// =====================================================

class TechnicianSettingsPage extends StatelessWidget {
  const TechnicianSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = currentUid;
    return LiveBuilder<Map<String, dynamic>>(
      stream: () => AccountService.watchUser(uid),
      builder: (context, user) => LiveBuilder<TechnicianProfile?>(
        stream: () => TechnicianService.watch(uid),
        builder: (context, tech) {
          final g = context.palette;
          final email = asText(user['email'], FirebaseAuth.instance.currentUser?.email ?? '');
          return PageBody(
            children: [
              PageHeader(title: tr('Profile and Settings'), subtitle: tr('Your profile, customer feedback, security and app preferences.')),

              // ---------------- profile ----------------
              SectionCard(
                title: tr('My profile'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InfoRow(icon: LucideIcons.mail, label: tr('E-mail'), value: email),
                    Text(tr('Your e-mail is your login and cannot be changed here.'), style: TextStyle(color: g.muted, fontSize: 12)),
                    const SizedBox(height: 14),
                    if (tech == null)
                      NoticeBox(
                        text: tr('Your technician card was not found. Please contact the admin.'),
                        icon: LucideIcons.triangleAlert,
                        color: AppColors.warning,
                      )
                    else
                      TechnicianProfileForm(
                        key: const ValueKey('settings-profile-form'),
                        uid: uid,
                        profile: tech,
                        initialName: asText(user['name']),
                        initialPhone: asText(user['phone']),
                        showName: true,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // ---------------- customer feedback ----------------
              SectionCard(
                title: tr('Customer Feedback'),
                child: LiveBuilder<List<FeedbackEntry>>(
                  stream: () => FeedbackService.forTechnician(uid),
                  builder: (context, list) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      RatingSummaryCard(summary: RatingSummary(list)),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 46)),
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => AppPage(title: tr('Customer Feedback'), body: const CustomerFeedbackPage())),
                        ),
                        icon: const Icon(LucideIcons.messageSquareText),
                        label: Text(list.isEmpty ? tr('No ratings yet') : tr('View all feedback ({n})', {'n': list.length})),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // ---------------- security ----------------
              SectionCard(
                title: tr('Password and security'),
                child: Column(
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(LucideIcons.keyRound, color: g.accent),
                      title: Text(tr('Change password')),
                      subtitle: Text(tr('You need your current password.')),
                      trailing: const Icon(LucideIcons.chevronRight),
                      onTap: () => showDialog(context: context, builder: (_) => const _ChangePasswordDialog()),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(LucideIcons.mailCheck, color: g.accent),
                      title: Text(tr('Send password reset e-mail')),
                      subtitle: Text(email.isEmpty ? tr('No e-mail on this account') : tr('To {email}', {'email': email})),
                      trailing: const Icon(LucideIcons.chevronRight),
                      onTap: () async {
                        final ok = await confirmDialog(
                          context,
                          title: tr('Send reset e-mail?'),
                          message: tr('Firebase will send a link to {email} so you can choose a new password.', {'email': email}),
                          confirmText: tr('Send'),
                        );
                        if (!ok || !context.mounted) return;
                        await runWithFeedback(context, AccountService.sendPasswordReset,
                            success: tr('Reset e-mail sent to {email}', {'email': email}));
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // ---------------- appearance ----------------
              SectionCard(
                title: tr('Appearance'),
                child: Column(
                  children: [
                    ListenableBuilder(
                      listenable: ThemeController.instance,
                      builder: (context, _) => SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: Icon(ThemeController.instance.isDark ? LucideIcons.moon : LucideIcons.sun, color: g.accent),
                        title: Text(tr('Dark mode')),
                        subtitle: Text(tr('Saved on this phone.')),
                        value: ThemeController.instance.isDark,
                        onChanged: (on) => ThemeController.instance.setDark(on),
                      ),
                    ),
                    const Divider(height: 20),
                    const LanguageSetting(),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  foregroundColor: AppColors.danger,
                  side: BorderSide(color: AppColors.danger.withValues(alpha: 0.5)),
                ),
                onPressed: () async {
                  final ok = await confirmDialog(context, title: tr('Log out?'), message: tr('You will need to sign in again.'), confirmText: tr('Log out'));
                  if (ok) await AccountService.signOut();
                },
                icon: const Icon(LucideIcons.logOut),
                label: Text(tr('Sign out')),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Asks for the current password, then the new one twice.
class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _hide = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    String? problem;
    if (_current.text.isEmpty) {
      problem = tr('Please type your current password.');
    } else if (_new.text.length < 6) {
      problem = tr('The new password must be at least 6 characters.');
    } else if (_new.text != _confirm.text) {
      problem = tr('The new passwords do not match.');
    } else if (_new.text == _current.text) {
      problem = tr('The new password is the same as the current one.');
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AccountService.changePassword(currentPassword: _current.text, newPassword: _new.text);
      if (!mounted) return;
      showSnack(context, tr('Password changed'));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          prefixIcon: const Icon(LucideIcons.lock),
          suffixIcon: IconButton(
            onPressed: () => setState(() => _hide = !_hide),
            icon: Icon(_hide ? LucideIcons.eyeOff : LucideIcons.eye),
          ),
        );
    return AlertDialog(
      title: Text(tr('Change password')),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: _current, obscureText: _hide, decoration: deco(tr('Current password'))),
              const SizedBox(height: 12),
              TextField(controller: _new, obscureText: _hide, decoration: deco(tr('New password (6+ characters)'))),
              const SizedBox(height: 12),
              TextField(controller: _confirm, obscureText: _hide, decoration: deco(tr('Repeat new password')), onSubmitted: (_) => _submit()),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: AppColors.danger)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr('Change password')),
        ),
      ],
    );
  }
}
