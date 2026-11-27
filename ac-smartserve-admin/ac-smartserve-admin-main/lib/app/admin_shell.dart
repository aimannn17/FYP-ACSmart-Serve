import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/customers/customers_page.dart';
import 'package:ac_smartserve/modules/dashboard/dashboard_page.dart';
import 'package:ac_smartserve/modules/iot_monitoring/iot_page.dart';
import 'package:ac_smartserve/modules/notifications/notifications_page.dart';
import 'package:ac_smartserve/modules/payments/payments_page.dart';
import 'package:ac_smartserve/modules/service_reports/service_reports_module.dart';
import 'package:ac_smartserve/modules/service_requests/service_requests_module.dart';
import 'package:ac_smartserve/modules/settings/settings_module.dart';
import 'package:ac_smartserve/modules/subscriptions/subscriptions_page.dart';
import 'package:ac_smartserve/modules/technicians/technicians_module.dart';
import 'package:ac_smartserve/shared/admin_common.dart';

// =====================================================
// ADMIN SHELL
// Navy sidebar (10 modules) + top bar + the selected module.
// Each module lives in lib/modules/<name>/.
// =====================================================

/// One sidebar module. [builder] gets the tab to open first.
class AdminModule {
  const AdminModule(this.label, this.icon, this.builder);

  final String label;
  final IconData icon;
  final Widget Function(int initialTab) builder;
}

final List<AdminModule> adminModules = [
  AdminModule('Dashboard', LucideIcons.layoutDashboard, (_) => const DashboardView()),
  AdminModule('Service Requests', LucideIcons.clipboardList, (t) => ServiceRequestsModule(initialTab: t)),
  AdminModule('Customers', LucideIcons.users, (_) => const CustomersView()),
  AdminModule('Technicians', LucideIcons.hardHat, (t) => TechniciansModule(initialTab: t)),
  AdminModule('Service Reports', LucideIcons.fileText, (t) => ServiceReportsModule(initialTab: t)),
  AdminModule('IoT Monitoring', LucideIcons.radioTower, (_) => const IotMonitoringView()),
  AdminModule('Subscriptions', LucideIcons.crown, (_) => const SubscriptionsView()),
  AdminModule('Payments', LucideIcons.banknote, (_) => const PaymentsView()),
  AdminModule('Notifications', LucideIcons.bell, (_) => const AdminNotificationsView()),
  AdminModule('Settings', LucideIcons.settings, (t) => SettingsModule(initialTab: t)),
];

/// Old page names that are now a tab inside a module, so
/// AdminNav.go(context, 'Quotations') keeps working.
const Map<String, (String, int)> adminPageAliases = {
  'Quotations': ('Service Requests', 1),
  'Scheduling': ('Technicians', 1),
  'Ratings & Feedback': ('Service Reports', 1),
  'System Ops': ('Settings', 1),
};

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _module = 0;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    // Once per start: make sure the AC Care plan prices exist
    // (settings/plans). The phone app and the security rules need them.
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensurePlanSettings());
  }

  Future<void> _ensurePlanSettings() async {
    try {
      final created = await CareService.ensureSettings(await Actor.current());
      if (created && mounted) {
        final prices = CareSettings.defaults.ordered.map((p) => '${p.name} ${p.priceText}').join(', ');
        showSnack(context, 'AC Care plans were set up with the default prices ($prices). You can change them in Settings.');
      }
    } catch (e) {
      if (mounted) showSnack(context, 'Could not check the AC Care plan settings: ${friendlyError(e)}', error: true);
    }
  }

  /// Opens a module (or an old page name that is now a tab).
  void _goTo(String label) {
    final alias = adminPageAliases[label];
    final name = alias?.$1 ?? label;
    final i = adminModules.indexWhere((m) => m.label == name);
    if (i < 0) return;
    // Close any open dialog first, so the new page is visible.
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _module = i;
      _tab = alias?.$2 ?? 0;
    });
  }

  void _select(int i) => setState(() {
        _module = i;
        _tab = 0;
      });

  Future<void> _logout() async {
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: 'You will need to sign in again to use AC Smart Admin.',
      confirmText: 'Logout',
    );
    // Back to the login page happens automatically (authStateChanges).
    if (ok) await AccountService.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    // Narrow windows / tablets: icon-only sidebar.
    final compact = width < 1100;
    final current = adminModules[_module.clamp(0, adminModules.length - 1)];

    return Scaffold(
      body: Row(
        children: [
          _Sidebar(
            compact: compact,
            selected: _module,
            onSelect: _select,
            onLogout: _logout,
          ),
          Expanded(
            child: Column(
              children: [
                _TopBar(title: current.label, onNotifications: () => _goTo('Notifications')),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(compact ? 20 : 28, 20, compact ? 20 : 28, 0),
                    // AdminNav lets a page jump to another page,
                    // e.g. Dashboard "Pending Approvals" -> Technicians.
                    child: AdminNav(
                      onGo: _goTo,
                      child: KeyedSubtree(key: ValueKey('${current.label}#$_tab'), child: current.builder(_tab)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.compact, required this.selected, required this.onSelect, required this.onLogout});

  final bool compact;
  final int selected;
  final ValueChanged<int> onSelect;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: compact ? 76 : 252,
      color: p.sidebar,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(compact ? 0 : 20, 22, compact ? 0 : 20, 22),
              child: Row(
                mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(11)),
                    child: const Icon(LucideIcons.snowflake, color: Colors.white, size: 20),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('AC Smart', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16, color: p.onSidebar)),
                          Text('Admin Console', style: TextStyle(color: p.onSidebar.withValues(alpha: 0.6), fontSize: 12)),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (var i = 0; i < adminModules.length; i++)
                    adminModules[i].label == 'Notifications'
                        ? UnreadCount(
                            recipientId: adminsRecipient,
                            prefsUid: adminUid,
                            builder: (context, unread) => SidebarItem(
                              icon: adminModules[i].icon,
                              label: adminModules[i].label,
                              selected: i == selected,
                              compact: compact,
                              badge: unread,
                              onTap: () => onSelect(i),
                            ),
                          )
                        : SidebarItem(
                            icon: adminModules[i].icon,
                            label: adminModules[i].label,
                            selected: i == selected,
                            compact: compact,
                            onTap: () => onSelect(i),
                          ),
                ],
              ),
            ),
            Divider(color: p.onSidebar.withValues(alpha: 0.1), height: 1),
            const SizedBox(height: 6),
            SidebarItem(
              icon: LucideIcons.logOut,
              label: 'Logout',
              selected: false,
              compact: compact,
              color: const Color(0xFFFF9B9B),
              onTap: onLogout,
            ),
            const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.onNotifications});

  final String title;
  final VoidCallback onNotifications;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(color: p.surface, border: Border(bottom: BorderSide(color: p.border))),
      child: Row(
        children: [
          Expanded(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ),
          NotificationBell(recipientId: adminsRecipient, prefsUid: adminUid, onTap: onNotifications),
          const ThemeToggleButton(),
          const SizedBox(width: 12),
          Container(width: 1, height: 28, color: p.border),
          const SizedBox(width: 12),
          StreamBuilder<Map<String, dynamic>>(
            stream: AccountService.watchUser(adminUid),
            builder: (context, snap) {
              final name = asText(snap.data?['name'], 'Admin');
              return Row(
                children: [
                  CircleAvatar(
                    radius: 16,
                    backgroundColor: p.accentSoft,
                    child: Text(name.isEmpty ? 'A' : name[0].toUpperCase(), style: TextStyle(color: p.accent, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                        Text('Administrator', style: TextStyle(color: p.muted, fontSize: 11.5)),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
