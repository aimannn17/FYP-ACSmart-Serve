import 'package:flutter/material.dart';

import '../../i18n/translator.dart';
import '../app_palette.dart';

/// Short message at the bottom of the screen.
void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? context.palette.danger : null,
    ));
}

/// Yes / No question. Returns true only when the user pressed the
/// confirm button.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = 'Yes',
  bool danger = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('No'))),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: ctx.palette.danger) : null,
          onPressed: () => Navigator.pop(ctx, true),
          // Only the default is translated here; callers pass their own text already translated.
          child: Text(confirmText == 'Yes' ? tr('Yes') : confirmText),
        ),
      ],
    ),
  );
  return ok == true;
}

/// A dialog with the app's look: icon, title, content and actions.
Future<T?> showAppDialog<T>(
  BuildContext context, {
  required String title,
  required Widget content,
  IconData? icon,
  List<Widget> actions = const [],
  double maxWidth = 480,
}) {
  return showDialog<T>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: icon == null ? null : Icon(icon, color: ctx.palette.accent),
      title: Text(title),
      content: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: content),
      actions: actions,
    ),
  );
}
