import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../i18n/translator.dart';
import '../app_palette.dart';
import '../app_spacing.dart';

/// Centred spinner (optionally with a message).
class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.message = ''});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.5)),
            if (message.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              Text(message, style: TextStyle(color: context.palette.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Nothing here yet" with an icon, a message and an optional button.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message = '', this.action});

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(color: p.accentSoft, shape: BoxShape.circle),
                child: Icon(icon, size: 28, color: p.accent),
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              if (message.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm - 2),
                Text(message, textAlign: TextAlign.center, style: TextStyle(color: p.muted, height: 1.4)),
              ],
              if (action != null) ...[const SizedBox(height: AppSpacing.lg + 4), action!],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown when loading data fails (most often: the security rules said no).
class ErrorState extends StatelessWidget {
  const ErrorState(this.error, {super.key, this.onRetry});

  final Object? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final text = error.toString();
    final denied = text.contains('permission-denied') || text.contains('PERMISSION_DENIED');
    return EmptyState(
      icon: denied ? LucideIcons.lock : LucideIcons.circleAlert,
      title: denied ? tr('You do not have access to this') : tr('Something went wrong'),
      message: denied
          ? tr('The database rules blocked this. If you are a new technician, wait for the admin to approve your account.')
          : text,
      action: onRetry == null
          ? null
          : OutlinedButton.icon(onPressed: onRetry, icon: const Icon(LucideIcons.refreshCw, size: 18), label: Text(tr('Try again'))),
    );
  }
}

/// Small coloured note box (info / warning).
class NoticeBox extends StatelessWidget {
  const NoticeBox({super.key, required this.text, this.icon = LucideIcons.info, this.color});

  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.palette.accent;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md + 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.button),
        border: Border.all(color: c.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c, size: 18),
          const SizedBox(width: AppSpacing.sm + 2),
          Expanded(child: Text(text, style: const TextStyle(height: 1.4, fontSize: 13.5))),
        ],
      ),
    );
  }
}
