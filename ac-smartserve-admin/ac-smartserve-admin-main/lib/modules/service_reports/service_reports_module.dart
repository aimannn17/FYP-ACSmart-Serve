import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/service_reports/ratings_page.dart';
import 'package:ac_smartserve/modules/service_reports/report_details.dart';
import 'package:ac_smartserve/shared/module_tabs.dart';

/// Sidebar "Service Reports": technician reports and customer ratings.
class ServiceReportsModule extends StatelessWidget {
  const ServiceReportsModule({super.key, this.initialTab = 0});

  /// 0 = Reports, 1 = Ratings & Feedback.
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return ModuleTabs(
      initialIndex: initialTab,
      tabs: [
        ModuleTab('Reports', LucideIcons.fileText, (_) => const ServiceReportsView()),
        ModuleTab('Ratings & Feedback', LucideIcons.star, (_) => const RatingsView()),
      ],
    );
  }
}
