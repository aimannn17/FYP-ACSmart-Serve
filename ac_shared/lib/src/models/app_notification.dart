import 'package:flutter/material.dart';
import '../design/app_colors.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../i18n/translator.dart';
import '../utils/formatters.dart';

// =====================================================
// IN-APP NOTIFICATION (collection: notifications)
//   recipientId  the user's uid, or 'admins' for the admin team
//   title, body
//   type         e.g. 'request_created', 'request_cancelled' ...
//   category     'requests' | 'schedule' | 'feedback' | 'iot' | 'account'
//                (used by the notification preferences in Settings)
//   requestId    the serviceRequests document id (for "open")
//   requestCode  "SR-1042"
//   read         false until the user opens / marks it
//   createdAt, createdBy
//
// Each notification is written in the SAME transaction as the change
// it describes, with an id made from that change, so one change can
// never produce two copies.
// =====================================================

class NotificationCategory {
  NotificationCategory._();
  static const String requests = 'requests';
  static const String schedule = 'schedule';
  static const String feedback = 'feedback';
  static const String iot = 'iot';
  static const String account = 'account'; // cannot be turned off

  static const Map<String, String> labels = {
    requests: 'Request updates (new, assigned, status, cancel, reject)',
    schedule: 'Schedule (appointment confirmed, delays)',
    feedback: 'Ratings and feedback',
    iot: 'AC control results',
  };
}

class AppNotification {
  AppNotification(this.id, Map<String, dynamic> d)
      : recipientId = asText(d['recipientId']),
        title = asText(d['title'], 'Notification'),
        body = asText(d['body']),
        type = asText(d['type']),
        category = asText(d['category'], NotificationCategory.requests),
        requestId = asText(d['requestId']),
        requestCode = asText(d['requestCode']),
        read = d['read'] == true,
        createdAt = asDateTime(d['createdAt']);

  final String id;
  final String recipientId;
  final String title;
  final String body;
  final String type;
  final String category;
  final String requestId;
  final String requestCode;
  final bool read;
  final DateTime? createdAt;

  /// The title in the chosen language. Titles are saved in English and
  /// most contain the request code ("SR-1042 cancelled"), so the code is
  /// swapped for {code} to find the translated pattern. The body is
  /// always shown exactly as saved.
  String get shownTitle {
    final direct = tr(title);
    if (direct != title || requestCode.isEmpty || !title.contains(requestCode)) return direct;
    return tr(title.replaceAll(requestCode, '{code}'), {'code': requestCode});
  }

  IconData get icon {
    if (type.contains('cancel')) return LucideIcons.circleX;
    if (type.contains('reject')) return LucideIcons.ban;
    if (type.contains('delay')) return LucideIcons.clock;
    if (type.contains('schedule') || type.contains('confirm')) return LucideIcons.calendarCheck;
    if (type.contains('feedback')) return LucideIcons.star;
    if (type.contains('tech_')) return LucideIcons.idCard;
    if (type.contains('ac_')) return LucideIcons.snowflake;
    if (type.contains('location')) return LucideIcons.mapPinPen;
    if (type.contains('completed')) return LucideIcons.circleCheckBig;
    if (type.contains('assigned') || type.contains('accepted')) return LucideIcons.hardHat;
    return LucideIcons.bell;
  }

  Color get color {
    if (type.contains('cancel') || type.contains('reject') || type.contains('failed')) return AppColors.danger;
    if (type.contains('delay')) return AppColors.warning;
    if (type.contains('completed') || type.contains('approved') || type.contains('confirm')) return AppColors.success;
    if (type.contains('feedback')) return Colors.amber.shade700;
    return AppColors.primary;
  }
}
