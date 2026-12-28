import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../widgets.dart';
import 'booking.dart';
import 'visit_panel.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(dayProvider);
    final user = ref.watch(sessionProvider).valueOrNull;
    return OfficePage(
      title: 'Schedule',
      actions: [
        DayPicker(day: day, onChanged: (d) => ref.read(dayProvider.notifier).state = d),
        if (user?.desk ?? false)
          FilledButton.icon(
              onPressed: () => showPanel<void>(context, const BookingPanel()), icon: const Icon(Icons.add_rounded), label: const Text('New visit')),
      ],
      children: [
        AsyncView(
            value: ref.watch(overviewProvider),
            skeleton: 1,
            onRetry: () => ref.invalidate(overviewProvider),
            builder: (o) => _Digest(overview: o, user: user!)),
        const SizedBox(height: 26),
        AsyncView(
            value: ref.watch(boardProvider(day)),
            onRetry: () => ref.invalidate(boardProvider(day)),
            builder: (lanes) => lanes.isEmpty
                ? const StateNotice(title: 'No schedule to show', text: 'Your account is not linked to a practitioner yet. An administrator can do it.')
                : lanes.every((l) => l.slots.isEmpty)
                    ? const StateNotice(title: 'The clinic is closed on this day', text: 'Choose another day with the arrows above.')
                    : DayBoard(lanes: lanes)),
        const SizedBox(height: 34),
        AsyncView(
            value: ref.watch(overviewProvider),
            skeleton: 1,
            onRetry: () => ref.invalidate(overviewProvider),
            builder: (o) => AttendanceChart(overview: o)),
      ],
    );
  }
}

/// What today needs, in sentences that lead to the right page.
class _Digest extends StatelessWidget {
  const _Digest({required this.overview, required this.user});
  final Overview overview;
  final AppUser user;

  @override
  Widget build(BuildContext context) {
    final o = overview, c = context.colors;
    final todo = [
      if (user.clinical && o.toReview > 0) (Icons.fact_check_rounded, '${plural(o.toReview, 'questionnaire')} to review', '/triage', c.danger),
      if (user.desk && o.toCall > 0) (Icons.call_rounded, '${plural(o.toCall, 'person', 'people')} to call', '/reminders', c.attention),
      if (user.desk && o.waiting > 0) (Icons.hourglass_empty_rounded, '${plural(o.waiting, 'person', 'people')} waiting for a slot', '/waiting', c.brand),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text.rich(
          TextSpan(children: [
            TextSpan(text: '${plural(o.visits, 'visit')} today', style: const TextStyle(fontWeight: FontWeight.w700)),
            TextSpan(text: o.arrived == 0 ? '. Nobody has arrived yet. ' : ', ${o.arrived} already here or seen. '),
            if (o.expectedMisses >= .5) TextSpan(text: 'About ${o.expectedMisses.round()} may be missed.'),
          ]),
          style: context.text.bodyLarge),
      if (todo.isNotEmpty) ...[
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (icon, label, path, tone) in todo)
            Material(
              color: tone.soft,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: TapArea(
                onTap: () => context.go(path),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon, size: 19, color: tone.ink),
                    const SizedBox(width: 9),
                    Flexible(child: Text(label, style: context.text.labelLarge!.copyWith(color: tone.ink))),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, size: 20, color: tone.ink),
                  ]),
                ),
              ),
            ),
        ]),
      ],
    ]);
  }
}

/// One rail per practitioner. Visits are cards seated in their slot; open slots show as empty places.
class DayBoard extends StatelessWidget {
  const DayBoard({super.key, required this.lanes});
  final List<Lane> lanes;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LayoutBuilder(builder: (context, box) => box.maxWidth < 700 ? _List(lanes: lanes) : _Rails(lanes: lanes, width: box.maxWidth)),
        const SizedBox(height: 16),
        Wrap(spacing: 18, runSpacing: 8, children: [
          LegendKey(context.colors.primary, 'Booked'),
          LegendKey(context.colors.good.ink, 'Confirmed or here'),
          LegendKey(context.colors.open, 'Free'),
          LegendKey(context.colors.line, 'Over'),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.warning_amber_rounded, size: 17, color: context.colors.attention.ink),
            const SizedBox(width: 6),
            Text('High chance of a missed visit', style: context.text.bodySmall),
          ]),
        ]),
      ]);
}

