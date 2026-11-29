import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../design/design.dart';
import '../i18n/translator.dart';
import '../widgets/notifications_view.dart';

// =====================================================
// ROLE SHELL
// The frame around every customer / technician page.
//
// Two layouts:
//   * with [RoleShell.tabs] (customer app):
//       phone  -> top bar + BOTTOM NAVIGATION BAR with the tabs
//       wide   -> navy sidebar with the tabs
//   * without tabs (technician app):
//       phone  -> top bar + slide-out navy drawer with every page
//       wide   -> navy sidebar with every page
//
// Every page is a [ShellDestination]. A destination belongs to one tab
// ([ShellDestination.tab]); the first destination of a tab is the tab's
// home page, the others open inside the tab with a back arrow.
//
// Pages can jump to another page with
//   RoleShell.go(context, 'Book Service');
// Labels stay ENGLISH (they are also the IDs used by go()); the shell
// translates them only when it shows them.
//
// Back button: previous page, then the dashboard, then (after asking)
// close the app, so the app never closes by accident.
// =====================================================

/// One entry of the ⋮ menu: shows [label] and opens the shell page
/// called [destination].
class ShellMenuItem {
  const ShellMenuItem({required this.label, required this.icon, required this.destination});

  final String label;
  final IconData icon;

  /// The [ShellDestination.label] it opens.
  final String destination;
}

/// One bottom-bar tab.
class ShellTab {
  const ShellTab({required this.label, required this.icon});

  final String label;
  final IconData icon;
}

class ShellDestination {
  const ShellDestination({
    required this.icon,
    required this.label,
    required this.builder,
    this.isNotifications = false,
    this.tab,
  });

  final IconData icon;
  final String label;
  final WidgetBuilder builder;

  /// The Notifications page shows the unread badge and is where the
  /// bell takes you.
  final bool isNotifications;

  /// The [ShellTab.label] this page belongs to (tab layout only).
  final String? tab;
}

/// The navigation of the signed-in customer / technician, for screens
/// that are pushed on top of the shell (they are not inside RoleShell,
/// so they cannot find it in the widget tree).
class RoleNav {
  RoleNav._();

  static _RoleShellState? _shell;

  /// true while a customer or technician shell is open.
  static bool get available => _shell?.mounted ?? false;

  /// Closes pushed screens and shows the dashboard.
  static void home() {
    if (available) _shell!._select(0);
  }

  /// Closes pushed screens and shows the shell page [label].
  static void go(String label) {
    if (available) _shell!._goLabel(label);
  }

  /// The Home and ⋮ buttons for an app bar (empty outside a shell).
  static List<Widget> actions(BuildContext context) {
    if (!available) return const [];
    return [
      IconButton(tooltip: tr('Home'), icon: const Icon(LucideIcons.house), onPressed: home),
      _shell!._menuButton(),
    ];
  }
}

class RoleShell extends StatefulWidget {
  const RoleShell({
    super.key,
    required this.appTitle,
    required this.roleLabel,
    required this.userName,
    required this.destinations,
    required this.recipientId,
    required this.prefsUid,
    required this.onLogout,
    this.menu = const [],
    this.tabs,
    this.banner,
    this.topActions = const [],
  });

  final String appTitle;
  final String roleLabel;
  final String userName;
  final List<ShellDestination> destinations;
  final String recipientId;
  final String prefsUid;
  final VoidCallback onLogout;

  /// The ⋮ menu (Logout is always added at the end).
  final List<ShellMenuItem> menu;

  /// Bottom-bar tabs. null = drawer / sidebar with every destination.
  final List<ShellTab>? tabs;

  /// Optional strip shown above every page (e.g. "approval pending").
  final Widget? banner;

  /// Extra buttons in the top bar, shown just before the notification
  /// bell (e.g. the technician's Available / Off Duty switch).
  final List<Widget> topActions;

  /// Switch the shell to the page with this label.
  static void go(BuildContext context, String label) {
    final shell = context.findAncestorStateOfType<_RoleShellState>();
    if (shell != null) {
      shell._goLabel(label);
    } else {
      RoleNav.go(label);
    }
  }

  @override
  State<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends State<RoleShell> {
  int _index = 0;
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  /// Pages visited before the current one (for the back button).
  final List<int> _history = [];

  bool get _hasTabs => widget.tabs != null && widget.tabs!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    RoleNav._shell = this;
  }

  @override
  void dispose() {
    if (RoleNav._shell == this) RoleNav._shell = null;
    super.dispose();
  }

  // ---------- tabs ----------

