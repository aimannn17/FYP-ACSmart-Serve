import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';

/// "Profile" tab: who is signed in, and links to the account pages.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  Future<void> _logout(BuildContext context) async {
    final ok = await confirmDialog(
      context,
      title: tr('Log out?'),
      message: tr('You will need to sign in again to use the app.'),
      confirmText: tr('Logout'),
    );
    if (!ok || !context.mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    await AccountService.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final uid = currentUid;
    return PageBody(
      maxWidth: 680,
      children: [
        StreamBuilder<Map<String, dynamic>>(
          stream: AccountService.watchUser(uid),
          builder: (context, snap) => _ProfileHeader(data: snap.data ?? const {}, uid: uid),
        ),
        SectionTitle(tr('Account')),
        _MenuGroup(children: [
          _MenuTile(
            icon: LucideIcons.userCog,
            title: tr('Profile and Settings'),
            subtitle: tr('Name, phone, address, password and language'),
            onTap: () => RoleShell.go(context, CustomerMenu.settings),
          ),
          _MenuTile(
            icon: LucideIcons.bell,
            title: tr('Notifications'),
            onTap: () => RoleShell.go(context, CustomerMenu.notifications),
          ),
        ]),
        SectionTitle(tr('Plan and payments')),
        _MenuGroup(children: [
          _MenuTile(
            icon: LucideIcons.crown,
            title: tr('My Subscription'),
            subtitle: tr('Basic, Standard or Premium AC Care plan'),
            onTap: () => RoleShell.go(context, CustomerMenu.subscription),
          ),
          _MenuTile(
            icon: LucideIcons.receiptText,
            title: tr('Payment History'),
            onTap: () => RoleShell.go(context, CustomerMenu.payments),
          ),
          _MenuTile(
            icon: LucideIcons.star,
            title: tr('Ratings / Feedback'),
            onTap: () => RoleShell.go(context, CustomerMenu.ratings),
          ),
        ]),
        SectionTitle(tr('Preferences')),
        _MenuGroup(children: [
          ListenableBuilder(
            listenable: ThemeController.instance,
            builder: (context, _) => SwitchListTile(
              secondary: const Icon(LucideIcons.moon),
              title: Text(tr('Dark mode')),
              value: ThemeController.instance.isDark,
              onChanged: ThemeController.instance.setDark,
            ),
          ),
        ]),
        const SizedBox(height: AppSpacing.xl),
        AppButton.secondary(
          label: tr('Logout'),
          icon: LucideIcons.logOut,
          expand: true,
          onPressed: () => _logout(context),
        ),
      ],
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({required this.data, required this.uid});
  final Map<String, dynamic> data;
  final String uid;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final name = asText(data['name'], tr('Customer'));
    final email = asText(data['email']);
    final phone = asText(data['phone']);
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return AppCard(
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: p.accentSoft,
            child: Text(initial, style: TextStyle(color: p.accent, fontSize: 24, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                if (email.isNotEmpty) Text(email, style: TextStyle(color: p.muted)),
                if (phone.isNotEmpty) Text(phone, style: TextStyle(color: p.muted)),
                const SizedBox(height: AppSpacing.sm),
                StreamBuilder<Subscription?>(
                  stream: CareService.watch(uid),
                  builder: (context, snap) {
                    final sub = snap.data;
                    final active = sub != null && sub.isActiveAt(DateTime.now());
                    return StatusBadge(
                      active ? sub.planName : 'No plan',
                      color: active ? planColor(sub.planId) : p.muted,
                      icon: LucideIcons.crown,
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// White card holding a list of menu rows.
class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(indent: 56, color: p.border),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({required this.icon, required this.title, required this.onTap, this.subtitle = ''});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: IconBox(icon, size: 36),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: subtitle.isEmpty ? null : Text(subtitle, style: TextStyle(color: context.palette.muted, fontSize: 12.5)),
      trailing: Icon(LucideIcons.chevronRight, color: context.palette.muted, size: 18),
      onTap: onTap,
    );
  }
}
