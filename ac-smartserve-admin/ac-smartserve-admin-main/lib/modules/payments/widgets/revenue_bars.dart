import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/payments/payment_report.dart';
import 'package:ac_smartserve/shared/admin_common.dart';

/// Stacked bars per month: subscription + service = that month's revenue.
class RevenueBars extends StatelessWidget {
  const RevenueBars({super.key, required this.months});

  final List<MonthRevenue> months;

  static const Color subColor = Color(0xFF8DBBF0);
  static const Color serviceColor = AppColors.primary;
  static const List<String> _names = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final top = months.fold(0, (m, r) => r.totalSen > m ? r.totalSen : m);
    if (top == 0) {
      return const AdminEmpty('No paid payments in the last 6 months yet.', icon: LucideIcons.chartColumn);
    }
    const barArea = 150.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: barArea + 44,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final m in months)
                Expanded(
                  child: Tooltip(
                    message: '${_names[m.month.month - 1]} ${m.month.year}\n'
                        'Subscription ${formatRM(m.subscriptionSen)}\nService ${formatRM(m.serviceSen)}\nTotal ${formatRM(m.totalSen)}',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(m.totalSen == 0 ? '' : formatRM(m.totalSen),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                          const SizedBox(height: 4),
                          _bar(m.serviceSen, top, barArea, serviceColor, topRadius: true),
                          _bar(m.subscriptionSen, top, barArea, subColor, topRadius: m.serviceSen == 0),
                          const SizedBox(height: 6),
                          Text(_names[m.month.month - 1], style: TextStyle(color: g.muted, fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          children: [
            _legend(subColor, 'Subscription'),
            _legend(serviceColor, 'Service (DSR)'),
          ],
        ),
      ],
    );
  }

  Widget _bar(int sen, int top, double area, Color color, {required bool topRadius}) {
    if (sen <= 0) return const SizedBox.shrink();
    return Container(
      height: (sen / top * area).clamp(2, area).toDouble(),
      decoration: BoxDecoration(
        color: color,
        borderRadius: topRadius ? const BorderRadius.vertical(top: Radius.circular(4)) : null,
      ),
    );
  }

  Widget _legend(Color c, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      );
}
