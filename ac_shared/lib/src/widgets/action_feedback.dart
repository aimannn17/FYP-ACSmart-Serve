import 'package:flutter/material.dart';

import '../design/components/app_dialogs.dart' show showSnack;
import '../i18n/translator.dart';
import '../services/request_service.dart' show ActionNotAllowed;

/// Turns any error into a short message a user can understand.
String friendlyError(Object e) {
  if (e is ActionNotAllowed) return e.message;
  final s = e.toString();
  if (s.contains('permission-denied') || s.contains('PERMISSION_DENIED')) {
    return tr('Not allowed: the database rules blocked this action.');
  }
  if (s.contains('unavailable') || s.contains('network')) return tr('No connection. Please check your internet.');
  return s.replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '');
}

/// Runs [action], shows a success or error snackbar, returns true if it worked.
Future<bool> runWithFeedback(BuildContext context, Future<void> Function() action, {String? success}) async {
  try {
    await action();
    if (context.mounted && success != null) showSnack(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showSnack(context, friendlyError(e), error: true);
    return false;
  }
}
