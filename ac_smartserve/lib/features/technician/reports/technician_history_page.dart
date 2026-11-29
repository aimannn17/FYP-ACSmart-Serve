import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/widgets/tabbed_page.dart';
import 'package:ac_smartserve/features/technician/reports/service_history_page.dart';
import 'package:ac_smartserve/features/technician/reports/service_reports_page.dart';

/// "History" page of the technician (content only): one place for the
/// service history (jobs finished, on hold, return visits) and the
/// report history (the digital service reports I wrote).
class TechnicianHistoryPage extends StatelessWidget {
  const TechnicianHistoryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return TabbedPage(
      tabs: [
        PageTab(label: 'Service History', icon: LucideIcons.history, builder: (_) => const TechnicianServiceHistoryPage()),
        PageTab(label: 'Report History', icon: LucideIcons.fileText, builder: (_) => const ServiceReportsPage()),
      ],
    );
  }
}
