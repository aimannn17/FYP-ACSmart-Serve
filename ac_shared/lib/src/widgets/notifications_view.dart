import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../i18n/translator.dart';
import '../models/app_notification.dart';
import '../services/account_service.dart';
import '../services/notification_service.dart';
import '../design/design.dart';
import '../utils/formatters.dart';
import 'action_feedback.dart';

// =====================================================
// NOTIFICATIONS (same page in all three apps)
//   recipientId : the user's uid, or 'admins' in the admin app
//   prefsUid    : whose notification preferences to apply
//   onOpen      : what to do when a notification is tapped
//                 (each app opens its own request screen)
// =====================================================

/// Gives [builder] the visible notifications (preferences applied).
class NotificationFeed extends StatelessWidget {
  const NotificationFeed({super.key, required this.recipientId, required this.prefsUid, required this.builder});

  final String recipientId;
  final String prefsUid;
  final Widget Function(BuildContext context, List<AppNotification>? visible, int hiddenCount, Object? error) builder;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Map<String, dynamic>>(
      stream: AccountService.watchUser(prefsUid),
      builder: (context, userSnap) {
        final prefs = NotificationPrefs.fromUserData(userSnap.data);
        return StreamBuilder<List<AppNotification>>(
          stream: NotificationService.stream(recipientId),
          builder: (context, snap) {
            if (snap.hasError) return builder(context, null, 0, snap.error);
            if (!snap.hasData) return builder(context, null, 0, null);
            final all = snap.data!;
            final visible = all.where((n) => prefs.allows(n.category)).toList();
            return builder(context, visible, all.length - visible.length, null);
          },
        );
      },
    );
  }
}

/// Bell icon with a red unread count.
class NotificationBell extends StatelessWidget {
  const NotificationBell({super.key, required this.recipientId, required this.prefsUid, required this.onTap});

  final String recipientId;
  final String prefsUid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return NotificationFeed(
      recipientId: recipientId,
      prefsUid: prefsUid,
      builder: (context, visible, _, _) {
        final unread = visible?.where((n) => !n.read).length ?? 0;
        return IconButton(
          tooltip: unread == 0 ? tr('Notifications') : tr('{n} unread notifications', {'n': unread}),
          onPressed: onTap,
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text(unread > 99 ? '99+' : '$unread'),
            child: const Icon(LucideIcons.bell),
          ),
        );
      },
    );
  }
}

/// Just the unread number (for a sidebar badge).
class UnreadCount extends StatelessWidget {
  const UnreadCount({super.key, required this.recipientId, required this.prefsUid, required this.builder});

  final String recipientId;
  final String prefsUid;
  final Widget Function(BuildContext context, int unread) builder;

  @override
  Widget build(BuildContext context) => NotificationFeed(
        recipientId: recipientId,
        prefsUid: prefsUid,
        builder: (context, visible, _, _) => builder(context, visible?.where((n) => !n.read).length ?? 0),
      );
}

class NotificationsView extends StatefulWidget {
  const NotificationsView({
    super.key,
    required this.recipientId,
    required this.prefsUid,
    required this.onOpen,
    this.showHeader = true,
  });

  final String recipientId;
  final String prefsUid;
  final void Function(BuildContext context, AppNotification n) onOpen;
  final bool showHeader;

  @override
  State<NotificationsView> createState() => _NotificationsViewState();
}

