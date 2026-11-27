import 'package:ac_shared/ac_shared.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/location/address_form.dart';
import 'package:ac_smartserve/features/customer/customer_navigation.dart';

// =====================================================
// CUSTOMER SETTINGS
// Profile (name / phone / address), password, notification
// preferences, light / dark mode and About. Every switch and button
// here really saves something – nothing is just for show.
// =====================================================

class CustomerSettingsPage extends StatelessWidget {
  const CustomerSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = currentUid;
    final email = FirebaseAuth.instance.currentUser?.email ?? '';
    final g = context.palette;
    return PageBody(
      children: [
        PageHeader(title: tr('Settings'), subtitle: tr('Your profile, security and app preferences.')),
        SectionCard(title: tr('Profile'), child: _ProfileForm(uid: uid)),
        const SizedBox(height: 16),
        SectionCard(
          title: tr('Password'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(LucideIcons.rotateCcwKey, color: g.accent),
                title: Text(tr('Change password')),
                subtitle: Text(tr('You need your current password.')),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: () => showDialog<void>(context: context, builder: (_) => const _ChangePasswordDialog()),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(LucideIcons.mailCheck, color: g.accent),
                title: Text(tr('Email me a reset link')),
                subtitle: Text(email.isEmpty ? tr('No e-mail on this account') : tr('Sent to {email}', {'email': email})),
                trailing: const Icon(LucideIcons.chevronRight),
                onTap: email.isEmpty
                    ? null
                    : () async {
                        final ok = await confirmDialog(
                          context,
                          title: tr('Send reset link?'),
                          message: tr('We will e-mail a password reset link to {email}.', {'email': email}),
                          confirmText: tr('Send'),
                        );
                        if (!ok || !context.mounted) return;
                        await runWithFeedback(context, AccountService.sendPasswordReset,
                            success: tr('Reset link sent to {email}. Check your inbox (and spam folder).', {'email': email}));
                      },
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: tr('Notifications'),
          child: NotificationPrefsEditor(
            uid: uid,
            categories: const [
              NotificationCategory.requests,
              NotificationCategory.schedule,
              NotificationCategory.feedback,
              NotificationCategory.iot,
            ],
          ),
        ),
        const SizedBox(height: 16),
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
                  onChanged: (v) => ThemeController.instance.setDark(v),
                ),
              ),
              const Divider(height: 20),
              const LanguageSetting(),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: tr('About'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InfoRow(icon: LucideIcons.snowflake, label: tr('App'), value: 'AC Smart'),
              InfoRow(icon: LucideIcons.user, label: tr('Signed in as'), value: email.isEmpty ? tr('Unknown') : email),
              InfoRow(icon: LucideIcons.idCard, label: tr('Account type'), value: tr('Customer')),
              const SizedBox(height: 8),
              Text(
                tr('IoT control is simulated until a real AC device is connected. Phone pop-ups for notifications appear while the app is open or in the background; push when the app is closed is not set up yet.'),
                style: TextStyle(color: g.muted, fontSize: 12),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: () async {
                  final ok = await confirmDialog(context, title: tr('Log out?'), message: tr('You will need to sign in again.'), confirmText: tr('Log out'));
                  if (ok) await AccountService.signOut();
                },
                icon: const Icon(LucideIcons.logOut),
                label: Text(tr('Log out')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------
// PROFILE FORM
// -----------------------------------------------------

class _ProfileForm extends StatefulWidget {
  const _ProfileForm({required this.uid});
  final String uid;

  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = AddressFormController();
  ServiceAddress _savedAddress = ServiceAddress.empty;
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await AccountService.watchUser(widget.uid).first;
      if (!mounted) return;
      setState(() {
        _name.text = asText(d['name']);
        _phone.text = asText(d['phone']);
        _savedAddress = ServiceAddress.fromUser(d);
        _address.set(_savedAddress);
        _loaded = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _loaded = true);
        showSnack(context, friendlyError(e), error: true);
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // An empty address is allowed (it just is not filled into bookings);
    // a half-filled one is not. An address that was not touched (for
    // example an old one-line address) is left as it is.
    final address = _address.value;
    final changed = address != _savedAddress;
    if (changed && !address.isEmpty && !_address.validate()) {
      showSnack(context, tr('Please complete your service address (the boxes marked in red).'), error: true);
      return;
    }
    setState(() => _saving = true);
    final ok = await runWithFeedback(
      context,
      () => AccountService.updateProfile(widget.uid, name: _name.text, phone: _phone.text, address: changed ? address : null),
      success: tr('Profile saved.'),
    );
    if (ok && changed) _savedAddress = address;
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const LoadingView();
    return Column(
      children: [
        TextField(
          controller: _name,
          maxLength: 60,
          decoration: InputDecoration(labelText: tr('Name'), prefixIcon: const Icon(LucideIcons.user)),
        ),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          maxLength: 20,
          decoration: InputDecoration(labelText: tr('Phone'), prefixIcon: const Icon(LucideIcons.phone)),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(tr('Service Location'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            tr('Used to fill in new bookings. Changing it here does not change requests you already made.'),
            style: TextStyle(color: context.palette.muted, fontSize: 13),
          ),
        ),
        const SizedBox(height: 12),
        AddressForm(controller: _address, enabled: !_saving),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(LucideIcons.save),
            label: Text(tr('Save profile')),
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------
// CHANGE PASSWORD (current + new + confirm)
// -----------------------------------------------------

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
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    String? problem;
    if (_current.text.isEmpty) {
      problem = tr('Please enter your current password.');
    } else if (_new.text.length < 6) {
      problem = tr('The new password must be at least 6 characters.');
    } else if (_new.text != _confirm.text) {
      problem = tr('The new passwords do not match.');
    } else if (_new.text == _current.text) {
      problem = tr('The new password must be different from the current one.');
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AccountService.changePassword(currentPassword: _current.text, newPassword: _new.text);
      if (!mounted) return;
      Navigator.pop(context);
      showSnack(context, tr('Password changed.'));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) => InputDecoration(
          labelText: label,
          suffixIcon: IconButton(
            tooltip: _hide ? tr('Show') : tr('Hide'),
            icon: Icon(_hide ? LucideIcons.eye : LucideIcons.eyeOff),
            onPressed: () => setState(() => _hide = !_hide),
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
              TextField(controller: _new, obscureText: _hide, decoration: deco(tr('New password (min 6 characters)'))),
              const SizedBox(height: 12),
              TextField(controller: _confirm, obscureText: _hide, decoration: deco(tr('Confirm new password'))),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: AppColors.danger)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr('Change password')),
        ),
      ],
    );
  }
}
