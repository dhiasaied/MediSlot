import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/session.dart';
import 'feedback.dart';

class PasswordField extends StatefulWidget {
  const PasswordField({super.key, required this.controller, required this.label, this.minLength = 1, this.hints});
  final TextEditingController controller;
  final String label;
  final int minLength;
  final List<String>? hints;
  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: widget.controller,
        obscureText: _hidden,
        autofillHints: widget.hints,
        decoration: InputDecoration(
            labelText: widget.label,
            helperText: widget.minLength > 1 ? 'At least ${widget.minLength} characters' : null,
            suffixIcon: IconButton(
                tooltip: _hidden ? 'Show password' : 'Hide password',
                onPressed: () => setState(() => _hidden = !_hidden),
                icon: Icon(_hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded))),
        validator: (v) => (v ?? '').isEmpty
            ? 'Enter your password'
            : v!.length < widget.minLength
                ? 'Use at least ${widget.minLength} characters'
                : null,
      );
}

/// The current password, the new one, and a fresh session afterwards.
class PasswordChange extends ConsumerStatefulWidget {
  const PasswordChange({super.key});
  @override
  ConsumerState<PasswordChange> createState() => _PasswordChangeState();
}

class _PasswordChangeState extends ConsumerState<PasswordChange> {
  final _form = GlobalKey<FormState>(), _current = TextEditingController(), _next = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final email = ref.read(sessionProvider).requireValue!.email;
    await ref.read(apiProvider).post('/me/password', {'current': _current.text, 'new': _next.text});
    // Every session was closed on the server, so open a fresh one here.
    await ref.read(sessionProvider.notifier).signIn(email, _next.text);
    if (!mounted) return;
    _current.clear();
    _next.clear();
    showMessage(context, 'Password changed. Other devices were signed out.');
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PasswordField(controller: _current, label: 'Current password'),
          const SizedBox(height: 14),
          PasswordField(controller: _next, label: 'New password', minLength: 10),
          const SizedBox(height: 18),
          ActionButton(label: 'Change password', onPressed: _save),
        ]),
      );
}
