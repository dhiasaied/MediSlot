import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:medislot_core/medislot_core.dart';

class StartScreen extends StatelessWidget {
  const StartScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: Semantics(label: 'MediSlot is starting', child: const BrandMark(size: 88))));
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const BrandName(),
                      const SizedBox(height: 44),
                      SeatedCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Your next visit', style: context.text.labelMedium!.copyWith(color: c.onPrimary)),
                          const SizedBox(height: 6),
                          Text('Booked, prepared\nand easy to move.', style: context.text.headlineMedium!.copyWith(color: c.onPrimary)),
                          const SizedBox(height: 26),
                        ]),
                      ),
                      const SizedBox(height: 34),
                      Text('Care works better when the slot is kept.', style: context.text.headlineSmall),
                      const SizedBox(height: 10),
                      Text("Choose a time, answer a few questions before the visit, and pass your slot on when you can't come.",
                          style: context.text.bodyLarge!.copyWith(color: c.muted)),
                      const SizedBox(height: 30),
                      FilledButton(onPressed: () => context.go('/welcome/register'), child: const Text('Create an account')),
                      const SizedBox(height: 12),
                      OutlinedButton(onPressed: () => context.go('/welcome/sign-in'), child: const Text('I already have one')),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>(), _email = TextEditingController(), _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_form.currentState!.validate()) {
      await ref.read(sessionProvider.notifier).signIn(_email.text.trim(), _password.text);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: Form(
          key: _form,
          child: AutofillGroup(
            child: PageBody(maxWidth: 440, children: [
              Text('Welcome back', style: context.text.headlineMedium),
              const SizedBox(height: 24),
              TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.username],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Email'),
                  validator: validEmail),
              const SizedBox(height: 14),
              PasswordField(controller: _password, label: 'Password', hints: const [AutofillHints.password]),
              const SizedBox(height: 24),
              ActionButton(label: 'Sign in', onPressed: _submit),
              const SizedBox(height: 10),
              TextButton(onPressed: () => context.go('/welcome/register'), child: const Text('Create an account')),
            ]),
          ),
        ),
      );
}

String? validEmail(String? v) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim()) ? null : 'Enter an email such as name@example.com';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _email = TextEditingController(), _phone = TextEditingController();
  final _password = TextEditingController();
  DateTime? _birth;

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    await ref.read(sessionProvider.notifier).register({
      'full_name': _name.text.trim(),
      'email': _email.text.trim(),
      'phone': _phone.text.trim(),
      'password': _password.text,
      'birth_date': isoDate(_birth!),
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: Form(
          key: _form,
          child: PageBody(maxWidth: 440, children: [
            Text('Create your account', style: context.text.headlineMedium),
            const SizedBox(height: 24),
            TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                decoration: const InputDecoration(labelText: 'Full name'),
                validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your name' : null),
            const SizedBox(height: 14),
            BirthDateField(value: _birth, onChanged: (d) => setState(() => _birth = d)),
            const SizedBox(height: 14),
            TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                autofillHints: const [AutofillHints.telephoneNumber],
                decoration: const InputDecoration(labelText: 'Phone (optional)', helperText: 'So the clinic can call you about a visit')),
            const SizedBox(height: 14),
            TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Email'),
                validator: validEmail),
            const SizedBox(height: 14),
            PasswordField(controller: _password, label: 'Password', minLength: 10, hints: const [AutofillHints.newPassword]),
            const SizedBox(height: 24),
            ActionButton(label: 'Create account', onPressed: _submit),
            const SizedBox(height: 10),
            TextButton(onPressed: () => context.go('/welcome/sign-in'), child: const Text('I already have an account')),
          ]),
        ),
      );
}

class BirthDateField extends StatelessWidget {
  const BirthDateField({super.key, required this.value, required this.onChanged});
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  @override
  Widget build(BuildContext context) => FormField<DateTime>(
        validator: (_) => value == null ? 'Choose your date of birth' : null,
        builder: (field) => Semantics(
          button: true,
          child: TapArea(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                  context: context,
                  initialDate: value ?? DateTime(now.year - 30),
                  firstDate: DateTime(1900),
                  lastDate: now,
                  initialDatePickerMode: DatePickerMode.year);
              if (picked != null) {
                onChanged(picked);
                field.didChange(picked);
              }
            },
            child: InputDecorator(
                isEmpty: value == null,
                decoration: InputDecoration(
                    labelText: 'Date of birth', errorText: field.errorText, suffixIcon: const Icon(Icons.calendar_month_rounded)),
                child: value == null ? null : Text(fullDate(value!), style: context.text.bodyLarge)),
          ),
        ),
      );
}
