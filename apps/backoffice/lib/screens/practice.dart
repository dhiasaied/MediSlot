import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../app.dart' show roleLabel;
import '../data.dart';
import '../widgets.dart';

class PracticeScreen extends ConsumerStatefulWidget {
  const PracticeScreen({super.key});
  @override
  ConsumerState<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends ConsumerState<PracticeScreen> {
  int _tab = 0;
  @override
  Widget build(BuildContext context) => OfficePage(
        title: 'Practice',
        maxWidth: 1080,
        actions: [
          FittedBox(
              fit: BoxFit.scaleDown,
              child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Practitioners')),
                    ButtonSegment(value: 1, label: Text('Team')),
                    ButtonSegment(value: 2, label: Text('Clinic')),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first))),
        ],
        children: [
          const [_Practitioners(), _Team(), _ClinicForm()][_tab]
        ],
      );
}

class _Practitioners extends ConsumerWidget {
  const _Practitioners();
  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Heading('Practitioners and schedules',
            trailing: Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton(onPressed: () => showPanel<void>(context, const _SpecialtyForm()), child: const Text('Add a specialty')),
              FilledButton(onPressed: () => showPanel<void>(context, const ScheduleForm(), width: 640), child: const Text('Add a practitioner')),
            ])),
        AsyncView(
          value: ref.watch(schedulesProvider),
          onRetry: () => ref.invalidate(schedulesProvider),
          builder: (rows) => RowsCard(children: [
            for (final s in rows)
              Material(
                color: Colors.transparent,
                child: TapArea(
                  onTap: () => showPanel<void>(context, ScheduleForm(schedule: s), width: 640),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      Avatar(s.practitioner.fullName, size: 44),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.practitioner.fullName, style: context.text.titleSmall),
                        Text('${s.practitioner.specialty.name}, ${s.practitioner.room}, ${s.practitioner.slotMinutes} min slots',
                            style: context.text.bodySmall),
                        const SizedBox(height: 8),
                        _WeekLine(rules: s.rules),
                      ])),
                      if (!s.practitioner.isActive) Pill('Not booking', tone: context.colors.neutral),
                      if (s.timeOff.isNotEmpty) Pill(plural(s.timeOff.length, 'absence'), tone: context.colors.attention),
                      Icon(Icons.chevron_right_rounded, color: context.colors.muted),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ]);
}

/// Seven small slots, filled on working days.
class _WeekLine extends StatelessWidget {
  const _WeekLine({required this.rules});
  final List<Rule> rules;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 4, runSpacing: 4, children: [
        for (var d = 0; d < 7; d++)
          Builder(builder: (context) {
            final on = rules.any((r) => r.weekday == d);
            return Semantics(
              label: '${weekdayName(d)}, ${on ? 'works' : 'off'}',
              excludeSemantics: true,
              child: Container(
                  width: 34,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: on ? context.colors.tint : null,
                      border: Border.all(color: on ? context.colors.tint : context.colors.line),
                      borderRadius: BorderRadius.circular(7)),
                  child: Text(weekdayName(d).substring(0, 3), style: context.text.labelSmall!.copyWith(fontSize: 11.5, color: on ? context.colors.ink : null))),
            );
          }),
      ]);
}

class _SpecialtyForm extends ConsumerStatefulWidget {
  const _SpecialtyForm();
  @override
  ConsumerState<_SpecialtyForm> createState() => _SpecialtyFormState();
}

class _SpecialtyFormState extends ConsumerState<_SpecialtyForm> {
  final _name = TextEditingController(), _description = TextEditingController();
  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const PanelTitle('Add a specialty'),
        const SizedBox(height: 18),
        TextField(controller: _name, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 14),
        TextField(controller: _description, decoration: const InputDecoration(labelText: 'Short description')),
        const SizedBox(height: 22),
        ActionButton(
            label: 'Save',
            onPressed: _name.text.trim().length < 2
                ? null
                : () async {
                    await ref.read(apiProvider).post('/specialties', {'name': _name.text.trim(), 'description': _description.text.trim()});
                    ref.invalidate(specialtiesProvider);
                    if (!context.mounted) return;
                    showMessage(context, 'Specialty added');
                    Navigator.pop(context);
                  }),
      ]);
}

class ScheduleForm extends ConsumerStatefulWidget {
  const ScheduleForm({super.key, this.schedule});
  final Schedule? schedule;
  @override
  ConsumerState<ScheduleForm> createState() => _ScheduleFormState();
}