class _NotificationsViewState extends State<NotificationsView> {
  bool _unreadOnly = false;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return NotificationFeed(
      recipientId: widget.recipientId,
      prefsUid: widget.prefsUid,
      builder: (context, visible, hidden, error) {
        if (error != null) return ErrorState(error);
        if (visible == null) return const LoadingView();
        final unread = visible.where((n) => !n.read).length;
        final list = _unreadOnly ? visible.where((n) => !n.read).toList() : visible;

        return PageBody(
          children: [
            if (widget.showHeader)
              PageHeader(
                title: tr('Notifications'),
                subtitle: unread == 0 ? tr('You are all caught up.') : tr('{n} unread', {'n': unread}),
                trailing: TextButton.icon(
                  onPressed: unread == 0
                      ? null
                      : () => runWithFeedback(context, () => NotificationService.markAllRead(visible), success: tr('All marked as read')),
                  icon: const Icon(LucideIcons.checkCheck),
                  label: Text(tr('Mark all read')),
                ),
              ),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(label: Text(tr('All')), selected: !_unreadOnly, onSelected: (_) => setState(() => _unreadOnly = false)),
                ChoiceChip(label: Text(tr('Unread ({n})', {'n': unread})), selected: _unreadOnly, onSelected: (_) => setState(() => _unreadOnly = true)),
              ],
            ),
            if (hidden > 0)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(tr('{n} hidden by your notification settings.', {'n': hidden}), style: TextStyle(color: g.muted, fontSize: 12)),
              ),
            const SizedBox(height: 12),
            if (list.isEmpty)
              EmptyState(
                icon: LucideIcons.bellOff,
                title: _unreadOnly ? tr('No unread notifications') : tr('No notifications yet'),
                message: tr('Updates about requests, schedules and ratings will appear here.'),
              )
            else
              for (final n in list) _tile(context, n),
          ],
        );
      },
    );
  }

  Widget _tile(BuildContext context, AppNotification n) {
    final g = context.palette;
    return Dismissible(
      key: ValueKey(n.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: AppColors.danger.withValues(alpha: 0.8), borderRadius: BorderRadius.circular(18)),
        child: const Icon(LucideIcons.trash2, color: Colors.white),
      ),
      onDismissed: (_) => NotificationService.dismiss(n.id),
      child: AppCard(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        color: n.read ? null : g.accent.withValues(alpha: 0.10),
        onTap: () {
          if (!n.read) NotificationService.markRead(n.id);
          widget.onOpen(context, n);
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(radius: 20, backgroundColor: n.color.withValues(alpha: 0.15), child: Icon(n.icon, color: n.color, size: 20)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(n.shownTitle, style: TextStyle(fontWeight: n.read ? FontWeight.w500 : FontWeight.bold)),
                      ),
                      if (!n.read)
                        Container(width: 8, height: 8, decoration: BoxDecoration(color: g.accent, shape: BoxShape.circle)),
                    ],
                  ),
                  if (n.body.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(n.body, style: TextStyle(color: g.muted, fontSize: 13)),
                  ],
                  const SizedBox(height: 4),
                  Text(timeAgo(n.createdAt), style: TextStyle(color: g.muted, fontSize: 11)),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: tr('More'),
              icon: Icon(LucideIcons.ellipsisVertical, color: g.muted, size: 20),
              onSelected: (v) {
                if (v == 'read') NotificationService.markRead(n.id);
                if (v == 'dismiss') NotificationService.dismiss(n.id);
              },
              itemBuilder: (_) => [
                if (!n.read) PopupMenuItem(value: 'read', child: Text(tr('Mark as read'))),
                PopupMenuItem(value: 'dismiss', child: Text(tr('Dismiss'))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// On/off switches for each notification category (used in Settings).
class NotificationPrefsEditor extends StatelessWidget {
  const NotificationPrefsEditor({super.key, required this.uid, this.categories});

  final String uid;

  /// Which categories to show; defaults to all.
  final List<String>? categories;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Map<String, dynamic>>(
      stream: AccountService.watchUser(uid),
      builder: (context, snap) {
        final prefs = NotificationPrefs.fromUserData(snap.data);
        final cats = categories ?? NotificationCategory.labels.keys.toList();
        return Column(
          children: [
            for (final c in cats)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr(NotificationCategory.labels[c] ?? c)),
                value: prefs.allows(c),
                onChanged: snap.hasData
                    ? (on) => runWithFeedback(context, () => NotificationPrefs.save(uid, c, on))
                    : null,
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                tr('Account messages (like approval results) are always shown. These switches control the in-app list, the badge and the phone pop-ups. Pop-ups appear while the phone app is open or in the background, not after it is closed.'),
                style: TextStyle(color: context.palette.muted, fontSize: 12),
              ),
            ),
          ],
        );
      },
    );
  }
}
