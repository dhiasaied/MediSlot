import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visits = ref.watch(visitsProvider);
    final offers = ref.watch(offersProvider).valueOrNull ?? const [];
    final unread = (ref.watch(noticesProvider).valueOrNull ?? const []).where((n) => !n.read).length;
    final name = ref.watch(sessionProvider).valueOrNull?.fullName.split(' ').first ?? '';
    return PageBody(
      onRefresh: () async {
        refreshVisits(ref);
        await ref.read(visitsProvider.future);
      },
      children: [
        Row(children: [
          const BrandName(size: 30),
          const Spacer(),
          Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            backgroundColor: context.colors.open,
            textColor: context.colors.onOpen,
            offset: const Offset(-4, 4),
            child: IconButton(
                tooltip: unread == 0 ? 'Messages' : 'Messages, $unread unread',
                onPressed: () => context.push('/inbox'),
                icon: const Icon(Icons.notifications_none_rounded, size: 27)),
          ),
        ]),
        const SizedBox(height: 14),
        Semantics(header: true, child: Text('Hello $name', style: context.text.headlineMedium)),
        const SizedBox(height: 18),
        for (final offer in offers) ...[OfferCard(key: ValueKey(offer.id), offer: offer), const SizedBox(height: 18)],
        AsyncView(
          value: visits,
          onRetry: () => ref.invalidate(visitsProvider),
          builder: (all) {
            final next = all.where((v) => v.status.open || v.status == VisitStatus.arrived).toList();
            if (next.isEmpty) {
              return StateNotice(
                  title: 'No visit planned',
                  text: 'Choose a practitioner and a time that suits you.',
                  action: 'Find a time',
                  onAction: () => context.go('/find'));
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              NextVisitCard(visit: next.first),
              if (_canPrepare(next.first)) ...[const SizedBox(height: 18), _PrepareCard(visit: next.first)],
              if (next.length > 1) ...[
                SectionTitle('Later', action: 'All visits', onAction: () => context.go('/visits')),
                for (final v in next.skip(1).take(3)) Padding(padding: const EdgeInsets.only(bottom: 10), child: VisitRow(visit: v)),
              ],
            ]);
          },
        ),
        const SectionTitle('Need it sooner?'),
        MediCard(
          onTap: () => context.push('/waitlist'),
          child: Row(children: [
            const Icon(Icons.hourglass_empty_rounded),
            const SizedBox(width: 14),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Waiting list', style: context.text.titleMedium),
              Text('When someone gives up a slot, we offer it to the people waiting.', style: context.text.bodySmall),
            ])),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      ],
    );
  }
}

bool _canPrepare(Visit v) => v.status.open && (v.intake == null || v.intake!.inProgress);

class NextVisitCard extends ConsumerWidget {
  const NextVisitCard({super.key, required this.visit});
  final Visit visit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, on = c.onPrimary;
    final confirmed = visit.status != VisitStatus.booked;
    return SeatedCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(relativeDay(visit.start), style: context.text.titleMedium!.copyWith(color: on)),
        const SizedBox(height: 2),
        Text(clock(visit.start), style: context.text.displaySmall!.copyWith(color: on, fontSize: 46)),
        const SizedBox(height: 10),
        Text(visit.practitioner.fullName, style: context.text.titleMedium!.copyWith(color: on)),
        Text('${visit.practitioner.specialty.name}, ${visit.practitioner.room}', style: context.text.bodyMedium!.copyWith(color: on)),
        const SizedBox(height: 18),
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (confirmed)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.check_circle_rounded, color: on, size: 21),
              const SizedBox(width: 7),
              Text(visit.status.label, style: context.text.labelLarge!.copyWith(color: on)),
              const SizedBox(width: 6),
            ])
          else
            Theme(
              data: Theme.of(context).copyWith(
                  filledButtonTheme: FilledButtonThemeData(
                      style: Theme.of(context).filledButtonTheme.style!.copyWith(
                          backgroundColor: WidgetStatePropertyAll(c.open), foregroundColor: WidgetStatePropertyAll(c.onOpen), iconColor: WidgetStatePropertyAll(c.onOpen)))),
              child: ActionButton(
                  label: "I'll be there",
                  icon: Icons.check_rounded,
                  onPressed: () async {
                    await ref.read(apiProvider).post('/appointments/${visit.id}/confirm');
                    refreshVisits(ref, visit.id);
                    if (context.mounted) showMessage(context, 'Thank you. Your visit is confirmed.');
                  }),
            ),
          OutlinedButton(
              onPressed: () => context.push('/visit/${visit.id}'),
              style: OutlinedButton.styleFrom(foregroundColor: on, side: BorderSide(color: on.withValues(alpha: .7))),
              child: const Text('Details')),
        ]),
      ]),
    );
  }
}

