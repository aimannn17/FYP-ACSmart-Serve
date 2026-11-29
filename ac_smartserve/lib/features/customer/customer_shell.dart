import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/history/history_hub_page.dart';
import 'package:ac_smartserve/features/customer/home/customer_home_page.dart';
import 'package:ac_smartserve/features/customer/my_ac/iot_control_screen.dart';
import 'package:ac_smartserve/features/customer/my_ac/my_acs_page.dart';
import 'package:ac_smartserve/features/customer/profile/customer_settings_page.dart';
import 'package:ac_smartserve/features/customer/profile/profile_page.dart';
import 'package:ac_smartserve/features/customer/services/services_page.dart';
import 'package:ac_smartserve/features/customer/subscription/subscription_screen.dart';

/// The frame of the customer app: bottom navigation (Home, My AC,
/// Services, History, Profile) on phones and a sidebar on wide screens.
///
/// Every page keeps its own name, so `RoleShell.go(context, CustomerMenu.book)`
/// works from anywhere; the page opens inside its tab.
class CustomerShell extends StatelessWidget {
  const CustomerShell({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = currentUid;
    return StreamBuilder<Map<String, dynamic>>(
      stream: AccountService.watchUser(uid),
      builder: (context, snap) {
        final name = asText(snap.data?['name'], tr('Customer'));
        return RoleShell(
          appTitle: "AC SmartServe",
          roleLabel: tr('Customer'),
          userName: name,
          recipientId: uid,
          prefsUid: uid,
          onLogout: AccountService.signOut,
          tabs: const [
            ShellTab(label: CustomerTab.home, icon: LucideIcons.house),
            ShellTab(label: CustomerTab.myAc, icon: LucideIcons.snowflake),
            ShellTab(label: CustomerTab.services, icon: LucideIcons.wrench),
            ShellTab(label: CustomerTab.history, icon: LucideIcons.history),
            ShellTab(label: CustomerTab.profile, icon: LucideIcons.user),
          ],
          menu: const [
            ShellMenuItem(label: 'Profile and Settings', icon: LucideIcons.userCog, destination: CustomerMenu.settings),
            ShellMenuItem(label: 'History', icon: LucideIcons.history, destination: CustomerMenu.history),
          ],
          // The first page of each tab is that tab's home page.
          destinations: [
            ShellDestination(
              tab: CustomerTab.home,
              icon: LucideIcons.house,
              label: CustomerMenu.dashboard,
              builder: (_) => CustomerHomePage(userName: name),
            ),
            ShellDestination(
              tab: CustomerTab.home,
              icon: LucideIcons.bell,
              label: CustomerMenu.notifications,
              isNotifications: true,
              builder: (_) => NotificationsView(
                recipientId: uid,
                prefsUid: uid,
                showHeader: true,
                onOpen: (context, n) {
                  if (n.requestId.isNotEmpty) openRequestDetails(context, n.requestId);
                },
              ),
            ),
            ShellDestination(tab: CustomerTab.myAc, icon: LucideIcons.snowflake, label: CustomerMenu.myAcs, builder: (_) => const MyAcsPage()),
            ShellDestination(
              tab: CustomerTab.myAc,
              icon: LucideIcons.slidersHorizontal,
              label: CustomerMenu.iot,
              builder: (_) => const IoTControlScreen(),
            ),
            ShellDestination(
              tab: CustomerTab.services,
              icon: LucideIcons.clipboardList,
              label: CustomerMenu.requests,
              builder: (_) => const ServicesPage(),
            ),
            ShellDestination(
              tab: CustomerTab.services,
              icon: LucideIcons.circlePlus,
              label: CustomerMenu.book,
              builder: (_) => const ServicesPage(initialIndex: 1),
            ),
            ShellDestination(
              tab: CustomerTab.history,
              icon: LucideIcons.history,
              label: CustomerMenu.history,
              builder: (_) => const HistoryHubPage(),
            ),
            ShellDestination(
              tab: CustomerTab.history,
              icon: LucideIcons.receiptText,
              label: CustomerMenu.payments,
              builder: (_) => const HistoryHubPage(initialIndex: 1),
            ),
            ShellDestination(
              tab: CustomerTab.history,
              icon: LucideIcons.star,
              label: CustomerMenu.ratings,
              builder: (_) => const HistoryHubPage(initialIndex: 2),
            ),
            ShellDestination(tab: CustomerTab.profile, icon: LucideIcons.user, label: CustomerMenu.profile, builder: (_) => const ProfilePage()),
            ShellDestination(
              tab: CustomerTab.profile,
              icon: LucideIcons.crown,
              label: CustomerMenu.subscription,
              builder: (_) => const SubscriptionScreen(),
            ),
            ShellDestination(
              tab: CustomerTab.profile,
              icon: LucideIcons.settings,
              label: CustomerMenu.settings,
              builder: (_) => const CustomerSettingsPage(),
            ),
          ],
        );
      },
    );
  }
}
