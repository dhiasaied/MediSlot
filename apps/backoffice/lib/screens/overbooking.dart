import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../widgets.dart';

class OverbookingScreen extends ConsumerStatefulWidget {
  const OverbookingScreen({super.key});
  @override
  ConsumerState<OverbookingScreen> createState() => _OverbookingScreenState();
}

class _OverbookingScreenState extends ConsumerState<OverbookingScreen> {
  int? _practitioner;
  DateTime _day = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day + 1);
  double _idle = 1, _wait = .35, _late = 1.8;
  Json? _result;
  Set<String> _picked = {};

  Future<void> _run() async {
    final Json r = await ref.read(apiProvider).post('/overbooking/simulate', {
      'practitioner_id': _practitioner, 'day': isoDate(_day), 'idle_cost': _idle, 'wait_cost': _wait, 'overtime_cost': _late,
    });
    if (!mounted) return;
    setState(() {
      _result = r;
      _picked = Set<String>.from(r['slots']);
    });
  }

  Future<void> _open() async {
    final r = await ref.read(apiProvider).post('/overbooking/open', {'simulation_id': _result!['id'], 'slots': _picked.toList()});
    refreshCare(ref);
    if (!mounted) return;
    showMessage(context, '${plural(r['opened'], 'second place')} opened for booking');
    setState(() => _result = null);
  }

  void _change(VoidCallback f) => setState(() {
        f();
        _result = null;
      });

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(practitionersProvider).valueOrNull ?? const <Practitioner>[];
    _practitioner ??= people.firstOrNull?.id;
    return OfficePage(
      title: 'Overbooking',
      help: 'Test a second place in some slots before offering it. Nothing opens until you approve.',
      children: [
        TwoPanes(
          ratio: const (4, 7),
          first: MediCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<int>(
                  value: _practitioner,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Practitioner'),
                  items: [for (final p in people) DropdownMenuItem(value: p.id, child: Text(p.fullName))],
                  onChanged: (v) => _change(() => _practitioner = v)),
              const SizedBox(height: 14),
              DayPicker(day: _day, first: dateOnly(DateTime.now()), onChanged: (d) => _change(() => _day = d)),
              const SizedBox(height: 18),
              Text('What costs the most to your practice?', style: context.text.titleSmall),
              const SizedBox(height: 8),
              _Weight('An idle minute for the doctor', _idle, (v) => _change(() => _idle = v)),
              _Weight('A minute of waiting for a patient', _wait, (v) => _change(() => _wait = v)),
              _Weight('A minute after closing time', _late, (v) => _change(() => _late = v)),
              const SizedBox(height: 14),
              ActionButton(label: 'Simulate this day', icon: Icons.play_arrow_rounded, onPressed: _practitioner == null ? null : _run),
            ]),
          ),
          second: AnimatedSwitcher(
              duration: Duration(milliseconds: context.still ? 0 : 260),
              child: _result == null
                  ? const StateNotice(
                      title: 'No simulation yet',
                      text: 'MediSlot replays the day 1,500 times with the no-show estimate of each booked patient, then compares three ways of filling it.')
                  : _Result(key: ValueKey(_result!['id']), result: _result!, picked: _picked, onToggle: _toggle, onOpen: _picked.isEmpty ? null : _open)),
        ),
      ],
    );
  }

  void _toggle(String raw) => setState(() => _picked.contains(raw) ? _picked.remove(raw) : _picked.add(raw));
}

class _Weight extends StatelessWidget {
  const _Weight(this.label, this.value, this.onChanged);
  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: Text(label, style: context.text.bodyMedium)),
          Text(value.toStringAsFixed(2), style: context.text.labelMedium),
        ]),
        Slider(value: value, max: 4, divisions: 80, label: value.toStringAsFixed(2), semanticFormatterCallback: (v) => '$label, ${v.toStringAsFixed(2)}', onChanged: onChanged),
      ]);
}

class _Result extends StatelessWidget {
  const _Result({super.key, required this.result, required this.picked, required this.onToggle, required this.onOpen});
  final Json result;
  final Set<String> picked;
  final ValueChanged<String> onToggle;
  final Future<void> Function()? onOpen;