  String _tabOf(int destination) => widget.destinations[destination].tab ?? widget.tabs!.first.label;

  int get _currentTab {
    final i = widget.tabs!.indexWhere((t) => t.label == _tabOf(_index));
    return i < 0 ? 0 : i;
  }

  /// The first destination of a tab is that tab's home page.
  int _tabRoot(int tab) {
    final label = widget.tabs![tab].label;
    final i = widget.destinations.indexWhere((d) => (d.tab ?? widget.tabs!.first.label) == label);
    return i < 0 ? 0 : i;
  }

  bool get _atTabRoot => !_hasTabs || _tabRoot(_currentTab) == _index;

  // ---------- navigation ----------

  void _goLabel(String label) {
    final i = widget.destinations.indexWhere((d) => d.label == label);
    if (i >= 0) _select(i);
  }

  void _select(int i, {bool remember = true}) {
    // Close any pushed screens (e.g. a request details page) first.
    Navigator.of(context).popUntil((route) => route.isFirst);
    _scaffoldKey.currentState?.closeDrawer();
    if (i == _index) return;
    setState(() {
      if (i == 0) {
        _history.clear();
      } else if (remember) {
        _history.remove(i);
        _history.add(_index);
        if (_history.length > 20) _history.removeAt(0);
      }
      _index = i;
    });
  }

  void _selectTab(int tab) {
    final root = _tabRoot(tab);
    // Tapping the tab you are in goes back to its home page.
    _select(root);
  }

