import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/shared/admin_common.dart';
import 'package:ac_smartserve/modules/subscriptions/plan_settings_editor.dart';
import 'package:ac_smartserve/modules/settings/sample_data.dart';

// =====================================================
// SETTINGS PAGE
// Every item here really does something. Nothing is a placeholder.
//   Profile, Security, Appearance, Notification preferences,
//   Service categories, AC Care plans, Users & roles, System info,
//   Data tools.
// =====================================================

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 20);
    return ListView(
      children: const [
        AdminPageTitle('Settings'),
        SectionCard(title: 'Admin Profile', child: _ProfileSection()),
        gap,
        SectionCard(title: 'Security', child: _SecuritySection()),
        gap,
        SectionCard(title: 'Appearance', child: _AppearanceSection()),
        gap,
        SectionCard(title: 'Notification Preferences', child: _NotificationSection()),
        gap,
        SectionCard(title: 'Service Categories', child: _CategoriesSection()),
        gap,
        SectionCard(title: 'AC Care Plans', child: CarePlansEditor()),
        gap,
        SectionCard(title: 'Users & Roles', child: _UsersSection()),
        gap,
        SectionCard(title: 'System Info', child: _SystemInfoSection()),
        gap,
        SectionCard(title: 'Data Tools', child: _DataToolsSection()),
        SizedBox(height: 10),
      ],
    );
  }
}

TextStyle _hint(BuildContext context) => TextStyle(color: context.palette.muted, fontSize: 12);

// =====================================================
// PROFILE
// =====================================================

class _ProfileSection extends StatefulWidget {
  const _ProfileSection();

  @override
  State<_ProfileSection> createState() => _ProfileSectionState();
}

class _ProfileSectionState extends State<_ProfileSection> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _loaded = false;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    await runWithFeedback(
      context,
      () => AccountService.updateProfile(adminUid, name: _name.text, phone: _phone.text),
      success: 'Profile saved',
    );
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return StreamBuilder<Map<String, dynamic>>(
      stream: AccountService.watchUser(adminUid),
      builder: (context, snap) {
        if (snap.hasData && !_loaded) {
          // Fill the boxes once; after that the admin's typing wins.
          _loaded = true;
          _name.text = asText(snap.data!['name']);
          _phone.text = asText(snap.data!['phone']);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InfoRow(icon: LucideIcons.mail, label: 'Email', value: user?.email ?? ''),
            InfoRow(icon: LucideIcons.idCard, label: 'Role', value: asText(snap.data?['role'], 'admin')),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 300,
                  child: TextField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Display name', isDense: true),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone (optional)', isDense: true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text('Your name is shown in request timelines and notifications ("Assigned by …").', style: _hint(context)),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _saving || !snap.hasData ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(LucideIcons.save, size: 18),
              label: const Text('Save profile'),
            ),
          ],
        );
      },
    );
  }
}

// =====================================================
// SECURITY
// =====================================================

class _SecuritySection extends StatelessWidget {
  const _SecuritySection();

  Future<void> _sendReset(BuildContext context) async {
    final email = FirebaseAuth.instance.currentUser?.email ?? 'your email';
    final ok = await confirmDialog(
      context,
      title: 'Send password reset email?',
      message: 'Firebase will send a reset link to $email.',
      confirmText: 'Send',
    );
    if (!ok || !context.mounted) return;
    await runWithFeedback(context, AccountService.sendPasswordReset, success: 'Reset email sent to $email');
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(LucideIcons.keyRound),
          title: const Text('Change password'),
          subtitle: const Text('You will be asked for your current password first.'),
          trailing: const Icon(LucideIcons.chevronRight, size: 16),
          onTap: () => showDialog<void>(context: context, builder: (_) => const _ChangePasswordDialog()),
        ),
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(LucideIcons.mailCheck),
          title: const Text('Send password reset email'),
          subtitle: const Text('Useful if you forgot your current password.'),
          trailing: const Icon(LucideIcons.chevronRight, size: 16),
          onTap: () => _sendReset(context),
        ),
      ],
    );
  }
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _repeat = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_current.text.isEmpty || _new.text.isEmpty) {
      setState(() => _error = 'Please fill in all boxes.');
      return;
    }
    if (_new.text != _repeat.text) {
      setState(() => _error = 'The two new passwords are not the same.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AccountService.changePassword(currentPassword: _current.text, newPassword: _new.text);
      if (!mounted) return;
      Navigator.pop(context);
      showSnack(context, 'Password changed');
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) => InputDecoration(
      labelText: label,
      suffixIcon: IconButton(
        icon: Icon(_hide ? LucideIcons.eyeOff : LucideIcons.eye),
        onPressed: () => setState(() => _hide = !_hide),
      ),
    );
    return AlertDialog(
      title: const Text('Change password'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _current, obscureText: _hide, decoration: deco('Current password')),
            const SizedBox(height: 12),
            TextField(controller: _new, obscureText: _hide, decoration: deco('New password (at least 6 characters)')),
            const SizedBox(height: 12),
            TextField(
              controller: _repeat,
              obscureText: _hide,
              decoration: deco('Repeat new password'),
              onSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Change password'),
        ),
      ],
    );
  }
}

