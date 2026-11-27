import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/technician_widgets.dart';
import 'package:ac_smartserve/features/technician/profile/technician_profile_form.dart';

// =====================================================
// TECHNICIAN APPROVAL SCREEN
// Shown by AuthGate (main.dart) while a technician is NOT approved.
// main.dart streams technicians/{uid}, so this screen is replaced by
// the technician home by itself the moment the admin approves.
//   pending   -> "waiting" message + edit phone / skills / areas
//   rejected  -> the admin's reason + edit profile + "Apply again"
//   no card   -> old account without a technicians doc: "Send application"
// =====================================================

class TechnicianApprovalScreen extends StatefulWidget {
  const TechnicianApprovalScreen({super.key, this.profile});

  /// null = this technician has no technicians/{uid} document yet.
  final TechnicianProfile? profile;

  @override
  State<TechnicianApprovalScreen> createState() => _TechnicianApprovalScreenState();
}

class _TechnicianApprovalScreenState extends State<TechnicianApprovalScreen> {
  bool _busy = false;

  Future<void> _runBusy(Future<void> Function() action, String success) async {
    setState(() => _busy = true);
    await runWithFeedback(context, action, success: success);
    if (mounted) setState(() => _busy = false);
  }

  /// Old technician account without a technicians doc: create the
  /// application now (the same data the register screen writes).
  Future<void> _sendApplication(Map<String, dynamic> user) => _runBusy(() async {
        final uid = currentUid;
        final name = asText(user['name'], 'Technician');
        final email = asText(user['email'], FirebaseAuth.instance.currentUser?.email ?? '');
        final phone = asText(user['phone']);
        await FirebaseFirestore.instance
            .collection('technicians')
            .doc(uid)
            .set(TechnicianService.newApplication(uid: uid, name: name, email: email, phone: phone));
        // If this fails the application still exists; the admin sees it in the list.
        try {
          await TechnicianService.notifyAdminsOfApplication(uid, name);
        } catch (_) {}
      }, tr('Application sent. Please wait for the admin to approve you.'));

  Future<void> _applyAgain() => _runBusy(
        () async => TechnicianService.reapply(await Actor.current()),
        tr('Application sent again. Please wait for the admin.'),
      );