class _Rails extends StatelessWidget {
  const _Rails({required this.lanes, required this.width});
  final List<Lane> lanes;
  final double width;

  static const _name = 156.0, _pause = 34.0;

  @override
  Widget build(BuildContext context) {
    final times = [for (final l in lanes) for (final s in l.slots) (_min(s.start), _min(s.end))]..sort((a, b) => a.$1.compareTo(b.$1));
    // Hours when nobody works, such as lunch, are folded so the day fits on screen.
    final blocks = <(int, int)>[];
    for (final (start, end) in times) {
      if (blocks.isEmpty || start - blocks.last.$2 >= 45) {
        blocks.add((start, end));
      } else if (end > blocks.last.$2) {
        blocks.last = (blocks.last.$1, end);
      }
    }
    final minutes = blocks.fold(0, (sum, b) => sum + b.$2 - b.$1);
    final scale = ((width - _name - _pause * (blocks.length - 1) - 10) / minutes).clamp(1.6, 5.0);
    double x(int minute) {
      var at = 0.0;
      for (final (start, end) in blocks) {
        if (minute <= end) return at + (minute - start).clamp(0, end - start) * scale;
        at += (end - start) * scale + _pause;
      }
      return at;
    }

    final total = x(blocks.last.$2) + 8;
    final hours = [for (final (s, e) in blocks) for (var h = (s / 60).ceil(); h * 60 <= e; h++) h];
    final rowHeight = 92.0 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: _name,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 26),
          for (final l in lanes)
            SizedBox(
              height: rowHeight,
              child: Padding(
                padding: const EdgeInsets.only(top: 22, right: 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.practitioner.fullName, style: context.text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(l.practitioner.specialty.name, style: context.text.labelSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
        ]),
      ),
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: total,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                  height: 26,
                  child: Stack(children: [
                    for (final h in hours) Positioned(left: x(h * 60) + 2, child: Text('$h:00', style: context.text.labelSmall)),
                  ])),
              for (final l in lanes)
                SizedBox(
                  height: rowHeight,
                  child: Stack(children: [
                    for (final (start, end) in blocks)
                      if (l.slots.any((s) => _min(s.start) >= start && _min(s.end) <= end))
                        Positioned(
                            left: x(start),
                            width: (end - start) * scale,
                            bottom: 10,
                            child: SlotLip(height: 9, color: context.colors.dark ? context.colors.line : context.colors.lip)),
                    for (final s in l.slots)
                      Positioned(
                          left: x(_min(s.start)) + 2,
                          width: (_min(s.end) - _min(s.start)) * scale - 4,
                          top: 4,
                          bottom: 19,
                          child: _SlotTab(slot: s, lane: l)),
                  ]),
                ),
            ]),
          ),
        ),
      ),
    ]);
  }

  static int _min(DateTime d) => d.hour * 60 + d.minute;
}

(Color, Color) _tabColors(BuildContext context, BoardSlot slot) {
  final c = context.colors;
  final visit = slot.visits.firstOrNull;
  if (visit == null) return slot.state == 'free' ? (c.openSoft, c.free.ink) : (c.sunken, c.muted);
  return switch (visit.status) {
    VisitStatus.booked => (c.primary, c.onPrimary),
    VisitStatus.confirmed || VisitStatus.arrived => (c.good.ink, c.dark ? c.canvas : Colors.white),
    _ => (c.line, c.ink),
  };
}