// =====================================================
// APPEARANCE + NOTIFICATIONS
// =====================================================

class _AppearanceSection extends StatelessWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeController.instance,
      builder: (context, _) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: const Icon(LucideIcons.moon),
        title: const Text('Dark mode'),
        subtitle: const Text('Saved on this computer, so it is remembered next time.'),
        value: ThemeController.instance.isDark,
        onChanged: ThemeController.instance.setDark,
      ),
    );
  }
}

class _NotificationSection extends StatelessWidget {
  const _NotificationSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Choose which admin notifications appear in the Notifications page and its badge.', style: _hint(context)),
        const SizedBox(height: 6),
        NotificationPrefsEditor(uid: adminUid),
      ],
    );
  }
}

// =====================================================
// SERVICE CATEGORIES (settings/app.serviceCategories)
// The customer's booking screen reads this list.
// =====================================================

class _CategoriesSection extends StatefulWidget {
  const _CategoriesSection();

  @override
  State<_CategoriesSection> createState() => _CategoriesSectionState();
}

class _CategoriesSectionState extends State<_CategoriesSection> {
  final _newName = TextEditingController();

  @override
  void dispose() {
    _newName.dispose();
    super.dispose();
  }

  Future<bool> _save(List<String> list, String success) =>
      runWithFeedback(context, () => AppSettingsService.saveServiceCategories(list), success: success);

  Future<void> _add(List<String> current) async {
    final name = _newName.text.trim();
    if (name.isEmpty) return;
    if (current.any((c) => c.toLowerCase() == name.toLowerCase())) {
      showSnack(context, '"$name" is already in the list.', error: true);
      return;
    }
    if (await _save([...current, name], 'Added "$name"')) _newName.clear();
  }

  Future<void> _rename(List<String> current, int i) async {
    final ctrl = TextEditingController(text: current[i]);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename category'),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Name'),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    // Not disposed here: the dialog's TextField is still on screen during
    // the closing animation, and a disposed controller would throw.
    if (newName == null || newName.trim().isEmpty || newName.trim() == current[i] || !mounted) return;
    final list = [...current]..[i] = newName.trim();
    await _save(list, 'Renamed to "${newName.trim()}"');
  }

  Future<void> _remove(List<String> current, int i) async {
    final ok = await confirmDialog(
      context,
      title: 'Remove "${current[i]}"?',
      message: 'Customers will no longer be able to choose it when booking. Old requests keep their category.',
      confirmText: 'Remove',
      danger: true,
    );
    if (!ok || !mounted) return;
    await _save([...current]..removeAt(i), 'Removed "${current[i]}"');
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<String>>(
      stream: AppSettingsService.serviceCategories(),
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final list = snap.data!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'These are the services customers can choose when they book. At least one is required.',
              style: _hint(context),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < list.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(LucideIcons.wrench),
                title: Text(list[i]),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Rename',
                      icon: const Icon(LucideIcons.pencil),
                      onPressed: () => _rename(list, i),
                    ),
                    IconButton(
                      tooltip: list.length <= 1 ? 'Keep at least one category' : 'Remove',
                      icon: const Icon(LucideIcons.trash2),
                      color: AppColors.danger,
                      onPressed: list.length <= 1 ? null : () => _remove(list, i),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _newName,
                    decoration: const InputDecoration(isDense: true, labelText: 'New category, e.g. "Gas Top-up"'),
                    onSubmitted: (_) => _add(list),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(onPressed: () => _add(list), icon: const Icon(LucideIcons.plus), label: const Text('Add')),
              ],
            ),
          ],
        );
      },
    );
  }
}

// =====================================================
// USERS & ROLES (read-only on purpose)
// =====================================================