  @override
  Widget build(BuildContext context) {
    final uid = currentUid;
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('AC Smart', style: TextStyle(fontWeight: FontWeight.bold)),
          actions: [
            const ThemeToggleButton(),
            const SizedBox(width: 4),
            IconButton(tooltip: tr('Sign out'), onPressed: AccountService.signOut, icon: const Icon(LucideIcons.logOut)),
            const SizedBox(width: 8),
          ],
        ),
        body: LiveBuilder<Map<String, dynamic>>(
          stream: () => AccountService.watchUser(uid),
          builder: (context, user) {
            final p = widget.profile;
            final List<Widget> children;
            if (p == null) {
              children = _missing(context, user);
            } else if (p.isRejected) {
              children = _rejected(context, p, user);
            } else {
              children = _pending(context, p, user);
            }
            return PageBody(maxWidth: 700, children: [
              ...children,
              const SizedBox(height: 20),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  foregroundColor: AppColors.danger,
                  side: BorderSide(color: AppColors.danger.withValues(alpha: 0.5)),
                ),
                onPressed: AccountService.signOut,
                icon: const Icon(LucideIcons.logOut),
                label: Text(tr('Sign out')),
              ),
            ]);
          },
        ),
      ),
    );
  }

  // ---------------- the three states ----------------

  List<Widget> _pending(BuildContext context, TechnicianProfile p, Map<String, dynamic> user) {
    final name = asText(user['name'], p.name);
    return [
      _hero(
        context,
        icon: LucideIcons.hourglass,
        color: AppColors.warning,
        title: tr('Waiting for admin approval'),
        message: tr('Thanks for registering, {name}! An admin will check your details. This page changes by itself the moment you are approved – you do not need to sign out.',
            {'name': name.split(' ').first}),
      ),
      const SizedBox(height: 16),
      _summary(context, p, user),
      const SizedBox(height: 16),
      NoticeBox(
        icon: LucideIcons.lightbulb,
        text: tr('Tip: add your phone number, skills and service areas below so the admin can approve you faster. Until you are approved you cannot see or accept any jobs.'),
      ),
      const SizedBox(height: 16),
      SectionCard(title: tr('Update your details'), child: _form(p, user)),
    ];
  }

  List<Widget> _rejected(BuildContext context, TechnicianProfile p, Map<String, dynamic> user) {
    return [
      _hero(
        context,
        icon: LucideIcons.ban,
        color: AppColors.danger,
        title: tr('Application not approved'),
        message: p.approvalReason.isEmpty
            ? tr('The admin did not give a reason.')
            : tr('Reason from the admin: {reason}', {'reason': tr(p.approvalReason)}),
        footer: p.reviewedAt == null ? null : tr('Reviewed {date}', {'date': formatDateTime(p.reviewedAt!)}),
      ),
      const SizedBox(height: 16),
      NoticeBox(
        icon: LucideIcons.notebookPen,
        text: tr('Fix your details below and tap "Save profile", then tap "Apply again" to send your application back to the admin.'),
      ),
      const SizedBox(height: 16),
      SectionCard(title: tr('Your details'), child: _form(p, user)),
      const SizedBox(height: 16),
      _summary(context, p, user),
      const SizedBox(height: 16),
      FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
        onPressed: _busy ? null : _applyAgain,
        icon: _busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
            : const Icon(LucideIcons.send),
        label: Text(tr('Apply again'), style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    ];
  }

  List<Widget> _missing(BuildContext context, Map<String, dynamic> user) {
    return [
      _hero(
        context,
        icon: LucideIcons.idCard,
        color: context.palette.accent,
        title: tr('Send your technician application'),
        message: tr('This is a technician account, but no application was saved for it (older accounts were made before admin approval existed). Send your application so the admin can review and approve you.'),
      ),
      const SizedBox(height: 16),
      SectionCard(
        title: tr('Your account'),
        child: Column(
          children: [
            InfoRow(icon: LucideIcons.user, label: tr('Name'), value: asText(user['name'])),
            InfoRow(icon: LucideIcons.mail, label: tr('E-mail'), value: asText(user['email'], FirebaseAuth.instance.currentUser?.email ?? '')),
            InfoRow(icon: LucideIcons.phone, label: tr('Phone'), value: asText(user['phone'], tr('Not given'))),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Text(tr('After sending, you can add your skills and service areas on the next screen.'),
          style: TextStyle(color: context.palette.muted, fontSize: 12)),
      const SizedBox(height: 16),
      FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
        onPressed: _busy ? null : () => _sendApplication(user),
        icon: _busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2))
            : const Icon(LucideIcons.send),
        label: Text(tr('Send application'), style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    ];
  }

  // ---------------- pieces ----------------

  Widget _form(TechnicianProfile p, Map<String, dynamic> user) => TechnicianProfileForm(
        key: const ValueKey('approval-profile-form'),
        uid: currentUid,
        profile: p,
        initialName: asText(user['name']),
        initialPhone: asText(user['phone']),
      );

  Widget _summary(BuildContext context, TechnicianProfile p, Map<String, dynamic> user) {
    return SectionCard(
      title: tr('Your application'),
      child: Column(
        children: [
          InfoRow(
            icon: LucideIcons.calendarClock,
            label: tr('Applied'),
            value: p.appliedAt == null ? tr('Just now') : formatDateTime(p.appliedAt!),
          ),
          InfoRow(icon: LucideIcons.user, label: tr('Name'), value: asText(user['name'], p.name)),
          InfoRow(icon: LucideIcons.mail, label: tr('E-mail'), value: p.email.isNotEmpty ? p.email : asText(user['email'])),
          InfoRow(icon: LucideIcons.phone, label: tr('Phone'), value: p.phone.isNotEmpty ? p.phone : asText(user['phone'], tr('Not given'))),
          InfoRow(icon: LucideIcons.wrench, label: tr('Skills'), value: p.skills.isEmpty ? tr('None yet') : p.skills.map(tr).join(', ')),
          InfoRow(
            icon: LucideIcons.mapPin,
            label: tr('Service areas'),
            value: p.serviceAreas.isEmpty ? tr('None yet') : p.serviceAreas.join(', '),
          ),
        ],
      ),
    );
  }

  Widget _hero(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String message,
    String? footer,
  }) {
    final g = context.palette;
    return AppCard(
      hoverEffect: false,
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          CircleAvatar(radius: 34, backgroundColor: color.withValues(alpha: 0.15), child: Icon(icon, color: color, size: 36)),
          const SizedBox(height: 14),
          Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center, style: TextStyle(color: g.muted, height: 1.4)),
          if (footer != null) ...[
            const SizedBox(height: 8),
            Text(footer, style: TextStyle(color: g.muted, fontSize: 12)),
          ],
        ],
      ),
    );
  }
}
