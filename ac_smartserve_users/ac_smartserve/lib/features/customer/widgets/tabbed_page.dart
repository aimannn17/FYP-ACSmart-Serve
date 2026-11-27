import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

/// One section of a [TabbedPage].
class PageTab {
  const PageTab({required this.label, required this.icon, required this.builder});

  final String label;
  final IconData icon;
  final WidgetBuilder builder;
}

/// Several related pages under one bottom-bar tab, switched with a tab
/// strip at the top (e.g. Services: My Requests | Book Service).
class TabbedPage extends StatelessWidget {
  const TabbedPage({super.key, required this.tabs, this.initialIndex = 0});

  final List<PageTab> tabs;
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DefaultTabController(
      length: tabs.length,
      initialIndex: initialIndex.clamp(0, tabs.length - 1),
      child: Column(
        children: [
          Material(
            color: p.surface,
            child: Align(
              alignment: Alignment.centerLeft,
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                tabs: [
                  for (final t in tabs)
                    Tab(
                      height: 46,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [Icon(t.icon, size: 16), const SizedBox(width: 8), Text(tr(t.label))],
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: TabBarView(children: [for (final t in tabs) Builder(builder: t.builder)]),
          ),
        ],
      ),
    );
  }
}
