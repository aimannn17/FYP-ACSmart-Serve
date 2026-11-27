import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../i18n/translator.dart';
import '../../models/service_request.dart';
import '../app_colors.dart';
import '../app_palette.dart';
import '../app_spacing.dart';

/// Coloured pill for a status ("Pending", "Paid", "Online" ...).
///
/// Pass the ENGLISH text: it is translated here.
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.text, {super.key, this.color, this.icon, this.dense = false});

  final String text;
  final Color? color;
  final IconData? icon;

  /// Smaller version for tables.
  final bool dense;

  /// The status of a service request (shows "Rescheduled" etc. too).
  factory StatusBadge.request(ServiceRequest r, {Key? key, bool dense = false}) => StatusBadge(
        r.displayStatus,
        key: key,
        color: RequestStatus.color(r.status),
        icon: RequestStatus.icon(r.status),
        dense: dense,
      );

  /// Any saved status word, coloured the same way in every screen.
  factory StatusBadge.status(String status, {Key? key, bool dense = false}) =>
      StatusBadge(status, key: key, color: statusColor(status), icon: statusIcon(status), dense: dense);

  /// One colour per status word, used by every badge in both apps.
  static Color statusColor(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
      case 'pending payment':
      case 'preferred':
        return AppColors.statusPending;
      case 'approved':
      case 'confirmed':
      case 'accepted':
        return AppColors.statusApproved;
      case 'rejected':
      case 'failed':
      case 'offline':
      case 'expired':
        return AppColors.statusRejected;
      case 'assigned':
        return AppColors.statusAssigned;
      case 'in progress':
      case 'processing':
        return AppColors.statusInProgress;
      case 'on hold':
      case 'rescheduled':
        return AppColors.statusOnHold;
      case 'completed':
      case 'paid':
      case 'active':
      case 'online':
      case 'no payment needed':
        return AppColors.statusCompleted;
      case 'refunded':
        return AppColors.statusRefunded;
      default:
        return AppColors.statusCancelled;
    }
  }

  static IconData? statusIcon(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
      case 'pending payment':
        return LucideIcons.hourglass;
      case 'approved':
      case 'confirmed':
      case 'accepted':
        return LucideIcons.badgeCheck;
      case 'rejected':
      case 'failed':
        return LucideIcons.circleX;
      case 'assigned':
        return LucideIcons.hardHat;
      case 'in progress':
      case 'processing':
        return LucideIcons.wrench;
      case 'on hold':
        return LucideIcons.circlePause;
      case 'completed':
      case 'paid':
        return LucideIcons.circleCheckBig;
      case 'cancelled':
        return LucideIcons.ban;
      case 'online':
        return LucideIcons.wifi;
      case 'offline':
        return LucideIcons.wifiOff;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.palette.accent;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 8 : 10, vertical: dense ? 3 : 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: dense ? 12 : 14, color: c), const SizedBox(width: 5)],
          // Flexible: a long badge wraps instead of overflowing a narrow card.
          Flexible(
            child: Text(
              tr(text),
              style: TextStyle(color: c, fontSize: dense ? 11.5 : 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// A small coloured dot + label, e.g. "● Online".
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12.5)),
      ],
    );
  }
}
