import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';

/// Day and time selection shared by booking and rescheduling.
class TimeChooser extends ConsumerStatefulWidget {
  const TimeChooser({super.key, required this.practitionerId, required this.selected, required this.onSelect});
  final int practitionerId;
  final Slot? selected;
  final ValueChanged<Slot?> onSelect;
  @override
  ConsumerState<TimeChooser> createState() => _TimeChooserState();
}

class _TimeChooserState extends ConsumerState<TimeChooser> {
  DateTime? _day;

  @override
  Widget build(BuildContext context) => AsyncView(
        value: ref.watch(slotsProvider(widget.practitionerId)),
        onRetry: () => ref.invalidate(slotsProvider(widget.practitionerId)),
        builder: (days) {
          final open = days.where((d) => d.free > 0);
          if (open.isEmpty) {
            return StateNotice(
                title: 'Fully booked for three weeks',
                text: 'Join the waiting list and we will offer you the next slot that opens.',
                action: 'Join the waiting list',
                onAction: () => context.push('/waitlist/join'));
          }
          final day = open.firstWhere((d) => d.date == _day, orElse: () => open.first);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${month(day.date)} ${day.date.year}', style: context.text.titleSmall!.copyWith(color: context.colors.muted)),
            const SizedBox(height: 10),
            DayStrip(
                days: [for (final d in days) if (d.open) d],
                selected: day.date,
                onSelect: (d) {
                  setState(() => _day = d);
                  widget.onSelect(null);
                }),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: Duration(milliseconds: context.still ? 0 : 200),
              layoutBuilder: (current, previous) => Stack(alignment: Alignment.topLeft, children: [...previous, if (current != null) current]),
              child: SlotPicker(key: ValueKey(day.date), slots: day.slots, selected: widget.selected, onSelect: widget.onSelect),
            ),
          ]);
        },
      );
}

class BookingScreen extends ConsumerStatefulWidget {
  const BookingScreen({super.key, required this.practitionerId, this.practitioner});
  final int practitionerId;
  final Practitioner? practitioner;
  @override
  ConsumerState<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends ConsumerState<BookingScreen> {
  Slot? _slot;
  String _type = 'follow_up';
  Visit? _booked;

  Future<void> _book() async {
    try {
      final visit = Visit.fromJson(await ref.read(apiProvider).post('/appointments',
          {'practitioner_id': widget.practitionerId, 'starts_at': _slot!.raw, 'visit_type': _type}));
      refreshVisits(ref);
      if (mounted) setState(() => _booked = visit);
    } on ApiException catch (e) {
      if (e.status == 409) {
        ref.invalidate(slotsProvider(widget.practitionerId));
        if (mounted) setState(() => _slot = null);
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_booked != null) return BookedView(visit: _booked!, title: 'Your slot is booked');
    final list = widget.practitioner == null ? ref.watch(practitionersProvider((text: '', specialty: null))).valueOrNull : null;
    final person = widget.practitioner ?? list?.where((p) => p.id == widget.practitionerId).firstOrNull;
    return Scaffold(
      appBar: AppBar(),
      body: PageBody(children: [
        if (person != null)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Avatar(person.fullName, size: 62),
            const SizedBox(width: 16),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(header: true, child: Text(person.fullName, style: context.text.headlineSmall)),
              Text('${person.specialty.name}, ${person.room}', style: context.text.bodySmall),
              const SizedBox(height: 6),
              Text(person.bio, style: context.text.bodyMedium),
            ])),
          ]),
        const SectionTitle('Kind of visit'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in const ['first_visit', 'follow_up', 'check_up'])
            ChoiceChip(
                label: Text(visitTypeLabel(t)),
                selected: _type == t,
                showCheckmark: false,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
                selectedColor: context.colors.tint,
                backgroundColor: context.colors.surface,
                side: BorderSide(color: _type == t ? context.colors.primary : context.colors.line, width: _type == t ? 2 : 1),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                onSelected: (_) => setState(() => _type = t)),
        ]),
        const SectionTitle('Choose a time'),
        TimeChooser(practitionerId: widget.practitionerId, selected: _slot, onSelect: (s) => setState(() => _slot = s)),
      ]),
      bottomNavigationBar: ConfirmBar(slot: _slot, label: 'Book this time', onPressed: _book),
    );
  }
}