class _ScheduleFormState extends ConsumerState<ScheduleForm> {
  final _form = GlobalKey<FormState>();
  late final _s = widget.schedule;
  late final _name = TextEditingController(text: _s?.practitioner.fullName);
  late final _bio = TextEditingController(text: _s?.practitioner.bio);
  late final _room = TextEditingController(text: _s?.practitioner.room);
  late int? _specialty = _s?.practitioner.specialty.id;
  late int? _user = _s?.userId;
  late int _minutes = _s?.practitioner.slotMinutes ?? 30;
  late bool _active = _s?.practitioner.isActive ?? true;
  late final List<Rule> _rules = [...?_s?.rules];

  @override
  void dispose() {
    for (final c in [_name, _bio, _room]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final api = ref.read(apiProvider);
    final body = {
      'full_name': _name.text.trim(), 'bio': _bio.text.trim(), 'room': _room.text.trim(), 'specialty_id': _specialty, //
      'slot_minutes': _minutes, 'is_active': _active, 'user_id': _user, 'rules': [for (final r in _rules) r.toJson()],
    };
    _s == null ? await api.post('/schedules', body) : await api.put('/schedules/${_s.practitioner.id}', body);
    ref
      ..invalidate(schedulesProvider)
      ..invalidate(practitionersProvider);
    refreshCare(ref);
    if (!mounted) return;
    showMessage(context, 'Schedule saved');
    Navigator.pop(context);
  }

  Future<TimeOfDay?> _time(String value, String help) {
    final p = value.split(':');
    return showTimePicker(context: context, helpText: help, initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])));
  }

  Future<void> _editRule(int weekday, [int? index]) async {
    final old = index == null ? null : _rules[index];
    String text(TimeOfDay t) => '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';
    final start = await _time(old?.start ?? '08:30', '${weekdayName(weekday)}: starts at');
    if (start == null || !mounted) return;
    final end = await _time(old?.end ?? '12:30', '${weekdayName(weekday)}: ends at');
    if (end == null) return;
    final rule = Rule(weekday, text(start), text(end));
    setState(() => index == null ? _rules.add(rule) : _rules[index] = rule);
  }

  @override
  Widget build(BuildContext context) {
    final specialties = ref.watch(specialtiesProvider).valueOrNull ?? const <Specialty>[];
    final doctors = (ref.watch(staffProvider).valueOrNull ?? const <AppUser>[]).where((u) => u.role == UserRole.doctor);
    return Form(
      key: _form,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PanelTitle(_s == null ? 'Add a practitioner' : _s.practitioner.fullName),
        const SizedBox(height: 18),
        TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Full name'),
            validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the name' : null),
        const SizedBox(height: 14),
        DropdownButtonFormField<int>(
            key: ValueKey('specialty ${specialties.length}'),
            value: specialties.any((s) => s.id == _specialty) ? _specialty : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Specialty'),
            items: [for (final s in specialties) DropdownMenuItem(value: s.id, child: Text(s.name))],
            validator: (v) => v == null ? 'Choose a specialty' : null,
            onChanged: (v) => _specialty = v),
        const SizedBox(height: 14),
        TextFormField(controller: _bio, maxLines: 2, decoration: const InputDecoration(labelText: 'Short introduction for patients')),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: TextFormField(controller: _room, decoration: const InputDecoration(labelText: 'Room'))),
          const SizedBox(width: 14),
          Expanded(
              child: DropdownButtonFormField<int>(
                  value: _minutes,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Slot length'),
                  items: [
                    for (final m in {10, 15, 20, 30, 40, 45, 60, _minutes}.toList()..sort()) DropdownMenuItem(value: m, child: Text('$m minutes'))
                  ],
                  onChanged: (v) => _minutes = v!)),
        ]),
        const SizedBox(height: 14),
        DropdownButtonFormField<int?>(
            key: ValueKey('user ${doctors.length}'),
            value: doctors.any((d) => d.id == _user) ? _user : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Doctor account'),
            items: [
              const DropdownMenuItem(child: Text('No account')),
              for (final d in doctors) DropdownMenuItem(value: d.id, child: Text('${d.fullName}, ${d.email}')),
            ],
            onChanged: (v) => _user = v),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _active,
            onChanged: (v) => setState(() => _active = v),
            title: Text('Accepts new visits', style: context.text.titleSmall)),
        const SizedBox(height: 14),
        const Heading('Weekly schedule'),
        for (var d = 0; d < 7; d++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              SizedBox(width: 96, child: Text(weekdayName(d), style: context.text.bodyMedium)),
              Expanded(
                child: Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final (i, r) in _rules.indexed)
                    if (r.weekday == d)
                      InputChip(
                          label: Text('${r.start} to ${r.end}'),
                          backgroundColor: context.colors.tint,
                          side: BorderSide.none,
                          deleteButtonTooltipMessage: 'Remove this period',
                          onPressed: () => _editRule(d, i),
                          onDeleted: () => setState(() => _rules.removeAt(i))),
                ]),
              ),
              IconButton(tooltip: 'Add a period on ${weekdayName(d)}', onPressed: () => _editRule(d), icon: const Icon(Icons.add_rounded)),
            ]),
          ),
        if (_s != null) ...[
          const SizedBox(height: 14),
          Heading('Absences',
              trailing: TextButton(
                  onPressed: () async {
                    final now = dateOnly(DateTime.now());
                    final range = await showDateRangePicker(context: context, firstDate: now, lastDate: now.add(const Duration(days: 365)));
                    if (range == null) return;
                    // The clinic's own offset, so an absence covers whole days there.
                    final offset = await _clinicOffset();
                    try {
                      await ref.read(apiProvider).post('/schedules/${_s.practitioner.id}/time-off', {
                        'starts_at': '${isoDate(range.start)}T00:00:00$offset',
                        'ends_at': '${isoDate(DateTime(range.end.year, range.end.month, range.end.day + 1))}T00:00:00$offset',
                      });
                      _closeAbsence('Absence added');
                    } catch (error) {
                      if (context.mounted) showMessage(context, errorText(error));
                    }
                  },
                  child: const Text('Add'))),
          if (_s.timeOff.isEmpty) Text('None planned.', style: context.text.bodyMedium),
          for (final t in _s.timeOff)
            Row(children: [
              Expanded(
                  child: Text('${shortDate(t.start)} to ${shortDate(t.end.subtract(const Duration(minutes: 1)))}${t.reason.isEmpty ? '' : ', ${t.reason}'}')),
              IconButton(
                  tooltip: 'Remove this absence',
                  onPressed: () async {
                    try {
                      await ref.read(apiProvider).delete('/schedules/${_s.practitioner.id}/time-off/${t.id}');
                      _closeAbsence('Absence removed');
                    } catch (error) {
                      if (context.mounted) showMessage(context, errorText(error));
                    }
                  },
                  icon: const Icon(Icons.close_rounded)),
            ]),
        ],
        const SizedBox(height: 22),
        ActionButton(label: 'Save', onPressed: _save),
      ]),
    );
  }

  Future<String> _clinicOffset() async => (await ref.read(apiProvider).get('/clinic'))['now'].toString().substring(19);

  void _closeAbsence(String message) {
    ref.invalidate(schedulesProvider);
    refreshCare(ref);
    if (!mounted) return;
    showMessage(context, message);
    Navigator.pop(context);
  }
}

