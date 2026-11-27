import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/services/widgets/request_card.dart';

// =====================================================
// MY REQUESTS
// Every request of this customer (query: customerId == my uid),
// with filter chips. Tap a card to open the details page.
// =====================================================

class MyRequestsPage extends StatefulWidget {
  const MyRequestsPage({super.key});

  @override
  State<MyRequestsPage> createState() => _MyRequestsPageState();
}

enum _Filter { active, completed, cancelled, all }

class _MyRequestsPageState extends State<MyRequestsPage> {
  _Filter _filter = _Filter.active;
  late final Stream<List<ServiceRequest>> _requests = RequestService.forCustomer(currentUid);

  bool _matches(ServiceRequest r, _Filter f) {
    switch (f) {
      case _Filter.active:
        return r.isActive;
      case _Filter.completed:
        return r.status == RequestStatus.completed;
      case _Filter.cancelled:
        return r.status == RequestStatus.cancelled;
      case _Filter.all:
        return true;
    }
  }

  String _label(_Filter f) {
    switch (f) {
      case _Filter.active:
        return tr('Active');
      case _Filter.completed:
        return tr('Completed');
      case _Filter.cancelled:
        return tr('Cancelled');
      case _Filter.all:
        return tr('All');
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ServiceRequest>>(
      stream: _requests,
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final all = snap.data!;
        final list = all.where((r) => _matches(r, _filter)).toList();

        return PageBody(
          children: [
            PageHeader(
              title: tr('My Requests'),
              subtitle: tr('Tap a request to see its progress, schedule and history.'),
              trailing: IconButton.filledTonal(
                tooltip: tr('Book a service'),
                onPressed: () => RoleShell.go(context, CustomerMenu.book),
                icon: const Icon(LucideIcons.plus),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in _Filter.values)
                  ChoiceChip(
                    label: Text('${_label(f)} (${all.where((r) => _matches(r, f)).length})'),
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (list.isEmpty)
              EmptyState(
                icon: LucideIcons.inbox,
                title: all.isEmpty ? tr('No requests yet') : tr('Nothing here'),
                message: all.isEmpty
                    ? tr('Book your first AC service and it will show up here.')
                    : tr('You have no {filter} requests.', {'filter': _label(_filter).toLowerCase()}),
                action: all.isEmpty
                    ? FilledButton.icon(
                        onPressed: () => RoleShell.go(context, CustomerMenu.book),
                        icon: const Icon(LucideIcons.plus),
                        label: Text(tr('Book Service')),
                      )
                    : null,
              )
            else
              for (final r in list) RequestCard(request: r),
          ],
        );
      },
    );
  }
}
