import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../i18n/translator.dart';
import '../models/service_request.dart';
import '../services/chat_service.dart';
import '../services/request_service.dart';
import '../design/design.dart';
import '../navigation/app_page.dart';
import '../utils/formatters.dart';
import 'action_feedback.dart';

/// Button for the request / job screens. Opens the chat for [request].
class RequestChatButton extends StatelessWidget {
  const RequestChatButton({super.key, required this.request, required this.label});

  final ServiceRequest request;

  /// e.g. "Chat with technician" / "Chat with customer".
  final String label;

  @override
  Widget build(BuildContext context) {
    if (!ChatService.hasChat(request)) return const SizedBox.shrink();
    final open = ChatService.isOpen(request);
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      icon: Icon(open ? LucideIcons.messageCircle : LucideIcons.history),
      label: Text(open ? label : tr('View chat history')),
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => RequestChatScreen(requestId: request.id)),
      ),
    );
  }
}

/// Full-screen chat for one service request.
class RequestChatScreen extends StatelessWidget {
  const RequestChatScreen({super.key, required this.requestId});

  final String requestId;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<ServiceRequest?>(
      stream: RequestService.watch(requestId),
      builder: (context, snap) {
        if (snap.hasError) return AppPage(title: tr('Chat'), body: ErrorState(snap.error));
        if (!snap.hasData) return AppPage(title: tr('Chat'), body: const LoadingView());
        final r = snap.data;
        if (r == null) {
          return AppPage(
            title: tr('Chat'),
            body: EmptyState(icon: LucideIcons.searchX, title: tr('Request not found')),
          );
        }
        return AppPage(title: tr('Chat · {code}', {'code': r.code}), body: _ChatBody(request: r));
      },
    );
  }
}

class _ChatBody extends StatefulWidget {
  const _ChatBody({required this.request});
  final ServiceRequest request;

  @override
  State<_ChatBody> createState() => _ChatBodyState();
}

class _ChatBodyState extends State<_ChatBody> {
  late final Stream<List<ChatMessage>> _messages = ChatService.watch(widget.request.id);
  final _input = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text;
    if (text.trim().isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ChatService.send(widget.request, text);
      _input.clear();
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final r = widget.request;
    final myId = FirebaseAuth.instance.currentUser?.uid ?? '';
    final open = ChatService.isOpen(r);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          children: [
            // Who is in this chat.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Icon(LucideIcons.users, size: 18, color: g.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('{customer} (customer) and {technician} (technician)',
                          {'customer': r.customerName, 'technician': r.technicianName ?? ''}),
                      style: TextStyle(color: g.muted, fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<List<ChatMessage>>(
                stream: _messages,
                builder: (context, snap) {
                  if (snap.hasError) return ErrorState(snap.error);
                  if (!snap.hasData) return const LoadingView();
                  final list = snap.data!;
                  if (list.isEmpty) {
                    return EmptyState(
                      icon: LucideIcons.messageCircle,
                      title: tr('No messages yet'),
                      message: open
                          ? tr('Send a message about this job, for example directions or which unit needs service.')
                          : '',
                    );
                  }
                  // reverse: newest at the bottom, list starts scrolled down.
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final m = list[list.length - 1 - i];
                      final older = list.length - 2 - i >= 0 ? list[list.length - 2 - i] : null;
                      final newDay = older == null ||
                          (m.createdAt != null && older.createdAt != null && !isSameDay(m.createdAt!, older.createdAt!));
                      return Column(
                        children: [
                          if (newDay && m.createdAt != null) _DayLabel(m.createdAt!),
                          _Bubble(message: m, mine: m.senderId == myId),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
            if (open)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _input,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: ChatService.maxLength,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(hintText: tr('Type a message'), counterText: ''),
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: tr('Send'),
                        onPressed: _sending ? null : _send,
                        icon: _sending
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(LucideIcons.send),
                      ),
                    ],
                  ),
                ),
              )
            else
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: NoticeBox(
                    icon: LucideIcons.lock,
                    text: tr('This chat is closed because the job is {status}. You can still read the messages.',
                        {'status': tr(r.status).toLowerCase()}),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayLabel extends StatelessWidget {
  const _DayLabel(this.day);
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final label = isSameDay(day, now)
        ? tr('Today')
        : isSameDay(day, now.subtract(const Duration(days: 1)))
            ? tr('Yesterday')
            : formatDate(day);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(label, style: TextStyle(color: context.palette.muted, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine});
  final ChatMessage message;
  final bool mine;

  String _roleLabel(String role) => switch (role) {
        'technician' => tr('Technician'),
        'admin' => tr('Admin'),
        _ => tr('Customer'),
      };

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final time = message.createdAt == null ? '' : formatTime(message.createdAt!);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: (MediaQuery.sizeOf(context).width * 0.75).clamp(200, 520).toDouble()),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          decoration: BoxDecoration(
            color: mine ? g.accent : g.surfaceAlt,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(mine ? 16 : 4),
              bottomRight: Radius.circular(mine ? 4 : 16),
            ),
            border: mine ? null : Border.all(color: g.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!mine)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    '${message.senderName} · ${_roleLabel(message.senderRole)}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: g.accent),
                  ),
                ),
              Text(message.text, style: TextStyle(color: mine ? Colors.white : null, height: 1.35)),
              const SizedBox(height: 2),
              Align(
                alignment: Alignment.bottomRight,
                child: Text(
                  time,
                  style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : g.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
