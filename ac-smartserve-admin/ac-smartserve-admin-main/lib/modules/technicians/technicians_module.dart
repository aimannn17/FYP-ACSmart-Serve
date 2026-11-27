import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/technicians/scheduling_page.dart';
import 'package:ac_smartserve/modules/technicians/technicians_page.dart';
import 'package:ac_smartserve/shared/module_tabs.dart';

/// Sidebar "Technicians": the team (with approvals) and the schedule.
class TechniciansModule extends StatelessWidget {
  const TechniciansModule({super.key, this.initialTab = 0});

  /// 0 = Technicians, 1 = Scheduling.
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return ModuleTabs(
      initialIndex: initialTab,
      tabs: [
        ModuleTab('Technicians', LucideIcons.hardHat, (_) => const TechniciansView()),
        ModuleTab('Scheduling', LucideIcons.calendarDays, (_) => const SchedulingView()),
      ],
    );
  }
}