class _Team extends ConsumerWidget {
  const _Team();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).valueOrNull;
    Future<void> change(AppUser u, Json body) async {
      try {
        await ref.read(apiProvider).patch('/staff/${u.id}', body);
        ref.invalidate(staffProvider);
        if (context.mounted) showMessage(context, 'Access updated for ${u.fullName}');
      } catch (error) {
        if (context.mounted) showMessage(context, errorText(error));
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Heading('Staff accounts',
          help: 'The front desk never sees questionnaire answers. Doctors see their own visits only.',
          trailing: FilledButton(onPressed: () => showPanel<void>(context, const _StaffForm()), child: const Text('Add an account'))),
      AsyncView(
        value: ref.watch(staffProvider),
        onRetry: () => ref.invalidate(staffProvider),
        builder: (rows) => RowsCard(children: [
          for (final u in rows)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
              child: Row(children: [
                Avatar(u.fullName, size: 40),
                const SizedBox(width: 14),
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(u.fullName, style: context.text.titleSmall),
                  Text(u.email, style: context.text.bodySmall),
                ])),
                Pill(u.isActive ? roleLabel(u.role) : 'Access off', tone: u.isActive ? context.colors.brand : context.colors.neutral),
                if (u.id == me?.id)
                  const SizedBox(width: 48)
                else
                  PopupMenuButton<Json>(
                      tooltip: 'Change access for ${u.fullName}',
                      onSelected: (body) => change(u, body),
                      itemBuilder: (_) => [
                            for (final r in const [UserRole.reception, UserRole.nurse, UserRole.doctor, UserRole.admin])
                              if (r != u.role) PopupMenuItem(value: {'role': r.name}, child: Text('Make ${roleLabel(r).toLowerCase()}')),
                            PopupMenuItem(value: {'is_active': !u.isActive}, child: Text(u.isActive ? 'Turn access off' : 'Turn access on')),
                          ]),
              ]),
            ),
        ]),
      ),
    ]);
  }
}

