import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../widgets.dart';
import 'booking.dart';
import 'triage.dart';

class VisitTile extends StatelessWidget {
  const VisitTile({super.key, required this.visit, this.showDate = false, this.trailing});
  final Visit visit;
  final bool showDate;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: TapArea(
          onTap: () => showPanel<void>(context, VisitPanel(visit: visit)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Avatar(visit.patient!.fullName, size: 40),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(visit.patient!.fullName, style: context.text.titleSmall),
                Text(
                    '${showDate ? '${relativeDay(visit.start)}, ' : ''}${clock(visit.start)} with ${visit.practitioner.fullName}',
                    style: context.text.bodySmall),
              ])),
              const SizedBox(width: 8),
              trailing ?? StatusPill(visit.status),
            ]),
          ),
        ),
      );
}

/// Everything staff can do with one visit.
class VisitPanel extends ConsumerStatefulWidget {
  const VisitPanel({super.key, required this.visit});
  final Visit visit;
  @override
  ConsumerState<VisitPanel> createState() => _VisitPanelState();
}

class _VisitPanelState extends ConsumerState<VisitPanel> {
  late Visit _visit = widget.visit;

  Future<void> _do(String action, String done, [Json? body]) async {
    final next = Visit.fromJson(await ref.read(apiProvider).post('/appointments/${_visit.id}/$action', body));
    refreshCare(ref);
    if (!mounted) return;
    setState(() => _visit = next);
    showMessage(context, done);
  }

  @override
  Widget build(BuildContext context) {
    final v = _visit, p = v.patient!, c = context.colors;
    final user = ref.watch(sessionProvider).requireValue!;
    final now = DateTime.now(), today = dateOnly(v.start) == dateOnly(now);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PanelTitle(p.fullName, text: '${p.ageOn(now)} years old${p.phone.isEmpty ? '' : ', ${p.phone}'}'),
      const SizedBox(height: 16),
      InfoLine(icon: Icons.event_rounded, text: '${longDate(v.start)}, ${clock(v.start)} to ${clock(v.end)}', strong: true),
      InfoLine(icon: Icons.person_rounded, text: '${v.practitioner.fullName}, ${v.practitioner.room}'),
      InfoLine(icon: Icons.medical_information_rounded, text: '${visitTypeLabel(v.visitType)}${v.isOverbook ? ', second place in this slot' : ''}'),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        StatusPill(v.status),
        if (v.intake?.urgency case final u?) UrgencyPill(u),
        if (v.intake?.needsHuman ?? false) Pill('Needs review', tone: c.danger, icon: Icons.flag_rounded),
      ]),
      if (v.risk != null && v.status.open) ...[
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: c.sunken, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('No-show estimate', style: context.text.titleSmall)),
              RiskPill(risk: v.risk!, band: v.riskBand!),
            ]),
            const SizedBox(height: 8),
            for (final f in v.riskFactors)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Icon(f.effect > 0 ? Icons.north_east_rounded : Icons.south_east_rounded, size: 17, color: c.muted),
                  const SizedBox(width: 8),
                  Expanded(child: Text(f.label, style: context.text.bodyMedium)),
                  Text('${f.effect > 0 ? '+' : '−'}${(f.effect.abs() * 100).round()} points', style: context.text.labelMedium),
                ]),
              ),
            const SizedBox(height: 6),
            Text('Used to plan reminders. It is not a reason to refuse or delay care.', style: context.text.bodySmall),
          ]),
        ),
      ],
      const SizedBox(height: 20),
      if (user.clinical && v.intake?.urgency != null) ...[
        OutlinedButton.icon(
            onPressed: () => showPanel<void>(context, ReviewPane(visitId: v.id), width: 760),
            icon: const Icon(Icons.forum_rounded),
            label: const Text('Questionnaire and summary')),
        const SizedBox(height: 10),
      ],
      Wrap(spacing: 10, runSpacing: 10, children: [
        if (v.status.open && today)
          ActionButton(label: 'Check in', icon: Icons.how_to_reg_rounded, onPressed: () => _do('outcome', '${p.fullName} is checked in', {'status': 'arrived'})),
        if (v.status == VisitStatus.arrived)
          ActionButton(label: 'Visit completed', icon: Icons.done_all_rounded, onPressed: () => _do('outcome', 'Visit completed', {'status': 'completed'})),
        if (v.status.open && v.start.isBefore(now))
          ActionButton(label: 'Did not come', icon: Icons.person_off_rounded, outlined: true, onPressed: () => _do('outcome', 'Marked as missed', {'status': 'no_show'})),
        if (user.desk && v.status == VisitStatus.booked && v.start.isAfter(now))
          ActionButton(label: 'Confirmed by phone', icon: Icons.check_rounded, outlined: true, onPressed: () => _do('confirm', 'Visit confirmed')),
        if (user.desk && v.status.open && v.start.isAfter(now)) ...[
          OutlinedButton.icon(
              onPressed: () async {
                final moved = await showPanel<Visit>(context, MovePanel(visit: v));
                if (moved != null && mounted) setState(() => _visit = moved);
              },
              icon: const Icon(Icons.edit_calendar_rounded),
              label: const Text('Move')),
          ActionButton(
              label: 'Cancel visit',
              icon: Icons.event_busy_rounded,
              outlined: true,
              danger: true,
              onPressed: () async {
                final sure = await confirmDialog(context,
                    title: 'Cancel this visit?',
                    text: 'The slot goes straight to the waiting-list agent, which offers it to the next suitable person.',
                    action: 'Cancel the visit',
                    keep: 'Keep it',
                    danger: true);
                if (sure) await _do('cancel', 'Visit cancelled. The waiting-list agent is on it.');
              }),
        ],
      ]),
    ]);
  }
}
