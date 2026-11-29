import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

/// One view inside a [ModuleTabs] page.
class ModuleTab {
  const ModuleTab(this.label, this.icon, this.builder);

  final String label;
  final IconData icon;
  final WidgetBuilder builder;
}

/// A sidebar module with more than one view, e.g. Service Requests:
/// Requests | Quotations. The tab strip sits at the top of the page.
class ModuleTabs extends StatelessWidget {
  const ModuleTabs({super.key, required this.tabs, this.initialIndex = 0});

  final List<ModuleTab> tabs;
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DefaultTabController(
      length: tabs.length,
      initialIndex: initialIndex.clamp(0, tabs.length - 1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
            child: TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              dividerColor: Colors.transparent,
              tabs: [
                for (final t in tabs)
                  Tab(
                    height: 44,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [Icon(t.icon, size: 16), const SizedBox(width: 8), Text(t.label)],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Expanded(
            child: TabBarView(
              physics: const NeverScrollableScrollPhysics(),
              children: [for (final t in tabs) Builder(builder: t.builder)],
            ),
          ),
        ],
      ),
    );
  }
}