  /// Back on a shell page: the previous page, then the dashboard, then
  /// (only after asking) close the app.
  Future<void> _back() async {
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
      return;
    }
    if (_index != 0) {
      final previous = _history.isEmpty ? 0 : _history.removeLast();
      setState(() => _index = previous.clamp(0, widget.destinations.length - 1));
      return;
    }
    final close = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Close {app}?', {'app': widget.appTitle})),
        content: Text(tr('You are on the home page. Do you want to close the app?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Stay'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Close app'))),
        ],
      ),
    );
    if (close == true) await SystemNavigator.pop();
  }

  void _openNotifications() {
    final i = widget.destinations.indexWhere((d) => d.isNotifications);
    if (i >= 0) _select(i);
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Log out?')),
        content: Text(tr('You will need to sign in again to use the app.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Logout'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    widget.onLogout();
  }

  /// The ⋮ button. Its items are this role's menu, so a customer never
  /// sees technician pages and the other way round.
  Widget _menuButton() {
    final items = widget.menu.where((m) => widget.destinations.any((d) => d.label == m.destination)).toList();
    final danger = context.palette.danger;
    return PopupMenuButton<String>(
      tooltip: tr('More'),
      icon: const Icon(LucideIcons.ellipsisVertical),
      onSelected: (value) {
        if (value == '__logout') {
          _logout();
        } else if (value == '__theme') {
          ThemeController.instance.toggle();
        } else {
          _goLabel(value);
        }
      },
      itemBuilder: (context) => [
        for (final m in items)
          PopupMenuItem<String>(
            value: m.destination,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(m.icon, size: AppIconSize.md),
              title: Text(tr(m.label)),
            ),
          ),
        // Light / dark mode lives in this menu (not in the top bar).
        PopupMenuItem<String>(
          value: '__theme',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(ThemeController.instance.isDark ? LucideIcons.sun : LucideIcons.moon, size: AppIconSize.md),
            title: Text(ThemeController.instance.isDark ? tr('Light mode') : tr('Dark mode')),
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: '__logout',
          child: ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(LucideIcons.logOut, color: danger, size: AppIconSize.md),
            title: Text(tr('Logout'), style: TextStyle(color: danger)),
          ),
        ),
      ],
    );
  }

  // ---------- layout ----------

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.desktop;
    final current = widget.destinations[_index.clamp(0, widget.destinations.length - 1)];

    final page = KeyedSubtree(key: ValueKey(current.label), child: Builder(builder: current.builder));
    final body = Column(children: [?widget.banner, Expanded(child: page)]);

    final atHome = _index == 0;
    final showBack = _hasTabs ? !_atTabRoot : !atHome;
    final actions = [
      ...widget.topActions,
      // The bell only shows when this role has a Notifications page.
      if (widget.destinations.any((d) => d.isNotifications))
        NotificationBell(recipientId: widget.recipientId, prefsUid: widget.prefsUid, onTap: _openNotifications),
      _menuButton(),
      const SizedBox(width: 4),
    ];
    final backButton = IconButton(tooltip: tr('Back'), icon: const Icon(LucideIcons.arrowLeft), onPressed: _back);

    // The phone's back button never closes the app by surprise.
    Widget guard(Widget child) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: child,
        );

    final title = atHome ? Text(widget.appTitle) : Text(tr(current.label));

    if (wide) {
      return guard(Scaffold(
        key: _scaffoldKey,
        body: SafeArea(
          child: Row(
            children: [
              SizedBox(width: 248, child: _sidebar(context)),
              Expanded(
                child: Column(
                  children: [
                    _WideTopBar(
                      leading: showBack ? backButton : null,
                      title: tr(current.label),
                      actions: actions,
                    ),
                    Expanded(child: body),
                  ],
                ),
              ),
            ],
          ),
        ),
      ));
    }

    return guard(Scaffold(
      key: _scaffoldKey,
      appBar: AppBar(
        leading: showBack
            ? backButton
            : (_hasTabs
                ? null
                : IconButton(
                    tooltip: tr('Menu'),
                    icon: const Icon(LucideIcons.menu),
                    onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                  )),
        automaticallyImplyLeading: false,
        titleSpacing: showBack || !_hasTabs ? 0 : AppSpacing.lg,
        title: atHome && _hasTabs ? _Brand(title: widget.appTitle) : title,
        actions: actions,
      ),
      drawer: _hasTabs ? null : Drawer(backgroundColor: context.palette.sidebar, child: SafeArea(child: _sidebar(context))),
      body: body,
      bottomNavigationBar: _hasTabs ? _bottomBar(context) : null,
    ));
  }

  Widget _bottomBar(BuildContext context) {
    final p = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(border: Border(top: BorderSide(color: p.border))),
      child: NavigationBar(
        selectedIndex: _currentTab,
        onDestinationSelected: _selectTab,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: [
          for (final t in widget.tabs!) NavigationDestination(icon: Icon(t.icon), label: tr(t.label)),
        ],
      ),
    );
  }

  /// Navy sidebar: the tabs (tab layout) or every page (drawer layout).
  Widget _sidebar(BuildContext context) {
    final p = context.palette;
    final items = <Widget>[];
    if (_hasTabs) {
      for (var t = 0; t < widget.tabs!.length; t++) {
        items.add(SidebarItem(
          icon: widget.tabs![t].icon,
          label: tr(widget.tabs![t].label),
          selected: t == _currentTab,
          onTap: () => _selectTab(t),
        ));
      }
    } else {
      for (var i = 0; i < widget.destinations.length; i++) {
        final d = widget.destinations[i];
        // Notifications are opened from the bell in the top bar.
        if (d.isNotifications) continue;
        items.add(d.isNotifications
            ? UnreadCount(
                recipientId: widget.recipientId,
                prefsUid: widget.prefsUid,
                builder: (context, unread) => SidebarItem(
                  icon: d.icon,
                  label: tr(d.label),
                  badge: unread,
                  selected: i == _index,
                  onTap: () => _select(i),
                ),
              )
            : SidebarItem(icon: d.icon, label: tr(d.label), selected: i == _index, onTap: () => _select(i)));
      }
    }

    return ColoredBox(
      color: p.sidebar,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
            child: Row(
              children: [
                const _LogoMark(),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.appTitle,
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16, color: p.onSidebar)),
                      Text(
                        '${tr(widget.roleLabel)} • ${widget.userName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.onSidebar.withValues(alpha: 0.6), fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: ListView(padding: const EdgeInsets.symmetric(vertical: 4), children: items)),
          Divider(color: p.onSidebar.withValues(alpha: 0.1), height: 1),
          const SizedBox(height: 6),
          SidebarItem(
            icon: LucideIcons.logOut,
            label: tr('Logout'),
            selected: false,
            color: const Color(0xFFFF9B9B),
            onTap: _logout,
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// Top bar of the wide layout (next to the sidebar).
class _WideTopBar extends StatelessWidget {
  const _WideTopBar({required this.title, required this.actions, this.leading});

  final String title;
  final List<Widget> actions;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      height: 64,
      padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
      decoration: BoxDecoration(color: p.surface, border: Border(bottom: BorderSide(color: p.border))),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 4)],
          Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
          ...actions,
        ],
      ),
    );
  }
}

/// App logo: a blue rounded square with a snowflake.
class _LogoMark extends StatelessWidget {
  const _LogoMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(11)),
      child: const Icon(LucideIcons.snowflake, color: Colors.white, size: 20),
    );
  }
}

/// Logo + app name for the phone top bar on the home page.
class _Brand extends StatelessWidget {
  const _Brand({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _LogoMark(),
        const SizedBox(width: 10),
        Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
      ],
    );
  }
}
