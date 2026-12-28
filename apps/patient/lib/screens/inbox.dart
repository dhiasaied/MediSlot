import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';

class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});

  static IconData _icon(String kind) => switch (kind) {
        'offer' => Icons.event_available_rounded,
        'reminder' => Icons.alarm_rounded,
        'booking' => Icons.event_rounded,
        _ => Icons.mail_outline_rounded,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notices = ref.watch(noticesProvider);
    final unread = notices.valueOrNull?.any((n) => !n.read) ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Messages'), actions: [
        if (unread)
          TextButton(
              onPressed: () async {
                try {
                  await ref.read(apiProvider).post('/notifications/read');
                  ref.invalidate(noticesProvider);
                } catch (error) {
                  if (context.mounted) showMessage(context, errorText(error));
                }
              },
              child: const Text('Mark all as read')),
        const SizedBox(width: 8),
      ]),
      body: PageBody(
        onRefresh: () => ref.refresh(noticesProvider.future),
        children: [
          AsyncView(
            value: notices,
            onRetry: () => ref.invalidate(noticesProvider),
            builder: (rows) => rows.isEmpty
                ? const StateNotice(title: 'No messages yet', text: 'Reminders and offers from your clinic appear here.')
                : Column(children: [
                    for (final n in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: MediCard(
                          border: n.read ? null : context.colors.primary,
                          onTap: n.kind == 'offer'
                              ? () => context.go('/home')
                              : n.appointmentId == null
                                  ? null
                                  : () => context.push('/visit/${n.appointmentId}'),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Icon(_icon(n.kind), color: context.colors.primary),
                            const SizedBox(width: 14),
                            Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(n.title, style: context.text.titleSmall),
                              const SizedBox(height: 3),
                              Text(n.body, style: context.text.bodyMedium),
                              const SizedBox(height: 6),
                              Text('${relativeDay(n.sentAt)}, ${clock(n.sentAt)}${n.read ? '' : ', new'}', style: context.text.labelSmall),
                            ])),
                          ]),
                        ),
                      ),
                  ]),
          ),
        ],
      ),
    );
  }
}
