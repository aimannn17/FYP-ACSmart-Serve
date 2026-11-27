import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../i18n/translator.dart';
import '../services/account_service.dart';
import '../design/design.dart';
import 'action_feedback.dart';

/// "Forgot password?" on a login screen. Sends Firebase's reset e-mail.
Future<void> showForgotPasswordDialog(BuildContext context, {String initialEmail = ''}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _ForgotPasswordDialog(initialEmail: initialEmail),
  );
}

class _ForgotPasswordDialog extends StatefulWidget {
  const _ForgotPasswordDialog({required this.initialEmail});
  final String initialEmail;

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  late final _email = TextEditingController(text: widget.initialEmail.trim());
  bool _sending = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await AccountService.sendPasswordResetTo(_email.text);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AlertDialog(
      title: Text(tr('Reset your password')),
      content: SizedBox(
        width: 400,
        child: _sent
            ? Text(
                tr('If an account exists for {email}, a reset link has been sent. Check your inbox and spam folder, then log in with your new password.',
                    {'email': _email.text.trim()}),
                style: TextStyle(color: g.muted, height: 1.4),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Enter the e-mail you registered with. We will send you a link to choose a new password.'),
                      style: TextStyle(color: g.muted, height: 1.4)),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _email,
                    autofocus: widget.initialEmail.isEmpty,
                    keyboardType: TextInputType.emailAddress,
                    onSubmitted: (_) => _sending ? null : _send(),
                    decoration: InputDecoration(labelText: tr('Email'), prefixIcon: const Icon(LucideIcons.mail)),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!, style: const TextStyle(color: AppColors.danger)),
                  ],
                ],
              ),
      ),
      actions: _sent
          ? [FilledButton(onPressed: () => Navigator.pop(context), child: Text(tr('OK')))]
          : [
              TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
              FilledButton(
                onPressed: _sending ? null : _send,
                child: _sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(tr('Send reset link')),
              ),
            ],
    );
  }
}
