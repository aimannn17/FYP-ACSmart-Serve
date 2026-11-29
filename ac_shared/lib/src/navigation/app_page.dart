import 'package:flutter/material.dart';

import 'role_shell.dart' show RoleNav;

/// Use this instead of a plain Scaffold for a screen opened with
/// Navigator.push. Customer / technician screens also get the Home and
/// ⋮ buttons of the signed-in role (see [RoleNav]).
class AppPage extends StatelessWidget {
  const AppPage({super.key, required this.title, required this.body, this.actions, this.floatingActionButton, this.bottom});

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? floatingActionButton;

  /// Optional widget pinned to the bottom (e.g. a big action button).
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [...?actions, ...RoleNav.actions(context), if (RoleNav.available) const SizedBox(width: 4)],
      ),
      body: body,
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), child: bottom)),
    );
  }
}