class _StaffForm extends ConsumerStatefulWidget {
  const _StaffForm();
  @override
  ConsumerState<_StaffForm> createState() => _StaffFormState();
}

class _StaffFormState extends ConsumerState<_StaffForm> {
  final _form = GlobalKey<FormState>(), _name = TextEditingController(), _email = TextEditingController(), _password = TextEditingController();
  UserRole _role = UserRole.reception;
  @override
  void dispose() {
    for (final c in [_name, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const PanelTitle('Add an account'),
          const SizedBox(height: 18),
          TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Full name'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the name' : null),
          const SizedBox(height: 14),
          TextFormField(
              controller: _email, decoration: const InputDecoration(labelText: 'Email'), validator: (v) => (v ?? '').contains('@') ? null : 'Enter an email'),
          const SizedBox(height: 14),
          TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'First password', helperText: 'At least 10 characters'),
              validator: (v) => (v ?? '').length < 10 ? 'Use at least 10 characters' : null),
          const SizedBox(height: 14),
          DropdownButtonFormField<UserRole>(
              value: _role,
              decoration: const InputDecoration(labelText: 'Role'),
              items: [
                for (final r in const [UserRole.reception, UserRole.nurse, UserRole.doctor, UserRole.admin])
                  DropdownMenuItem(value: r, child: Text(roleLabel(r))),
              ],
              onChanged: (r) => _role = r!),
          const SizedBox(height: 22),
          ActionButton(
              label: 'Create the account',
              onPressed: () async {
                if (!_form.currentState!.validate()) return;
                await ref
                    .read(apiProvider)
                    .post('/staff', {'full_name': _name.text.trim(), 'email': _email.text.trim(), 'password': _password.text, 'role': _role.name});
                ref.invalidate(staffProvider);
                if (!context.mounted) return;
                showMessage(context, 'Account created');
                Navigator.pop(context);
              }),
        ]),
      );
}

class _ClinicForm extends ConsumerWidget {
  const _ClinicForm();
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      AsyncView(value: ref.watch(settingsProvider), onRetry: () => ref.invalidate(settingsProvider), builder: (s) => _ClinicFields(settings: s));
}

class _ClinicFields extends ConsumerStatefulWidget {
  const _ClinicFields({required this.settings});
  final Json settings;
  @override
  ConsumerState<_ClinicFields> createState() => _ClinicFieldsState();
}

class _ClinicFieldsState extends ConsumerState<_ClinicFields> {
  late final _name = TextEditingController(text: widget.settings['name']);
  late final _address = TextEditingController(text: widget.settings['address']);
  late final _phone = TextEditingController(text: widget.settings['phone']);
  late double _offer = (widget.settings['offer_minutes'] as int).toDouble().clamp(10, 240);
  late double _cap = (widget.settings['max_overbook_per_day'] as int).toDouble();

  @override
  void dispose() {
    for (final c in [_name, _address, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Heading('Clinic'),
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 14),
            TextField(controller: _address, decoration: const InputDecoration(labelText: 'Address')),
            const SizedBox(height: 14),
            TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Phone')),
            const SizedBox(height: 26),
            const Heading('Agents'),
            Text('Time to answer a waiting-list offer: ${_offer.round()} minutes', style: context.text.titleSmall),
            Slider(value: _offer, min: 10, max: 240, divisions: 46, onChanged: (v) => setState(() => _offer = v)),
            const SizedBox(height: 10),
            Text('Second places per practitioner and day: ${_cap.round()} at most', style: context.text.titleSmall),
            Slider(value: _cap, max: 8, divisions: 8, onChanged: (v) => setState(() => _cap = v)),
            const SizedBox(height: 22),
            Align(
              alignment: Alignment.centerLeft,
              child: ActionButton(
                  label: 'Save changes',
                  onPressed: () async {
                    await ref.read(apiProvider).put('/settings', {
                      'name': _name.text.trim(), 'address': _address.text.trim(), 'phone': _phone.text.trim(), //
                      'offer_minutes': _offer.round(), 'max_overbook_per_day': _cap.round(),
                    });
                    ref
                      ..invalidate(settingsProvider)
                      ..invalidate(clinicProvider);
                    if (context.mounted) showMessage(context, 'Clinic settings saved');
                  }),
            ),
          ]),
        ),
      );
}
