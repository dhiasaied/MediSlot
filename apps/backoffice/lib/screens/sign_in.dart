import 'package:flutter/material.dart';
import 'package:medislot_core/medislot_core.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>(), _email = TextEditingController(), _password = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).signIn(_email.text.trim(), _password.text);
    } catch (error) {
      if (mounted) showMessage(context, errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final form = Form(
      key: _form,
      child: AutofillGroup(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Align(alignment: Alignment.centerLeft, child: BrandName(size: 36)),
          const SizedBox(height: 40),
          Text('Back-office', style: context.text.headlineMedium),
          Text('Sign in with your staff account.', style: context.text.bodyMedium!.copyWith(color: c.muted)),
          const SizedBox(height: 26),
          TextFormField(
              controller: _email,
              autofillHints: const [AutofillHints.username],
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: (v) => (v ?? '').contains('@') ? null : 'Enter your email'),
          const SizedBox(height: 14),
          TextFormField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              onFieldSubmitted: (_) => _submit(),
              decoration: const InputDecoration(labelText: 'Password'),
              validator: (v) => (v ?? '').isEmpty ? 'Enter your password' : null),
          const SizedBox(height: 22),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Signing in' : 'Sign in')),
        ]),
      ),
    );
    final side = Container(
      color: c.tint,
      padding: const EdgeInsets.all(56),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _MiniBoard(),
            const SizedBox(height: 40),
            Text('Every slot, seated.', style: context.text.displaySmall),
            const SizedBox(height: 10),
            Text('See who may not come, offer freed slots to people who are waiting, and read each questionnaire before the visit.',
                style: context.text.bodyLarge),
          ]),
        ),
      ),
    );
    return Scaffold(
      body: LayoutBuilder(builder: (context, box) {
        final panel = Center(
            child: SingleChildScrollView(
                padding: const EdgeInsets.all(28), child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 380), child: form)));
        return box.maxWidth < 900 ? panel : Row(children: [Expanded(child: panel), Expanded(child: side)]);
      }),
    );
  }
}

/// Decorative day board: cards seat themselves, one slot stays open.
class _MiniBoard extends StatelessWidget {
  const _MiniBoard();
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const rows = [[1, 1, 2, 1, 1], [1, 2, 1, 1, 2]];
    return ExcludeSemantics(
      child: Column(children: [
        for (final (r, row) in rows.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: Column(children: [
              Row(children: [
                for (final (i, kind) in row.indexed)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: SizedBox(
                        height: 60,
                        child: ClipRect(
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: context.still ? 0 : 1, end: 0),
                            duration: Duration(milliseconds: 600 + (r * 5 + i) * 90),
                            curve: Curves.easeOutQuart,
                            builder: (_, t, child) => FractionalTranslation(translation: Offset(0, t), child: child),
                            child: Container(
                                margin: EdgeInsets.only(top: kind == 2 ? 26 : 0),
                                decoration: BoxDecoration(
                                    color: kind == 2 ? c.open : c.primary,
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(12)))),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
              const SlotLip(),
            ]),
          ),
      ]),
    );
  }
}

class PatientsOnlyScreen extends ConsumerWidget {
  const PatientsOnlyScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
      body: Center(
          child: StateNotice(
              icon: Icons.phone_iphone_rounded,
              title: 'This space is for clinic staff',
              text: 'Your account is a patient account. Use the MediSlot patient app to manage your visits.',
              action: 'Sign out',
              onAction: ref.read(sessionProvider.notifier).signOut)));
}
