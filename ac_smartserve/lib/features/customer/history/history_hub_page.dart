import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/history/history_page.dart';
import 'package:ac_smartserve/features/customer/payments/payment_flow.dart';
import 'package:ac_smartserve/features/customer/ratings/ratings_page.dart';
import 'package:ac_smartserve/features/customer/widgets/tabbed_page.dart';

/// "History" tab: past services and reports, payments and ratings.
class HistoryHubPage extends StatelessWidget {
  const HistoryHubPage({super.key, this.initialIndex = 0});

  /// 0 = Services, 1 = Payments, 2 = Ratings.
  final int initialIndex;

  @override
  Widget build(BuildContext context) {
    return TabbedPage(
      initialIndex: initialIndex,
      tabs: [
        PageTab(label: 'Services', icon: LucideIcons.history, builder: (_) => const HistoryPage()),
        PageTab(label: 'Payments', icon: LucideIcons.receiptText, builder: (_) => PaymentHistoryPage(uid: currentUid)),
        PageTab(label: 'Ratings', icon: LucideIcons.star, builder: (_) => const RatingsPage()),
      ],
    );
  }
}
