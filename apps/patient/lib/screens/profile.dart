import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

import '../data.dart';
import '../push.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).valueOrNull;
    final clinic = ref.watch(clinicProvider).valueOrNull;
    final hue = ref.watch(themeProvider.select((t) => t.hue));
    return PageBody(children: [
      const SizedBox(height: 8),
      Row(children: [
        Avatar(user?.fullName ?? '', size: 62),
        const SizedBox(width: 16),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(user?.fullName ?? '', style: context.text.headlineSmall)),
          Text(user?.email ?? '', style: context.text.bodySmall),
        ])),
      ]),
      const SizedBox(height: 24),
      _Link(Icons.badge_outlined, 'Your details', 'Name, phone, reminders', () => context.push('/details')),
      _Link(Icons.palette_outlined, 'Colours', hueName(hue), () => context.push('/appearance')),
      _Link(Icons.hourglass_empty_rounded, 'Waiting list', 'Requests for an earlier time', () => context.push('/waitlist')),
      _Link(Icons.lock_outline_rounded, 'Privacy and security', 'Password, your data', () => context.push('/privacy')),
      if (clinic != null) ...[
        const SectionTitle('Your clinic'),
        MediCard(
            child: Column(children: [
          InfoLine(icon: Icons.local_hospital_outlined, text: clinic.name, strong: true),
          InfoLine(icon: Icons.place_outlined, text: clinic.address),
          InfoLine(icon: Icons.phone_outlined, text: clinic.phone),
          InfoLine(icon: Icons.emergency_outlined, text: 'In an emergency, call ${clinic.emergencyNumber}'),
        ])),
      ],
      const SizedBox(height: 24),
      ActionButton(label: 'Sign out', icon: Icons.logout_rounded, outlined: true, onPressed: ref.read(sessionProvider.notifier).signOut),
    ]);
  }
}

class _Link extends StatelessWidget {
  const _Link(this.icon, this.title, this.text, this.onTap);
  final IconData icon;
  final String title, text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: MediCard(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            Icon(icon, color: context.colors.primary),
            const SizedBox(width: 14),
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.text.titleSmall),
              Text(text, style: context.text.bodySmall),
            ])),
            Icon(Icons.chevron_right_rounded, color: context.colors.muted),
          ]),
        ),
      );
}

class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Colours')),
        body: const PageBody(maxWidth: 860, children: [ColorStudio()]),
      );
}

class DetailsScreen extends ConsumerWidget {
  const DetailsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Your details')),
        body: PageBody(children: [
          AsyncView(
              value: ref.watch(profileProvider),
              onRetry: () => ref.invalidate(profileProvider),
              builder: (p) => _DetailsForm(patient: p)),
        ]),
      );
}

class _DetailsForm extends ConsumerStatefulWidget {
  const _DetailsForm({required this.patient});
  final Patient patient;
  @override
  ConsumerState<_DetailsForm> createState() => _DetailsFormState();
}

class _DetailsFormState extends ConsumerState<_DetailsForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.patient.fullName);
  late final _phone = TextEditingController(text: widget.patient.phone);
  late double _distance = widget.patient.distanceKm.clamp(0, 60);
  late bool _reminders = widget.patient.remindersEnabled;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 6),
          TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Full name'),
              validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your name' : null),
          const SizedBox(height: 14),
          TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
          const SizedBox(height: 22),
          Text('Distance to the clinic: ${_distance.round()} km', style: context.text.titleSmall),
          Slider(
              value: _distance,
              max: 60,
              divisions: 60,
              semanticFormatterCallback: (v) => '${v.round()} kilometres',
              onChanged: (v) => setState(() => _distance = v)),
          Text('Used only to choose how early we remind you.', style: context.text.bodySmall),
          const SizedBox(height: 14),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _reminders,
              onChanged: (v) => setState(() => _reminders = v),
              title: Text('Reminders before a visit', style: context.text.titleSmall),
              subtitle: Text('Turning this off also cancels the reminders already planned.', style: context.text.bodySmall)),
          const SizedBox(height: 22),
          ActionButton(
              label: 'Save changes',
              onPressed: () async {
                if (!_form.currentState!.validate()) return;
                await ref.read(apiProvider).patch('/me', {
                  'full_name': _name.text.trim(),
                  'phone': _phone.text.trim(),
                  'distance_km': _distance,
                  'reminders_enabled': _reminders,
                });
                await ref.read(sessionProvider.notifier).reload();
                ref.invalidate(profileProvider);
                if (context.mounted) showMessage(context, 'Changes saved');
              }),
        ]),
      );
}

class PrivacyScreen extends ConsumerWidget {
  const PrivacyScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Privacy and security')),
        body: PageBody(children: [
          Callout(
              tone: context.colors.brand,
              icon: Icons.lock_outline_rounded,
              title: 'Who sees what',
              text: 'Only nurses and your own doctor can read your questionnaire. The front desk sees your visits and contact details. '
                  'MediSlot also estimates how likely a visit is to be missed, to plan reminders. It never affects your care or your place on a waiting list.'),
          const SectionTitle('Your data'),
          Text('Everything stored about you, including that estimate, as text you can keep.', style: context.text.bodyMedium),
          const SizedBox(height: 12),
          ActionButton(
              label: 'Copy my data',
              icon: Icons.copy_rounded,
              outlined: true,
              onPressed: () async {
                final data = await ref.read(apiProvider).get('/me/export');
                await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(data)));
                if (context.mounted) showMessage(context, 'Your data is on the clipboard');
              }),
          const SectionTitle('Notifications on this phone'),
          Text(
              PushService.configured
                  ? 'Lock-screen messages never mention who you see or why.'
                  : 'Phone notifications are not set up for this version. Messages appear inside the app.',
              style: context.text.bodyMedium),
          const SectionTitle('Change your password'),
          const PasswordChange(),
        ]),
      );
}
