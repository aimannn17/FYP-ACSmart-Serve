import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/services/my_requests_page.dart';
import 'package:ac_smartserve/features/customer/services/service_booking_screen.dart';
import 'package:ac_smartserve/features/customer/widgets/tabbed_page.dart';

/// "Services" tab: the customer's requests and the booking form.
class ServicesPage extends StatelessWidget {
  const ServicesPage({super.key, this.initialIndex = 0});

  /// 0 = My Requests, 1 = Book Service.
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    return TabbedPage(
      initialIndex: initialIndex,
      tabs: [
        PageTab(label: 'My Requests', icon: LucideIcons.clipboardList, builder: (_) => const MyRequestsPage()),
        PageTab(label: 'Book Service', icon: LucideIcons.circlePlus, builder: (_) => const ServiceBookingScreen()),
      ],
    );
  }
}
