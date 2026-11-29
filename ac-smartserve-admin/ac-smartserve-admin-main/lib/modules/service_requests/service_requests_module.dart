import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/service_requests/quotations_page.dart';
import 'package:ac_smartserve/modules/service_requests/requests_page.dart';
import 'package:ac_smartserve/shared/module_tabs.dart';

/// Sidebar "Service Requests": the requests and their final quotations.
class ServiceRequestsModule extends StatelessWidget {
  const ServiceRequestsModule({super.key, this.initialTab = 0});

  /// 0 = Requests, 1 = Quotations.
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return ModuleTabs(
      initialIndex: initialTab,
      tabs: [
        ModuleTab('Requests', LucideIcons.clipboardList, (_) => const ServiceRequestsView()),
        ModuleTab('Quotations', LucideIcons.fileSpreadsheet, (_) => const QuotationsView()),
      ],
    );
  }
}
