import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import 'home.dart';

class WaitlistScreen extends ConsumerWidget {
  const WaitlistScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(offersProvider).valueOrNull ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Waiting list')),
      body: PageBody(
        onRefresh: () async {
          refreshVisits(ref);
          await ref.read(waitlistProvider.future);
        },
        children: [
          for (final offer in offers) ...[OfferCard(key: ValueKey(offer.id), offer: offer), const SizedBox(height: 14)],
          AsyncView(
            value: ref.watch(waitlistProvider),
            onRetry: () => ref.invalidate(waitlistProvider),
            builder: (entries) => entries.isEmpty
                ? StateNotice(
                    title: 'You are not waiting for a slot',
                    text: 'Tell us which specialty and dates suit you. When a slot opens, you get the first chance to take it.',
                    action: 'Join the list',
                    onAction: () => context.push('/waitlist/join'))
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final e in entries) Padding(padding: const EdgeInsets.only(bottom: 12), child: _EntryCard(e)),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                        onPressed: () => context.push('/waitlist/join'), icon: const Icon(Icons.add_rounded), label: const Text('Add another request')),
                  ]),
          ),
        ],
      ),
    );
  }
}

String dayPartLabel(String part) => switch (part) { 'morning' => 'Mornings', 'afternoon' => 'Afternoons', _ => 'Any time of day' };

class _EntryCard extends ConsumerWidget {
  const _EntryCard(this.entry);
  final WaitEntry entry;
  @override
  Widget build(BuildContext context, WidgetRef ref) => MediCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(entry.specialty.name, style: context.text.titleMedium)),
            Pill(entry.status == 'offered' ? 'Slot offered' : 'Waiting', tone: entry.status == 'offered' ? context.colors.free : context.colors.brand),
          ]),
          const SizedBox(height: 8),
          InfoLine(icon: Icons.person_rounded, text: entry.practitioner?.fullName ?? 'Any practitioner'),
          InfoLine(icon: Icons.date_range_rounded, text: '${shortDate(entry.earliest)} to ${shortDate(entry.latest)}'),
          InfoLine(icon: Icons.schedule_rounded, text: dayPartLabel(entry.dayPart)),
          if (entry.appointmentId != null) const InfoLine(icon: Icons.swap_horiz_rounded, text: 'Replaces your later visit'),
          InfoLine(icon: Icons.bolt_rounded, text: entry.autoBook ? 'Booked for you when there is a day or more of notice' : 'You are asked before anything is booked'),
          const SizedBox(height: 6),
          TextButton(
              onPressed: () async {
                final sure = await confirmDialog(context,
                    title: 'Leave the waiting list?', text: 'You lose your place for ${entry.specialty.name}.', action: 'Leave', keep: 'Stay', danger: true);
                if (!sure) return;
                try {
                  await ref.read(apiProvider).delete('/waitlist/${entry.id}');
                  refreshVisits(ref);
                } catch (error) {
                  if (context.mounted) showMessage(context, errorText(error));
                }
              },
              child: const Text('Leave the list')),
        ]),
      );
}

class JoinWaitlistScreen extends ConsumerStatefulWidget {
  const JoinWaitlistScreen({super.key, this.visit});

  /// When set, the request is for an earlier time for this visit.
  final Visit? visit;
  @override
  ConsumerState<JoinWaitlistScreen> createState() => _JoinWaitlistScreenState();
}

class _JoinWaitlistScreenState extends ConsumerState<JoinWaitlistScreen> {
  late int? _specialty = widget.visit?.practitioner.specialty.id;
  late int? _practitioner = widget.visit?.practitioner.id;
  late DateTimeRange _dates = () {
    final today = dateOnly(DateTime.now());
    final limit = widget.visit == null ? today.add(const Duration(days: 14)) : dateOnly(widget.visit!.start);
    return DateTimeRange(start: today, end: limit.isBefore(today) ? today : limit);
  }();
  String _part = 'any';
  bool _auto = false;

  Future<void> _submit() async {
    await ref.read(apiProvider).post('/waitlist', {
      'specialty_id': _specialty,
      'practitioner_id': _practitioner,
      'appointment_id': widget.visit?.id,
      'earliest': isoDate(_dates.start),
      'latest': isoDate(_dates.end),
      'day_part': _part,
      'auto_book': _auto,
    });
    refreshVisits(ref);
    if (!mounted) return;
    showMessage(context, "You're on the list. We'll tell you as soon as a slot opens.");
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final specialties = ref.watch(specialtiesProvider).valueOrNull ?? const <Specialty>[];
    final people = _specialty == null
        ? const <Practitioner>[]
        : ref.watch(practitionersProvider((text: '', specialty: _specialty))).valueOrNull ?? const <Practitioner>[];
    return Scaffold(
      appBar: AppBar(title: Text(widget.visit == null ? 'Join the waiting list' : 'Ask for an earlier time')),
      body: PageBody(children: [
        if (widget.visit != null)
          Callout(
              tone: context.colors.brand,
              icon: Icons.event_available_rounded,
              text: 'You keep your visit on ${longDate(widget.visit!.start)} until you accept an earlier one.')
        else
          DropdownButtonFormField<int>(
              value: _specialty,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Specialty'),
              items: [for (final s in specialties) DropdownMenuItem(value: s.id, child: Text(s.name))],
              onChanged: (v) => setState(() {
                    _specialty = v;
                    _practitioner = null;
                  })),
        const SizedBox(height: 16),
        DropdownButtonFormField<int?>(
            key: ValueKey('$_specialty ${people.length}'),
            value: people.any((p) => p.id == _practitioner) ? _practitioner : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Practitioner'),
            items: [
              const DropdownMenuItem(child: Text('Any practitioner')),
              for (final p in people) DropdownMenuItem(value: p.id, child: Text(p.fullName)),
            ],
            onChanged: _specialty == null ? null : (v) => setState(() => _practitioner = v)),
        const SizedBox(height: 16),
        TapArea(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            final now = dateOnly(DateTime.now());
            final picked = await showDateRangePicker(
                context: context, firstDate: now, lastDate: now.add(const Duration(days: 120)), initialDateRange: _dates);
            if (picked != null) setState(() => _dates = picked);
          },
          child: InputDecorator(
              decoration: const InputDecoration(labelText: 'Dates that suit you', suffixIcon: Icon(Icons.date_range_rounded)),
              child: Text('${shortDate(_dates.start)} to ${shortDate(_dates.end)}', style: context.text.bodyLarge)),
        ),
        const SizedBox(height: 22),
        Text('Time of day', style: context.text.titleSmall),
        const SizedBox(height: 10),
        SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'any', label: Text('Any')),
              ButtonSegment(value: 'morning', label: Text('Morning')),
              ButtonSegment(value: 'afternoon', label: Text('Afternoon')),
            ],
            selected: {_part},
            onSelectionChanged: (s) => setState(() => _part = s.first)),
        const SizedBox(height: 16),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _auto,
            onChanged: (v) => setState(() => _auto = v),
            title: Text('Book it for me', style: context.text.titleSmall),
            subtitle: Text('If the slot is at least 24 hours away, book it without asking first.', style: context.text.bodySmall)),
        const SizedBox(height: 22),
        ActionButton(label: 'Join the list', onPressed: _specialty == null ? null : _submit),
      ]),
    );
  }
}
