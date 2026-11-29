import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/service_requests/request_widgets.dart';
import 'package:ac_smartserve/shared/admin_common.dart';

/// The admin team's shared inbox (recipientId 'admins'), the same
/// notifications page the phone app uses.
class AdminNotificationsView extends StatelessWidget {
  const AdminNotificationsView({super.key});

  @override
  Widget build(BuildContext context) {
    return NotificationsView(
      recipientId: adminsRecipient,
      prefsUid: adminUid,
      onOpen: (context, n) {
        if (n.requestId.isNotEmpty) {
          showRequestDetails(context, n.requestId);
        } else if (n.type == 'tech_application') {
          AdminNav.go(context, 'Technicians');
        }
      },
    );
  }
}
