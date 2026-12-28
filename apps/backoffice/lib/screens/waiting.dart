import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../widgets.dart';

class WaitingScreen extends ConsumerWidget {
  const WaitingScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(sessionProvider).valueOrNull?.role;
    return OfficePage(
      title: 'Waiting list',
      help: 'When a slot opens, the agent offers it to the best match, then to the next person if there is no answer.',
      children: [
        TwoPanes(
          ratio: const (6, 5),
          first: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Heading('People waiting'),
            AsyncView(
              value: ref.watch(entriesProvider),
              onRetry: () => ref.invalidate(entriesProvider),
              builder: (rows) => rows.isEmpty
                  ? const StateNotice(title: 'Nobody is waiting', text: 'Requests from the patient app appear here.')
                  : RowsCard(children: [
                      for (final e in rows) _EntryRow(entry: e, canPrioritise: role == UserRole.nurse || role == UserRole.admin),
                    ]),
            ),
          ]),
          second: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Heading('Recent offers'),
            AsyncView(
              value: ref.watch(offersProvider),
              skeleton: 1,
              onRetry: () => ref.invalidate(offersProvider),
              builder: (rows) => rows.isEmpty
                  ? Text('No slot has been offered yet. Cancel a visit, or open a free slot in the schedule, to see the agent work.',
                      style: context.text.bodyMedium)
                  : RowsCard(children: [for (final o in rows.take(8)) _OfferRow(o)]),
            ),
            const SizedBox(height: 28),
            Heading('What the agent did',
                help: 'Every decision is recorded with its reasons.',
                trailing: IconButton(tooltip: 'Refresh', onPressed: () => refreshCare(ref), icon: const Icon(Icons.refresh_rounded))),
            AsyncView(
              value: ref.watch(runsProvider),
              onRetry: () => ref.invalidate(runsProvider),
              builder: (all) {
                final rows = all.where((r) => r.agent == 'waitlist').take(12).toList();
                return rows.isEmpty ? Text('Nothing yet.', style: context.text.bodyMedium) : RowsCard(children: [for (final r in rows) RunTile(run: r)]);
              },
            ),
          ]),
        ),
      ],
    );
  }
}

class _EntryRow extends ConsumerWidget {
  const _EntryRow({required this.entry, required this.canPrioritise});
  final WaitEntry entry;
  final bool canPrioritise;
  static const _levels = ['Normal', 'Raised', 'High'];

  Future<void> _run(BuildContext context, WidgetRef ref, Future<dynamic> Function() work, String done) async {
    try {
      await work();
      refreshCare(ref);
      if (context.mounted) showMessage(context, done);
    } catch (error) {
      if (context.mounted) showMessage(context, errorText(error));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = entry, api = ref.read(apiProvider);
    final part = switch (e.dayPart) { 'morning' => ', mornings', 'afternoon' => ', afternoons', _ => '' };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 6, 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Avatar(e.patient!.fullName, size: 40),
        const SizedBox(width: 12),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.patient!.fullName, style: context.text.titleSmall),
          Text('${e.specialty.name}, ${e.practitioner?.fullName ?? 'any practitioner'}', style: context.text.bodyMedium),
          Text('${shortDate(e.earliest)} to ${shortDate(e.latest)}$part. Asked ${relativeDayInline(e.createdAt)}.', style: context.text.bodySmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, children: [
            Pill(e.status == 'offered' ? 'Slot offered' : 'Waiting', tone: e.status == 'offered' ? context.colors.free : context.colors.neutral),
            if (e.priority > 0) Pill('${_levels[e.priority]} priority', tone: context.colors.attention, icon: Icons.arrow_upward_rounded),
            if (e.autoBook) Pill('Books automatically', tone: context.colors.brand, icon: Icons.bolt_rounded),
          ]),
        ])),
        PopupMenuButton<int>(
          tooltip: 'Options for ${e.patient!.fullName}',
          onSelected: (v) async {
            if (v >= 0) {
              await _run(context, ref, () => api.post('/waitlist/${e.id}/priority', {'priority': v}), 'Priority saved');
            } else if (await confirmDialog(context,
                    title: 'Remove this request?', text: '${e.patient!.fullName} will no longer be offered slots.', action: 'Remove', danger: true) &&
                context.mounted) {
              await _run(context, ref, () => api.delete('/waitlist/${e.id}'), 'Request removed');
            }
          },
          itemBuilder: (_) => [
            if (canPrioritise)
              for (final (i, l) in _levels.indexed) CheckedPopupMenuItem(value: i, checked: e.priority == i, child: Text('$l priority')),
            const PopupMenuItem(value: -1, child: Text('Remove the request')),
          ],
        ),
      ]),
    );
  }
}

class _OfferRow extends StatelessWidget {
  const _OfferRow(this.offer);
  final Offer offer;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (label, tone) = switch (offer.status) {
      'pending' => ('Until ${clock(offer.expiresAt)}', c.free),
      'accepted' => ('Accepted', c.good),
      'declined' => ('Declined', c.neutral),
      _ => ('No answer', c.neutral),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(offer.patient!.fullName, style: context.text.titleSmall),
          Text('${shortDate(offer.start)} at ${clock(offer.start)}, ${offer.practitioner.fullName}', style: context.text.bodySmall),
        ])),
        const SizedBox(width: 8),
        Pill(label, tone: tone),
      ]),
    );
  }
}

class RunTile extends StatelessWidget {
  const RunTile({super.key, required this.run});
  final AgentRun run;

  static const _icons = {
    'observe': Icons.visibility_rounded, 'check': Icons.rule_rounded, 'decide': Icons.alt_route_rounded, 'act': Icons.play_arrow_rounded,
  };

  @override
  Widget build(BuildContext context) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Text(run.outcome, style: context.text.titleSmall),
          subtitle: Text('${run.trigger}. ${relativeDay(run.at)}, ${clock(run.at)}', style: context.text.bodySmall),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          children: [
            for (final s in run.steps)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(_icons[s.step] ?? Icons.circle, size: 18, color: context.colors.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(s.text, style: context.text.bodyMedium)),
                ]),
              ),
          ],
        ),
      );
}
