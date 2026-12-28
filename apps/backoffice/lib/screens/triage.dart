import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../widgets.dart';

class TriageScreen extends ConsumerStatefulWidget {
  const TriageScreen({super.key});
  @override
  ConsumerState<TriageScreen> createState() => _TriageScreenState();
}

class _TriageScreenState extends ConsumerState<TriageScreen> {
  int? _selected;

  @override
  Widget build(BuildContext context) => OfficePage(
        title: 'Triage',
        help: 'Urgency levels are estimates that sort the queue. Your review decides.',
        children: [
          AsyncView(
            value: ref.watch(triageProvider),
            onRetry: () => ref.invalidate(triageProvider),
            builder: (rows) {
              if (rows.isEmpty) return const StateNotice(title: 'No questionnaire yet', text: 'Answers appear here as soon as patients finish them.');
              final id = rows.any((v) => v.id == _selected) ? _selected! : rows.first.id;
              return LayoutBuilder(builder: (context, box) {
                final wide = box.maxWidth >= 940;
                final list = RowsCard(children: [
                  for (final v in rows)
                    _QueueRow(
                        visit: v,
                        selected: wide && v.id == id,
                        onTap: () => wide ? setState(() => _selected = v.id) : showPanel<void>(context, ReviewPane(visitId: v.id), width: 760)),
                ]);
                return wide
                    ? TwoPanes(ratio: const (4, 6), first: list, second: MediCard(padding: const EdgeInsets.all(24), child: ReviewPane(key: ValueKey(id), visitId: id, closable: false)))
                    : list;
              });
            },
          ),
        ],
      );
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({required this.visit, required this.selected, required this.onTap});
  final Visit visit;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final v = visit, state = v.intake!;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? context.colors.tint : Colors.transparent,
        child: TapArea(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(v.patient!.fullName, style: context.text.titleSmall)),
                Text('${relativeDay(v.start)}, ${clock(v.start)}', style: context.text.labelSmall),
              ]),
              const SizedBox(height: 3),
              Text(v.reason == null ? 'No reason given' : '“${v.reason}”', maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium),
              const SizedBox(height: 9),
              Wrap(spacing: 8, runSpacing: 6, children: [
                UrgencyPill(state.urgency!),
                if (state.needsHuman)
                  Pill('Needs review', tone: context.colors.danger, icon: Icons.flag_rounded)
                else if (state.reviewed)
                  Pill('Reviewed', tone: context.colors.good, icon: Icons.check_rounded),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Summary, transcript and the human decision on the urgency level.
class ReviewPane extends ConsumerStatefulWidget {
  const ReviewPane({super.key, required this.visitId, this.closable = true});
  final int visitId;
  final bool closable;
  @override
  ConsumerState<ReviewPane> createState() => _ReviewPaneState();
}

class _ReviewPaneState extends ConsumerState<ReviewPane> {
  final _note = TextEditingController();
  Urgency? _choice;
  bool _transcript = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(Urgency level) async {
    await ref.read(apiProvider).post('/appointments/${widget.visitId}/intake/review', {'urgency': level.name, 'note': _note.text.trim()});
    ref.invalidate(intakeProvider(widget.visitId));
    refreshCare(ref);
    if (mounted) showMessage(context, 'Review saved');
  }

  @override
  Widget build(BuildContext context) => AsyncView(
      value: ref.watch(intakeProvider(widget.visitId)), onRetry: () => ref.invalidate(intakeProvider(widget.visitId)), builder: _body);

  Widget _body(Intake i) {
    final v = i.visit!, c = context.colors;
    final level = _choice ?? i.finalUrgency ?? i.estimate ?? Urgency.routine;
    final lowers = i.estimate != null && level.index < i.estimate!.index;
    final title = v.patient!.fullName;
    final text = '${v.patient!.ageOn(DateTime.now())} years old, ${longDate(v.start)} at ${clock(v.start)} with ${v.practitioner.fullName}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.closable)
        PanelTitle(title, text: text)
      else ...[Text(title, style: context.text.headlineSmall), Text(text, style: context.text.bodySmall)],
      const SizedBox(height: 18),
      Callout(
        tone: (i.estimate?.index ?? 0) >= Urgency.urgent.index ? (i.estimate == Urgency.emergency ? c.danger : c.attention) : c.brand,
        icon: Icons.rule_rounded,
        title: 'Estimate: ${i.estimate?.label ?? 'none'}, ${percent(i.confidence ?? 0)} confidence',
        text: i.reasons.map((r) => '• $r').join('\n'),
      ),
      const SizedBox(height: 22),
      const Heading('Summary for the visit'),
      for (final s in i.sections)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.title, style: context.text.titleSmall!.copyWith(color: c.primary)),
            const SizedBox(height: 3),
            for (final l in s.lines)
              Text.rich(TextSpan(children: [TextSpan(text: l.text), TextSpan(text: '   ${l.source}', style: context.text.bodySmall)]),
                  style: context.text.bodyLarge),
          ]),
        ),
      if (i.missing.isNotEmpty) Text('Not stated by the patient: ${i.missing.join(', ').toLowerCase()}.', style: context.text.bodyMedium),
      const SizedBox(height: 8),
      if (i.summaryNotice != null) Text(i.summaryNotice!, style: context.text.bodySmall),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
            onPressed: () => setState(() => _transcript = !_transcript),
            icon: Icon(_transcript ? Icons.expand_less_rounded : Icons.expand_more_rounded),
            label: Text(_transcript ? 'Hide the conversation' : 'Read the conversation')),
      ),
      SoftSize(
        child: !_transcript
            ? const SizedBox(width: double.infinity)
            : Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: c.sunken, borderRadius: BorderRadius.circular(16)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final m in i.messages)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text.rich(TextSpan(children: [
                          TextSpan(text: m.fromPatient ? 'Patient: ' : 'MediSlot: ', style: const TextStyle(fontWeight: FontWeight.w700)),
                          TextSpan(text: m.text),
                        ]))),
                ]),
              ),
      ),
      const SizedBox(height: 14),
      const Divider(),
      const SizedBox(height: 18),
      Heading('Your decision',
          help: i.reviewer == null ? null : 'Reviewed by ${i.reviewer} on ${shortDate(i.reviewedAt!)} at ${clock(i.reviewedAt!)}${i.note == null ? '' : ': ${i.note}'}'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final u in Urgency.values)
          ChoiceChip(
              label: Text(u.label),
              selected: level == u,
              showCheckmark: false,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
              selectedColor: c.tint,
              backgroundColor: c.surface,
              side: BorderSide(color: level == u ? c.primary : c.line, width: level == u ? 2 : 1),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              onSelected: (_) => setState(() => _choice = u)),
      ]),
      const SizedBox(height: 14),
      TextField(
          controller: _note,
          minLines: 1,
          maxLines: 4,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: lowers ? 'Why the level is lower (required)' : 'Note (optional)')),
      const SizedBox(height: 14),
      Align(
          alignment: Alignment.centerLeft,
          child: ActionButton(
              label: level == i.estimate ? 'Agree and save' : 'Change to ${level.label.toLowerCase()} and save',
              onPressed: lowers && _note.text.trim().isEmpty ? null : () => _save(level))),
    ]);
  }
}