/// Slides up once a time is chosen and repeats it in words before anything is booked.
class ConfirmBar extends StatelessWidget {
  const ConfirmBar({super.key, required this.slot, required this.label, required this.onPressed});
  final Slot? slot;
  final String label;
  final Future<void> Function() onPressed;
  @override
  Widget build(BuildContext context) => SoftSize(
        child: slot == null
            ? const SizedBox(width: double.infinity)
            : Container(
                decoration: BoxDecoration(color: context.colors.surface, border: Border(top: BorderSide(color: context.colors.line))),
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                child: SafeArea(
                  top: false,
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Text('${longDate(slot!.start)}, ${clock(slot!.start)} to ${clock(slot!.end)}', style: context.text.titleMedium),
                        const SizedBox(height: 12),
                        ActionButton(label: label, onPressed: onPressed),
                      ]),
                    ),
                  ),
                ),
              ),
      );
}

class BookedView extends StatelessWidget {
  const BookedView({super.key, required this.visit, required this.title});
  final Visit visit;
  final String title;
  @override
  Widget build(BuildContext context) {
    final c = context.colors, on = c.onPrimary;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SeatedCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.check_circle_rounded, color: on, size: 34),
                  const SizedBox(height: 26),
                  Text(longDate(visit.start), style: context.text.titleMedium!.copyWith(color: on)),
                  Text(clock(visit.start), style: context.text.displaySmall!.copyWith(color: on, fontSize: 46)),
                  const SizedBox(height: 8),
                  Text(visit.practitioner.fullName, style: context.text.titleMedium!.copyWith(color: on)),
                  Text(visit.practitioner.room, style: context.text.bodyMedium!.copyWith(color: on)),
                ])),
                const SizedBox(height: 30),
                Semantics(liveRegion: true, child: Text(title, style: context.text.headlineMedium, textAlign: TextAlign.center)),
                const SizedBox(height: 8),
                Text("We'll remind you in time. If something changes, move or cancel here so someone else can have the slot.",
                    style: context.text.bodyMedium!.copyWith(color: c.muted), textAlign: TextAlign.center),
                const SizedBox(height: 26),
                if (visit.intake == null)
                  FilledButton(
                      onPressed: () => context
                        ..go('/home')
                        ..push('/visit/${visit.id}/questions'),
                      child: const Text('Prepare the visit')),
                const SizedBox(height: 10),
                TextButton(onPressed: () => context.go('/home'), child: const Text('Done')),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class MoveScreen extends ConsumerStatefulWidget {
  const MoveScreen({super.key, required this.visitId});
  final int visitId;
  @override
  ConsumerState<MoveScreen> createState() => _MoveScreenState();
}

class _MoveScreenState extends ConsumerState<MoveScreen> {
  Slot? _slot;
  Visit? _moved;

  Future<void> _move(Visit visit) async {
    try {
      final moved = Visit.fromJson(await ref.read(apiProvider).post('/appointments/${visit.id}/reschedule', {'starts_at': _slot!.raw}));
      refreshVisits(ref, visit.id);
      if (mounted) setState(() => _moved = moved);
    } on ApiException catch (e) {
      if (e.status == 409) ref.invalidate(slotsProvider(visit.practitioner.id));
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_moved != null) return BookedView(visit: _moved!, title: 'Your visit has moved');
    final visit = ref.watch(visitProvider(widget.visitId));
    return Scaffold(
      appBar: AppBar(title: const Text('Move your visit')),
      body: PageBody(children: [
        AsyncView(
          value: visit,
          onRetry: () => ref.invalidate(visitProvider(widget.visitId)),
          builder: (v) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Callout(
                tone: context.colors.brand,
                icon: Icons.event_rounded,
                title: 'Current time',
                text: '${longDate(v.start)} at ${clock(v.start)} with ${v.practitioner.fullName}. You keep it until you choose a new one.'),
            const SectionTitle('Choose a new time'),
            TimeChooser(practitionerId: v.practitioner.id, selected: _slot, onSelect: (s) => setState(() => _slot = s)),
          ]),
        ),
      ]),
      bottomNavigationBar: visit.hasValue ? ConfirmBar(slot: _slot, label: 'Move to this time', onPressed: () => _move(visit.requireValue)) : null,
    );
  }
}