  static const _names = {'none': 'One patient per slot', 'fixed': 'Always double the first slots', 'recommended': 'MediSlot plan'};

  @override
  Widget build(BuildContext context) {
    final policies = result['policies'] as Json, slots = List<String>.from(result['slots']);
    final top = policies.values.map((p) => (p['cost'] as num).toDouble()).reduce((a, b) => a > b ? a : b);
    final best = policies['recommended'] as Json, none = policies['none'] as Json;
    String n(Json p, String k, [int digits = 0]) => (p[k] as num).toStringAsFixed(digits);
    final saved = 1 - (best['cost'] as num) / (none['cost'] as num);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MediCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
              slots.isEmpty
                  ? result['cap'] == 0
                      ? 'The daily limit is reached'
                      : 'Keep one patient per slot'
                  : 'Open ${plural(slots.length, 'second place')}',
              style: context.text.headlineSmall),
          const SizedBox(height: 4),
          Text(
              slots.isEmpty
                  ? 'On this day a second place would add more waiting than it saves.'
                  : 'In the simulation this lowers the total cost of the day by ${percent(saved)} and sees ${((best['seen'] as num) - (none['seen'] as num)).toStringAsFixed(1)} more patients on average.',
              style: context.text.bodyLarge),
          if (slots.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final raw in slots)
                FilterChip(
                    label: Text(clock(clinicTime(raw))),
                    selected: picked.contains(raw),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                    selectedColor: context.colors.openSoft,
                    side: BorderSide(color: context.colors.open),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    onSelected: (_) => onToggle(raw)),
            ]),
            const SizedBox(height: 16),
            Align(alignment: Alignment.centerLeft, child: ActionButton(label: 'Approve and open ${plural(picked.length, 'place')}', onPressed: onOpen)),
          ],
        ]),
      ),
      const SizedBox(height: 16),
      MediCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Heading('Average of 1,500 simulated days', help: 'The bar is the total cost with your weights. Shorter is better.'),
          for (final key in ['none', 'fixed', 'recommended'])
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(_names[key]!, style: context.text.titleSmall)),
                  Text(n(policies[key], 'cost'), style: context.text.titleSmall),
                ]),
                HoverBar(
                    fraction: (policies[key]['cost'] as num) / top,
                    color: key == 'recommended' ? context.colors.primary : context.colors.muted.withValues(alpha: .55),
                    tip: '${_names[key]}: cost ${n(policies[key], 'cost', 1)}'),
                Text(
                    '${n(policies[key], 'seen', 1)} patients seen, ${n(policies[key], 'idle_minutes')} min idle, '
                    '${n(policies[key], 'wait_per_patient', 1)} min wait per patient, ${n(policies[key], 'overtime_minutes')} min overtime',
                    style: context.text.bodySmall),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      MediCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Heading('No-show estimate of each slot', help: 'Urgent visits, empty slots and visits that have started are never doubled'),
          for (final s in result['timeline'] as List)
            Row(children: [
              SizedBox(width: 52, child: Text(clock(clinicTime(s['starts_at'])), style: context.text.labelMedium)),
              Expanded(
                  child: s['risk'] == null
                      ? Text('Empty', style: context.text.bodySmall)
                      : HoverBar(
                          fraction: (s['risk'] as num) / .8,
                          color: slots.contains(s['starts_at']) ? context.colors.open : context.colors.primary,
                          tip: '${s['patient']}: ${percent(s['risk'])}')),
              SizedBox(
                  width: 104,
                  child: Text(s['blocked'] != null && s['blocked'] != 'empty' ? s['blocked'] : s['risk'] == null ? '' : percent(s['risk']),
                      textAlign: TextAlign.right, style: context.text.labelMedium)),
            ]),
          const SizedBox(height: 10),
          Wrap(spacing: 18, runSpacing: 6, children: [
            LegendKey(context.colors.primary, 'One patient'),
            LegendKey(context.colors.open, 'Second place recommended'),
          ]),
        ]),
      ),
    ]);
  }
}