class _UsersSection extends StatelessWidget {
  const _UsersSection();

  static const _order = ['admin', 'technician', 'customer'];
  static const _labels = {'admin': 'Admins', 'technician': 'Technicians', 'customer': 'Customers'};
  static const _icons = {
    'admin': LucideIcons.shieldUser,
    'technician': LucideIcons.hardHat,
    'customer': LucideIcons.user,
  };

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('users').snapshots(),
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();

        final groups = <String, List<Map<String, dynamic>>>{};
        for (final d in snap.data!.docs) {
          final role = asText(d.data()['role'], 'other').toLowerCase();
          groups.putIfAbsent(_order.contains(role) ? role : 'other', () => []).add({...d.data(), '_id': d.id});
        }
        final keys = [..._order.where(groups.containsKey), if (groups.containsKey('other')) 'other'];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NoticeBox(
              icon: LucideIcons.shield,
              text:
                  'This list is read-only on purpose. Admin rights can only be given in the Firebase console '
                  '(users/<uid>, field role = "admin"), so nobody can make themselves an admin from an app. '
                  'Technician accounts are approved on the Technicians page.',
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => AdminNav.go(context, 'Technicians'),
                icon: const Icon(LucideIcons.userCheck, size: 18),
                label: const Text('Go to technician approvals'),
              ),
            ),
            Text('${snap.data!.docs.length} users in total', style: _hint(context)),
            for (final k in keys)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                leading: Icon(_icons[k] ?? LucideIcons.circleQuestionMark),
                title: Text('${_labels[k] ?? 'No / unknown role'} (${groups[k]!.length})'),
                children: [
                  for (final u
                      in (groups[k]!
                        ..sort((a, b) => asText(a['name']).toLowerCase().compareTo(asText(b['name']).toLowerCase()))))
                    ListTile(
                      dense: true,
                      title: Text(asText(u['name'], '(no name)')),
                      subtitle: Text(
                        [
                          asText(u['email']),
                          if (k == 'other') 'role: "${asText(u['role'])}"',
                        ].where((s) => s.isNotEmpty).join('  •  '),
                      ),
                    ),
                ],
              ),
          ],
        );
      },
    );
  }
}

// =====================================================
// SYSTEM INFO
// =====================================================

class _SystemInfoSection extends StatefulWidget {
  const _SystemInfoSection();

  @override
  State<_SystemInfoSection> createState() => _SystemInfoSectionState();
}

class _SystemInfoSectionState extends State<_SystemInfoSection> {
  static const _collections = [
    'serviceRequests',
    'serviceReports',
    'technicians',
    'users',
    'airConditioners',
    'feedback',
    'notifications',
    'subscriptions',
    'quotations',
    'payments',
    'settings',
  ];

  late Future<Map<String, int?>> _counts = _load();

  /// Counts each collection. count() reads only a number; if this
  /// platform does not support it we fall back to reading the list.
  /// null = could not read (for example the rules said no).
  Future<Map<String, int?>> _load() async {
    final db = FirebaseFirestore.instance;
    Future<int?> one(String name) async {
      try {
        final s = await db.collection(name).count().get();
        return s.count ?? 0;
      } catch (_) {
        try {
          return (await db.collection(name).get()).size;
        } catch (_) {
          return null;
        }
      }
    }

    final values = await Future.wait(_collections.map(one));
    return {for (var i = 0; i < _collections.length; i++) _collections[i]: values[i]};
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    String projectId;
    try {
      projectId = Firebase.app().options.projectId;
    } catch (_) {
      projectId = 'unknown';
    }
    final g = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InfoRow(icon: LucideIcons.cloud, label: 'Firebase project', value: projectId),
        InfoRow(icon: LucideIcons.mail, label: 'Signed in as', value: user?.email ?? ''),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Icon(LucideIcons.fingerprintPattern, size: 20, color: g.accent),
              const SizedBox(width: 12),
              SizedBox(
                width: 110,
                child: Text('Admin uid', style: TextStyle(color: g.muted)),
              ),
              Expanded(
                child: SelectableText(
                  user?.uid ?? '',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Expanded(
              child: Text('Documents per collection', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _counts = _load()),
              icon: const Icon(LucideIcons.refreshCw, size: 18),
              label: const Text('Refresh'),
            ),
          ],
        ),
        FutureBuilder<Map<String, int?>>(
          future: _counts,
          builder: (context, snap) {
            if (!snap.hasData) return const LinearProgressIndicator();
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final e in snap.data!.entries)
                  Container(
                    width: 170,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: g.accent.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: g.accent.withValues(alpha: 0.25)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.key, style: TextStyle(color: g.muted, fontSize: 12)),
                        Text(
                          e.value == null ? 'no access' : '${e.value}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        const NoticeBox(
          icon: LucideIcons.info,
          color: AppColors.warning,
          text:
              'Not set up yet:\n'
              '• Push notifications (FCM): notifications are in-app only. Users see them when they open the app.\n'
              '• IoT hardware: no real AC devices are connected. Units are simulated unless switched to '
              '"Real device" on the IoT Monitoring page.',
        ),
      ],
    );
  }
}

