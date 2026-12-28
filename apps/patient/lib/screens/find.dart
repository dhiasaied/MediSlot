import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';

class FindScreen extends ConsumerStatefulWidget {
  const FindScreen({super.key});
  @override
  ConsumerState<FindScreen> createState() => _FindScreenState();
}

class _FindScreenState extends ConsumerState<FindScreen> {
  final _text = TextEditingController();
  int? _specialty;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final search = (text: _text.text.trim(), specialty: _specialty);
    final specialties = ref.watch(specialtiesProvider).valueOrNull ?? const <Specialty>[];
    return PageBody(children: [
      const SizedBox(height: 8),
      Semantics(header: true, child: Text('Find a time', style: context.text.headlineMedium)),
      const SizedBox(height: 16),
      TextField(
          controller: _text,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
              hintText: 'Name or specialty',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _text.text.isEmpty
                  ? null
                  : IconButton(tooltip: 'Clear', onPressed: () => setState(_text.clear), icon: const Icon(Icons.close_rounded)))),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [
        _Filter(label: 'All', selected: _specialty == null, onTap: () => setState(() => _specialty = null)),
        for (final s in specialties)
          _Filter(
              label: s.name,
              icon: specialtyIcon(s.icon),
              selected: _specialty == s.id,
              onTap: () => setState(() => _specialty = _specialty == s.id ? null : s.id)),
      ]),
      const SizedBox(height: 20),
      AsyncView(
        value: ref.watch(practitionersProvider(search)),
        onRetry: () => ref.invalidate(practitionersProvider(search)),
        builder: (people) => people.isEmpty
            ? const StateNotice(title: 'No match', text: 'Try another name, or choose a specialty above.')
            : Column(children: [
                for (final p in people) Padding(padding: const EdgeInsets.only(bottom: 12), child: _PractitionerCard(p)),
              ]),
      ),
    ]);
  }
}

class _Filter extends StatelessWidget {
  const _Filter({required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? c.primary : c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: selected ? c.primary : c.line)),
        clipBehavior: Clip.antiAlias,
        child: TapArea(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 18, color: selected ? c.onPrimary : c.primary), const SizedBox(width: 7)],
              Text(label, style: context.text.labelMedium!.copyWith(color: selected ? c.onPrimary : c.ink)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PractitionerCard extends StatelessWidget {
  const _PractitionerCard(this.person);
  final Practitioner person;
  @override
  Widget build(BuildContext context) {
    final free = person.nextFree;
    return MediCard(
      onTap: () => context.push('/book/${person.id}', extra: person),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Avatar(person.fullName, size: 52),
        const SizedBox(width: 14),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(person.fullName, style: context.text.titleMedium),
          Text(person.specialty.name, style: context.text.bodySmall),
          const SizedBox(height: 10),
          Pill(free == null ? 'No free time for now' : 'First free: ${relativeDayInline(free)}, ${clock(free)}',
              tone: free == null ? context.colors.neutral : context.colors.free),
        ])),
        Icon(Icons.chevron_right_rounded, color: context.colors.muted),
      ]),
    );
  }
}
