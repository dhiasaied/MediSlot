import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import 'home.dart';

class VisitsScreen extends ConsumerStatefulWidget {
  const VisitsScreen({super.key});
  @override
  ConsumerState<VisitsScreen> createState() => _VisitsScreenState();
}

class _VisitsScreenState extends ConsumerState<VisitsScreen> {
  bool _past = false;
  @override
  Widget build(BuildContext context) => PageBody(
        onRefresh: () async {
          refreshVisits(ref);
          await ref.read(visitsProvider.future);
        },
        children: [
          const SizedBox(height: 8),
          Semantics(header: true, child: Text('Your visits', style: context.text.headlineMedium)),
          const SizedBox(height: 16),
          SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: false, label: Text('Upcoming')), ButtonSegment(value: true, label: Text('Past'))],
              selected: {_past},
              onSelectionChanged: (s) => setState(() => _past = s.first)),
          const SizedBox(height: 18),
          AsyncView(
            value: ref.watch(visitsProvider),
            onRetry: () => ref.invalidate(visitsProvider),
            builder: (all) {
              bool upcoming(Visit v) => v.status.open || v.status == VisitStatus.arrived;
              final rows = _past ? all.where((v) => !upcoming(v)).toList().reversed.toList() : all.where(upcoming).toList();
              if (rows.isEmpty) {
                return _past
                    ? const StateNotice(title: 'Nothing here yet', text: 'Visits appear here once they are over or cancelled.')
                    : StateNotice(
                        title: 'No visit planned',
                        text: 'Choose a practitioner and a time that suits you.',
                        action: 'Find a time',
                        onAction: () => context.go('/find'));
              }
              return Column(children: [
                for (final v in rows) Padding(padding: const EdgeInsets.only(bottom: 10), child: VisitRow(visit: v)),
              ]);
            },
          ),
        ],
      );
}

class VisitScreen extends ConsumerWidget {
  const VisitScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Visit')),
        body: PageBody(children: [
          AsyncView(
              value: ref.watch(visitProvider(id)), onRetry: () => ref.invalidate(visitProvider(id)), builder: (v) => _body(context, ref, v)),
        ]),
      );

  Widget _body(BuildContext context, WidgetRef ref, Visit v) {
    final clinic = ref.watch(clinicProvider).valueOrNull;
    final intake = v.intake;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MediCard(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          StatusPill(v.status),
          const SizedBox(height: 14),
          Text(longDate(v.start), style: context.text.titleMedium),
          Text('${clock(v.start)} to ${clock(v.end)}', style: context.text.displaySmall),
          const SizedBox(height: 14),
          const Divider(),
          const SizedBox(height: 10),
          InfoLine(icon: Icons.person_rounded, text: v.practitioner.fullName, strong: true),
          InfoLine(icon: specialtyIcon(v.practitioner.specialty.icon), text: '${v.practitioner.specialty.name}, ${visitTypeLabel(v.visitType).toLowerCase()}'),
          if (clinic != null) InfoLine(icon: Icons.place_rounded, text: '${clinic.name}, ${v.practitioner.room}\n${clinic.address}'),
        ]),
      ),
      if (v.status.open) ...[
        const SizedBox(height: 14),
        if (intake == null || intake.inProgress)
          MediCard(
            color: context.colors.tint,
            border: context.colors.tint,
            onTap: () => context.push('/visit/$id/questions'),
            child: Row(children: [
              const Icon(Icons.forum_outlined),
              const SizedBox(width: 14),
              Expanded(child: Text(intake == null ? 'Prepare your visit with a few questions' : 'Finish your questions', style: context.text.titleSmall)),
              const Icon(Icons.chevron_right_rounded),
            ]),
          )
        else
          MediCard(
            onTap: () => context.push('/visit/$id/questions'),
            child: Row(children: [
              Icon(Icons.task_alt_rounded, color: context.colors.good.ink),
              const SizedBox(width: 14),
              Expanded(child: Text('Your answers are with the care team', style: context.text.titleSmall)),
              const Icon(Icons.chevron_right_rounded),
            ]),
          ),
        const SizedBox(height: 20),
        if (v.status == VisitStatus.booked) ...[
          ActionButton(
              label: "Confirm I'll be there",
              icon: Icons.check_rounded,
              onPressed: () async {
                await ref.read(apiProvider).post('/appointments/$id/confirm');
                refreshVisits(ref, id);
                if (context.mounted) showMessage(context, 'Thank you. Your visit is confirmed.');
              }),
          const SizedBox(height: 10),
        ],
        OutlinedButton.icon(
            onPressed: () => context.push('/visit/$id/move'), icon: const Icon(Icons.edit_calendar_rounded), label: const Text('Move to another time')),
        const SizedBox(height: 10),
        OutlinedButton.icon(
            onPressed: () => context.push('/waitlist/join', extra: v),
            icon: const Icon(Icons.hourglass_empty_rounded),
            label: const Text('Ask for an earlier time')),
        const SizedBox(height: 10),
        ActionButton(
            label: 'Cancel this visit',
            icon: Icons.event_busy_rounded,
            outlined: true,
            danger: true,
            onPressed: () async {
              final sure = await confirmDialog(context,
                  title: 'Cancel this visit?',
                  text: '${longDate(v.start)} at ${clock(v.start)} will be offered to someone who is waiting. You can book again at any time.',
                  action: 'Cancel the visit',
                  keep: 'Keep it',
                  danger: true);
              if (!sure) return;
              await ref.read(apiProvider).post('/appointments/$id/cancel');
              refreshVisits(ref, id);
              if (context.mounted) showMessage(context, 'Cancelled. Thank you for telling us in time.');
            }),
      ],
    ]);
  }
}