// =====================================================
// DATA TOOLS
// =====================================================

class _DataToolsSection extends StatelessWidget {
  const _DataToolsSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _ToolTile(
          icon: LucideIcons.cloudUpload,
          title: 'Add sample data',
          subtitle:
              'Adds starter requests, technicians and simulated AC units – only to collections that are '
              'completely empty. Subscriptions, quotations and payments are never added: they only come from '
              'real payments and completed jobs.',
          run: seedSampleData,
        ),
        const Divider(),
        _ToolTile(
          icon: LucideIcons.clockArrowUp,
          title: 'Update old subscriptions',
          subtitle:
              'Subscriptions made before plans had real dates get a plan id, a real expiry date and a '
              'subscription year, so plan benefits can be checked. Subscriptions that are already up to date '
              'are not touched.',
          confirmTitle: 'Update old subscriptions?',
          confirmMessage:
              'Old subscriptions get an expiry date from their saved "next payment" date (or one paid period '
              'from their start). Prices are taken from the current plan settings. This cannot be undone.',
          run: () async {
            final n = await CareService.migrateOld(await Actor.current());
            return n == 0
                ? 'Every subscription is already up to date.'
                : '$n subscription${n == 1 ? ' was' : 's were'} updated.';
          },
        ),
        const Divider(),
        _ToolTile(
          icon: LucideIcons.pin,
          title: 'Give old requests a number',
          subtitle:
              'Requests made before request numbers existed show "#ABC123". This gives each one a '
              'proper number (SR-1001 …), oldest first. Requests that already have a number are not touched.',
          run: () async {
            final n = await RequestService.assignMissingNumbers();
            return n == 0 ? 'Every request already has a number.' : '$n request${n == 1 ? '' : 's'} got a number.';
          },
        ),
        const Divider(),
        _ToolTile(
          icon: LucideIcons.link,
          title: 'Link old reports to customers',
          subtitle:
              'Older service reports have no customerId, so customers cannot open them under the new security '
              'rules. This copies it from the matching request.',
          run: () async {
            final n = await RequestService.backfillReportOwners();
            return n == 0
                ? 'All reports are already linked.'
                : '$n report${n == 1 ? '' : 's'} linked to their customer.';
          },
        ),
      ],
    );
  }
}

/// One tool: a button that shows a spinner while it runs and the
/// result (e.g. "3 requests got a number") afterwards.
class _ToolTile extends StatefulWidget {
  const _ToolTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.run,
    this.confirmTitle,
    this.confirmMessage = '',
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Future<String> Function() run;

  /// When set, the admin is asked first.
  final String? confirmTitle;
  final String confirmMessage;

  @override
  State<_ToolTile> createState() => _ToolTileState();
}

class _ToolTileState extends State<_ToolTile> {
  bool _running = false;
  String? _result;
  bool _failed = false;

  Future<void> _go() async {
    if (widget.confirmTitle != null) {
      final ok = await confirmDialog(
        context,
        title: widget.confirmTitle!,
        message: widget.confirmMessage,
        confirmText: 'Run',
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _running = true;
      _result = null;
    });
    try {
      final msg = await widget.run();
      if (!mounted) return;
      setState(() {
        _result = msg;
        _failed = false;
      });
      showSnack(context, msg);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _result = friendlyError(e);
        _failed = true;
      });
      showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(widget.icon, color: context.palette.accent),
      title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.subtitle),
          if (_result != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _result!,
                style: TextStyle(color: _failed ? AppColors.danger : AppColors.success, fontWeight: FontWeight.w600),
              ),
            ),
        ],
      ),
      trailing: FilledButton.tonal(
        onPressed: _running ? null : _go,
        child: _running
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Text('Run'),
      ),
    );
  }
}
