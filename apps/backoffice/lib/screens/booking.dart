import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../widgets.dart';
import 'patients.dart';

/// Books a visit for a patient. Opens with a time already chosen when it comes from the board.
class BookingPanel extends ConsumerStatefulWidget {
  const BookingPanel({super.key, this.practitioner, this.slotRaw, this.patient});
  final Practitioner? practitioner;
  final String? slotRaw;
  final Patient? patient;
  @override
  ConsumerState<BookingPanel> createState() => _BookingPanelState();
}

class _BookingPanelState extends ConsumerState<BookingPanel> {
  late Patient? _patient = widget.patient;
  late Practitioner? _practitioner = widget.practitioner;
  late String? _raw = widget.slotRaw;
  String _type = 'follow_up', _search = '';

  Future<void> _save() async {
    await ref.read(apiProvider).post('/appointments',
        {'patient_id': _patient!.id, 'practitioner_id': _practitioner!.id, 'starts_at': _raw, 'visit_type': _type});
    refreshCare(ref);
    if (!mounted) return;
    showMessage(context, 'Visit booked for ${_patient!.fullName}');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final query = (text: _search, page: 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const PanelTitle('New visit'),
      const SizedBox(height: 18),
      if (_patient != null)
        MediCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(children: [
            Avatar(_patient!.fullName, size: 38),
            const SizedBox(width: 12),
            Expanded(child: Text(_patient!.fullName, style: context.text.titleSmall)),
            TextButton(onPressed: () => setState(() => _patient = null), child: const Text('Change')),
          ]),
        )
      else ...[
        TextField(
            autofocus: true,
            onChanged: (v) => setState(() => _search = v.trim()),
            decoration: const InputDecoration(labelText: 'Patient', hintText: 'Name or phone', prefixIcon: Icon(Icons.search_rounded))),
        const SizedBox(height: 8),
        AsyncView(
          value: ref.watch(patientsProvider(query)),
          skeleton: 1,
          onRetry: () => ref.invalidate(patientsProvider(query)),
          builder: (found) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final p in found.items.take(4))
              ListTile(
                  leading: Avatar(p.fullName, size: 36),
                  title: Text(p.fullName),
                  subtitle: Text('Born ${fullDate(p.birthDate)}'),
                  onTap: () => setState(() => _patient = p)),
            TextButton.icon(
                onPressed: () async {
                  final made = await showPanel<Patient>(context, PatientForm(name: _search));
                  if (made != null && mounted) setState(() => _patient = made);
                },
                icon: const Icon(Icons.person_add_alt_rounded),
                label: const Text('Add a new patient')),
          ]),
        ),
      ],
      const SizedBox(height: 18),
      if (widget.slotRaw != null)
        Callout(
            tone: context.colors.brand,
            icon: Icons.event_rounded,
            text: '${longDate(clinicTime(widget.slotRaw!))} at ${clock(clinicTime(widget.slotRaw!))} with ${_practitioner!.fullName}')
      else ...[
        DropdownButtonFormField<int>(
            value: _practitioner?.id,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Practitioner'),
            items: [
              for (final p in ref.watch(practitionersProvider).valueOrNull ?? const <Practitioner>[])
                DropdownMenuItem(value: p.id, child: Text('${p.fullName}, ${p.specialty.name}')),
            ],
            onChanged: (id) => setState(() {
                  _practitioner = ref.read(practitionersProvider).requireValue.firstWhere((p) => p.id == id);
                  _raw = null;
                })),
        if (_practitioner != null) ...[
          const SizedBox(height: 16),
          TimeSelect(practitionerId: _practitioner!.id, selected: _raw, onSelect: (raw) => setState(() => _raw = raw)),
        ],
      ],
      const SizedBox(height: 18),
      DropdownButtonFormField<String>(
          value: _type,
          decoration: const InputDecoration(labelText: 'Kind of visit'),
          items: [for (final t in const ['first_visit', 'follow_up', 'check_up', 'procedure']) DropdownMenuItem(value: t, child: Text(visitTypeLabel(t)))],
          onChanged: (t) => setState(() => _type = t!)),
      const SizedBox(height: 22),
      ActionButton(label: 'Book the visit', onPressed: _patient == null || _raw == null ? null : _save),
    ]);
  }
}

class TimeSelect extends ConsumerStatefulWidget {
  const TimeSelect({super.key, required this.practitionerId, required this.selected, required this.onSelect});
  final int practitionerId;
  final String? selected;
  final ValueChanged<String?> onSelect;
  @override
  ConsumerState<TimeSelect> createState() => _TimeSelectState();
}

class _TimeSelectState extends ConsumerState<TimeSelect> {
  final _from = dateOnly(DateTime.now());
  DateTime? _day;
  @override
  Widget build(BuildContext context) {
    final key = (practitioner: widget.practitionerId, from: _from);
    return AsyncView(
      value: ref.watch(slotsProvider(key)),
      skeleton: 1,
      onRetry: () => ref.invalidate(slotsProvider(key)),
      builder: (days) {
        final open = days.where((d) => d.free > 0);
        if (open.isEmpty) return const StateNotice(title: 'No free time', text: 'Nothing is free in the next two weeks. Add this person to the waiting list.');
        final day = open.firstWhere((d) => d.date == _day, orElse: () => open.first);
        final chosen = day.slots.where((s) => s.raw == widget.selected).firstOrNull;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DayStrip(
              days: [for (final d in days) if (d.open) d],
              selected: day.date,
              onSelect: (d) {
                setState(() => _day = d);
                widget.onSelect(null);
              }),
          SlotPicker(slots: day.slots, selected: chosen, onSelect: (s) => widget.onSelect(s.raw)),
        ]);
      },
    );
  }
}

class MovePanel extends ConsumerStatefulWidget {
  const MovePanel({super.key, required this.visit});
  final Visit visit;
  @override
  ConsumerState<MovePanel> createState() => _MovePanelState();
}

class _MovePanelState extends ConsumerState<MovePanel> {
  String? _raw;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PanelTitle('Move the visit', text: '${widget.visit.patient!.fullName}, now ${shortDate(widget.visit.start)} at ${clock(widget.visit.start)}'),
        const SizedBox(height: 18),
        TimeSelect(practitionerId: widget.visit.practitioner.id, selected: _raw, onSelect: (r) => setState(() => _raw = r)),
        const SizedBox(height: 22),
        ActionButton(
            label: 'Move to this time',
            onPressed: _raw == null
                ? null
                : () async {
                    final moved =
                        Visit.fromJson(await ref.read(apiProvider).post('/appointments/${widget.visit.id}/reschedule', {'starts_at': _raw}));
                    refreshCare(ref);
                    if (!context.mounted) return;
                    showMessage(context, 'Visit moved');
                    Navigator.pop(context, moved);
                  }),
      ]);
}
