import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../widgets.dart';
import 'booking.dart';
import 'visit_panel.dart';

class PatientsScreen extends ConsumerStatefulWidget {
  const PatientsScreen({super.key});
  @override
  ConsumerState<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends ConsumerState<PatientsScreen> {
  String _text = '';
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final search = (text: _text, page: _page);
    final desk = ref.watch(sessionProvider).valueOrNull?.desk ?? false;
    return OfficePage(
      title: 'Patients',
      maxWidth: 980,
      actions: [
        if (desk)
          FilledButton.icon(
              onPressed: () => showPanel<void>(context, const PatientForm()), icon: const Icon(Icons.person_add_alt_rounded), label: const Text('Add a patient')),
      ],
      children: [
        TextField(
            onChanged: (v) => setState(() {
                  _text = v.trim();
                  _page = 0;
                }),
            decoration: const InputDecoration(hintText: 'Name or phone', prefixIcon: Icon(Icons.search_rounded))),
        const SizedBox(height: 18),
        AsyncView(
          value: ref.watch(patientsProvider(search)),
          onRetry: () => ref.invalidate(patientsProvider(search)),
          builder: (found) => found.items.isEmpty
              ? const StateNotice(title: 'No match', text: 'Check the spelling, or search by phone number.')
              : Column(children: [
                  RowsCard(children: [for (final p in found.items) _PatientRow(p)]),
                  const SizedBox(height: 12),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Flexible(
                        child: Text('${_page * patientsPerPage + 1} to ${_page * patientsPerPage + found.items.length} of ${found.total}',
                            style: context.text.bodySmall)),
                    IconButton(tooltip: 'Previous page', onPressed: _page == 0 ? null : () => setState(() => _page--), icon: const Icon(Icons.chevron_left_rounded)),
                    IconButton(
                        tooltip: 'Next page',
                        onPressed: (_page + 1) * patientsPerPage >= found.total ? null : () => setState(() => _page++),
                        icon: const Icon(Icons.chevron_right_rounded)),
                  ]),
                ]),
        ),
      ],
    );
  }
}

class _PatientRow extends StatelessWidget {
  const _PatientRow(this.patient);
  final Patient patient;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: TapArea(
          onTap: () => showPanel<void>(context, PatientPanel(patient: patient), width: 620),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Avatar(patient.fullName, size: 40),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(patient.fullName, style: context.text.titleSmall),
                Text('${patient.ageOn(DateTime.now())} years old${patient.phone.isEmpty ? '' : ', ${patient.phone.replaceAll(' ', '\u00a0')}'}', style: context.text.bodySmall),
              ])),
              Text(patient.visits == 0 ? 'No past visit' : '${plural(patient.visits, 'visit')}, ${patient.missed} missed', style: context.text.bodySmall),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, color: context.colors.muted),
            ]),
          ),
        ),
      );
}

class PatientPanel extends ConsumerWidget {
  const PatientPanel({super.key, required this.patient});
  final Patient patient;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = patient, desk = ref.watch(sessionProvider).valueOrNull?.desk ?? false;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PanelTitle(p.fullName, text: 'Born ${fullDate(p.birthDate)}, ${p.ageOn(DateTime.now())} years old'),
      const SizedBox(height: 14),
      InfoLine(icon: Icons.phone_rounded, text: p.phone.isEmpty ? 'No phone number' : p.phone),
      InfoLine(icon: Icons.place_rounded, text: '${p.distanceKm.round()} km from the clinic'),
      InfoLine(
          icon: Icons.notifications_rounded,
          text: !p.hasAccount ? 'No app account: remind by phone' : p.remindersEnabled ? 'Receives reminders in the app' : 'Turned reminders off'),
      if (desk) ...[
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, children: [
          FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                showPanel<void>(context, BookingPanel(patient: p));
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('New visit')),
          OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                showPanel<void>(context, PatientForm(patient: p));
              },
              icon: const Icon(Icons.edit_rounded),
              label: const Text('Edit')),
        ]),
      ],
      const SizedBox(height: 24),
      const Heading('Visits'),
      AsyncView(
        value: ref.watch(patientVisitsProvider(p.id)),
        onRetry: () => ref.invalidate(patientVisitsProvider(p.id)),
        builder: (rows) => rows.isEmpty
            ? Text('No visit yet.', style: context.text.bodyMedium)
            : RowsCard(children: [for (final v in rows.reversed.take(20)) VisitTile(visit: v, showDate: true)]),
      ),
    ]);
  }
}

class PatientForm extends ConsumerStatefulWidget {
  const PatientForm({super.key, this.patient, this.name = ''});
  final Patient? patient;
  final String name;
  @override
  ConsumerState<PatientForm> createState() => _PatientFormState();
}

class _PatientFormState extends ConsumerState<PatientForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.patient?.fullName ?? widget.name);
  late final _phone = TextEditingController(text: widget.patient?.phone);
  late final _distance = TextEditingController(text: '${widget.patient?.distanceKm.round() ?? 5}');
  late DateTime? _birth = widget.patient?.birthDate;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _distance.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final api = ref.read(apiProvider);
    final body = {
      'full_name': _name.text.trim(),
      'birth_date': isoDate(_birth!),
      'phone': _phone.text.trim(),
      'distance_km': double.parse(_distance.text),
      'reminders_enabled': widget.patient?.remindersEnabled ?? true,
    };
    final saved = Patient.fromJson(widget.patient == null ? await api.post('/patients', body) : await api.patch('/patients/${widget.patient!.id}', body));
    ref.invalidate(patientsProvider);
    refreshCare(ref);
    if (!mounted) return;
    showMessage(context, 'Patient saved');
    Navigator.pop(context, saved);
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PanelTitle(widget.patient == null ? 'Add a patient' : 'Edit patient'),
          const SizedBox(height: 18),
          TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Full name'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the name' : null),
          const SizedBox(height: 14),
          FormField<DateTime>(
            validator: (_) => _birth == null ? 'Choose the date of birth' : null,
            builder: (field) => TapArea(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                final picked = await showDatePicker(
                    context: context,
                    initialDate: _birth ?? DateTime(1985),
                    firstDate: DateTime(1900),
                    lastDate: DateTime.now(),
                    initialDatePickerMode: DatePickerMode.year);
                if (picked != null) setState(() => _birth = picked);
              },
              child: InputDecorator(
                  isEmpty: _birth == null,
                  decoration: InputDecoration(labelText: 'Date of birth', errorText: field.errorText, suffixIcon: const Icon(Icons.calendar_month_rounded)),
                  child: _birth == null ? null : Text(fullDate(_birth!))),
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
          const SizedBox(height: 14),
          TextFormField(
              controller: _distance,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Distance to the clinic (km)'),
              validator: (v) {
                final n = double.tryParse(v ?? '');
                return n == null || n < 0 || n > 500 ? 'Enter a number between 0 and 500' : null;
              }),
          const SizedBox(height: 22),
          ActionButton(label: 'Save', onPressed: _save),
        ]),
      );
}
