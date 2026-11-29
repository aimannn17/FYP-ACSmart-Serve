import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/settings/settings_page.dart';
import 'package:ac_smartserve/modules/settings/system_ops_page.dart';
import 'package:ac_smartserve/shared/module_tabs.dart';

/// Sidebar "Settings": admin settings and system health.
class SettingsModule extends StatelessWidget {
  const SettingsModule({super.key, this.initialTab = 0});

  /// 0 = Settings, 1 = System Ops.
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    return ModuleTabs(
      initialIndex: initialTab,
      tabs: [
        ModuleTab('Settings', LucideIcons.settings, (_) => const SettingsView()),
        ModuleTab('System Ops', LucideIcons.server, (_) => const SystemOpsView()),
      ],
    );
  }
}