class _SlotTab extends ConsumerWidget {
  const _SlotTab({required this.slot, required this.lane});
  final BoardSlot slot;
  final Lane lane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors, visit = slot.visits.firstOrNull;
    final (fill, ink) = _tabColors(context, slot);
    final double drop = visit == null ? 24 : slot.visits.length > 1 || slot.state == 'extra' ? 9 : 0;
    final label = _describe(slot);
    final risky = visit != null && visit.riskBand == 'high' && visit.status == VisitStatus.booked;
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 350),
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Stack(children: [
          if (slot.visits.length > 1 || slot.state == 'extra') // a second place behind the first card
            Positioned(
                left: 6,
                right: 6,
                top: 0,
                bottom: 8,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                        color: slot.visits.length > 1 ? c.primary.withValues(alpha: .55) : c.open,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(9))))),
          Positioned.fill(
            top: drop,
            child: Material(
              color: fill,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
              clipBehavior: Clip.antiAlias,
              child: TapArea(
                onTap: visit == null && !slot.bookable ? null : () => openSlot(context, ref, lane, slot),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(7, 6, 3, 0),
                  child: LayoutBuilder(builder: (context, box) {
                    final style = context.text.labelSmall!.copyWith(color: ink, height: 1.1);
                    if (visit == null) {
                      return slot.state == 'free' ? Text(box.maxWidth < 40 ? '+' : 'Free', style: style) : const SizedBox();
                    }
                    return ClipRect(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(box.maxWidth < 34 ? initials(visit.patient!.fullName) : visit.patient!.fullName.split(' ').first,
                            maxLines: 1, overflow: TextOverflow.fade, softWrap: false, style: style),
                        const SizedBox(height: 5),
                        Row(children: [
                          Container(
                            decoration: risky ? BoxDecoration(color: c.attention.soft, borderRadius: BorderRadius.circular(5)) : null,
                            padding: EdgeInsets.all(risky ? 2 : 0),
                            child: Icon(
                              switch (visit.status) {
                                VisitStatus.confirmed => Icons.check_rounded,
                                VisitStatus.arrived => Icons.how_to_reg_rounded,
                                VisitStatus.completed => Icons.done_all_rounded,
                                VisitStatus.noShow => Icons.person_off_rounded,
                                _ => risky ? Icons.warning_amber_rounded : Icons.event_rounded,
                              },
                              size: 16,
                              color: risky ? c.attention.ink : ink),
                          ),
                          if (visit.intake != null && !visit.intake!.inProgress && box.maxWidth > 52) ...[
                            const SizedBox(width: 4),
                            Icon(Icons.forum_rounded, size: 14, color: ink),
                          ],
                        ]),
                      ]),
                    );
                  }),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

String _describe(BoardSlot s) {
  final time = '${clock(s.start)} to ${clock(s.end)}';
  if (s.visits.isEmpty) return '$time, ${s.state == 'held' ? 'held for a waiting-list offer' : s.state}';
  final people = s.visits
      .map((v) => '${v.patient!.fullName}, ${v.status.label.toLowerCase()}${v.risk != null && v.status.open ? ', ${percent(v.risk!)} no-show estimate' : ''}')
      .join(' and ');
  return '$time, $people${s.state == 'extra' ? '. A second place is open' : ''}';
}

Future<void> openSlot(BuildContext context, WidgetRef ref, Lane lane, BoardSlot slot) async {
  final desk = ref.read(sessionProvider).valueOrNull?.desk ?? false;
  if (slot.visits.isEmpty && !desk) return;
  await showPanel<void>(
      context,
      slot.visits.isEmpty
          ? FreeSlotPanel(lane: lane, slot: slot)
          : slot.visits.length == 1 && slot.state != 'extra'
              ? VisitPanel(visit: slot.visits.first)
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  PanelTitle('Double slot at ${clock(slot.start)}', text: lane.practitioner.fullName),
                  const SizedBox(height: 14),
                  for (final v in slot.visits) Padding(padding: const EdgeInsets.only(bottom: 10), child: VisitTile(visit: v)),
                  if (slot.state == 'extra' && desk)
                    FilledButton(
                        onPressed: () {
                          Navigator.pop(context);
                          showPanel<void>(context, BookingPanel(practitioner: lane.practitioner, slotRaw: slot.raw));
                        },
                        child: const Text('Book the second place')),
                ]));
}