class _PrepareCard extends StatelessWidget {
  const _PrepareCard({required this.visit});
  final Visit visit;
  @override
  Widget build(BuildContext context) => MediCard(
        onTap: () => context.push('/visit/${visit.id}/questions'),
        child: Row(children: [
          Icon(Icons.forum_outlined, color: context.colors.primary, size: 28),
          const SizedBox(width: 14),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(visit.intake == null ? 'Prepare your visit' : 'Finish your questions', style: context.text.titleMedium),
            Text('A few questions, so your doctor is ready for you.', style: context.text.bodySmall),
          ])),
          const Icon(Icons.chevron_right_rounded),
        ]),
      );
}

class VisitRow extends StatelessWidget {
  const VisitRow({super.key, required this.visit});
  final Visit visit;
  @override
  Widget build(BuildContext context) => MediCard(
        padding: const EdgeInsets.all(14),
        onTap: () => context.push('/visit/${visit.id}'),
        child: Row(children: [
          SizedBox(
            width: 52,
            child: Column(children: [
              Text('${visit.start.day}', style: context.text.headlineSmall),
              Text(monthShort(visit.start), style: context.text.labelSmall),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(visit.practitioner.fullName, style: context.text.titleSmall),
            Text('${weekday(visit.start)} at ${clock(visit.start)}', style: context.text.bodySmall),
            const SizedBox(height: 7),
            StatusPill(visit.status),
          ])),
          Icon(Icons.chevron_right_rounded, color: context.colors.muted),
        ]),
      );
}

/// A slot the waiting-list agent is holding for this person, with the time left to answer.
class OfferCard extends ConsumerStatefulWidget {
  const OfferCard({super.key, required this.offer});
  final Offer offer;
  @override
  ConsumerState<OfferCard> createState() => _OfferCardState();
}

class _OfferCardState extends ConsumerState<OfferCard> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 15), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors, offer = widget.offer;
    final left = offer.closesAt.difference(DateTime.now());
    final minutes = (left.inSeconds / 60).ceil();
    final open = left.inSeconds > 0;
    return MediCard(
      color: c.openSoft,
      border: c.open,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Pill(open ? 'Held for you, ${plural(minutes, 'minute')} left' : 'This offer has ended', tone: Tone(c.onOpen, c.open), icon: Icons.timer_outlined),
        const SizedBox(height: 12),
        Text('An earlier time opened', style: context.text.titleLarge),
        const SizedBox(height: 4),
        Text('${longDate(offer.start)} at ${clock(offer.start)}', style: context.text.titleMedium),
        Text('${offer.practitioner.fullName}, ${offer.practitioner.specialty.name}', style: context.text.bodyMedium),
        const SizedBox(height: 16),
        Wrap(spacing: 10, runSpacing: 10, children: [
          ActionButton(
              label: 'Take this time',
              onPressed: !open
                  ? null
                  : () async {
                      await ref.read(apiProvider).post('/offers/${offer.id}/accept');
                      refreshVisits(ref);
                      if (context.mounted) showMessage(context, 'Done. Your new time is booked.');
                    }),
          ActionButton(
              label: 'Pass it on',
              outlined: true,
              onPressed: () async {
                await ref.read(apiProvider).post('/offers/${offer.id}/decline');
                refreshVisits(ref);
                if (context.mounted) showMessage(context, 'Passed on. You keep your place on the list.');
              }),
        ]),
      ]),
    );
  }
}
