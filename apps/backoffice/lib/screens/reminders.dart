import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../widgets.dart';
import 'visit_panel.dart';

class RemindersScreen extends ConsumerWidget {
  const RemindersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => OfficePage(
        title: 'Reminders',
        help: 'The higher the no-show estimate, the earlier and the more often a patient hears from the clinic.',
        children: [
          TwoPanes(
            first: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Heading('To call', help: 'High estimate, not confirmed, in the next 72 hours'),
              AsyncView(
                value: ref.watch(callListProvider),
                onRetry: () => ref.invalidate(callListProvider),
                builder: (rows) => rows.isEmpty
                    ? const StateNotice(title: 'No call to make', text: 'Everyone with a high estimate has confirmed.')
                    : RowsCard(children: [
                        for (final v in rows)
                          VisitTile(visit: v, showDate: true, trailing: RiskPill(risk: v.risk!, band: v.riskBand!, compact: true)),
                      ]),
              ),
              const SizedBox(height: 28),
              const Heading('The three plans'),
              const RowsCard(children: [
                _Plan('Low', 'One message, 24 hours before'),
                _Plan('Medium', '72 and 24 hours before, with a request to confirm'),
                _Plan('High', '7 days, 72, 24 and 3 hours before, then a phone call from the clinic'),
              ]),
              const SizedBox(height: 10),
              Text('Nothing is sent between 21:00 and 08:00. Once a patient confirms, only the last reminder is kept.', style: context.text.bodySmall),
            ]),
            second: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Heading('Planned and sent'),
              AsyncView(
                value: ref.watch(remindersProvider),
                onRetry: () => ref.invalidate(remindersProvider),
                builder: (rows) => rows.isEmpty
                    ? const StateNotice(title: 'Nothing planned', text: 'Reminders are created when a visit is booked.')
                    : RowsCard(children: [for (final r in rows.take(30)) _ReminderRow(r)]),
              ),
            ]),
          ),
        ],
      );
}

class _Plan extends StatelessWidget {
  const _Plan(this.band, this.text);
  final String band, text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          SizedBox(width: 76, child: Text(band, style: context.text.titleSmall)),
          Expanded(child: Text(text, style: context.text.bodyMedium)),
        ]),
      );
}

class _ReminderRow extends StatelessWidget {
  const _ReminderRow(this.r);
  final PlannedReminder r;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: r.pushResult ?? '',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(children: [
            Icon(r.asks ? Icons.help_outline_rounded : Icons.alarm_rounded, size: 21, color: context.colors.primary),
            const SizedBox(width: 12),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r.patient}: ${r.title}', style: context.text.titleSmall),
              Text('Visit ${relativeDayInline(r.visitAt)} at ${clock(r.visitAt)}, ${r.practitioner}', style: context.text.bodySmall),
            ])),
            const SizedBox(width: 8),
            Pill('${r.sent ? 'Sent' : relativeDay(r.at)} ${clock(r.at)}', tone: r.sent ? context.colors.good : context.colors.neutral),
          ]),
        ),
      );
}
