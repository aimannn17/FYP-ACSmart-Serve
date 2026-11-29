import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/home/availability_button.dart';
import 'package:ac_smartserve/features/technician/home/technician_dashboard_page.dart';
import 'package:ac_smartserve/features/technician/jobs/assigned_jobs_screen.dart';
import 'package:ac_smartserve/features/technician/jobs/job_details_screen.dart';
import 'package:ac_smartserve/features/technician/payments/technician_payments_page.dart';
import 'package:ac_smartserve/features/technician/profile/technician_settings_page.dart';
import 'package:ac_smartserve/features/technician/reports/technician_history_page.dart';
import 'package:ac_smartserve/features/technician/schedule/technician_schedule_screen.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

// =====================================================
// TECHNICIAN HOME
// Only shown to APPROVED technicians (see AuthGate).
// Uses the shared RoleShell: sidebar on wide screens, drawer on
// phones. Top bar: Available / Off Duty button, notification bell and
// the ⋮ menu (with light / dark mode). English only for technicians.
//
// Pages (kept short on purpose):
//   Dashboard, My Jobs (list -> Job Details with Accept / Reject and
//   Update Status inside), Scheduling, History (service history +
//   report history), Payments, Settings (profile, customer feedback,
//   security, dark mode).
// =====================================================

class TechnicianHomeScreen extends StatelessWidget {
  const TechnicianHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = currentUid;
    // Technicians use English only (no language setting for them).
    if (LanguageController.instance.isMalay) {
      WidgetsBinding.instance.addPostFrameCallback((_) => LanguageController.instance.set(AppLanguage.english));
    }
    return LiveBuilder<Map<String, dynamic>>(
      stream: () => AccountService.watchUser(uid),
      // Loading / error happen before the shell exists, so give them a background.
      onError: (context, e) => AppBackground(child: Scaffold(backgroundColor: Colors.transparent, body: ErrorState(e))),
      loading: (context) => const AppBackground(child: Scaffold(backgroundColor: Colors.transparent, body: LoadingView())),
      builder: (context, user) {
        final name = asText(user['name'], tr('Technician'));
        return RoleShell(
          appTitle: 'AC Smart',
          roleLabel: tr('Technician'),
          userName: name,
          recipientId: uid,
          prefsUid: uid,
          onLogout: AccountService.signOut,
          topActions: const [AvailabilityButton()],
          // The ⋮ menu of technicians (Logout is added by the shell).
          menu: const [
            ShellMenuItem(label: 'Profile and Settings', icon: LucideIcons.userCog, destination: 'Settings'),
            ShellMenuItem(label: 'History', icon: LucideIcons.history, destination: 'History'),
          ],
          destinations: [
            ShellDestination(
              icon: LucideIcons.layoutDashboard,
              label: 'Dashboard',
              builder: (_) => TechnicianDashboardPage(userName: name),
            ),
            ShellDestination(icon: LucideIcons.clipboardList, label: 'My Jobs', builder: (_) => const AssignedJobsScreen()),
            ShellDestination(icon: LucideIcons.calendarDays, label: 'Scheduling', builder: (_) => const TechnicianScheduleScreen()),
            ShellDestination(icon: LucideIcons.history, label: 'History', builder: (_) => const TechnicianHistoryPage()),
            ShellDestination(icon: LucideIcons.banknote, label: 'Payments', builder: (_) => const TechnicianPaymentsPage()),
            // Opened from the bell in the top bar (not shown in the side menu).
            ShellDestination(
              icon: LucideIcons.bell,
              label: 'Notifications',
              isNotifications: true,
              builder: (_) => NotificationsView(
                recipientId: uid,
                prefsUid: uid,
                onOpen: (context, n) {
                  if (n.requestId.isEmpty) return;
                  Navigator.push(context, MaterialPageRoute(builder: (_) => JobDetailsScreen(requestId: n.requestId)));
                },
              ),
            ),
            ShellDestination(icon: LucideIcons.settings, label: 'Settings', builder: (_) => const TechnicianSettingsPage()),
          ],
        );
      },
    );
  }
}