class FreeSlotPanel extends ConsumerWidget {
  const FreeSlotPanel({super.key, required this.lane, required this.slot});
  final Lane lane;
  final BoardSlot slot;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PanelTitle('Free slot at ${clock(slot.start)}', text: '${lane.practitioner.fullName}, ${longDate(slot.start)}'),
        const SizedBox(height: 20),
        FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              showPanel<void>(context, BookingPanel(practitioner: lane.practitioner, slotRaw: slot.raw));
            },
            icon: const Icon(Icons.person_add_alt_rounded),
            label: const Text('Book a patient')),
        const SizedBox(height: 10),
        ActionButton(
            label: 'Offer it to the waiting list',
            icon: Icons.hourglass_empty_rounded,
            outlined: true,
            onPressed: () async {
              final run = AgentRun.fromJson(await ref
                  .read(apiProvider)
                  .post('/agents/waitlist/fill', {'practitioner_id': lane.practitioner.id, 'starts_at': slot.raw}));
              refreshCare(ref);
              if (!context.mounted) return;
              showMessage(context, run.outcome);
              Navigator.pop(context);
            }),
      ]);
}

/// Narrow screens: the same day as a list.
class _List extends ConsumerWidget {
  const _List({required this.lanes});
  final List<Lane> lanes;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final l in lanes) ...[
          Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 10),
              child: Text('${l.practitioner.fullName}, ${l.practitioner.specialty.name}', style: context.text.titleMedium)),
          for (final s in l.slots.where((s) => s.visits.isNotEmpty || s.bookable))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Builder(builder: (context) {
                final (fill, ink) = _tabColors(context, s);
                return Material(
                  color: context.colors.surface,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: context.colors.line)),
                  clipBehavior: Clip.antiAlias,
                  child: TapArea(
                    onTap: () => openSlot(context, ref, l, s),
                    child: Row(children: [
                      Container(
                          width: 66,
                          color: fill,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(clock(s.start), style: context.text.titleSmall!.copyWith(color: ink))),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(s.visits.isEmpty ? 'Free' : s.visits.map((v) => '${v.patient!.fullName}, ${v.status.label.toLowerCase()}').join('\n'),
                              style: context.text.bodyMedium)),
                      if (s.visits.firstOrNull case final v? when v.risk != null && v.status.open)
                        Padding(padding: const EdgeInsets.only(right: 10), child: RiskPill(risk: v.risk!, band: v.riskBand!, compact: true)),
                    ]),
                  ),
                );
              }),
            ),
        ],
      ]);
}

/// Eight weeks of completed and missed visits.
class AttendanceChart extends StatelessWidget {
  const AttendanceChart({super.key, required this.overview});
  final Overview overview;
  @override
  Widget build(BuildContext context) {
    final c = context.colors, weeks = overview.weeks;
    final top = weeks.fold(1, (m, w) => w.completed + w.missed > m ? w.completed + w.missed : m);
    const plot = 150.0;
    return MediCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Heading('Attendance over eight weeks',
            help: overview.noShowRate == null
                ? 'No finished visits in the last 28 days'
                : '${percent(overview.noShowRate!)} of visits were missed in the last 28 days. The waiting list refilled ${plural(overview.refilled, 'slot')}.'),
        Wrap(spacing: 18, runSpacing: 6, children: [LegendKey(c.primary, 'Completed'), LegendKey(c.open, 'Missed')]),
        const SizedBox(height: 16),
        SizedBox(
          height: plot + 46 * MediaQuery.textScalerOf(context).scale(1),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final w in weeks)
              Expanded(
                child: Tooltip(
                  message: 'Week of ${shortDate(w.start)}: ${w.completed} completed, ${w.missed} missed',
                  child: Container(
                    color: Colors.transparent,
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Text(w.completed + w.missed == 0 ? '' : percent(w.missed / (w.completed + w.missed)), style: context.text.labelSmall),
                      const SizedBox(height: 4),
                      Container(
                          width: 24,
                          height: plot * w.missed / top,
                          decoration: BoxDecoration(color: c.open, borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))),
                      const SizedBox(height: 2),
                      Container(width: 24, height: plot * w.completed / top, color: c.primary),
                      Container(height: 1, color: c.line),
                      const SizedBox(height: 5),
                      Text('${w.start.day} ${monthShort(w.start)}', style: context.text.labelSmall, maxLines: 1, overflow: TextOverflow.fade, softWrap: false),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 4),
        Text('The figure above each bar is the share of missed visits.', style: context.text.bodySmall),
      ]),
    );
  }
}
